import AVFoundation
import AVKit
import Observation
import UIKit

/// Playback state for one video, shared by the inline and the fullscreen player so switching
/// between them keeps playing without a hitch.
@MainActor @Observable
final class PlayerModel {
    /// Speed while long-pressing (应用设置: 2x or 3x).
    var boostRate: Float = 2
    /// The chosen playback speed (倍速 menu); long-press 2x is on top of nothing, then back to this.
    var playbackRate: Float = 1 {
        didSet {
            if isPlaying && !isBoosted { player.rate = playbackRate }
            onPlaybackChange?()
        }
    }
    /// 左右反転。映像だけに効き、コメントは反転しない。
    var isMirrored = false
    /// Replay from the start when the video ends.
    var loops = false
    /// Called when the video plays to its end without looping (for 自动播放下一个).
    @ObservationIgnored var onEnded: (() -> Void)?
    /// 見ている位置と長さを、5秒進むごとと、止まったときに知らせる。
    @ObservationIgnored var onProgress: ((Double, Double) -> Void)?
    /// 再生と停止、速さ、位置、長さが変わったときに知らせる。コントロールセンターの表示に使う。
    @ObservationIgnored var onPlaybackChange: (() -> Void)?
    @ObservationIgnored private var reportedTime: Double = 0
    /// Picture in picture, once the inline picture layer exists.
    private(set) var isPictureInPicturePossible = false
    @ObservationIgnored private var pictureInPicture: AVPictureInPictureController?
    /// PiPの小窓に重ねるコメント。設定がオンのときだけ作る。
    @ObservationIgnored private var pictureInPictureComments: PictureInPictureComments?
    @ObservationIgnored private var pictureInPictureDanmaku: DanmakuContent?
    /// PiPやそのコメントを出せなかった理由。再生は続いているので、`failure` とは分ける。
    var pictureInPictureFailure: String?
    /// Picture layers currently on screen, most recent last.
    @ObservationIgnored private var layers: [AVPlayerLayer] = []
    @ObservationIgnored private var startsPictureInPictureAutomatically = true
    /// 今の映像についての見張り。映像を読み込み直すたびに入れ替える。
    @ObservationIgnored private var itemObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var itemObservations: [NSKeyValueObservation] = []

