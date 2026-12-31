import NicoKit
import SwiftUI
import UIKit

/// 動画の情報。題名といいね、件数、タグ、投稿者、操作の列、シリーズ、関連動画の順に並べる。
/// 題名、件数、タグの行を押すと、説明文などの詳細を開く。
struct VideoInfoTab: View {
    let page: VideoPageModel
    let onShowComments: () -> Void
    let onShowDetails: () -> Void
    let onGoHome: () -> Void

    @Environment(AccountStore.self) private var account
    /// 開いている大百科の記事。
    @State private var article: WebPageLink?

    var body: some View {
        ScrollView {
            if let info = page.info {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        Button(action: onShowDetails) {
                            Text(verbatim: info.title)
                                .font(.headline.bold())
                                .foregroundStyle(Theme.text)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("動画の詳細を開く")
                        likeButton
                    }
                    Button(action: onShowDetails) { stats(info) }.buttonStyle(.plain)
                    VideoAccessLabel(access: info.access)
                    if !info.tags.isEmpty { tags(info.tags) }
                    UploaderRow(page: page)
                    VideoActionBar(page: page, onShowComments: onShowComments, onGoHome: onGoHome)
                    if let error = page.actionError {
                        Text(verbatim: error).font(.footnote).foregroundStyle(.red)
                    }
                    if let series = page.series { seriesCard(series) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                related
            } else if page.loadError == nil {
                ProgressView().padding(40)
            }
        }
        .sheet(item: $article) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    // MARK: Parts

    /// 題名の右の、枠だけの丸いボタン。中にハートと件数を縦に並べる。
    private var likeButton: some View {
        Button {
            Task { await page.toggleLike(account.client) }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: page.isLiked ? "heart.fill" : "heart").font(.body)
                Text(verbatim: VideoCard.compact(page.likeCount)).font(.footnote).lineLimit(1).fixedSize()
            }
            .foregroundStyle(page.isLiked ? Theme.fresh : Theme.text)
            .padding(.horizontal, 8)
            .frame(minWidth: 56, minHeight: 56)
            .overlay { RoundedRectangle(cornerRadius: 28).stroke(Theme.separator, lineWidth: 1) }
            .contentShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .disabled(!account.isLoggedIn)
        .accessibilityLabel("いいね！")
        .accessibilityValue(Text(verbatim: "\(page.likeCount)"))
        .accessibilityAddTraits(page.isLiked ? .isSelected : [])
    }

    private func stats(_ info: VideoInfo) -> some View {
        HStack(spacing: 12) {
            if let date = info.registeredAt {
                Text("\(date.formatted(date: .numeric, time: .omitted)) 投稿")
            }
            StatLabel(icon: "play.fill", value: VideoCard.compact(info.counts.view))
            StatLabel(icon: "text.bubble.fill", value: VideoCard.compact(info.counts.comment))
            StatLabel(icon: "folder.fill", value: VideoCard.compact(info.counts.mylist))
        }
        .lineLimit(1)
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    /// タグを1行にまとめたもの。押すと詳細を開き、長押しすると大百科の記事を選べる。
    private func tags(_ tags: [String]) -> some View {
        Button(action: onShowDetails) {
            HStack(spacing: 8) {
                Image(systemName: "tag.fill").foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
                Text(verbatim: tags.joined(separator: ", ")).foregroundStyle(Theme.secondaryText).lineLimit(1)
                Spacer(minLength: 0)
                Text("もっと見る").fontWeight(.bold).foregroundStyle(Theme.text).fixedSize()
            }
            .font(.footnote)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Section("大百科を見る") {
                ForEach(tags, id: \.self) { tag in
                    Button { openArticle(tag) } label: { Text(verbatim: tag) }
                }
            }
        }
    }

    private func openArticle(_ tag: String) {
        article = Nicopedia.articleURL(for: tag).map(WebPageLink.init)
    }

    private func seriesCard(_ series: SeriesPosition) -> some View {
        NavigationLink(value: Route.series(series.series, current: page.id)) {
            HStack(spacing: 8) {
                Text("シリーズ：").font(.subheadline.weight(.semibold))
                Text(series.series.title).font(.subheadline).lineLimit(1)
                Spacer(minLength: 8)
                if let order = series.order, let total = series.totalCount {
                    Text("\(order)/\(total)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                } else if let total = series.totalCount {
                    Text("全 \(total)").font(.subheadline).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var related: some View {
        if !page.related.isEmpty {
            Theme.separator.frame(height: 8)
            LazyVStack(alignment: .leading, spacing: 24) {
                Text("関連動画")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(page.related) { VideoLargeCard(video: $0) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
        }
    }

}

/// 操作の列。ローカルリスト、あとで見る、コメント、共有、ホームへを同じ幅で並べる。
struct VideoActionBar: View {
    let page: VideoPageModel
    let onShowComments: () -> Void
    let onGoHome: () -> Void

    @Environment(AccountStore.self) private var account
    @Environment(WatchLaterStore.self) private var watchLater
    @Environment(LocalLibrary.self) private var library
    @State private var isTogglingWatchLater = false
    @State private var showingMylists = false

    var body: some View {
        if let info = page.info {
            HStack(alignment: .top, spacing: 0) {
                let saved = library.item(for: info.id)
                Menu {
                    if account.isLoggedIn {
                        Button("マイリストに追加", systemImage: "folder.badge.plus") { showingMylists = true }
                    }
                    if let saved {
                        Section("「\(library.displayName(saved.group))」にあります") {
                            ForEach(library.groups.filter { $0 != saved.group }, id: \.self) { name in
                                Button("「\(library.displayName(name))」へ移動") { library.move(info.id, to: name) }
                            }
                            Button("保存を解除", systemImage: "trash", role: .destructive) { library.remove([info.id]) }
                        }
                    } else {
                        Section("ローカルリストに保存") {
                            ForEach(library.groups, id: \.self) { name in
                                Button(library.displayName(name)) { library.add(info.summary, to: name) }
                            }
                        }
                    }
                } label: {
                    label(saved != nil ? "folder.fill" : "folder.badge.plus", saved != nil ? "保存済み" : "保存",
                          active: saved != nil)
                }

                let later = watchLater.contains(info.id)
                action(later ? "clock.fill" : "clock", later ? "あとで見る済み" : "あとで見る", active: later) {
                    isTogglingWatchLater = true
                    Task {
                        await watchLater.toggle(info.id, account.client)
                        isTogglingWatchLater = false
                    }
                }
                .disabled(!account.isLoggedIn || isTogglingWatchLater || !watchLater.loaded)

                action("text.bubble", "コメント", perform: onShowComments)

                ShareLink(item: URL(string: info.id.watchURL)!, subject: Text(verbatim: info.title)) {
                    label("square.and.arrow.up", "共有")
                }

                action("house", "ホームへ", perform: onGoHome)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showingMylists) { AddToMylistSheet(video: info.id) }
            .task(id: account.client.userSession) { await watchLater.loadIfNeeded(account.client) }
        }
    }

    private func action(
        _ icon: String, _ title: String, active: Bool = false, perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) { label(icon, title, active: active) }
    }

    private func label(_ icon: String, _ title: String, active: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.title3).frame(height: 28)
            Text(verbatim: title).font(.footnote).lineLimit(2).multilineTextAlignment(.center)
        }
        .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.text))
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .top)
        .contentShape(.rect)
    }
}

/// Lays children out left to right, wrapping to new lines (for tag chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// 行と行の間。指定しなければ `spacing` と同じ。
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for (index, x) in row.items {
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
            }
        }
    }

    private struct Row {
        var items: [(index: Int, x: CGFloat)] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for (index, subview) in subviews.enumerated() {
            var size = subview.sizeThatFits(.unspecified)
            // 1つで行の幅を超えるときは、幅に収めて末尾を省かせる。
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if rows[rows.count - 1].width > 0, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + (lineSpacing ?? spacing)))
            }
            var row = rows[rows.count - 1]
            let x = row.width == 0 ? 0 : row.width + spacing
            row.items.append((index, x))
            row.width = x + size.width
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
