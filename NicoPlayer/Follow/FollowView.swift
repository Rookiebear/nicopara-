import NicoKit
import SwiftUI

/// フォロー新着。上にフォロー相手のアイコン、下に新しい投稿を日付ごとに並べる。
struct FollowView: View {
    @Environment(AccountStore.self) private var account
    @Environment(FollowStore.self) private var store
    @State private var kind = FollowFeedKind.video

    private var timeline: FollowStore.Paged<FollowUpload> { store[timeline: kind] }

    var body: some View {
        Group {
            if !account.isLoggedIn {
                LoginRequiredView(feature: "フォロー")
            } else {
                feed
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle("フォロー新着")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var feed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                followingBar
                kindBar
                ForEach(DayGroup.split(timeline.items) { $0.postedAt }) { day in
                    Section {
                        ForEach(day.items) { upload in
                            FollowUploadRow(upload: upload, isUnread: store.isUnread(upload))
                                .onAppear {
                                    if upload.id == timeline.items.last?.id {
                                        Task { await store.loadMoreUploads(account.client, kind) }
                                    }
                                }
                        }
                    } header: {
                        DayHeader(date: day.date)
                    }
                }
                ListFooter(state: timeline, empty: "フォロー中の投稿者の新着はありません")
            }
        }
        .refreshable {
            await store.refreshUploads(account.client, kind)
            markSeen()
            await store.refreshFollowing(account.client)
        }
        .onAppear { markSeen() }
        .task(id: LoadKey(session: account.client.userSession, kind: kind)) {
            await store.loadUploadsIfNeeded(account.client, kind)
            markSeen()
            await store.loadFollowingIfNeeded(account.client)
        }
    }

    private struct LoadKey: Equatable {
        var session: String?
        var kind: FollowFeedKind
    }

    /// 未読は動画だけで数えるので、動画を表示しているときだけ見たことにする。
    private func markSeen() {
        if kind == .video { store.markSeen() }
    }

    /// 表示する種類の切り替え。
    private var kindBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FollowFeedKind.allCases, id: \.self) { option in
                    FilterChip(title: option.label, isSelected: option == kind) { kind = option }
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 8)
    }

    // MARK: フォロー相手

    private var followingBar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(store.following.items) { user in
                        NavigationLink(value: user) {
                            VStack(spacing: 4) {
                                UserIcon(url: user.iconURL, size: 48)
                                Text(verbatim: user.nickname)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                            }
                            .frame(width: 64)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
            Divider()
            NavigationLink(value: Route.following) {
                VStack(spacing: 4) {
                    Image(systemName: "list.bullet").font(.title3).frame(height: 48)
                    Text("フォロー一覧").font(.footnote).multilineTextAlignment(.center)
                }
                .foregroundStyle(Theme.text)
                .frame(width: 88)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: 76)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
    }
}

/// フォロー中の一覧。フォローした日時が新しい順(サイトと同じ)。
struct FollowingListView: View {
    @Environment(AccountStore.self) private var account
    @Environment(FollowStore.self) private var store

    var body: some View {
        List {
            ForEach(store.following.items) { user in
                NavigationLink(value: user) { UserRow(user: user) }
                    .listRowBackground(Theme.background)
                    .onAppear {
                        if user.id == store.following.items.last?.id {
                            Task { await store.loadMoreFollowing(account.client) }
                        }
                    }
            }
            ListFooter(state: store.following, empty: "まだ誰もフォローしていません")
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("フォロー中")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refreshFollowing(account.client) }
        .task { await store.loadFollowingIfNeeded(account.client) }
    }
}

/// Spinner while loading, the error, or an empty-list message.
private struct ListFooter<Item>: View {
    let state: FollowStore.Paged<Item>
    let empty: String

