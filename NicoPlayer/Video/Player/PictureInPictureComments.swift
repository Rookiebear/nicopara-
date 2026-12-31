import AVFoundation
import AVKit
import NicoKit
import UIKit

/// PiPの小窓に描くコメント一式。
struct DanmakuContent {
    var comments: [NicoComment] = []
    var counts: [String: Int] = [:]
    var translations: [String: String] = [:]
    var settings = DanmakuSettings()
}

/// 標準のPiPの小窓に、コメントを重ねる。
///
/// 映像と再生・停止ボタンは標準のPiPのまま。アプリの中に作られる小窓のウインドウに、コメントの
/// 層だけを足す。ウインドウを取り出す正式な方法はないので、見つからないときはコメントだけをあきらめる。
@MainActor
final class PictureInPictureComments: NSObject {
    var onFailure: ((String) -> Void)?

    private let player: AVPlayer
    private let view = PictureInPictureCommentsView()
    private var timeObserver: Any?
    private var search: Task<Void, Never>?

    init(player: AVPlayer) {
        self.player = player
        super.init()
    }

    func update(_ content: DanmakuContent) {
        view.content = content
        // 停止中に設定を変えたときも、すぐ描き直す。
        if timeObserver != nil { view.show(player.currentTime()) }
    }

    /// 小窓に重ねる。ウインドウが少し遅れて用意されることがあるので、しばらく探す。
    func start() {
        search?.cancel()
        search = Task { [weak self] in
            for _ in 0..<10 {
                guard let self, !Task.isCancelled else { return }
                if self.place() { return }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }
            self?.onFailure?("PiPの小窓に、コメントを重ねられませんでした。映像はそのまま見られます。\n\n確認用：\(PictureInPictureWindows.shared.summary)")
        }
    }

    func stop() {
        search?.cancel()
        search = nil
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        view.removeFromSuperview()
    }

    @discardableResult
    private func place() -> Bool {
        guard let window = PictureInPictureWindows.shared.current else { return false }
        if view.superview !== window {
            view.translatesAutoresizingMaskIntoConstraints = false
            window.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: window.trailingAnchor),
                view.topAnchor.constraint(equalTo: window.topAnchor),
                view.bottomAnchor.constraint(equalTo: window.bottomAnchor),
            ])
        }
        guard timeObserver == nil else { return true }
        // 画面の更新に合わせる方法は、アプリを離れると止まるので、再生の時計で動かす。
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 60), queue: .main
        ) { [weak view] time in
            MainActor.assumeIsolated { view?.show(time) }
        }
        view.show(player.currentTime())
        return true
    }
}

extension PictureInPictureComments: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { _ = place() }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { start() }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { stop() }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error
    ) {
        let message = error.localizedDescription
        MainActor.assumeIsolated {
            stop()
            onFailure?("PiPを始められませんでした。\(message)")
        }
    }
}

/// PiPの小窓のウインドウを見つける。PiPの部品を作るより先に `watch()` を呼んでおく。
@MainActor
final class PictureInPictureWindows {
    static let shared = PictureInPictureWindows()

    /// これまでに表示されたウインドウ。新しいものほど後ろ。
    private var seen: [WeakWindow] = []

    private struct WeakWindow {
        weak var window: UIWindow?
    }

    private init() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBecameVisible(_:)), name: UIWindow.didBecomeVisibleNotification, object: nil
        )
    }

    /// `shared` を作って見張り始めるだけ。
    func watch() {}

    /// 今出ている小窓。小窓は専用のシーンに作られ、アプリのシーンの一覧には出ないことがあるので、
    /// 表示されたという知らせで覚えたものも合わせて探す。
    var current: UIWindow? { visible.last(where: Self.isPictureInPicture) }

    /// 見つからなかったときに、原因を調べるための部品名の一覧。
    var summary: String {
        let names = visible.map { window in
            let root = window.rootViewController
            let inside = (root?.children ?? []).map(Self.name).joined(separator: "+")
            return "\(Self.name(window))/\(root.map(Self.name) ?? "-")/\(inside.isEmpty ? "-" : inside)"
        }
        return "iOS \(UIDevice.current.systemVersion)、" + names.map { String($0.prefix(120)) }.joined(separator: "、")
    }

    private var visible: [UIWindow] {
        let inScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return (inScenes + seen.compactMap(\.window)).filter { !$0.isHidden }
    }

    @objc private func windowBecameVisible(_ notification: Notification) {
        guard let window = notification.object as? UIWindow else { return }
        seen.removeAll { $0.window == nil || $0.window === window }
        seen.append(WeakWindow(window: window))
    }

    /// 小窓のウインドウは普通の `UIWindow` のことがあり、名前では分からない。中にPiPの画面が
    /// 入っているかで見分ける。`PGHostedWindow` は、古い作り方のときの名前。
    private static func isPictureInPicture(_ window: UIWindow) -> Bool {
        if name(window).contains("PGHostedWindow") { return true }
        return (window.rootViewController?.children ?? []).contains { name($0).contains("PictureInPicture") }
    }

    private static func name(_ object: NSObject) -> String { NSStringFromClass(type(of: object)) }
}

