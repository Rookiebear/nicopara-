import NicoKit
import Observation

/// Everything one video page shows, loaded once and kept while the page is on the stack
/// (so going back to it finds the player paused where it was).
@MainActor @Observable
final class VideoPageModel {
    let id: VideoID
    /// 一覧から開いたときの並び。コントロールセンターの前後のボタンに使う。
    @ObservationIgnored var queue: PlaybackQueue?

    private(set) var info: VideoInfo?
    private(set) var loadError: String?

    private(set) var player: PlayerModel?
    /// Long-press speed for the player (应用设置).
    var boostRate: Float = 2 {
        didSet { player?.boostRate = boostRate }
    }
    /// 循环播放 (应用设置 / ⚙ menu).
    var loops = false {
        didSet { player?.loops = loops }
    }
    /// The quality being played (画质 / 音质); nil IDs mean 自动.
    private(set) var selection = HLSSelection.automatic
    /// Goes up each time the video plays to its end (not when looping), for 自动播放下一个.
    private(set) var endedCount = 0
    /// The account's NG list (when 同步账号屏蔽设置 is on and logged in).
    private(set) var ngItems: [NGItem] = []
    private(set) var isStarting = false
    private(set) var playError: String?

    private(set) var comments: [NicoComment] = [] {
        didSet { commentsVersion += 1 }
    }
    @ObservationIgnored private var commentsVersion = 0
    private(set) var commentsLoaded = false
    private(set) var commentsError: String?

    /// 書きかけのコメント。縦向きと全画面で共通。
    var draft = CommentDraft() {
        didSet { if draft.body != oldValue.body { postError = nil } }
    }
    private(set) var isPosting = false
    private(set) var postError: String?
    /// ニコるの返事を待っているコメントのID。
    private(set) var pendingNicoru: Set<String> = []
    var nicoruError: String?

    private(set) var related: [VideoSummary] = []
    private(set) var profile: UserProfile?
    private(set) var uploadCount: Int?
    private(set) var series: SeriesPosition?

    private(set) var isLiked = false
    private(set) var likeCount = 0
    /// nil when not known (guests, or the watch data didn't say).
    private(set) var isFollowing: Bool?
    private(set) var actionError: String?
    /// The login the watch data was loaded with; reload when it changes.
    private var loadedSession: String?
    private var hasLoaded = false
    @ObservationIgnored private var progress: WatchProgressStore?

    /// 映像を手放したときの状態。ページに戻ったとき、同じ場面で止まった状態に戻す。
    private struct Parked {
        var position: Double
        var rate: Float
        var isMirrored: Bool
    }
    @ObservationIgnored private var parked: Parked?
    /// 再生の準備の途中で別の画面へ移った。戻ってきたら、改めて始める。
    @ObservationIgnored private var startsOnReturn = false

    /// 「最後まで再生した」を見張るための値。別のモデルに替わったときと区別する。
    struct EndMark: Equatable {
        var model: ObjectIdentifier
        var count: Int

        func ended(since old: EndMark) -> Bool { model == old.model && count > old.count }
    }
    var endMark: EndMark { EndMark(model: ObjectIdentifier(self), count: endedCount) }

    /// コントロールセンターから頼まれた、並びの前後への移動。画面のほうで見張って移る。
    struct StepMark: Equatable {
        var model: ObjectIdentifier
        var count: Int
        var offset: Int

        func requested(since old: StepMark) -> Bool { model == old.model && count > old.count }
    }
    private var stepCount = 0
    private var stepOffset = 0
    var stepMark: StepMark { StepMark(model: ObjectIdentifier(self), count: stepCount, offset: stepOffset) }

    init(id: VideoID, queue: PlaybackQueue? = nil) {
        self.id = id
        self.queue = queue
    }

    /// 再生を止めて、コントロールセンターの欄も空ける。映像は読み込んだまま残す。
    func pause() {
        player?.pause()
        NowPlayingCenter.shared.clear(self)
    }

    /// 再生を止めて、読み込んだ映像も手放す。続けて開いた動画の分が、裏に溜まらないようにする。
    func stop() {
        if let player {
            parked = Parked(position: player.currentTime, rate: player.playbackRate, isMirrored: player.isMirrored)
            player.finish()
            self.player = nil
        }
        lastShown = nil
        NowPlayingCenter.shared.clear(self)
    }

    /// 再生中なら欄を受け持つ。止まっているときは、受け持っている場合だけ出し直す。
    private func updateNowPlaying() {
        if let player, player.player.timeControlStatus != .paused {
            NowPlayingCenter.shared.activate(self)
        } else {
            NowPlayingCenter.shared.refresh(self)
        }
    }