    var body: some View {
        Group {
            if let error = state.error {
                Text(verbatim: error).foregroundStyle(.red).font(.footnote)
            } else if state.isLoading || !state.loaded {
                ProgressView()
            } else if state.items.isEmpty {
                Text(verbatim: empty).foregroundStyle(Theme.secondaryText).font(.footnote)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.background)
    }
}

private extension FollowFeedKind {
    var label: String {
        switch self {
        case .video: "動画"
        case .shortVideo: "ショート"
        case .live: "生放送"
        case .publish: "投稿"
        case .all: "すべて"
        }
    }
}

/// 新着の1件。左に投稿者のアイコン、右に名前と時刻、その下に動画のカード。
private struct FollowUploadRow: View {
    let upload: FollowUpload
    let isUnread: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // チャンネルのページはまだないので、ユーザーだけリンクにする。
            if upload.uploaderType == "user" {
                NavigationLink(value: NicoUser(id: upload.uploaderID, nickname: upload.uploaderName,
                                               iconURL: upload.uploaderIconURL)) { icon }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: upload.uploaderName))
            } else {
                icon.accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: upload.uploaderName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let date = upload.postedAt {
                        Text(date, format: .relative(presentation: .named))
                            .font(.footnote)
                            .foregroundStyle(isFresh(date) ? Theme.fresh : Theme.secondaryText)
                            .fixedSize()
                    }
                    if isUnread {
                        Text("新着")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .background(Theme.accentFill, in: .rect(cornerRadius: 4))
                            .fixedSize()
                    }
                }
                Text(verbatim: upload.message ?? "動画を投稿しました").font(.footnote).foregroundStyle(Theme.secondaryText)
                card.padding(.top, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
    }

    private func isFresh(_ date: Date) -> Bool { Date().timeIntervalSince(date) < 24 * 60 * 60 }

    private var icon: some View {
        UserIcon(url: upload.uploaderIconURL, size: 40).frame(width: 44, height: 44).contentShape(.rect)
    }

    /// 動画はアプリの中で、生放送やイラストなどはサイトのページで開く。
    @ViewBuilder private func link(@ViewBuilder label: () -> some View) -> some View {
        if let video = upload.videoID {
            NavigationLink(value: video, label: label)
        } else if let url = upload.url {
            Link(destination: url, label: label)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            link {
                Theme.surface
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { CoverImage(url: upload.thumbnailURL) }
                    .overlay(alignment: .bottomTrailing) {
                        if let duration = upload.duration {
                            DurationBadge(seconds: duration)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let video = upload.videoID { WatchedLine(id: video) }
                    }
                    .clipped()
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true) // 下の題名のリンクと同じ行き先

            HStack(alignment: .top, spacing: 0) {
                link {
                    Text(verbatim: upload.title)
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if let video = upload.videoID { VideoMenu(id: video, title: upload.title) }
            }
        }
        .background(Theme.surface)
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Theme.separator, lineWidth: 1) }
    }
}

/// 丸く切り抜いたユーザーのアイコン。
struct UserIcon: View {
    let url: URL?
    let size: CGFloat
    @State private var loaded: (url: URL, image: UIImage)?

    private var shown: UIImage? {
        if let loaded, loaded.url == url { return loaded.image }
        return url.flatMap { CoverLoader.cached($0) }
    }

    var body: some View {
        ZStack {
            if let shown { Image(uiImage: shown).resizable().scaledToFill() } else { Theme.chip }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .task(id: url) {
            guard let url, let image = await CoverLoader.image(for: url, trims: false) else { return }
            loaded = (url, image)
        }
    }
}

struct UserRow: View {
    let user: NicoUser

    var body: some View {
        HStack(spacing: 12) {
            UserIcon(url: user.iconURL, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(user.nickname).font(.body.weight(.medium)).lineLimit(1)
                    if user.isPremium {
                        Image(systemName: "crown.fill").font(.footnote).foregroundStyle(.orange)
                    }
                }
                if let description = user.shortDescription, !description.isEmpty {
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}
