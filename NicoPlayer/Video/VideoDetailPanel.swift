import NicoKit
import SwiftUI
import UIKit

/// 動画の詳細。映像の下を覆い、題名、日時、件数、順位、投稿者、説明、ジャンルとタグの順に並べる。
struct VideoDetailPanel: View {
    let page: VideoPageModel
    let onClose: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(TranslationStore.self) private var translator
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab
    /// アプリの中で開いているウェブのページ。
    @State private var web: WebPageLink?

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                if let info = page.info {
                    VStack(alignment: .leading, spacing: 0) {
                        summary(info).padding(.horizontal, 12).padding(.vertical, 12)
                        if !info.descriptionParts.isEmpty {
                            description(info).padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 32)
                        }
                        Theme.separator.frame(height: 4)
                        tags(info).padding(.horizontal, 12).padding(.vertical, 24)
                    }
                }
            }
        }
        .background(Theme.background)
        .accessibilityAction(.escape) { onClose() }
        .sheet(item: $web) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    /// つまみと閉じるボタン。ここを下へ引いても閉じる。
    private var header: some View {
        ZStack(alignment: .top) {
            Capsule().fill(Theme.separator).frame(width: 28, height: 4).padding(.top, 6)
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("閉じる")
            }
            .padding(.trailing, 4)
        }
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 12).onEnded { value in
                if value.translation.height > 48 { onClose() }
            }
        )
    }

    private func summary(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: info.title)
                .font(.headline.bold())
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            Group {
                if let date = info.registeredAt {
                    Text("\(date.formatted(date: .numeric, time: .shortened))投稿")
                }
                HStack(spacing: 12) {
                    StatLabel(icon: "play.fill", value: info.counts.view.formatted())
                    StatLabel(icon: "text.bubble.fill", value: info.counts.comment.formatted())
                    StatLabel(icon: "heart.fill", value: page.likeCount.formatted())
                    StatLabel(icon: "folder.fill", value: info.counts.mylist.formatted())
                }
                .lineLimit(1)
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            if let ranking = info.ranking {
                NavigationLink(value: Route.genreRanking(key: ranking.genreKey, label: ranking.label)) {
                    DetailChip(icon: "crown.fill", title: "\(ranking.label)ランキング 現在\(ranking.rank)位")
                }
                .buttonStyle(.plain)
            }
            VideoAccessLabel(access: info.access)
            UploaderRow(page: page)
            if let error = page.actionError {
                Text(verbatim: error).font(.footnote).foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 説明文。リンクは押すと開く。翻訳がオンなら、下に訳を添える。
    private func description(_ info: VideoInfo) -> some View {
        let text = info.descriptionText
        let translated = settings.translationEnabled
            ? translator.translation(of: text, to: settings.translationTarget) : nil
        return VStack(alignment: .leading, spacing: 8) {
            Text(Self.linked(info.descriptionParts))
                .foregroundStyle(Theme.text)
                .tint(Theme.accent)
                .lineSpacing(3)
                .textSelection(.enabled)
                .environment(\.openURL, OpenURLAction { url in
                    open(url)
                    return .handled
                })
            if let translated {
                Text(verbatim: translated)
                    .foregroundStyle(Theme.secondaryText)
                    .textSelection(.enabled)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) { Rectangle().fill(.tint.opacity(0.5)).frame(width: 2) }
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: settings.translationEnabled ? settings.translationTarget + text : "") {
            guard settings.translationEnabled else { return }
            await translator.request([text], to: settings.translationTarget)
        }
    }

    private static func linked(_ parts: [LinkedText]) -> AttributedString {
        parts.reduce(into: AttributedString()) { result, part in
            var piece = AttributedString(part.text)
            if let link = part.link {
                piece.link = link
                piece.underlineStyle = .single
            }
            result += piece
        }
    }

    /// 動画、マイリスト、シリーズ、投稿者はアプリの画面で、ほかはアプリの中のブラウザで開く。
    private func open(_ url: URL) {
        switch NicoLink(url) {
        case .video(let id): router.push(id, in: currentTab)
        case .mylist(let id): router.push(Route.mylist(Mylist(id: id), isOwn: false), in: currentTab)
        case .series(let id): router.push(Route.series(SeriesRef(id: id, title: "シリーズ"), current: nil), in: currentTab)
        case .user(let id): router.push(NicoUser(id: id, nickname: ""), in: currentTab)
        case .web(let url): web = WebPageLink(url: url)
        }
    }

    private func tags(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("ジャンル・タグ")
                .font(.headline.bold())
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            // 公式アプリに合わせて、高さ24のチップを32ごとに並べる。上下の余白も押せる。
            FlowLayout(spacing: 12, lineSpacing: 0) {
                if let genre = info.genre {
                    NavigationLink(value: Route.genreRanking(key: nil, label: genre)) {
                        DetailChip(icon: "square.grid.2x2.fill", title: genre)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(info.tags, id: \.self) { tag in
                    NavigationLink(value: SearchOptions.query(mode: .tag, text: tag)) {
                        DetailChip(icon: "tag.fill", title: tag)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("大百科で「\(tag)」を見る", systemImage: "book") {
                            web = Nicopedia.articleURL(for: tag).map(WebPageLink.init)
                        }
                        Button("タグをコピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = tag }
                    }
                }
            }
            Text(verbatim: info.id.rawValue)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 詳細に並べる、アイコン付きの小さいチップ。大きさは公式アプリの画面から測った値。
private struct DetailChip: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(verbatim: title).lineLimit(1)
        }
        .font(.caption2)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .frame(minHeight: 24)
        .background(Theme.chip, in: .capsule)
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

/// 有料や会員限定の印。だれでも見られる動画では何も出さない。
struct VideoAccessLabel: View {
    let access: VideoInfo.Access

    var body: some View {
        if let text {
            Label(text, systemImage: "lock.fill").font(.footnote).foregroundStyle(.orange)
        }
    }

    private var text: String? {
        switch access {
        case .free: nil
        case .premiumOnly: "プレミアム会員限定"
        case .channelMemberOnly: "チャンネル会員限定"
        case .paid: "有料動画"
        }
    }
}

/// 投稿者のアイコン、名前、フォローのボタン。
struct UploaderRow: View {
    let page: VideoPageModel

    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @Environment(FollowStore.self) private var follow

    @ViewBuilder var body: some View {
        switch page.info?.uploader {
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
                            Button("フォロー中") { toggleFollow(NicoUser(id: id, nickname: name, iconURL: iconURL)) }
                                .buttonStyle(.bordered)
                        } else {
                            Button("フォローする") { toggleFollow(NicoUser(id: id, nickname: name, iconURL: iconURL)) }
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
                Text("チャンネル").font(.footnote).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.quaternary, in: .capsule)
            }
        case nil:
            EmptyView()
        }
    }

    private var uploaderNumbers: String {
        var parts: [String] = []
        if let profile = page.profile { parts.append("フォロワー \(VideoCard.compact(profile.followerCount))") }
        if let count = page.uploadCount { parts.append("投稿 \(count)") }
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
}