/// コメントを1つずつ画像にして、位置だけを動かす。
///
/// SwiftUIの `Canvas` はGPUで描くため、アプリを離れると止まる。ここではCPUで描いた画像を層に
/// 置くだけなので、アプリを離れていても動かせる。
private final class PictureInPictureCommentsView: UIView {
    /// 同じ画像を使い回せるかを決める、文字の見た目。
    private struct Look: Hashable {
        var text: String
        var fontSize: CGFloat
        var isTranslation: Bool
        var color: UInt32 = 0
        var stroke = DanmakuSettings.Stroke.none
    }

    /// 影や縁取りが切れないように、画像の周りに足す余白。
    private static let margin: CGFloat = 4

    var content = DanmakuContent() {
        didSet { alpha = content.settings.opacity }
    }

    private let layout = DanmakuLayout()
    private var shown: [String: (look: Look, layer: CALayer)] = [:]
    private var sizes: [Look: CGSize] = [:]
    private var latest = CMTime.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    /// 小窓の大きさが決まったときと変わったとき。停止中でも置き直す。
    override func layoutSubviews() {
        super.layoutSubviews()
        show(latest)
    }

    func show(_ time: CMTime) {
        guard time.seconds.isFinite else { return }
        latest = time
        // あとから映像の層が足されても、コメントを手前に保つ。
        if let superview, superview.subviews.last !== self { superview.bringSubviewToFront(self) }
        let settings = content.settings
        let sprites = layout.sprites(
            size: bounds.size, timeMs: time.seconds * 1000, comments: content.comments, counts: content.counts,
            translations: content.translations, settings: settings
        ) { text, fontSize, isTranslation in
            self.measure(Look(text: text, fontSize: fontSize, isTranslation: isTranslation))
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var gone = Set(shown.keys)
        for sprite in sprites {
            gone.remove(sprite.id)
            let look = Look(text: sprite.text, fontSize: sprite.fontSize, isTranslation: sprite.isTranslation,
                            color: sprite.color, stroke: settings.stroke)
            let picture = shown[sprite.id]?.layer ?? CALayer()
            if shown[sprite.id]?.look != look {
                draw(look, on: picture)
                if picture.superlayer == nil { layer.addSublayer(picture) }
                shown[sprite.id] = (look, picture)
            }
            picture.position = CGPoint(x: sprite.origin.x - Self.margin, y: sprite.origin.y - Self.margin)
        }
        for id in gone { shown.removeValue(forKey: id)?.layer.removeFromSuperlayer() }
        CATransaction.commit()
    }

    private func attributes(_ look: Look, color: UIColor) -> [NSAttributedString.Key: Any] {
        [.font: UIFont.systemFont(ofSize: look.fontSize, weight: look.isTranslation ? .semibold : .bold),
         .foregroundColor: color]
    }

    private func measure(_ look: Look) -> CGSize {
        if let size = sizes[look] { return size }
        // 翻訳だけは、画面の幅で折り返す。
        let width = look.isTranslation ? bounds.width : CGFloat.greatestFiniteMagnitude
        let box = (look.text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes(look, color: .white), context: nil
        )
        let size = CGSize(width: box.width.rounded(.up), height: box.height.rounded(.up))
        if sizes.count > 1000 { sizes = [:] }
        sizes[look] = size
        return size
    }

    private func draw(_ look: Look, on picture: CALayer) {
        let textSize = measure(Look(text: look.text, fontSize: look.fontSize, isTranslation: look.isTranslation))
        let size = CGSize(width: textSize.width + Self.margin * 2, height: textSize.height + Self.margin * 2)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.preferredRange = .standard
        // とても長いコメントでも、画像の大きさの上限を超えないようにする。
        format.scale = min(3, 8000 / max(size.width, size.height))
        let text = look.text as NSString
        let color = UIColor(red: CGFloat((look.color >> 16) & 0xFF) / 255, green: CGFloat((look.color >> 8) & 0xFF) / 255,
                            blue: CGFloat(look.color & 0xFF) / 255, alpha: 1)
        let box = CGRect(origin: CGPoint(x: Self.margin, y: Self.margin), size: textSize)
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let edge = UIColor.black.withAlphaComponent(0.85)
            switch look.stroke {
            case .shadow:
                context.cgContext.setShadow(offset: .zero, blur: 2.4, color: edge.cgColor)
            case .outline:
                for (dx, dy) in [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)] {
                    text.draw(with: box.offsetBy(dx: dx, dy: dy), options: options,
                              attributes: attributes(look, color: edge), context: nil)
                }
            case .none:
                break
            }
            text.draw(with: box, options: options, attributes: attributes(look, color: color), context: nil)
        }
        picture.anchorPoint = .zero
        picture.contentsScale = format.scale
        picture.contents = image.cgImage
        picture.bounds = CGRect(origin: .zero, size: size)
    }
}
