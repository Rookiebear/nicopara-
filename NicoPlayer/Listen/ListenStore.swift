import AVFoundation
import NicoKit
import Observation

/// 听视频: plays a list of videos as audio only (Niconico serves an audio-only playlist), in
/// the background, with lock-screen / Control Center controls. One per app.
@MainActor @Observable
final class ListenStore {
    enum Mode: CaseIterable {
        case loopAll, loopOne, shuffle

        var symbol: String {
            switch self {
            case .loopAll: "repeat"
            case .loopOne: "repeat.1"
            case .shuffle: "shuffle"
            }
        }

        var label: String {
            switch self {
            case .loopAll: "リストをリピート"
            case .loopOne: "1曲リピート"
            case .shuffle: "シャッフル"
            }
        }
    }

    // MARK: Queue
    private(set) var queue: [VideoSummary] = []
    /// Name of the list being played (shown at the top of the page).
    private(set) var sourceTitle = ""
    private(set) var index: Int?
    var mode: Mode = .loopAll {
        didSet { rebuildOrder() }
    }
    /// The page is open (full screen); closing it keeps playing, with a small bar to come back.
    var isPresented = false

    // MARK: Now playing
    private(set) var info: VideoInfo?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var error: String?
    private(set) var isLiked = false
    private(set) var likeCount = 0
    private(set) var isFollowing: Bool?
    var isScrubbing = false

