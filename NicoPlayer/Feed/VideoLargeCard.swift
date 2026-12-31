import NicoKit
import SwiftUI

/// 1列の一覧で使う大きいカード。サムネイルの下に、投稿者のアイコン、題名、件数を置く。
/// ホームとランキングで共通。
struct VideoLargeCard: View {
    let video: VideoSummary
    var queue: PlaybackQueue?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VideoLink(id: video.id, queue: queue) {
                VideoThumbnail(video: video)
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 4) { VideoBadges(video: video) }.font(.footnote).padding(4)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true) // 下の題名のリンクと同じ行き先

            HStack(alignment: .top, spacing: 0) {
                VideoLink(id: video.id, queue: queue) {
                    HStack(alignment: .top, spacing: 8) {
                        AsyncImage(url: video.ownerIconURL) { $0.resizable() } placeholder: { Theme.chip }
                            .frame(width: 32, height: 32)
                            .clipShape(.circle)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: video.title)
                                .font(.body)
                                .foregroundStyle(Theme.text)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            stats
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                VideoMenu(video: video)
            }
        }
    }

    private var stats: some View {
        HStack(spacing: 12) {
            if let name = video.ownerName {
                Text(verbatim: name).lineLimit(1)
            }
            HStack(spacing: 12) {
                StatLabel(icon: "play.fill", value: VideoCard.compact(video.counts.view))
                StatLabel(icon: "text.bubble.fill", value: VideoCard.compact(video.counts.comment))
                if let date = video.registeredAt {
                    Text(verbatim: date.formatted(date: .numeric, time: .omitted))
                }
            }
            .fixedSize()
        }
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
    }
}

/// 16:9のサムネイル。右下に再生時間、下端に見たところまでの線を重ねる。
struct VideoThumbnail: View {
    let video: VideoSummary

    var body: some View {
        Theme.surface
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { CoverImage(url: video.thumbnailURL) }
            .overlay(alignment: .bottomTrailing) {
                DurationBadge(seconds: video.duration)
            }
            .overlay(alignment: .bottom) { WatchedLine(id: video.id) }
            .clipShape(.rect(cornerRadius: 4))
    }
}

/// サムネイルの右下に置く再生時間。
struct DurationBadge: View {
    let seconds: Int

    var body: some View {
        Text(verbatim: VideoCard.duration(seconds))
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
            .padding(4)
    }
}

/// 「CH」と「有料」の印。
struct VideoBadges: View {
    let video: VideoSummary

    var body: some View {
        if video.isChannelVideo {
            Text(verbatim: "CH")
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .background(Theme.badge, in: .rect(cornerRadius: 4))
        }
        if video.isPaymentRequired {
            Text("有料")
                .foregroundStyle(.black)
                .padding(.horizontal, 4)
                .background(Theme.paid, in: .rect(cornerRadius: 4))
        }
    }
}

/// 動画の「︙」メニュー。項目は今あるアプリの機能だけにする。
struct VideoMenu: View {
    let id: VideoID
    let title: String
    /// ローカルリストに保存する内容。nilなら、保存の項目を出さない。
    let summary: VideoSummary?

    init(video: VideoSummary) {
        id = video.id
        title = video.title
        summary = video
    }

    init(id: VideoID, title: String) {
        self.id = id
        self.title = title
        summary = nil
    }

    @Environment(AccountStore.self) private var account
    @Environment(WatchLaterStore.self) private var watchLater
    @Environment(LocalLibrary.self) private var library
    @State private var showingMylists = false

    var body: some View {
        Menu {
            if account.isLoggedIn {
                let saved = watchLater.contains(id)
                Button(saved ? "あとで見る済み" : "あとで見る", systemImage: saved ? "clock.fill" : "clock") {
                    Task {
                        // 一覧を読む前に切り替えると、登録済みかどうかを取り違える。
                        await watchLater.loadIfNeeded(account.client)
                        guard watchLater.loaded, watchLater.contains(id) == saved else { return }
                        await watchLater.toggle(id, account.client)
                    }
                }
            }
            if account.isLoggedIn {
                Button("マイリストに追加", systemImage: "folder.badge.plus") { showingMylists = true }
            }
            if library.item(for: id) != nil {
                Button("保存を解除", systemImage: "star.slash") { library.remove([id]) }
            } else if let summary {
                Menu("ローカルリストに保存", systemImage: "star") {
                    ForEach(library.groups, id: \.self) { name in
                        Button(library.displayName(name)) { library.add(summary, to: name) }
                    }
                }
            }
            if let url = URL(string: id.watchURL) {
                ShareLink(item: url, subject: Text(verbatim: title)) {
                    Label("共有", systemImage: "square.and.arrow.up")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .rotationEffect(.degrees(90))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("その他の操作")
        .sheet(isPresented: $showingMylists) { AddToMylistSheet(video: id) }
    }
}
