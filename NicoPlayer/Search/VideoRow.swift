import NicoKit
import SwiftUI

/// 一覧の1行。左にサムネイル、右に題名、投稿日、件数を置く。
struct VideoRow: View {
    let video: VideoSummary

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VideoThumbnail(video: video)
                .frame(width: 128)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: video.title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if let date = video.registeredAt {
                        Text(verbatim: date.formatted(date: .numeric, time: .omitted))
                    }
                    VideoBadges(video: video)
                }
                stats
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 72)
    }

    /// 幅が足りないときは、マイリスト数、いいね数の順に省く。文字は縮めない。
    private var stats: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { view; comment; like; mylist }
            HStack(spacing: 12) { view; comment; like }
            HStack(spacing: 12) { view; comment }
        }
        .lineLimit(1)
    }

    private var view: some View { StatLabel(icon: "play.fill", value: VideoCard.compact(video.counts.view)) }
    private var comment: some View { StatLabel(icon: "text.bubble.fill", value: VideoCard.compact(video.counts.comment)) }
    private var like: some View { StatLabel(icon: "heart.fill", value: VideoCard.compact(video.counts.like)) }
    private var mylist: some View { StatLabel(icon: "folder.fill", value: VideoCard.compact(video.counts.mylist)) }
}

/// `List` の中の動画の1行。行を押すと動画を開き、右上の「︙」だけは別に押せる。
/// リンクを背面に置くのは、`List` が付ける右端の矢印を出さないため。
struct VideoListRow: View {
    let video: VideoSummary
    var memo: String?
    var queue: PlaybackQueue?
    /// 投稿者のアイコンと名前の段を出す(視聴履歴)。
    var showsOwner = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                VideoRow(video: video)
                if showsOwner, let name = video.ownerName {
                    HStack(spacing: 8) {
                        UserIcon(url: video.ownerIconURL, size: 24)
                        Text(verbatim: name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                    .padding(.top, 4)
                }
                if let memo {
                    Text(verbatim: memo).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
            VideoMenu(video: video)
        }
        .background {
            VideoLink(id: video.id, queue: queue) { EmptyView() }.opacity(0)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 0))
        .listRowBackground(Theme.background)
    }
}

/// Icon and number with no gap between them.
struct StatLabel: View {
    let icon: String
    let value: String

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: icon)
            Text(verbatim: value)
        }
    }
}
