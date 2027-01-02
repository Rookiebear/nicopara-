import NicoKit
import SwiftUI

/// 動画ページ。上に映像を固定し、下は1枚の縦スクロールにする。コメントの一覧は、映像を
/// 見せたまま、下から出るシートで開く。動画の詳細も同じ形で開く。
///
/// Fullscreen is a separate landscape screen sharing the same player, shown without the
/// slide-up animation so switching is quick.
struct VideoPage: View {
    @Environment(AccountStore.self) private var account
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(TranslationStore.self) private var translator
    @Environment(ListenStore.self) private var listen
    @Environment(MiniPlayerStore.self) private var mini
    @Environment(NetworkStatus.self) private var network
    @Environment(WatchProgressStore.self) private var progress
    @State private var page: VideoPageModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingComments = false
    @State private var showingDetails = false
    @State private var isFullscreen = false
    @State private var pull = PullToMinimize()
    /// このページが、タブの中で何枚目か。
    @State private var level: Int?

    private let queue: PlaybackQueue?

    /// `queue` があれば、並びの前後の動画へ、同じページのまま移れる(全画面も保つ)。
    init(id: VideoID, queue: PlaybackQueue? = nil) {
        self.queue = queue
        _page = State(initialValue: VideoPageModel(id: id, queue: queue))
    }

    var body: some View {
        VStack(spacing: 0) {
            // 引っ張ったとき、下の内容より手前に映像を出す。
            // キーボードが出て下が狭くなっても、映像は縮めない。
            playerArea.zIndex(1).layoutPriority(1)
            lowerArea.modifier(PulledContent(pull: pull))
        }
        .background(Theme.background)
        // 途中まで戻る操作でも呼ばれるので、数えるのは最初の1回だけ。
        .onAppear { if level == nil { level = router.noteVideo(in: currentTab) } }
        .onChange(of: isCovered) { if isCovered { keepWatching() } }
        .toolbar(.hidden, for: .navigationBar)
        // 下部タブを隠すのは動画ページだけ。上に別の画面が重なったら出す。
        .toolbar(isCovered && !router.isVideoOnTop(in: currentTab) ? .visible : .hidden, for: .tabBar)
        // Only our own close button: never the system back button (search used to leave it showing).
        .navigationBarBackButtonHidden(true)
        .task(id: LoadKey(video: page.id, session: account.client.userSession)) {
            listen.pause()
            if let playing = mini.handOver(to: page.id) {
                playing.queue = queue
                page = playing
            }
            await page.load(account.client, settings: settings, network: network, progress: progress, autoplay: settings.autoplay)
        }
        .onChange(of: settings.loopPlayback) { page.loops = settings.loopPlayback }
        .onChange(of: settings.boostRate) { page.boostRate = Float(settings.boostRate) }
        .onChange(of: page.endMark) { old, new in if new.ended(since: old), !isCovered { playNext() } }
        .onChange(of: page.stepMark) { old, new in
            if new.requested(since: old), !isCovered { step(new.offset)?() }
        }
        // Translate the top / bottom danmaku up front: they are few, and their translation
        // must be ready when they appear (scrolling danmaku are not translated).
        .task(id: TranslationKey(loaded: page.commentsLoaded, enabled: settings.translationEnabled,
                                 target: settings.translationTarget)) {
            guard page.commentsLoaded, settings.translationEnabled else { return }
            await translator.request(page.comments.filter { $0.position != .scroll }.map(\.body),
                                     to: settings.translationTarget)
        }
        // 別の動画を開いたときと、ページを閉じたときは止める。全画面と小窓では続ける。
        .onDisappear {
            guard !isFullscreen, mini.page !== page else { return }
            if continuesInMini {
                mini.keep(page, queue: queue, from: nil)
            } else if isCovered, !router.isVideoOnTop(in: currentTab) {
                page.pause() // すぐ戻ってくることが多いので、映像は残しておく。
            } else {
                page.stop()
            }
        }
        .fullScreenCover(isPresented: $isFullscreen, onDismiss: { OrientationLock.set(.portrait) }) {
            if let player = page.player {
                let shown = page.shownComments(settings)
                FullscreenPlayer(
                    page: page, model: player, title: page.info?.title ?? "",
                    danmaku: shown.overlay, danmakuCounts: shown.counts,
                    danmakuTranslations: overlayTranslations, heat: heat(shown), quality: qualityOptions,
                    onReload: reloadPlayback,
                    onExit: toggleFullscreen,
                    onPrevious: step(-1), onNext: step(1)
                )
            } else {
                fullscreenPlaceholder
            }
        }
    }

