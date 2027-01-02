import NicoKit
import Observation
import SwiftUI

/// ながら見。動画ページを閉じても再生を続けたまま、アプリの中を見て回れる。
@MainActor @Observable
final class MiniPlayerStore {
    enum Side { case left, right }

    private(set) var page: VideoPageModel?
    private(set) var queue: PlaybackQueue?
    /// まだ動かしていないときに小窓を出す側。
    private(set) var side: Side = .right
    /// 動かしたあとの中心の位置。次に小さくしたときも同じ場所に出す。
    var center: CGPoint?
    /// 指で広げたり縮めたりしたあとの幅。
    var width: CGFloat?
    /// 小さくし始めたときの映像の位置(画面全体の座標)。ここから隅へ動かす。
    @ObservationIgnored private(set) var entryFrame: CGRect?

    /// 動画ページを閉じるとき、開いていた動画を引き継ぐ。
    func keep(_ page: VideoPageModel, queue: PlaybackQueue?, from frame: CGRect?) {
        if self.page !== page { self.page?.stop() }
        entryFrame = frame
        self.page = page
        self.queue = queue
    }

    /// 左下か右下の隅に出すようにする。
    func place(on side: Side) {
        self.side = side
        center = nil
    }

    /// 同じ動画のページを開いたとき、再生中のものを返して小窓を消す。
    /// 別の動画なら、止めて消す。
    func handOver(to id: VideoID) -> VideoPageModel? {
        guard let page else { return nil }
        self.page = nil
        queue = nil
        guard page.id == id else {
            page.stop()
            return nil
        }
        return page
    }

    func close() {
        page?.stop()
        page = nil
        queue = nil
    }