    let player = AVPlayer()
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double
    /// True while the long-press 2x is active.
    private(set) var isBoosted = false
    /// 今の速さ。止まっていれば0。
    var currentRate: Float { isPlaying ? (isBoosted ? boostRate : playbackRate) : 0 }
    /// 今この瞬間の再生位置。``currentTime`` は0.25秒ごとにしか進まないので、コメントの表示と投稿にはこちらを使う。
    /// 読み込みやシークが終わるまでは、移る先の位置を返す。
    var playbackTime: Double {
        guard !isSeeking, player.currentItem?.status == .readyToPlay else { return currentTime }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : currentTime
    }
    /// シークを頼んでから終わるまで。この間に届く時刻は、移る前のもののことがある。
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var seekCount = 0
    /// While the user drags the progress bar, time updates from the player are ignored.
    var isScrubbing = false
    private(set) var failure: String?

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    /// `fallbackDuration` (from the video's metadata) is shown until the stream reports its own.
    init(fallbackDuration: Int) {
        duration = Double(fallbackDuration)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        observations.append(player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in self?.update(status) }
        })
    }

    isolated deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        for observer in itemObservers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Starts playing an HLS stream. The cookies unlock the master playlist and the AES key.
    /// `startAt` continues from a position (switching quality keeps the place).
    func load(_ url: URL, cookies: [HTTPCookie], startAt: Double = 0, autoplay: Bool = true) {
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPCookiesKey: cookies])
        let item = AVPlayerItem(asset: asset)
        if startAt > 0 {
            item.seek(to: CMTime(seconds: startAt, preferredTimescale: 600), completionHandler: nil)
        }
        currentTime = startAt
        failure = nil
        isSeeking = false
        seekCount += 1
        stopWatchingItem()
        itemObservers.append(NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        })
        // 通信が切れたときなど、途中で続けられなくなったとき。
        itemObservers.append(NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? any Error
            let message = Self.describeFailure(of: notification.object as? AVPlayerItem, error: error)
            MainActor.assumeIsolated { self?.fail(message) }
        })
        itemObservations.append(item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = Self.describeFailure(of: item, error: nil)
            Task { @MainActor in self?.fail(message) }
        })
        itemObservations.append(item.observe(\.duration, options: [.new]) { [weak self] item, _ in
            let seconds = item.duration.seconds
            guard seconds.isFinite, seconds > 0 else { return }
            Task { @MainActor in
                self?.duration = seconds
                self?.onPlaybackChange?()
            }
        })
        player.replaceCurrentItem(with: item)
        if autoplay { play() }
    }

    private func stopWatchingItem() {
        for observer in itemObservers { NotificationCenter.default.removeObserver(observer) }
        itemObservers = []
        itemObservations = []
    }

    /// 再生を続けられなくなった理由を出す。位置はそのまま残す。
    func fail(_ message: String) { failure = message }

    /// もう使わないとき。見た位置を知らせてから止め、読み込んだ映像を手放す。
    func finish() {
        onProgress?(currentTime, duration)
        onProgress = nil
        onEnded = nil
        onPlaybackChange = nil
        stopWatchingItem()
        pictureInPictureComments?.stop()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    /// Hooks picture in picture to the on-screen picture layer.
    /// `danmaku` があれば、PiPの小窓にもコメントを流す。
    func attach(_ layer: AVPlayerLayer, startsAutomatically: Bool, danmaku: DanmakuContent? = nil) {
        pictureInPictureDanmaku = danmaku
        startsPictureInPictureAutomatically = startsAutomatically
        if !layers.contains(where: { $0 === layer }) { layers.append(layer) }
        usePictureInPicture(with: layers.last)
    }

    /// A picture layer left the screen (e.g. fullscreen closed): go back to the previous one.
    func detach(_ layer: AVPlayerLayer) {
        layers.removeAll { $0 === layer }
        usePictureInPicture(with: layers.last)
    }

    private func usePictureInPicture(with layer: AVPlayerLayer?) {
        guard AVPictureInPictureController.isPictureInPictureSupported(), let layer else {
            pictureInPictureComments?.stop()
            pictureInPictureComments = nil
            pictureInPicture = nil
            isPictureInPicturePossible = false
            return
        }
        PictureInPictureWindows.shared.watch()
        if pictureInPicture?.playerLayer !== layer {
            pictureInPictureComments?.stop()
            pictureInPicture = AVPictureInPictureController(playerLayer: layer)
        }
        pictureInPicture?.canStartPictureInPictureAutomaticallyFromInline = startsPictureInPictureAutomatically
        isPictureInPicturePossible = pictureInPicture != nil
        showCommentsInPictureInPicture()
    }

    private func showCommentsInPictureInPicture() {
        guard let danmaku = pictureInPictureDanmaku, let pictureInPicture else {
            pictureInPictureComments?.stop()
            pictureInPictureComments = nil
            return
        }
        let comments = pictureInPictureComments ?? PictureInPictureComments(player: player)
        pictureInPictureComments = comments
        comments.onFailure = { [weak self] message in self?.pictureInPictureFailure = message }
        comments.update(danmaku)
        if pictureInPicture.delegate !== comments {
            pictureInPicture.delegate = comments
            // PiPの途中で設定をオンにしたとき。
            if pictureInPicture.isPictureInPictureActive { comments.start() }
        }
    }

    func togglePictureInPicture() {
        guard let pictureInPicture else { return }
        if pictureInPicture.isPictureInPictureActive {
            pictureInPicture.stopPictureInPicture()
        } else {
            pictureInPicture.startPictureInPicture()
        }
    }

    private func ended() {
        onProgress?(duration, duration)
        if loops {
            seek(to: 0)
            play()
        } else {
            onEnded?()
        }
    }

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play() {
        if duration > 0, currentTime >= duration - 0.5 { seek(to: 0) }
        player.play()
        player.rate = isBoosted ? boostRate : playbackRate
    }

    func pause() {
        player.pause()
    }

    func seek(to seconds: Double) {
        let target = min(max(0, seconds), duration)
        currentTime = target
        let time = CMTime(seconds: target, preferredTimescale: 600)
        seekCount += 1
        // 読み込みが終わる前に、終わりの知らせを付けて頼むと、アプリが落ちることがある。
        if player.currentItem?.status == .readyToPlay {
            isSeeking = true
            let count = seekCount
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in self?.seekEnded(count) }
            }
        } else {
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        onPlaybackChange?()
    }

    /// 続けてシークしたときは、最後の1回が終わるまで待つ。
    private func seekEnded(_ count: Int) {
        if count == seekCount { isSeeking = false }
    }

    /// Long press began: play at 2x while held (only when already playing, like Bilibili).
    func beginBoost() {
        guard isPlaying, !isBoosted else { return }
        isBoosted = true
        player.rate = boostRate
        onPlaybackChange?()
    }

    /// Long press ended: back to normal speed.
    func endBoost() {
        guard isBoosted else { return }
        isBoosted = false
        if isPlaying { player.rate = playbackRate }
        onPlaybackChange?()
    }

    private func tick(_ time: CMTime) {
        guard !isScrubbing, !isSeeking, time.seconds.isFinite, player.currentItem?.status == .readyToPlay else { return }
        currentTime = time.seconds
        if abs(currentTime - reportedTime) >= 5 { reportProgress() }
    }

    private func reportProgress() {
        reportedTime = currentTime
        onProgress?(currentTime, duration)
        onPlaybackChange?()
    }

    private func update(_ status: AVPlayer.TimeControlStatus) {
        isPlaying = status != .paused
        isBuffering = status == .waitingToPlayAtSpecifiedRate
        if status == .paused {
            isBoosted = false
            reportProgress()
        } else {
            onPlaybackChange?()
        }
    }

    /// Includes the last error-log entry (often an HTTP status) to make device reports useful.
    nonisolated private static func describeFailure(of item: AVPlayerItem?, error: (any Error)?) -> String {
        var message = "再生に失敗しました：\((error ?? item?.error)?.localizedDescription ?? "不明なエラー")"
        if let event = item?.errorLog()?.events.last {
            message += "\n[\(event.errorDomain) \(event.errorStatusCode)] \(event.errorComment ?? "")"
            if let uri = event.uri { message += "\n\(uri.prefix(80))" }
        }
        return message
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds.isFinite ? max(0, seconds) : 0)
        let pattern: Duration.TimeFormatStyle.Pattern = total >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(total).formatted(.time(pattern: pattern))
    }
}