    /// Loads the watch data (again if the login changed), starts playback once, and fills in
    /// comments, related videos, uploader numbers and the series alongside.
    func load(_ client: NicoClient, autoplay: Bool = true,
              selection: (VideoInfo) -> HLSSelection = { _ in .automatic }, loadNG: Bool = false) async {
        guard !hasLoaded || loadedSession != client.userSession else {
            // 手放した映像は、止まった状態で読み込み直す。
            if player == nil, parked != nil || startsOnReturn { await startPlayback(client, autoplay: parked == nil) }
            return
        }
        hasLoaded = true
        loadedSession = client.userSession
        do {
            let info = try await client.videoInfo(id)
            self.info = info
            loadError = nil
            isLiked = info.isLiked ?? false
            likeCount = info.counts.like
            isFollowing = info.isFollowingUploader
        } catch {
            // 途中で別の画面へ移ったときは、戻ってきたら読み直す。
            if !Task.isCancelled { loadError = error.localizedDescription }
            hasLoaded = false
            return
        }
        guard let info else { return }

        // コメントなどは、再生の準備を待たずに読み始める。
        // 読み込みの途中で小窓にしても、取得を続ける。(画面の `.task` は、ページを閉じると取り消される。)
        let extras = Task { await self.loadExtras(client, info, loadNG: loadNG) }
        if player == nil {
            if parked != nil {
                await startPlayback(client, autoplay: false)
            } else {
                self.selection = selection(info)
                if autoplay { await startPlayback(client) }
            }
        }

        await extras.value
    }

    private func loadExtras(_ client: NicoClient, _ info: VideoInfo, loadNG: Bool) async {
        async let comments: Void = loadComments(client, info, loadNG: loadNG && client.isLoggedIn)
        async let related: Void = loadRelated(client)
        async let uploader: Void = loadUploader(client, info)
        async let series: Void = loadSeries(client, info)
        _ = await (comments, related, uploader, series)
    }

    /// 設定に従って読み込む。動画ページと小さいプレイヤーで共通。
    func load(_ client: NicoClient, settings: AppSettings, network: NetworkStatus, progress: WatchProgressStore,
              autoplay: Bool) async {
        self.progress = progress
        boostRate = Float(settings.boostRate)
        loops = settings.loopPlayback
        await load(client, autoplay: autoplay,
                   selection: { settings.defaultSelection(for: $0, isCellular: network.isCellular) },
                   loadNG: settings.syncAccountNG)
    }

    /// NGを当てはめたコメント。コメントか設定が変わるまで、同じ結果を使い回す。
    struct ShownComments {
        fileprivate var version: Int
        fileprivate var options: DanmakuFilterOptions
        /// 映像に重ねるもの。同じものはまとめ、`counts` に数を入れる。
        var overlay: [NicoComment]
        var counts: [String: Int]
        /// 一覧に出すもの。
        var list: [NicoComment]
        /// 場面ごとのコメントの多さ(0〜1)。
        var heat: [Double]
    }
    @ObservationIgnored private var lastShown: ShownComments?

    /// 動画ページ、全画面、小窓で共通。
    func shownComments(_ settings: AppSettings) -> ShownComments {
        let comments = self.comments // 使い回すときも読んで、画面が変化を見張れるようにする。
        let options = settings.filterOptions(ng: ngItems)
        if let lastShown, lastShown.version == commentsVersion, lastShown.options == options { return lastShown }
        let overlay = DanmakuFilter.forOverlay(comments, options)
        let list = DanmakuFilter.forList(comments, options)
        let shown = ShownComments(version: commentsVersion, options: options, overlay: overlay.comments,
                                  counts: overlay.counts, list: list,
                                  heat: CommentHeat.levels(list, duration: info?.duration ?? 0))
        lastShown = shown
        return shown
    }

    /// 上下に固定するコメントの翻訳(コメントのID → 訳文)。
    func danmakuTranslations(_ settings: AppSettings, _ translator: TranslationStore) -> [String: String] {
        guard settings.translationEnabled else { return [:] }
        var result: [String: String] = [:]
        for comment in comments where comment.position != .scroll {
            if let text = translator.translation(of: comment.body, to: settings.translationTarget) {
                result[comment.id] = text
            }
        }
        return result
    }

