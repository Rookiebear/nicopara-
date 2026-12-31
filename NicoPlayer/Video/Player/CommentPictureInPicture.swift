import AVFoundation
import AVKit
import NicoKit
import Observation
import SwiftUI
import UIKit

/// 小窓に描くコメント一式。
struct DanmakuContent {
    var comments: [NicoComment] = []
    var counts: [String: Int] = [:]
    var translations: [String: String] = [:]
    var settings = DanmakuSettings()
}

/// コメント付きPiP。ビデオ通話用のPiPに、映像とコメントを重ねた画面を入れる。
///
/// 標準のPiPと違い、小窓に再生・停止ボタンは出ない。標準のPiPとは別の部品なので、設定が
/// オフの間は一切使わない。
@MainActor
final class CommentPictureInPicture: NSObject {
    private(set) weak var sourceLayer: AVPlayerLayer?
    private(set) var isActive = false
    var onFailure: ((String) -> Void)?

    private let player: AVPlayer
    private let picture = PlayerLayerView.LayerView()
    private let state = CommentPictureState()
    private let controller: AVPictureInPictureController
    private let content: AVPictureInPictureVideoCallViewController
    private var timeObserver: Any?

    init(player: AVPlayer, sourceView: UIView, sourceLayer: AVPlayerLayer) {
        self.player = player
        self.sourceLayer = sourceLayer
        let content = AVPictureInPictureVideoCallViewController()
        self.content = content
        controller = AVPictureInPictureController(contentSource: .init(
            activeVideoCallSourceView: sourceView, contentViewController: content
        ))
        super.init()
        controller.delegate = self
        // アプリを離れても、小窓に渡した映像を止めない。
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible

        content.view.backgroundColor = .black
        picture.backgroundColor = .black
        picture.playerLayer.videoGravity = .resizeAspect
        fill(content.view, with: picture)
        let host = UIHostingController(rootView: CommentPictureOverlay(state: state))
        host.view.backgroundColor = .clear
        content.addChild(host)
        fill(content.view, with: host.view)
        host.didMove(toParent: content)
    }

    /// 再生中だけ、ホームに戻ったとき自動で始める。
    var startsAutomatically: Bool {
        get { controller.canStartPictureInPictureAutomaticallyFromInline }
        set { controller.canStartPictureInPictureAutomaticallyFromInline = newValue }
    }

    func update(_ danmaku: DanmakuContent, isMirrored: Bool) {
        state.content = danmaku
        picture.transform = isMirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        let size = player.currentItem?.presentationSize ?? .zero
        content.preferredContentSize = size.width > 0 && size.height > 0 ? size : CGSize(width: 1600, height: 900)
    }

    func toggle() {
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            controller.startPictureInPicture()
        }
    }

    /// 使い終わったとき。映像を元の画面に返す。
    func close() {
        if controller.isPictureInPictureActive { controller.stopPictureInPicture() }
        end()
        player.audiovisualBackgroundPlaybackPolicy = .automatic
    }

    /// 1つの再生を2つの画面に同時には出せないので、小窓の間は元の画面から外す。
    private func begin() {
        guard !isActive else { return }
        isActive = true
        sourceLayer?.player = nil
        picture.playerLayer.player = player
        // 画面の更新に合わせる方法は、アプリを離れると止まるおそれがあるので、再生の時計で描く。
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30), queue: .main
        ) { [state] time in
            MainActor.assumeIsolated {
                if time.seconds.isFinite { state.timeMs = time.seconds * 1000 }
            }
        }
    }

    private func end() {
        guard isActive else { return }
        isActive = false
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        picture.playerLayer.player = nil
        sourceLayer?.player = player
    }

    private func fill(_ parent: UIView, with child: UIView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }
}

extension CommentPictureInPicture: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { begin() }
    }

    nonisolated func pictureInPictureControllerWillStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { end() }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error
    ) {
        let message = error.localizedDescription
        MainActor.assumeIsolated {
            end()
            onFailure?(message)
        }
    }
}

@MainActor @Observable
private final class CommentPictureState {
    var timeMs: Double = 0
    /// 時刻が進むたびに描き直すので、ここの変化は見張らなくてよい。
    @ObservationIgnored var content = DanmakuContent()
}

private struct CommentPictureOverlay: View {
    let state: CommentPictureState
    @State private var layout = DanmakuLayout()

    var body: some View {
        let timeMs = state.timeMs
        let content = state.content
        Canvas { context, size in
            layout.draw(in: &context, size: size, timeMs: timeMs, comments: content.comments, counts: content.counts,
                        translations: content.translations, settings: content.settings)
        }
        .opacity(content.settings.opacity)
        .ignoresSafeArea()
    }
}
