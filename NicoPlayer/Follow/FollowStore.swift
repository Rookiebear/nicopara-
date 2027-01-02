import Foundation
import NicoKit
import Observation

/// 关注 data for the app's lifetime, so switching 更新列表 / 关注列表 or tabs keeps the lists
/// and scroll position. Cleared when the login changes. Both lists refresh on pull.
@MainActor @Observable
final class FollowStore {
    struct Paged<Item> {
        var items: [Item] = []
        var cursor: String?
        var loaded = false
        var isLoading = false
        var error: String?

        var canLoadMore: Bool { loaded && cursor != nil }
    }

    private(set) var uploads = Paged<FollowUpload>()
    /// 動画以外の種類の新着。未読の数は動画(``uploads``)だけで数える。
    private var otherTimelines: [FollowFeedKind: Paged<FollowUpload>] = [:]
    private(set) var following = Paged<NicoUser>()

    private(set) subscript(timeline kind: FollowFeedKind) -> Paged<FollowUpload> {
        get { kind == .video ? uploads : otherTimelines[kind] ?? Paged() }
        set { if kind == .video { uploads = newValue } else { otherTimelines[kind] = newValue } }
    }
    private var session: String?

    /// この日時より新しい投稿を未読とする。フォロー新着を開くと進む。
    private(set) var lastSeen = UserDefaults.standard.object(forKey: "followLastSeen") as? Date {
        didSet { UserDefaults.standard.set(lastSeen, forKey: "followLastSeen") }
    }
    /// 今フォロー新着に「新着」の印を付ける境目。開いた直後に印が消えないよう、別に持つ。
    private(set) var markedSince: Date?
    private var lastCheck: Date?

    var unreadCount: Int {
        guard let lastSeen else { return 0 }
        return uploads.items.count { ($0.postedAt ?? .distantPast) > lastSeen }
    }

    func isUnread(_ upload: FollowUpload) -> Bool {
        guard let markedSince, let date = upload.postedAt else { return false }
        return date > markedSince
    }

    /// 今ある投稿をすべて見たことにする。
    func markSeen() {
        guard let newest = uploads.items.compactMap(\.postedAt).max() else { return }
        if let lastSeen, newest <= lastSeen { return }
        markedSince = lastSeen
        lastSeen = newest
    }

    /// 新しい投稿だけを一覧の上に足す。読んでいる位置を動かさないよう、一覧は作り直さない。
    /// 失敗しても画面には出さない(一覧を開いたときに出る)。
    func checkNew(_ client: NicoClient) async {
        resetIfLoginChanged(client)
        guard client.isLoggedIn, !uploads.isLoading else { return }
        lastCheck = .now
        if uploads.loaded {
            let session = session
            guard let page = try? await client.followFeed(), session == self.session else { return }
            let known = Set(uploads.items.map(\.id))
            uploads.items.insert(contentsOf: page.uploads.filter { !known.contains($0.id) }, at: 0)
        } else {
            await refreshUploads(client)
        }
        // 初めて使うときは、過去の投稿を未読にしない。
        if lastSeen == nil { markSeen() }
    }

    /// アプリを開いたとき。続けて開き直しても、5分に1回までにする。
    func checkNewIfStale(_ client: NicoClient) async {
        resetIfLoginChanged(client)
        if let lastCheck, Date.now.timeIntervalSince(lastCheck) < 5 * 60 { return }
        await checkNew(client)
    }

    /// まだ見ておらず、通知もしていない投稿。呼ぶと通知済みになる。
    func takeUnnotified() -> [FollowUpload] {
        guard let lastSeen else { return [] }
        let key = "followLastNotified"
        let since = max(lastSeen, UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast)
        let found = uploads.items.filter { ($0.postedAt ?? .distantPast) > since }
        if let newest = found.compactMap(\.postedAt).max() { UserDefaults.standard.set(newest, forKey: key) }
        return found
    }

    // MARK: 更新列表

    func loadUploadsIfNeeded(_ client: NicoClient, _ kind: FollowFeedKind = .video) async {
        resetIfLoginChanged(client)
        if !self[timeline: kind].loaded { await refreshUploads(client, kind) }
    }

    func refreshUploads(_ client: NicoClient, _ kind: FollowFeedKind = .video) async {
        await load(\.[timeline: kind], reset: true) { try await client.followFeed(kind).pair }
    }

    func loadMoreUploads(_ client: NicoClient, _ kind: FollowFeedKind = .video) async {
        let list = self[timeline: kind]
        guard list.canLoadMore else { return }
        await load(\.[timeline: kind], reset: false) { try await client.followFeed(kind, cursor: list.cursor).pair }
    }

    // MARK: 关注列表

    func loadFollowingIfNeeded(_ client: NicoClient) async {
        resetIfLoginChanged(client)
        if !following.loaded { await refreshFollowing(client) }
    }

    func refreshFollowing(_ client: NicoClient) async {
        await load(\.following, reset: true) { try await client.following().pair }
    }

    func loadMoreFollowing(_ client: NicoClient) async {
        guard following.canLoadMore else { return }
        let cursor = following.cursor
        await load(\.following, reset: false) { try await client.following(cursor: cursor).pair }
    }

    /// After 关注 / 取消关注 elsewhere (video page, 听视频): the list is newest first, so a new
    /// follow goes on top; 更新列表 reloads the next time it's shown.
    func followChanged(_ user: NicoUser, isFollowing: Bool) {
        following.items.removeAll { $0.id == user.id }
        if isFollowing, following.loaded { following.items.insert(user, at: 0) }
        uploads.loaded = false
        otherTimelines = [:]
    }

    // MARK: -

    private func resetIfLoginChanged(_ client: NicoClient) {
        guard client.userSession != session else { return }
        session = client.userSession
        uploads = Paged()
        otherTimelines = [:]
        following = Paged()
        lastCheck = nil
        markedSince = nil
    }

    private func load<Item: Identifiable>(
        _ list: ReferenceWritableKeyPath<FollowStore, Paged<Item>>, reset: Bool,
        _ fetch: () async throws -> ([Item], String?)
    ) async {
        guard !self[keyPath: list].isLoading else { return }
        let session = session
        self[keyPath: list].isLoading = true
        // 待っている間にログインが変わったら、前のログインの結果は入れない。
        defer { if session == self.session { self[keyPath: list].isLoading = false } }
        do {
            let (items, cursor) = try await fetch()
            guard session == self.session else { return }
            if reset {
                self[keyPath: list].items = items
            } else {
                let known = Set(self[keyPath: list].items.map(\.id))
                self[keyPath: list].items += items.filter { !known.contains($0.id) }
            }
            self[keyPath: list].cursor = cursor
            self[keyPath: list].loaded = true
            self[keyPath: list].error = nil
        } catch {
            guard session == self.session else { return }
            self[keyPath: list].error = error.localizedDescription
        }
    }
}

private extension FollowFeedPage {
    var pair: ([FollowUpload], String?) { (uploads, nextCursor) }
}

private extension FollowingPage {
    var pair: ([NicoUser], String?) { (users, nextCursor) }
}
