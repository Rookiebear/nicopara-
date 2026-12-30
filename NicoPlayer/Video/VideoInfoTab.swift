import NicoKit
import SwiftUI

/// 動画の情報。題名といいね、件数、タグ、投稿者、操作の列、説明、シリーズ、関連動画の順に並べる。
struct VideoInfoTab: View {
    let page: VideoPageModel
    let onShowComments: () -> Void

    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @Environment(TranslationStore.self) private var translator
    @Environment(FollowStore.self) private var follow
    @State private var descriptionExpanded = false
    @State private var tagsExpanded = false

    var body: some View {
        ScrollView {
            if let info = page.info {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(verbatim: info.title)
                            .font(.title3.bold())
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        likeButton
                    }
                    stats(info)
                    if info.access != .free {
                        Label(accessText(info.access), systemImage: "lock.fill").font(.footnote).foregroundStyle(.orange)
                    }
                    if !info.tags.isEmpty { tags(info.tags) }
                    uploaderRow(info)
                    VideoActionBar(page: page, onShowComments: onShowComments)
                    if let error = page.actionError {
                        Text(verbatim: error).font(.footnote).foregroundStyle(.red)
                    }
                    if !info.descriptionText.isEmpty { description(info.descriptionText) }
                    if let series = page.series { seriesCard(series) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                related
            } else if page.loadError == nil {
                ProgressView().padding(40)
            }
        }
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
        .accessibilityLabel("点赞")
        .accessibilityValue(Text(verbatim: "\(page.likeCount)"))
        .accessibilityAddTraits(page.isLiked ? .isSelected : [])
    }