    /// 並びの前後の動画へ。移る先がなければ何もしない。
    func step(_ offset: Int) {
        guard let page, let target = queue?.item(offset, from: page.id) else { return }
        page.player?.finish()
        let opened = VideoPageModel(id: target.id, queue: queue)
        self.page = opened
        NowPlayingCenter.shared.activate(opened)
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

/// アプリの中に浮かべる、小さい映像。コメントも流れる。押すと動画ページに戻る。
/// 好きな場所へ動かせ、2本の指で大きさを変えられる。画面の外へ流すと消える。
struct MiniPlayer: View {
    /// 画面の幅に対する、最初の小窓の幅。公式アプリの画面写真から測った値。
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

    /// 置き場所から離れている間の位置。小さくなり始め、元の大きさに戻るとき、画面の外へ流すときに使う。
    @State private var detached: CGRect?
    /// 元の大きさに戻るか、消える途中。この間は操作を受け付けない。
    @State private var isLeaving = false
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.3)))
    private var dragged: CGSize = .zero
    /// 2本の指で広げている間の倍率。
    @GestureState private var pinch: CGFloat = 1
    /// 最後に2本の指で大きさを変えた時刻。直後に指が動いても、消す操作とは扱わない。
    @State private var pinchedAt = Date.distantPast

    init(page: VideoPageModel, area: CGSize, top: CGFloat, bottom: CGFloat, entry: CGRect?) {
        self.page = page
        self.area = area
        self.top = top
        self.bottom = bottom
        _detached = State(initialValue: entry)
    }

    private static let minWidth: CGFloat = 160
    private static let margin: CGFloat = 8

    private func limited(_ width: CGFloat) -> CGFloat {
        min(max(width, Self.minWidth), max(Self.minWidth, area.width - Self.margin * 2))
    }

    /// `width` の小窓を、中心が `center` に近く、画面と下部タブからはみ出さない位置に置く。
    private func placed(width: CGFloat, center: CGPoint) -> CGRect {
        let size = CGSize(width: width, height: width * 9 / 16)
        let maxX = max(Self.margin, area.width - Self.margin - size.width)
        let maxY = max(top, area.height - bottom - size.height)
        return CGRect(origin: CGPoint(x: min(max(center.x - size.width / 2, Self.margin), maxX),
                                      y: min(max(center.y - size.height / 2, top), maxY)), size: size)
    }

    /// 落ち着いたときの位置と大きさ。
    private var resting: CGRect {
        let width = limited(store.width ?? min(area.width * MiniPlayer.widthRatio, 320))
        let corner = CGPoint(x: store.side == .left ? 0 : area.width, y: area.height)
        return placed(width: width, center: store.center ?? corner)
    }

    var body: some View {
        let resting = self.resting
        let size = resting.size
        let frame = detached ?? (pinch == 1 ? resting
            : placed(width: limited(size.width * pinch), center: CGPoint(x: resting.midX, y: resting.midY)))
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
            .overlay(alignment: .top) { if !isLeaving { buttons } }
            .clipShape(.rect(cornerRadius: 8))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            .highPriorityGesture(move.simultaneously(with: resize), including: isLeaving ? .none : .all)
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
                if store.queue?.isContinuous == true || settings.autoplayNext { store.step(1) }
            }
            .onChange(of: page.stepMark) { old, new in if new.requested(since: old) { store.step(new.offset) } }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            Button { store.close() } label: { icon("xmark") }
                .accessibilityLabel("小さいプレイヤーを閉じる")
            Spacer(minLength: 0)
            if let player = page.player, player.failure != nil {
                Button { Task { await page.reloadPlayback(account.client) } } label: { icon("arrow.clockwise") }
                    .disabled(page.isStarting)
                    .accessibilityLabel("再読み込み")
            } else if let player = page.player {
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

    /// 動かして離した場所に置く。勢いよく画面の外へ流すか、半分以上はみ出させて離すと消える。
    private var move: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($dragged) { value, dragged, _ in dragged = value.translation }
            .onEnded { value in
                let released = CGPoint(x: resting.midX + value.translation.width,
                                       y: resting.midY + value.translation.height)
                let landing = CGPoint(x: resting.midX + value.predictedEndTranslation.width,
                                      y: resting.midY + value.predictedEndTranslation.height)
                let wasPinching = Date.now.timeIntervalSince(pinchedAt) < 0.5
                if wasPinching || CGRect(origin: .zero, size: area).contains(landing) {
                    // 離したあとは、勢いの分だけ少し滑らせる。
                    withAnimation(.spring(duration: 0.3)) {
                        store.center = CGPoint(x: released.x + (landing.x - released.x) * 0.3,
                                               y: released.y + (landing.y - released.y) * 0.3)
                    }
                } else {
                    flingAway(toward: landing)
                }
            }
    }

    private var resize: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.02)
            .updating($pinch) { value, pinch, _ in pinch = value.magnification }
            .onChanged { _ in pinchedAt = .now }
            .onEnded { value in
                pinchedAt = .now
                let old = resting
                let changed = placed(width: limited(old.width * value.magnification),
                                     center: CGPoint(x: old.midX, y: old.midY))
                store.width = changed.width
                store.center = CGPoint(x: changed.midX, y: changed.midY)
            }
    }

    /// 流した向きのまま画面の外まで動かしてから、再生を止めて消す。
    private func flingAway(toward landing: CGPoint) {
        guard !isLeaving else { return }
        isLeaving = true
        let start = resting
        // 向きを保ったまま、小窓が完全に隠れる距離まで伸ばす。
        let direction = CGSize(width: landing.x - start.midX, height: landing.y - start.midY)
        let length = max(hypot(direction.width, direction.height), 1)
        let distance = hypot(area.width, area.height)
        withAnimation(.easeOut(duration: reduceMotion ? 0 : 0.3)) {
            detached = start.offsetBy(dx: direction.width / length * distance, dy: direction.height / length * distance)
        } completion: {
            // 流している間に連続再生で次へ進んでいても、まとめて止める。
            store.center = nil
            store.close()
        }
    }

    /// 元の大きさに広げてから、動画ページを開く。小窓は、ページが動画を受け取ったときに消える。
    private func expand() {
        // 読み込みの途中でページに引き継ぐと取り消されるので、終わるまで待ってもらう。
        guard !isLeaving, page.player != nil || page.loadError != nil || page.playError != nil else { return }
        isLeaving = true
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

    private var danmaku: DanmakuContent? {
        guard settings.danmakuEnabled else { return nil }
        let shown = page.shownComments(settings)
        return DanmakuContent(comments: shown.overlay, counts: shown.counts,
                              translations: page.danmakuTranslations(settings, translator), settings: settings.danmaku)
    }

    var body: some View {
        ZStack {
            Color.black
            if let player = page.player {
                let danmaku = self.danmaku
                PlayerLayerView(model: player, autoPictureInPicture: settings.autoPictureInPicture,
                                pictureInPictureDanmaku: settings.pictureInPictureComments ? danmaku : nil)
                    .scaleEffect(x: player.isMirrored ? -1 : 1)
                    .allowsHitTesting(false)
                if let danmaku, !danmaku.comments.isEmpty {
                    DanmakuOverlay(model: player, comments: danmaku.comments, counts: danmaku.counts,
                                   translations: danmaku.translations, settings: danmaku.settings)
                }
                if player.failure != nil {
                    Color.black.opacity(0.6)
                    if page.isStarting {
                        ProgressView().tint(.white)
                    } else {
                        Text("再生が止まりました").font(.footnote).foregroundStyle(.white)
                    }
                } else if player.isBuffering {
                    ProgressView().tint(.white)
                }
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
