import NicoKit
import Observation
import SwiftUI

/// ながら見。動画ページを閉じても再生を続けたまま、アプリの中を見て回れる。
@MainActor @Observable
final class MiniPlayerStore {
    private(set) var page: VideoPageModel?
    private(set) var queue: PlaybackQueue?

    /// 動画ページを閉じるとき、再生中の動画を引き継ぐ。
    func keep(_ page: VideoPageModel, queue: PlaybackQueue?) {
        if self.page !== page { self.page?.player?.pause() }
        self.page = page
        self.queue = queue
    }

    /// 同じ動画のページを開いたとき、再生中のものを返して小さいプレイヤーを消す。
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
        guard let page, let next = queue?.video(1, from: page.id) else { return }
        page.player?.pause()
        self.page = VideoPageModel(id: next)
    }
}

/// 下部タブの上に出す、小さいプレイヤー。押すと動画ページに戻る。
struct MiniPlayer: View {
    @Environment(MiniPlayerStore.self) private var store
    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @Environment(NetworkStatus.self) private var network
    @Environment(Router.self) private var router

    var body: some View {
        if let page = store.page {
            HStack(spacing: 0) {
                Button { open(page) } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Color.black
                            if let player = page.player {
                                PlayerLayerView(model: player, autoPictureInPicture: settings.autoPictureInPicture)
                                    .scaleEffect(x: player.isMirrored ? -1 : 1)
                                    .allowsHitTesting(false)
                            } else if page.loadError == nil, page.playError == nil {
                                ProgressView().tint(.white)
                            }
                        }
                        .frame(width: 112, height: 63)
                        .clipShape(.rect(cornerRadius: 4))
                        Text(verbatim: page.loadError ?? page.playError ?? page.info?.title ?? "")
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                }
                .accessibilityHint("打开视频页")
                if let player = page.player {
                    let label: LocalizedStringKey = player.isPlaying ? "暂停" : "播放"
                    Button { player.togglePlay() } label: { icon(player.isPlaying ? "pause.fill" : "play.fill") }
                        .accessibilityLabel(label)
                }
                Button { store.close() } label: { icon("xmark") }
                    .accessibilityLabel("关闭小窗")
            }
            .buttonStyle(.plain)
            .padding(8)
            .background(Theme.surface, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.separator, lineWidth: 1) }
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            .padding(.horizontal, 8)
            // 連続再生で次の動画に替わったとき、動画ページの代わりに読み込む。
            .task(id: page.id) {
                await page.load(account.client, settings: settings, network: network, autoplay: true)
            }
            .onChange(of: page.endMark) { old, new in
                if new.ended(since: old), !settings.loopPlayback { store.advance() }
            }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body)
            .foregroundStyle(Theme.text)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }

    private func open(_ page: VideoPageModel) {
        if let queue = store.queue {
            router.push(QueuedVideo(id: page.id, queue: queue), in: router.tab)
        } else {
            router.push(page.id, in: router.tab)
        }
    }
}