    @ViewBuilder private func uploaderRow(_ info: VideoInfo) -> some View {
        switch info.uploader {
        case .user(let id, let name, let iconURL):
            HStack(spacing: 10) {
                NavigationLink(value: NicoUser(id: id, nickname: name, iconURL: iconURL)) {
                    HStack(spacing: 10) {
                        avatar(iconURL)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                            Text(verbatim: uploaderNumbers).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if account.isLoggedIn {
                    Group {
                        if page.isFollowing ?? false {
                            Button("已关注") { toggleFollow(NicoUser(id: id, nickname: name, iconURL: iconURL)) }
                                .buttonStyle(.bordered)
                        } else {
                            Button("去关注") { toggleFollow(NicoUser(id: id, nickname: name, iconURL: iconURL)) }
                                .buttonStyle(.borderedProminent)
                                .tint(settings.accentFill)
                        }
                    }
                    .buttonBorderShape(.capsule)
                    .font(.subheadline)
                    .frame(minHeight: 44)
                }
            }
        case .channel(_, let name, let iconURL):
            HStack(spacing: 10) {
                avatar(iconURL)
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("频道").font(.footnote).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.quaternary, in: .capsule)
            }
        case nil:
            EmptyView()
        }
    }

    private var uploaderNumbers: String {
        var parts: [String] = []
        if let profile = page.profile { parts.append("\(VideoCard.compact(profile.followerCount)) 粉丝") }
        if let count = page.uploadCount { parts.append("\(count) 投稿") }
        return parts.isEmpty ? " " : parts.joined(separator: "  ")
    }

    private func toggleFollow(_ user: NicoUser) {
        Task {
            if let following = await page.toggleFollow(account.client) {
                follow.followChanged(user, isFollowing: following)
            }
        }
    }

    private func avatar(_ url: URL?) -> some View {
        AsyncImage(url: url) { $0.resizable() } placeholder: { Color.secondary.opacity(0.2) }
            .frame(width: 48, height: 48)
            .clipShape(.circle)
    }

    private func stats(_ info: VideoInfo) -> some View {
        HStack(spacing: 12) {
            if let date = info.registeredAt {
                Text("投稿于 \(date.formatted(date: .numeric, time: .omitted))")
            }
            StatLabel(icon: "play.fill", value: VideoCard.compact(info.counts.view))
            StatLabel(icon: "text.bubble.fill", value: VideoCard.compact(info.counts.comment))
            StatLabel(icon: "folder.fill", value: VideoCard.compact(info.counts.mylist))
        }
        .lineLimit(1)
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
    }

    /// ふだんは1行にまとめ、「もっと見る」を押すとタグごとに検索できるチップになる。
    @ViewBuilder private func tags(_ tags: [String]) -> some View {
        if tagsExpanded {
            FlowLayout(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    NavigationLink(value: SearchOptions.query(mode: .tag, text: tag)) {
                        Text(verbatim: tag)
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(Theme.chip, in: .capsule)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            Button { tagsExpanded = true } label: {
                HStack(spacing: 8) {
                    Text(verbatim: tags.joined(separator: ", ")).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("查看更多").foregroundStyle(.tint).fixedSize()
                }
                .font(.footnote)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    /// The description, with its translation underneath (沉浸式翻译) when enabled.
    private func description(_ text: String) -> some View {
        let translated = settings.translationEnabled
            ? translator.translation(of: text, to: settings.translationTarget) : nil
        return VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(descriptionExpanded ? nil : 3)
                .textSelection(.enabled)
            if let translated {
                Text(translated)
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.8))
                    .lineLimit(descriptionExpanded ? nil : 3)
                    .textSelection(.enabled)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(.tint.opacity(0.5)).frame(width: 2)
                    }
            }
            if descriptionExpanded {
                Text(verbatim: page.id.rawValue)
                    .font(.footnote).foregroundStyle(Theme.secondaryText).textSelection(.enabled)
            }
            Button(descriptionExpanded ? "收起" : "展开简介") { descriptionExpanded.toggle() }
                .font(.footnote)
                .frame(minHeight: 44)
        }
        .task(id: settings.translationEnabled ? settings.translationTarget + text : "") {
            guard settings.translationEnabled else { return }
            await translator.request([text], to: settings.translationTarget)
        }
    }

    private func seriesCard(_ series: SeriesPosition) -> some View {
        NavigationLink(value: Route.series(series.series, current: page.id)) {
            HStack(spacing: 8) {
                Text("合集：").font(.subheadline.weight(.semibold))
                Text(series.series.title).font(.subheadline).lineLimit(1)
                Spacer(minLength: 8)
                if let order = series.order, let total = series.totalCount {
                    Text("\(order)/\(total)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                } else if let total = series.totalCount {
                    Text("共 \(total)").font(.subheadline).foregroundStyle(.secondary)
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
                Text("相关推荐")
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

    private func accessText(_ access: VideoInfo.Access) -> String {
        switch access {
        case .free: ""
        case .premiumOnly: "仅高级会员可看"
        case .channelMemberOnly: "仅频道会员可看"
        case .paid: "付费视频"
        }
    }
}

/// 操作の列。ローカルリスト、あとで見る、コメント、共有、ホームへを同じ幅で並べる。
struct VideoActionBar: View {
    let page: VideoPageModel
    let onShowComments: () -> Void

    @Environment(AccountStore.self) private var account
    @Environment(WatchLaterStore.self) private var watchLater
    @Environment(LocalLibrary.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab
    @State private var isTogglingWatchLater = false
    @State private var showingMylists = false

    var body: some View {
        if let info = page.info {
            HStack(alignment: .top, spacing: 0) {
                let saved = library.item(for: info.id)
                Menu {
                    if account.isLoggedIn {
                        Button("添加到我的列表", systemImage: "folder.badge.plus") { showingMylists = true }
                    }
                    if let saved {
                        Section("在「\(library.displayName(saved.group))」里") {
                            ForEach(library.groups.filter { $0 != saved.group }, id: \.self) { name in
                                Button("移到「\(library.displayName(name))」") { library.move(info.id, to: name) }
                            }
                            Button("取消收藏", systemImage: "trash", role: .destructive) { library.remove([info.id]) }
                        }
                    } else {
                        Section("收藏到本地列表") {
                            ForEach(library.groups, id: \.self) { name in
                                Button(library.displayName(name)) { library.add(info.summary, to: name) }
                            }
                        }
                    }
                } label: {
                    label(saved != nil ? "folder.fill" : "folder.badge.plus", saved != nil ? "已收藏" : "收藏",
                          active: saved != nil)
                }

                let later = watchLater.contains(info.id)
                action(later ? "clock.fill" : "clock", later ? "已在稍后" : "稍后观看", active: later) {
                    isTogglingWatchLater = true
                    Task {
                        await watchLater.toggle(info.id, account.client)
                        isTogglingWatchLater = false
                    }
                }
                .disabled(!account.isLoggedIn || isTogglingWatchLater || !watchLater.loaded)

                action("text.bubble", "弹幕", perform: onShowComments)

                ShareLink(item: URL(string: info.id.watchURL)!, subject: Text(verbatim: info.title)) {
                    label("square.and.arrow.up", "分享")
                }

                action("house", "回到首页") { router.goHome(from: currentTab) }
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
            Text(verbatim: L(title)).font(.footnote).lineLimit(2).multilineTextAlignment(.center)
        }
        .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.text))
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .top)
        .contentShape(.rect)
    }
}

/// Lays children out left to right, wrapping to new lines (for tag chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for (index, x) in row.items {
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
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
            let size = subview.sizeThatFits(.unspecified)
            if rows[rows.count - 1].width > 0, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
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
