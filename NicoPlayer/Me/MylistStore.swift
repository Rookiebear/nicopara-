import NicoKit
import Observation

/// 自分のマイリストの一覧。ログインが変わったら消す。
@MainActor @Observable
final class MylistStore {
    private(set) var mylists: [Mylist] = []
    private(set) var loaded = false
    private(set) var isLoading = false
    private(set) var error: String?
    private var session: String?

    func loadIfNeeded(_ client: NicoClient) async {
        resetIfLoginChanged(client)
        if !loaded { await reload(client) }
    }

    func reload(_ client: NicoClient) async {
        resetIfLoginChanged(client)
        guard client.isLoggedIn, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            var all: [Mylist] = []
            for page in 1...10 {
                let result = try await client.myMylists(page: page)
                let known = Set(all.map(\.id))
                all += result.mylists.filter { !known.contains($0.id) }
                guard result.hasNext else { break }
            }
            mylists = all
            loaded = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 作成または編集。失敗したら、画面に出すためにそのまま投げる。自動では送り直さない。
    func save(_ mylist: Mylist, _ client: NicoClient) async throws {
        try await client.saveMylist(mylist)
        await reload(client)
    }

    /// 動画を追加する。動画を指す番号は動画ページのデータにあるので、先に読む。
    func add(_ video: VideoID, to mylist: Mylist, _ client: NicoClient) async throws {
        guard let itemID = try await client.videoInfo(video).threadID else {
            throw NicoError.decoding("comment.threads")
        }
        try await client.addToMylist(mylist.id, itemID: itemID)
        changeCount(of: mylist.id, by: 1)
    }

    func remove(_ item: MylistItem, from mylistID: String, _ client: NicoClient) async throws {
        try await client.removeFromMylist(mylistID, itemIDs: [item.id])
        changeCount(of: mylistID, by: -1)
    }

    private func changeCount(of id: String, by delta: Int) {
        guard let index = mylists.firstIndex(where: { $0.id == id }) else { return }
        mylists[index].itemsCount = max(0, mylists[index].itemsCount + delta)
    }

    private func resetIfLoginChanged(_ client: NicoClient) {
        guard client.userSession != session else { return }
        session = client.userSession
        mylists = []
        loaded = false
        error = nil
    }
}