    func startPlayback(_ client: NicoClient, autoplay: Bool = true) async {
        guard var info, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        startsOnReturn = false
        let parked = self.parked
        do {
            // 時間がたつと再生用の鍵が切れるので、戻ってきたときと、失敗のあとは取り直す。
            if parked != nil || playError != nil {
                info = try await client.videoInfo(id)
                self.info = info
            }
            let playback = try await client.hlsPlayback(for: info, selection: selection)
            // 受け取ったときには、もう別の画面へ移っていることがある。裏で音が出ないようにする。
            try Task.checkCancellation()
            let model = PlayerModel(fallbackDuration: info.duration)
            model.boostRate = boostRate
            model.loops = loops
            if let parked {
                model.playbackRate = parked.rate
                model.isMirrored = parked.isMirrored
            }
            model.onEnded = { [weak self] in self?.endedCount += 1 }
            model.onProgress = { [id = self.id, weak progress = self.progress] position, duration in
                progress?.record(id, position: position, duration: duration)
            }
            model.onPlaybackChange = { [weak self] in self?.updateNowPlaying() }
            model.load(playback.url, cookies: playback.httpCookies,
                       startAt: PlaybackHandoff.take(for: id) ?? parked?.position ?? progress?.resumePosition(for: id) ?? 0,
                       autoplay: autoplay)
            player = model
            self.parked = nil
            playError = nil
            updateNowPlaying()
            // As the site's player does: count the view and add it to the account's history.
            // 戻ってきて読み直しただけなら、もう一度は数えない。
            if parked == nil {
                let watched = info
                Task { try? await client.reportPlayback(of: watched) }
            }
        } catch {
            if Task.isCancelled {
                startsOnReturn = true
            } else {
                playError = error.localizedDescription
            }
        }
    }

