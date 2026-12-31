import NicoKit
import Observation
import SwiftUI

/// ながら見。動画ページを閉じても再生を続けたまま、アプリの中を見て回れる。
@MainActor @Observable
final class MiniPlayerStore {
    enum Side { case left, right }

    private(set) var page: VideoPageModel?
    private(set) var queue: PlaybackQueue?
    /// 小窓を寄せる側。動かすと変わり、次に小さくしたときも同じ側に出す。
    var side: Side = .right
    /// 小さくし始めたときの映像の位置(画面全体の座標)。ここから隅へ動かす。
    @ObservationIgnored private(set) var entryFrame: CGRect?

    /// 動画ページを閉じるとき、開いていた動画を引き継ぐ。
    func keep(_ page: VideoPageModel, queue: PlaybackQueue?, from frame: CGRect?) {
        if self.page !== page { self.page?.player?.pause() }
        entryFrame = frame
        self.page = page
        self.queue = queue
    }

    /// 同じ動画のページを開いたとき、再生中のものを返して小窓を消す。
    /// 別の動画なら、止めて消す。
    func handOver(to id: VideoID) -> VideoPageModel? {
        guard let page else { return nil }
        self.page = nil
        queue = nil
        guard page.id == id else {
            page.player?.pause()
            return nil
        }
        return page
    }

    func close() {
        page?.player?.pause()
        page = nil
        queue = nil
    }

    /// 並びの次の動画へ。次がなければ何もしない。
    func advance() {
        guard let page, let next = queue?.item(1, from: page.id) else { return }
        page.player?.pause()
        self.page = VideoPageModel(id: next.id)
    }
}

/// 動画ページの映像を下へ引っ張っている間の状態。
/// 指が動くたびに変わるので、ページ全体ではなく、下の2つの修飾子だけが読む。
@MainActor @Observable
final class PullToMinimize {
    var translation: CGSize = .zero
    /// 引っ張る前の映像の位置(画面全体の座標)。
    @ObservationIgnored var base: CGRect = .zero

    /// 0で元の大きさ、1で小窓の大きさ。
    var progress: CGFloat { min(max(translation.height / 300, 0), 1) }
    var scale: CGFloat { 1 - progress * (1 - MiniPlayer.widthRatio) }

    /// 今、映像が見えている位置(画面全体の座標)。
    var pictureFrame: CGRect? {
        guard base.width > 0 else { return nil }
        let width = base.width * scale
        return CGRect(x: base.midX - width / 2 + translation.width, y: base.minY + translation.height,
                      width: width, height: base.height * scale)
    }
}

/// 引っ張っている間、映像を縮めながら指に付いて動かす。
struct PulledPicture: ViewModifier {
    let pull: PullToMinimize

    func body(content: Content) -> some View {
        content
            .scaleEffect(pull.scale, anchor: .top)
            .offset(pull.translation)
            .background(Color.black.ignoresSafeArea(edges: .top).opacity(1 - pull.progress))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pull.base = $0 }
    }
}

/// 引っ張っている間、映像より下の内容を薄くする。
struct PulledContent: ViewModifier {
    let pull: PullToMinimize

    func body(content: Content) -> some View {
        content
            .opacity(1 - pull.progress)
            .offset(y: pull.translation.height)
    }
}

/// 画面の左下か右下に浮かべる、小さい映像。コメントも流れる。押すと動画ページに戻る。
struct MiniPlayer: View {
    /// 画面の幅に対する小窓の幅。公式アプリの画面写真から測った値。
    static let widthRatio: CGFloat = 0.74

    @Environment(MiniPlayerStore.self) private var store
    @Environment(ListenStore.self) private var listen

    var body: some View {
        if let page = store.page {
            GeometryReader { geometry in
                let frame = geometry.frame(in: .global)
                MiniWindow(
                    page: page,
                    area: geometry.size,
                    // 動画ページで映像が始まる高さ(ステータスバーのすぐ下)。
                    top: max(0, geometry.safeAreaInsets.top - frame.minY),
                    // 下部タブの上。音声だけの再生の帯が出ていれば、さらにその上。
                    bottom: listen.current != nil && !listen.isPresented ? 130 : 74,
                    entry: store.entryFrame?.offsetBy(dx: -frame.minX, dy: -frame.minY)
                )
            }
        }
    }
}

private struct MiniWindow: View {
    let page: VideoPageModel
    let area: CGSize
    let top: CGFloat
    let bottom: CGFloat

