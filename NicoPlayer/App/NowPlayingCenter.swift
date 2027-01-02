import AVFoundation
import MediaPlayer
import UIKit

/// コントロールセンターとロック画面の「再生中」に出す内容。
struct NowPlayingInfo {
    var title: String
    var artist: String
    var artworkURL: URL?
    var duration: Double
    var position: Double
    /// 今の速さ。止まっていれば0。
    var rate: Float
    var isVideo: Bool
    /// 並びの前後へ移れるか。どちらへも移れなければ、左右のボタンは10秒戻る・進むになる。
    var hasPrevious: Bool
    var hasNext: Bool
}

/// 「再生中」の欄のボタンで頼まれる操作。
enum NowPlayingCommand: Sendable {
    case play, pause, toggle
    /// 並びの前後へ。
    case step(Int)
    /// 今の位置から、秒数だけ動かす。
    case skip(Double)
    case seek(Double)
}

/// 「再生中」の欄に出せるもの。動画と、音声だけの再生。
@MainActor
protocol NowPlayingSource: AnyObject {
    var nowPlayingInfo: NowPlayingInfo? { get }
    func handle(_ command: NowPlayingCommand)
}

/// 「再生中」の欄の窓口。欄はアプリに1つなので、最後に再生を始めたものだけをつなぐ。
@MainActor
final class NowPlayingCenter {
    static let shared = NowPlayingCenter()

    private weak var source: (any NowPlayingSource)?
    private var artwork: (url: URL, image: MPMediaItemArtwork)?
    /// 最後に取りに行った画像。失敗しても、同じものを何度も取りに行かない。
    private var requestedArtwork: URL?

    /// 再生が止まった時刻。再生中ならnil。
    private var stoppedAt: Date?
    /// 電話などで止まったので、終わったら再生を再開する。
    private var resumesAfterInterruption = false

    private init() {
        setUpCommands()
        watchInterruptions()
    }

    /// 欄を受け持つ。
    func activate(_ source: any NowPlayingSource) {
        self.source = source
        publish()
    }

    /// 受け持っているときだけ、内容を出し直す。
    func refresh(_ source: any NowPlayingSource) {
        guard self.source === source else { return }
        publish()
    }

    /// 受け持っているときだけ、欄を空にする。
    func clear(_ source: any NowPlayingSource) {
        guard self.source === source else { return }
        self.source = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func publish() {
        guard let info = source?.nowPlayingInfo else { return }
        if info.rate > 0 {
            stoppedAt = nil
            resumesAfterInterruption = false
        } else if stoppedAt == nil {
            stoppedAt = .now
        }
        let mediaType: MPNowPlayingInfoMediaType = info.isVideo ? .video : .audio
        var shown: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPMediaItemPropertyArtist: info.artist,
            MPMediaItemPropertyPlaybackDuration: info.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.position,
            MPNowPlayingInfoPropertyPlaybackRate: Double(info.rate),
            MPNowPlayingInfoPropertyMediaType: mediaType.rawValue,
        ]
        if let url = info.artworkURL {
            if let artwork, artwork.url == url {
                shown[MPMediaItemPropertyArtwork] = artwork.image
            } else {
                loadArtwork(url)
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = shown

        let center = MPRemoteCommandCenter.shared()
        let usesTracks = info.hasPrevious || info.hasNext
        center.previousTrackCommand.isEnabled = info.hasPrevious
        center.nextTrackCommand.isEnabled = info.hasNext
        center.skipBackwardCommand.isEnabled = !usesTracks
        center.skipForwardCommand.isEnabled = !usesTracks
    }

    private func loadArtwork(_ url: URL) {
        guard requestedArtwork != url else { return }
        requestedArtwork = url
        Task {
            let image = await CoverLoader.image(for: url)
            // 待っている間に別の動画へ移っていたら使わない。
            guard requestedArtwork == url, let image else { return }
            artwork = (url, Self.makeArtwork(image))
            publish()
        }
    }

    /// 画像はシステムが別のスレッドから取りに来る。メインアクターの中で作ったクロージャを
    /// 渡すとアプリが落ちるので、外で作る。
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // MARK: 電話やアラームによる中断

    private func watchInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated { self?.interrupted(type: type, options: options) }
        }
    }

    private func interrupted(type: UInt?, options: UInt) {
        switch type.flatMap({ AVAudioSession.InterruptionType(rawValue: $0) }) {
        case .began:
            // 知らせが届く前に、iOSが再生を止めていることがある。直前まで再生していたら、再開の対象にする。
            resumesAfterInterruption = source != nil && (stoppedAt.map { Date.now.timeIntervalSince($0) < 1 } ?? true)
        case .ended:
            guard resumesAfterInterruption else { return }
            resumesAfterInterruption = false
            guard AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            source?.handle(.play)
        default: break
        }
    }

    // MARK: ボタン

    private func setUpCommands() {
        let center = MPRemoteCommandCenter.shared()
        route(center.playCommand, to: .play)
        route(center.pauseCommand, to: .pause)
        route(center.togglePlayPauseCommand, to: .toggle)
        route(center.nextTrackCommand, to: .step(1))
        route(center.previousTrackCommand, to: .step(-1))
        // 映像のダブルタップと同じ秒数。
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        route(center.skipForwardCommand, to: .skip(10))
        route(center.skipBackwardCommand, to: .skip(-10))
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            let isHandled = MainActor.assumeIsolated { self?.send(.seek(position)) ?? false }
            return isHandled ? .success : .noActionableNowPlayingItem
        }
    }

    private func route(_ remote: MPRemoteCommand, to command: NowPlayingCommand) {
        remote.addTarget { [weak self] _ in
            let isHandled = MainActor.assumeIsolated { self?.send(command) ?? false }
            return isHandled ? .success : .noActionableNowPlayingItem
        }
    }

    private func send(_ command: NowPlayingCommand) -> Bool {
        guard let source else { return false }
        source.handle(command)
        return true
    }
}