    /// 映像の下。情報と、その上に重ねる詳細やコメント一覧、下端の入力欄。
    private var lowerArea: some View {
        ZStack {
            VideoInfoTab(page: page, onShowDetails: { setDetails(visible: true) }, onGoHome: goHome)
                .id(page.id)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let queue { NextVideoBar(queue: queue, current: page.id, onSelect: { move(to: $0) }) }
                }
                .accessibilityHidden(showingComments || showingDetails)
            if showingDetails {
                VideoDetailPanel(page: page, onClose: { setDetails(visible: false) })
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom))
            }
            if showingComments {
                CommentsPanel(page: page, comments: page.shownComments(settings).list, onSeek: { seconds in
                    page.player?.seek(to: seconds)
                    page.player?.play()
                }, onClose: { setComments(visible: false) })
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CommentComposer(page: page, onShowComments: { setComments(visible: !showingComments) })
        }
        .scrollDismissesKeyboard(.interactively)
        .clipped()
    }

    // MARK: Player

    private var playerArea: some View {
        ZStack {
            if isCovered, mini.page === page {
                // 映像は小窓に出ている。
                Color.black
                CoverImage(url: page.info?.thumbnailURL)
            } else if let player = page.player {
                let shown = page.shownComments(settings)
                PlayerSurface(
                    model: player, title: page.info?.title ?? "", isFullscreen: false,
                    danmaku: shown.overlay, danmakuCounts: shown.counts,
                    danmakuTranslations: overlayTranslations, heat: heat(shown),
                    quality: qualityOptions,
                    isReloading: page.isStarting, onReload: reloadPlayback,
                    onBack: close,
                    onPull: onPull,
                    onPrevious: step(-1), onNext: step(1),
                    onToggleFullscreen: toggleFullscreen
                )
            } else {
                playerPlaceholder
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .modifier(PulledPicture(pull: pull))
    }

    /// 再生が始まるまでと、再生できなかったときの表示。
    @ViewBuilder private var playerPlaceholder: some View {
        Color.black
        CoverImage(url: page.info?.thumbnailURL)
        if let message = page.loadError ?? page.playError {
            VStack(spacing: 10) {
                Text(message).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center)
                Button("再試行") {
                    Task {
                        if page.info == nil {
                            await page.load(account.client, settings: settings, network: network, progress: progress, autoplay: true)
                        } else {
                            await page.startPlayback(account.client)
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.accentFill)
                if let next = step(1) {
                    Button("次の動画", action: next).buttonStyle(.bordered).tint(.white)
                }
            }
            .padding()
            .background(.black.opacity(0.6), in: .rect(cornerRadius: 10))
        } else if page.info != nil, !page.isStarting, !settings.autoplay {
            Button {
                Task { await page.startPlayback(account.client) }
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
                    .padding(22)
                    .background(.black.opacity(0.5), in: .circle)
            }
        } else {
            ProgressView().tint(.white).controlSize(.large)
        }
        VStack {
            HStack {
                PlayerCloseButton(action: close)
                Spacer()
            }
            .padding(.horizontal, 4)
            Spacer()
        }
    }

    /// 映像を下へ引っ張る操作。小窓を使わない設定ならnil。
    private var onPull: ((GestureSurface.Pull) -> Void)? {
        guard settings.miniPlayer else { return nil }
        return { pulled($0) }
    }

    /// 再生中なら小窓にして閉じる。
    private func close() {
        if keepsPlaying { minimize() } else { dismiss() }
    }

    private func goHome() {
        if keepsPlaying { mini.keep(page, queue: queue, from: pull.pictureFrame) }
        router.goHome(from: currentTab)
    }

    private var keepsPlaying: Bool { settings.miniPlayer && page.player?.isPlaying == true }

    /// このページの上に、別の画面が重なっているか。
    private var isCovered: Bool {
        guard let level else { return false }
        return router.depth(in: currentTab) > level
    }

    /// 重なった画面が動画でなければ、再生を小窓で続ける。
    private var continuesInMini: Bool { isCovered && keepsPlaying && !router.isVideoOnTop(in: currentTab) }

    /// タグや投稿者などを押して別の画面へ移ったとき、小窓にして再生を続ける。
    private func keepWatching() {
        let frame = pull.pictureFrame
        Task {
            // 開いたのが動画ページかどうかは、その画面が出てから分かる。
            try? await Task.sleep(for: .milliseconds(50))
            guard continuesInMini, !isFullscreen, mini.page !== page else { return }
            mini.keep(page, queue: queue, from: frame)
        }
    }

    /// 映像を小窓にして、動画を開く前の画面に戻る。
    private func minimize() {
        mini.keep(page, queue: queue, from: pull.pictureFrame)
        // 映像が隅へ動くのが画面の切り替わりなので、ページの横滑りは出さない。
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { router.closeVideos(in: currentTab) }
    }

    /// 映像を下へ引っ張る操作。十分に動かすか、下へ払うと小窓になる。途中で離すと元に戻る。
    private func pulled(_ update: GestureSurface.Pull) {
        switch update.phase {
        case .changed:
            // 上へなぞるのは全画面にする操作なので、映像は動かさない。
            pull.translation = update.translation.height > 0 ? update.translation : .zero
        case .ended where update.translation.height > 100
            || (update.translation.height > 20 && update.velocity.height > 800):
            // 左右どちらかへはっきり動かしたら、その側の隅へ。まっすぐ下なら前と同じ場所へ。
            let sideways = update.translation.width + update.velocity.width * 0.2
            if abs(sideways) > 40 { mini.place(on: sideways < 0 ? .left : .right) }
            minimize()
        case .ended, .cancelled:
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) { pull.translation = .zero }
        }
    }

    private func toggleFullscreen() {
        let entering = !isFullscreen
        if entering { OrientationLock.set(.landscape) }
        // No slide-up animation: the rotation itself is the transition.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isFullscreen = entering }
    }

    private var qualityOptions: PlayerQualityOptions {
        PlayerQualityOptions(
            videos: page.info?.videoStreams ?? [],
            audios: page.info?.audioStreams ?? [],
            selectedVideo: page.selection.videoID,
            selectedAudio: page.selection.audioID,
            onSelect: { video, audio in
                Task { await page.switchQuality(account.client, videoID: video, audioID: audio) }
            }
        )
    }

    /// 再生が途中で止まったとき、同じ位置から読み込み直す。
    private func reloadPlayback() {
        Task { await page.reloadPlayback(account.client) }
    }

    /// 最後まで再生したあと。連続再生なら並びの次へ進む。そうでなければ「次の動画を自動再生」がオンの
    /// ときだけ、並びの次、シリーズの次、関連動画の順に探す。
    private func playNext() {
        guard !settings.loopPlayback, queue?.isContinuous == true || settings.autoplayNext else { return }
        if queue != nil {
            step(1)?()
            return
        }
        let ended = page
        Task {
            // 探している間に別の動画へ移っていたら、何もしない。
            guard let next = await ended.nextVideo(account.client), page === ended, !isCovered else { return }
            move(to: next)
        }
    }

    // MARK: 並び

    private struct LoadKey: Equatable {
        var video: VideoID
        var session: String?
    }

    /// 並びの前後の動画へ移る操作。移る先がなければnil。
    private func step(_ offset: Int) -> (() -> Void)? {
        guard let target = queue?.item(offset, from: page.id) else { return nil }
        return { move(to: target.id) }
    }

    private func move(to id: VideoID) {
        page.player?.finish()
        showingDetails = false
        let opened = VideoPageModel(id: id, queue: queue)
        page = opened
        NowPlayingCenter.shared.activate(opened)
    }

    /// 全画面のまま次の動画を読み込んでいる間と、再生できなかったときの表示。
    private var fullscreenPlaceholder: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                if let message = page.loadError ?? page.playError {
                    Text(verbatim: message).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center)
                    if let next = step(1) { Button("次の動画", action: next).buttonStyle(.bordered).tint(.white) }
                } else {
                    ProgressView().tint(.white).controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button(action: toggleFullscreen) {
                Image(systemName: "chevron.left").font(.title3).foregroundStyle(.white)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("全画面を終了")
        }
        .statusBarHidden()
    }

    // MARK: Danmaku

    /// シークバーの上に出す、場面ごとのコメントの多さ。
    private func heat(_ shown: VideoPageModel.ShownComments) -> [Double] { settings.showsHeatGraph ? shown.heat : [] }

    /// Translations for the top / bottom danmaku on screen (comment ID → text).
    private var overlayTranslations: [String: String] { page.danmakuTranslations(settings, translator) }

    private struct TranslationKey: Equatable {
        var loaded: Bool
        var enabled: Bool
        var target: String
    }

    private func setDetails(visible: Bool) {
        withAnimation(.easeOut(duration: 0.25)) { showingDetails = visible }
    }

    private func setComments(visible: Bool) {
        withAnimation(.easeOut(duration: 0.25)) { showingComments = visible }
    }
}