    @Environment(MiniPlayerStore.self) private var store
    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @Environment(NetworkStatus.self) private var network
    @Environment(WatchProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 隅から離れている間の位置。小さくなり始めと、元の大きさに戻るときだけ使う。
    @State private var detached: CGRect?
    @State private var isExpanding = false
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.3)))
    private var dragged: CGSize = .zero

    init(page: VideoPageModel, area: CGSize, top: CGFloat, bottom: CGFloat, entry: CGRect?) {
        self.page = page
        self.area = area
        self.top = top
        self.bottom = bottom
        _detached = State(initialValue: entry)
    }

    private var size: CGSize {
        let width = min(area.width * MiniPlayer.widthRatio, 320)
        return CGSize(width: width, height: width * 9 / 16)
    }

    /// 隅に落ち着いたときの位置。
    private var corner: CGRect {
        CGRect(origin: CGPoint(x: store.side == .left ? 16 : area.width - 16 - size.width,
                               y: area.height - bottom - size.height), size: size)
    }

    var body: some View {
        let frame = detached ?? corner
        // 大きさは変えずに拡大・縮小する。大きさを変えると、コメントの行がその都度入れ替わる。
        MiniPicture(page: page)
            .frame(width: size.width, height: size.height)
            .contentShape(.rect)
            .onTapGesture(perform: expand)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: page.info?.title ?? ""))
            .accessibilityHint("動画ページを開きます")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { expand() }
            .overlay(alignment: .top) { if !isExpanding { buttons } }
            .clipShape(.rect(cornerRadius: 8))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            .highPriorityGesture(move)
            .scaleEffect(size.width > 0 ? frame.width / size.width : 1, anchor: .topLeading)
            .offset(x: frame.minX + dragged.width, y: frame.minY + dragged.height)
            .onAppear {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.35)) { detached = nil }
            }
            // 連続再生で次の動画に替わったとき、動画ページの代わりに読み込む。
            .task(id: page.id) {
                await page.load(account.client, settings: settings, network: network, progress: progress, autoplay: true)
            }
            .onChange(of: page.endMark) { old, new in
                guard new.ended(since: old), !settings.loopPlayback else { return }
                if store.queue?.isContinuous == true || settings.autoplayNext { store.advance() }
            }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            Button { store.close() } label: { icon("xmark") }
                .accessibilityLabel("小さいプレイヤーを閉じる")
            Spacer(minLength: 0)
            if let player = page.player {
                let label: LocalizedStringKey = player.isPlaying ? "一時停止" : "再生"
                Button { player.togglePlay() } label: { icon(player.isPlaying ? "pause.fill" : "play.fill") }
                    .accessibilityLabel(label)
            }
        }
        .buttonStyle(.plain)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(.black.opacity(0.5), in: .circle)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }

    /// 動かして離すと、近いほうの隅に寄る。
    private var move: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($dragged) { value, dragged, _ in dragged = value.translation }
            .onEnded { value in
                let middle = corner.midX + value.predictedEndTranslation.width
                withAnimation(.spring(duration: 0.3)) { store.side = middle < area.width / 2 ? .left : .right }
            }
    }

    /// 元の大きさに広げてから、動画ページを開く。小窓は、ページが動画を受け取ったときに消える。
    private func expand() {
        // 読み込みの途中でページに引き継ぐと取り消されるので、終わるまで待ってもらう。
        guard !isExpanding, page.player != nil || page.loadError != nil || page.playError != nil else { return }
        isExpanding = true
        guard !reduceMotion else { return open() }
        withAnimation(.spring(duration: 0.3)) {
            detached = CGRect(x: 0, y: top, width: area.width, height: area.width * 9 / 16)
        } completion: {
            open()
        }
    }

    private func open() {
        // 広げている間に閉じたり、次の動画に替わったりしたときは、今の動画に合わせる。
        guard let page = store.page else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if let queue = store.queue {
                router.push(QueuedVideo(id: page.id, queue: queue), in: router.tab)
            } else {
                router.push(page.id, in: router.tab)
            }
        }
    }
}

/// 小窓の中身。小窓を動かしている間に描き直さないよう、位置とは別の部品にする。
private struct MiniPicture: View {
    let page: VideoPageModel

    @Environment(AppSettings.self) private var settings
    @Environment(TranslationStore.self) private var translator

    var body: some View {
        ZStack {
            Color.black
            if let player = page.player {
                PlayerLayerView(model: player, autoPictureInPicture: settings.autoPictureInPicture)
                    .scaleEffect(x: player.isMirrored ? -1 : 1)
                    .allowsHitTesting(false)
                if settings.danmakuEnabled {
                    let danmaku = page.danmaku(settings)
                    if !danmaku.comments.isEmpty {
                        DanmakuOverlay(model: player, comments: danmaku.comments, counts: danmaku.counts,
                                       translations: page.danmakuTranslations(settings, translator),
                                       settings: settings.danmaku)
                    }
                }
                if player.isBuffering { ProgressView().tint(.white) }
            } else if let message = page.loadError ?? page.playError {
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.top, 44)
                    .padding(.bottom, 8)
            } else {
                ProgressView().tint(.white)
            }
        }
    }
}
