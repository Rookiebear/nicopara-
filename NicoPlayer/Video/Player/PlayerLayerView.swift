import AVFoundation
import SwiftUI
import UIKit

/// The video picture only: an `AVPlayerLayer`, no controls. Also where picture in picture
/// attaches, since iOS needs the on-screen layer for it.
struct PlayerLayerView: UIViewRepresentable {
    let model: PlayerModel
    var autoPictureInPicture = true
    /// PiPの小窓にも出すコメント。nilなら標準のPiP。
    var pictureInPictureDanmaku: DanmakuContent?

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        if !model.isPictureLent { view.playerLayer.player = model.player }
        model.attach(view.playerLayer, startsAutomatically: autoPictureInPicture, danmaku: pictureInPictureDanmaku)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== model.player, !model.isPictureLent { view.playerLayer.player = model.player }
        model.attach(view.playerLayer, startsAutomatically: autoPictureInPicture, danmaku: pictureInPictureDanmaku)
    }

    func makeCoordinator() -> PlayerModel { model }

    static func dismantleUIView(_ view: LayerView, coordinator model: PlayerModel) {
        model.detach(view.playerLayer)
    }
}

/// Touch handling on top of the video, with UIKit recognizers so the gestures don't fight:
/// single tap (shows / hides controls, waits for a double tap to fail), double tap
/// (左半分で戻る、右半分で進む), long press (speed-up while held), and pan: 横は再生速度, vertical
/// goes to `onPull` (小窓、全画面の切り替え). 全画面では、左右の端の縦なぞりだけ
/// adjusts brightness (left) / volume (right).
struct GestureSurface: UIViewRepresentable {
    enum PanKind { case rate, brightness, volume }

    struct PanUpdate {
        var kind: PanKind
        /// なぞり始めの1回だけtrue。
        var began = false
        /// Travel since the pan began: 再生速度は左向きを+にした距離(pt), brightness / volume は
        /// a fraction of the view's height (up is +). nil when the pan ended.
        var progress: Double?
    }

    struct Pull {
        enum Phase { case changed, ended, cancelled }

        var phase: Phase
        var translation: CGSize
        /// 1秒あたりの移動量。
        var velocity: CGSize
    }

    var onSingleTap: () -> Void
    var onDoubleTap: (_ isRightHalf: Bool) -> Void
    var onLongPress: (_ began: Bool) -> Void
    var onPan: (PanUpdate) -> Void
    /// 縦になぞる操作。
    var onPull: (Pull) -> Void
    /// 左右の端の縦なぞりを、明るさと音量に使う(全画面)。
    var adjustsAtEdges = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let coordinator = context.coordinator

        let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.singleTapped))
        singleTap.require(toFail: doubleTap)
        let longPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.longPressed(_:)))
        longPress.minimumPressDuration = 0.4
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.panned(_:)))
        pan.maximumNumberOfTouches = 1
        // A press that turns into a speed-up must not also seek or adjust.
        pan.require(toFail: longPress)

        [doubleTap, singleTap, longPress, pan].forEach(view.addGestureRecognizer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.surface = self
    }

    @MainActor
    final class Coordinator: NSObject {
        var surface: GestureSurface?
        private var kind: PanKind = .rate
        private var isPulling = false

        @objc func singleTapped() { surface?.onSingleTap() }
        @objc func doubleTapped(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view else { return }
            surface?.onDoubleTap(recognizer.location(in: view).x >= view.bounds.midX)
        }

        @objc func longPressed(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began: surface?.onLongPress(true)
            case .ended, .cancelled, .failed: surface?.onLongPress(false)
            default: break
            }
        }

        @objc func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view, view.bounds.width > 0, view.bounds.height > 0 else { return }
            if recognizer.state == .began {
                let velocity = recognizer.velocity(in: view)
                let position = recognizer.location(in: view).x / view.bounds.width
                let isAtEdge = position < 0.15 || position > 0.85
                isPulling = abs(velocity.y) > abs(velocity.x) && !(surface?.adjustsAtEdges == true && isAtEdge)
            }
            if isPulling {
                pulled(recognizer)
                return
            }
            let translation = recognizer.translation(in: view)
            switch recognizer.state {
            case .began:
                let velocity = recognizer.velocity(in: view)
                if abs(velocity.x) >= abs(velocity.y) {
                    kind = .rate
                } else {
                    kind = recognizer.location(in: view).x < view.bounds.midX ? .brightness : .volume
                }
                surface?.onPan(PanUpdate(kind: kind, began: true, progress: 0))
            case .changed:
                let progress = kind == .rate
                    ? -translation.x
                    : -translation.y / view.bounds.height
                surface?.onPan(PanUpdate(kind: kind, progress: progress))
            default:
                surface?.onPan(PanUpdate(kind: kind, progress: nil))
            }
        }

        private func pulled(_ recognizer: UIPanGestureRecognizer) {
            // 映像そのものが指に付いて動くので、動かないウインドウの座標で測る。
            let window = recognizer.view?.window
            let translation = recognizer.translation(in: window)
            let velocity = recognizer.velocity(in: window)
            let phase: Pull.Phase = switch recognizer.state {
            case .began, .changed: .changed
            case .ended: .ended
            default: .cancelled
            }
            surface?.onPull(Pull(phase: phase,
                                 translation: CGSize(width: translation.x, height: translation.y),
                                 velocity: CGSize(width: velocity.x, height: velocity.y)))
            if phase != .changed { isPulling = false }
        }
    }
}