    var current: VideoSummary? { index.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
    var isActive: Bool { !queue.isEmpty }

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var client = NicoClient()
    @ObservationIgnored private var audioPreference = "auto"
    @ObservationIgnored private var loadMore: (@MainActor () async -> [VideoSummary])?
    /// Play order (indices into `queue`); shuffled in 随机播放.
    @ObservationIgnored private var order: [Int] = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var failuresInARow = 0
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failureObserver: NSObjectProtocol?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    /// 通信が切れて止まったときの位置。再生ボタンで、ここから続ける。
    @ObservationIgnored private var resumePosition: Double = 0

    init() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing, self.player.currentItem != nil, time.seconds.isFinite else { return }
                self.currentTime = time.seconds
            }
        }
        statusObservation = Self.observePlaying(player) { [weak self] playing in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = playing
                if playing { NowPlayingCenter.shared.activate(self) } else { self.updateNowPlaying() }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, item === self.player.currentItem else { return }
                Task { await self.trackEnded() }
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, item === self.player.currentItem else { return }
                self.waitForConnection(at: self.currentTime)
            }
        }
    }

    // MARK: Starting

    /// Plays `videos` from `startIndex`. `loadMore` fetches the next page of a paged list
    /// (search results, rankings…) when the queue runs out.
    func start(_ videos: [VideoSummary], title: String, startIndex: Int = 0, client: NicoClient,
               audioPreference: String, loadMore: (@MainActor () async -> [VideoSummary])? = nil) {
        guard !videos.isEmpty else { return }
        self.client = client
        self.audioPreference = audioPreference
        self.loadMore = loadMore
        queue = videos
        sourceTitle = title
        failuresInARow = 0
        rebuildOrder(startingWith: min(max(startIndex, 0), videos.count - 1))
        isPresented = true
        Task { await play(at: min(max(startIndex, 0), videos.count - 1)) }
    }

    /// Stops and forgets the queue (e.g. 播放视频 hands over to the video page).
    func stop() {
        generation += 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        index = nil
        info = nil
        isPresented = false
        NowPlayingCenter.shared.clear(self)
    }

    func pause() { player.pause() }

    // MARK: Controls

    func togglePlay() {
        if isPlaying {
            player.pause()
        } else if player.currentItem == nil, let index {
            Task { await play(at: index, from: resumePosition) }
        } else {
            player.play()
        }
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        resumePosition = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        updateNowPlaying()
    }

    func next() async {
        await advance(by: 1)
    }

    func previous() async {
        await advance(by: -1)
    }

    func play(at queueIndex: Int, from position: Double = 0) async {
        guard queue.indices.contains(queueIndex) else { return }
        generation += 1
        let token = generation
        index = queueIndex
        info = nil
        error = nil
        currentTime = position
        resumePosition = position
        duration = Double(queue[queueIndex].duration)
        isLoading = true
        NowPlayingCenter.shared.activate(self)
        defer { if token == generation { isLoading = false } }
        do {
            let info = try await client.videoInfo(queue[queueIndex].id)
            guard token == generation else { return }
            self.info = info
            duration = Double(info.duration)
            isLiked = info.isLiked ?? false
            likeCount = info.counts.like
            isFollowing = info.isFollowingUploader
            loadFollowState(info, token: token)
            let playback = try await client.hlsPlayback(for: info, selection: audioSelection(for: info))
            guard token == generation else { return }
            let asset = AVURLAsset(url: playback.url, options: [AVURLAssetHTTPCookiesKey: playback.httpCookies])
            let item = AVPlayerItem(asset: asset)
            if position > 0 {
                item.seek(to: CMTime(seconds: position, preferredTimescale: 600), completionHandler: nil)
            }
            itemObservation = Self.observeFailure(item) { [weak self] in
                Task { @MainActor in
                    guard let self, token == self.generation, self.player.currentItem != nil else { return }
                    self.waitForConnection(at: self.currentTime)
                }
            }
            player.replaceCurrentItem(with: item)
            player.play()
            failuresInARow = 0
            updateNowPlaying()
            // Counts the view and adds it to the account's history, as the site's player does.
            Task { [client] in try? await client.reportPlayback(of: info) }
        } catch {
            guard token == generation else { return }
            // 通信の問題なら、次の曲も読めない。飛ばさずに止まって待つ。
            if (error as? NicoError)?.isConnectionProblem == true {
                waitForConnection(at: position)
                return
            }
            // Members-only, region-locked, deleted…: skip to the next one.
            failuresInARow += 1
            if failuresInARow < queue.count {
                await advance(by: 1)
            } else {
                self.error = error.localizedDescription
                failuresInARow = 0
            }
        }
    }

    /// 通信が切れたとき。今の曲のまま止め、再生ボタンで続きから読み込み直せるようにする。
    private func waitForConnection(at position: Double) {
        itemObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentTime = position
        resumePosition = position
        error = "通信できないため止めました。再生ボタンを押すと、続きから読み込みます。"
        updateNowPlaying()
    }

    func remove(at queueIndex: Int) {
        guard queue.indices.contains(queueIndex) else { return }
        let removingCurrent = queueIndex == index
        queue.remove(at: queueIndex)
        if let index, queueIndex < index { self.index = index - 1 }
        if queue.isEmpty {
            stop()
            return
        }
        rebuildOrder(startingWith: index ?? 0)
        if removingCurrent {
            let next = min(queueIndex, queue.count - 1)
            Task { await play(at: next) }
        }
    }

    func cycleMode() {
        let all = Mode.allCases
        mode = all[(all.firstIndex(of: mode)! + 1) % all.count]
    }

    // MARK: Like / follow (synced with the account)

    func toggleLike() async {
        guard let id = current?.id else { return }
        let liked = !isLiked
        isLiked = liked
        likeCount += liked ? 1 : -1
        do {
            try await client.setLiked(liked, video: id)
        } catch {
            isLiked = !liked
            likeCount += liked ? -1 : 1
        }
    }

    /// Returns the new state on success.
    @discardableResult
    func toggleFollow() async -> Bool? {
        guard case .user(let userID, _, _) = info?.uploader else { return nil }
        let following = !(isFollowing ?? false)
        isFollowing = following
        do {
            try await client.setFollowing(following, user: userID)
            return following
        } catch {
            isFollowing = !following
            return nil
        }
    }

    // MARK: Order

    private func rebuildOrder(startingWith start: Int? = nil) {
        let indices = Array(queue.indices)
        guard mode == .shuffle else {
            order = indices
            return
        }
        // A shuffled round with the current track first, so "next" never repeats within it.
        let first = start ?? index ?? 0
        order = [first] + indices.filter { $0 != first }.shuffled()
    }

    private func advance(by step: Int) async {
        guard !queue.isEmpty else { return }
        let position = index.flatMap { order.firstIndex(of: $0) } ?? 0
        var target = position + step
        if target >= order.count {
            if let loadMore {
                let more = await loadMore().filter { video in !queue.contains { $0.id == video.id } }
                if !more.isEmpty {
                    let start = queue.count
                    queue += more
                    let added = Array(start..<queue.count)
                    order += mode == .shuffle ? added.shuffled() : added
                }
            }
            if target >= order.count {
                target = 0 // 列表循环 / 随机播放: start over (a new shuffled round)
                if mode == .shuffle { rebuildOrder(startingWith: order.first) }
            }
        }
        if target < 0 { target = order.count - 1 }
        await play(at: order[target])
    }

    private func trackEnded() async {
        if mode == .loopOne {
            seek(to: 0)
            player.play()
        } else {
            await advance(by: 1)
        }
    }

    private func audioSelection(for info: VideoInfo) -> HLSSelection {
        let audios = info.audioStreams.filter(\.isAvailable).sorted { ($0.bitRate ?? 0) < ($1.bitRate ?? 0) }
        let audioID: String? = switch audioPreference {
        case "low": audios.first?.id
        case "high": audios.last?.id
        default: nil
        }
        return HLSSelection(audioID: audioID, audioOnly: true)
    }

    // MARK: Lock screen / Control Center

    private func updateNowPlaying() { NowPlayingCenter.shared.refresh(self) }

    /// The user API's own answer is the reliable one; the watch data sometimes lacks it.
    private func loadFollowState(_ info: VideoInfo, token: Int) {
        guard client.isLoggedIn, case .user(let userID, _, _) = info.uploader else { return }
        Task {
            guard let profile = try? await client.userProfile(userID), token == generation,
                  let following = profile.isFollowing else { return }
            isFollowing = following
        }
    }

    // The system calls this back on its own threads. Built outside the main actor, so the
    // callback isn't tied to it (Swift stops the app if a main-actor closure runs elsewhere).

    nonisolated private static func observeFailure(
        _ item: AVPlayerItem, _ handler: @escaping @Sendable () -> Void
    ) -> NSKeyValueObservation {
        item.observe(\.status, options: [.new]) { item, _ in
            if item.status == .failed { handler() }
        }
    }

    nonisolated private static func observePlaying(
        _ player: AVPlayer, _ handler: @escaping @Sendable (Bool) -> Void
    ) -> NSKeyValueObservation {
        player.observe(\.timeControlStatus, options: [.new]) { player, _ in
            handler(player.timeControlStatus != .paused)
        }
    }
}

extension ListenStore: NowPlayingSource {
    var nowPlayingInfo: NowPlayingInfo? {
        guard let current else { return nil }
        // 並びは最後まで行くと最初に戻るので、前後へはいつでも移れる。
        return NowPlayingInfo(title: current.title, artist: current.ownerName ?? "", artworkURL: current.thumbnailURL,
                              duration: duration, position: currentTime, rate: isPlaying ? 1 : 0, isVideo: false,
                              hasPrevious: true, hasNext: true)
    }

    func handle(_ command: NowPlayingCommand) {
        switch command {
        case .play: if !isPlaying { togglePlay() }
        case .pause: pause()
        case .toggle: togglePlay()
        case .step(let offset): Task { await advance(by: offset) }
        case .skip(let seconds): seek(to: min(max(0, currentTime + seconds), duration))
        case .seek(let position): seek(to: position)
        }
    }
}

/// Where 播放视频 continues from: the listening position for that video, taken once.
@MainActor
enum PlaybackHandoff {
    private static var positions: [VideoID: Double] = [:]

    static func set(_ seconds: Double, for id: VideoID) { positions[id] = seconds }

    static func take(for id: VideoID) -> Double? { positions.removeValue(forKey: id) }
}