/// Landscape fullscreen: status bar and home indicator hidden, brightness / volume gestures on.
struct FullscreenPlayer: View {
    let page: VideoPageModel
    let model: PlayerModel
    let title: String
    var danmaku: [NicoComment] = []
    var danmakuCounts: [String: Int] = [:]
    var danmakuTranslations: [String: String] = [:]
    var heat: [Double] = []
    var quality = PlayerQualityOptions()
    var onReload: (() -> Void)?
    let onExit: () -> Void
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?

    @State private var isComposing = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // Needed for the volume gesture; while it is on screen iOS doesn't show its own
            // volume popup.
            HiddenVolumeView().frame(width: 1, height: 1)
            PlayerSurface(model: model, title: title, isFullscreen: true, danmaku: danmaku,
                          danmakuCounts: danmakuCounts, danmakuTranslations: danmakuTranslations,
                          heat: heat, quality: quality, isReloading: page.isStarting, onReload: onReload,
                          onPrevious: onPrevious, onNext: onNext,
                          onComment: { isComposing = true }, onToggleFullscreen: onExit)
                .ignoresSafeArea()
            if isComposing {
                // 入力欄の外を押すと閉じる。書きかけの文字は残る。
                Color.clear.contentShape(.rect).onTapGesture { isComposing = false }.accessibilityHidden(true)
                CommentComposer(page: page, onFinish: { isComposing = false })
            }
        }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear { OrientationLock.set(.landscape) }
    }
}