    /// 再生が途中で止まったとき、再生用のURLを取り直して、同じ位置から続ける。
    func reloadPlayback(_ client: NicoClient) async {
        guard let player, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            let info = try await client.videoInfo(id)
            let playback = try await client.hlsPlayback(for: info, selection: selection)
            // 待っている間にページを閉じていたら、始めない。
            guard self.player === player else { return }
            self.info = info
            player.load(playback.url, cookies: playback.httpCookies, startAt: player.currentTime)
        } catch {
            player.fail(error.localizedDescription)
        }
    }

    /// 画质 / 音质: asks Niconico for a playlist with just that quality (nil = 自动, all of them)
    /// and continues from the same moment.
    func switchQuality(_ client: NicoClient, videoID: String?, audioID: String?) async {
        guard let player else { return }
        let newSelection = HLSSelection(videoID: videoID, audioID: audioID)
        guard newSelection != selection else { return }
        do {
            // 時間がたつと再生用の鍵が切れるので、取り直してから頼む。
            let info = try await client.videoInfo(id)
            let playback = try await client.hlsPlayback(for: info, selection: newSelection)
            guard self.player === player else { return }
            self.info = info
            selection = newSelection
            player.load(playback.url, cookies: playback.httpCookies, startAt: player.currentTime, autoplay: player.isPlaying)
            actionError = nil
        } catch {
            actionError = "画質や音質を変えられませんでした：\(error.localizedDescription)"
        }
    }

    /// The video to play after this one: the next in its series if known, else the first
    /// related video.
    func nextVideo(_ client: NicoClient) async -> VideoID? {
        if let series, let order = series.order {
            let pageSize = 100
            let page = (order) / pageSize + 1 // the page holding order + 1
            if let result = try? await client.series(series.series.id, page: page, pageSize: pageSize),
               let next = result.entries.first(where: { $0.order == order + 1 }) {
                return next.video.id
            }
        }
        return related.first?.id
    }

    /// いいね, synced with the account. Updates at once and rolls back if the call fails.
    func toggleLike(_ client: NicoClient) async {
        let liked = !isLiked
        isLiked = liked
        likeCount += liked ? 1 : -1
        do {
            try await client.setLiked(liked, video: id)
            actionError = nil
        } catch {
            isLiked = !liked
            likeCount += liked ? -1 : 1
            actionError = "いいね！できませんでした：\(error.localizedDescription)"
        }
    }

    /// 关注 / 取消关注 the uploader, synced with the account. Returns the new state on success.
    @discardableResult
    func toggleFollow(_ client: NicoClient) async -> Bool? {
        guard case .user(let userID, _, _) = info?.uploader else { return nil }
        let following = !(isFollowing ?? false)
        isFollowing = following
        do {
            try await client.setFollowing(following, user: userID)
            if let profile { self.profile?.followerCount = max(0, profile.followerCount + (following ? 1 : -1)) }
            actionError = nil
            return following
        } catch {
            isFollowing = !following
            actionError = "フォローできませんでした：\(error.localizedDescription)"
            return nil
        }
    }

    /// 書いたコメントを、今の再生位置に1回だけ投稿する。失敗しても送り直さず、文字は残す。
    func postComment(_ client: NicoClient) async -> Bool {
        guard let info, let player, !isPosting, draft.isPostable else { return false }
        isPosting = true
        defer { isPosting = false }
        do {
            let posted = try await client.postComment(draft, to: info, at: player.playbackTime)
            // 一覧と画面のコメントは、再生位置の順に並んでいる。
            let index = comments.firstIndex { $0.vposMs > posted.vposMs } ?? comments.endIndex
            comments.insert(posted, at: index)
            self.info?.counts.comment += 1
            draft.body = ""
            postError = nil
            return true
        } catch {
            postError = error.localizedDescription
            return false
        }
    }

    /// ニコる。もうニコっていれば取り消す。返事が来るまで、同じコメントには重ねて送らない。
    func toggleNicoru(_ comment: NicoComment, _ client: NicoClient) async {
        guard let info, !pendingNicoru.contains(comment.id) else { return }
        pendingNicoru.insert(comment.id)
        defer { pendingNicoru.remove(comment.id) }
        do {
            var updated = comment
            if let given = comment.nicoruID {
                try await client.cancelNicoru(given)
                updated.nicoruID = nil
                updated.nicoruCount = max(0, comment.nicoruCount - 1)
            } else {
                let result = try await client.sendNicoru(comment, of: info)
                updated.nicoruID = result.id
                updated.nicoruCount = result.count
            }
            if let index = comments.firstIndex(where: { $0.id == comment.id }) { comments[index] = updated }
        } catch {
            nicoruError = error.localizedDescription
        }
    }

    /// コメントを読めなかったとき、もう一度読む。
    func reloadComments(_ client: NicoClient) async {
        guard commentsLoaded else { return }
        commentsLoaded = false
        commentsError = nil
        // コメントを読むための鍵も、時間がたつと切れるので取り直す。
        if let fresh = try? await client.videoInfo(id) { info = fresh }
        guard let info else { return }
        await loadComments(client, info, loadNG: false)
    }

    private func loadComments(_ client: NicoClient, _ info: VideoInfo, loadNG: Bool) async {
        async let ng = loadNG ? (try? await client.ngSettings()) : nil
        async let found = client.comments(for: info)
        // 隠すはずのコメントが一瞬出ないよう、NGの設定を先に入れる。
        if let items = await ng { ngItems = items }
        do {
            comments = try await found
            commentsError = nil
        } catch {
            commentsError = "コメントを読み込めませんでした：\(error.localizedDescription)"
        }
        commentsLoaded = true
    }

    private func loadRelated(_ client: NicoClient) async {
        related = (try? await client.relatedVideos(to: id)) ?? []
    }

    private func loadUploader(_ client: NicoClient, _ info: VideoInfo) async {
        guard case .user(let userID, _, _) = info.uploader else { return }
        async let profile = try? client.userProfile(userID)
        async let uploads = try? client.userVideos(userID, pageSize: 1)
        self.profile = await profile
        // The user API's own answer is the reliable one; the watch data sometimes lacks it.
        if let following = self.profile?.isFollowing { isFollowing = following }
        uploadCount = await uploads?.totalCount
    }

    private func loadSeries(_ client: NicoClient, _ info: VideoInfo) async {
        series = try? await client.seriesPosition(of: info)
    }
}

extension VideoPageModel: NowPlayingSource {
    var nowPlayingInfo: NowPlayingInfo? {
        // 次の動画を読み込んでいる間は、並びの情報で先に出しておく。
        let item = queue?.item(0, from: id)
        guard let title = info?.title ?? item?.title else { return nil }
        return NowPlayingInfo(
            title: title, artist: info?.uploader?.name ?? "", artworkURL: info?.thumbnailURL ?? item?.thumbnailURL,
            duration: player?.duration ?? Double(info?.duration ?? item?.duration ?? 0),
            position: player?.currentTime ?? 0, rate: player?.currentRate ?? 0, isVideo: true,
            hasPrevious: queue?.item(-1, from: id) != nil, hasNext: queue?.item(1, from: id) != nil
        )
    }

    func handle(_ command: NowPlayingCommand) {
        switch command {
        case .play: player?.play()
        case .pause: player?.pause()
        case .toggle: player?.togglePlay()
        case .step(let offset):
            stepOffset = offset
            stepCount += 1
        case .skip(let seconds):
            if let player { player.seek(to: player.currentTime + seconds) }
        case .seek(let position): player?.seek(to: position)
        }
    }
}
