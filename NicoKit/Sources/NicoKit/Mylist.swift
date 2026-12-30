import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// マイリスト。URL、引数、項目名は、公式サイトのコードと公開マイリストの応答で確認したもの。

public struct Mylist: Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var isPublic: Bool
    public var itemsCount: Int
    public var defaultSort: MylistSort
    public var ownerName: String?
    /// 一覧に出す、先頭の動画のサムネイル。
    public var thumbnailURL: URL?

    public init(id: String, name: String = "", description: String = "", isPublic: Bool = false, itemsCount: Int = 0,
                defaultSort: MylistSort = .init(), ownerName: String? = nil, thumbnailURL: URL? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.isPublic = isPublic
        self.itemsCount = itemsCount
        self.defaultSort = defaultSort
        self.ownerName = ownerName
        self.thumbnailURL = thumbnailURL
    }
}

/// 並べ替え。サイトの `/v1/mylists/sort-kinds` にある組み合わせ。
public struct MylistSort: Sendable, Hashable {
    public enum Key: String, Sendable, CaseIterable {
        case addedAt, title, mylistComment, registeredAt, viewCount, lastCommentTime, commentCount
        case likeCount, mylistCount, duration

        /// サイトが、マイリストの初期の並び順として保存できるもの。
        public var canBeDefault: Bool { self != .likeCount }
    }

    public var key: Key
    public var order: SearchQuery.SortOrder

    public init(key: Key = .addedAt, order: SearchQuery.SortOrder = .desc) {
        self.key = key
        self.order = order
    }

    /// 題名とメモは昇順が先、ほかは降順が先(サイトの順番)。
    public static let all: [MylistSort] = Key.allCases.flatMap { key -> [MylistSort] in
        let orders: [SearchQuery.SortOrder] = key == .title || key == .mylistComment ? [.asc, .desc] : [.desc, .asc]
        return orders.map { MylistSort(key: key, order: $0) }
    }
}

public struct MylistItem: Sendable, Equatable, Identifiable {
    /// 登録項目の番号。削除に使う。
    public var id: String
    public var video: VideoSummary
    public var memo: String?
}

public struct MylistsPage: Sendable, Equatable {
    public var mylists: [Mylist]
    public var hasNext: Bool
}

public struct MylistPage: Sendable, Equatable {
    public var mylist: Mylist
    public var items: [MylistItem]
    public var page: Int
    public var hasNext: Bool
}

private struct MylistWire: Decodable {
    struct Item: Decodable {
        var itemId: LooseID
        var description: String?
        /// 削除された動画と非公開の動画では、ないことがある。
        var video: Lenient<EssentialVideo>?
    }
    struct Owner: Decodable { var name: String? }

    var id: LooseID
    var name: String
    var description: String?
    var isPublic: Bool?
    var defaultSortKey: String?
    var defaultSortOrder: String?
    var itemsCount: Int?
    var totalItemCount: Int?
    var hasNext: Bool?
    var owner: Lenient<Owner>?
    var sampleItems: LossyArray<Item>?
    var items: LossyArray<Item>?

    var mylist: Mylist {
        Mylist(
            id: id.value, name: name, description: description ?? "", isPublic: isPublic ?? false,
            itemsCount: itemsCount ?? totalItemCount ?? 0,
            defaultSort: MylistSort(key: MylistSort.Key(rawValue: defaultSortKey ?? "") ?? .addedAt,
                                    order: SearchQuery.SortOrder(rawValue: defaultSortOrder ?? "") ?? .desc),
            ownerName: owner?.value?.name,
            thumbnailURL: sampleItems?.elements.lazy.compactMap { $0.video?.value?.summary()?.thumbnailURL }.first
        )
    }
}

extension MylistsPage {
    static func parse(_ data: Data) throws -> MylistsPage {
        struct Payload: Decodable {
            var mylists: LossyArray<MylistWire>
            var hasNext: Bool?
        }
        let payload = try NVAPI.decode(Payload.self, from: data)
        return MylistsPage(mylists: payload.mylists.elements.map(\.mylist), hasNext: payload.hasNext ?? false)
    }
}

extension MylistPage {
    static func parse(_ data: Data, page: Int) throws -> MylistPage {
        struct Payload: Decodable { var mylist: MylistWire }
        let wire = try NVAPI.decode(Payload.self, from: data).mylist
        let items = (wire.items?.elements ?? []).compactMap { item -> MylistItem? in
            guard let video = item.video?.value?.summary() else { return nil }
            return MylistItem(id: item.itemId.value, video: video, memo: item.description?.isEmpty == false ? item.description : nil)
        }
        return MylistPage(mylist: wire.mylist, items: items, page: page, hasNext: wire.hasNext ?? false)
    }
}

extension Mylist {
    /// マイリストのリンク(`/mylist/123`、`/user/4/mylist/123`、`/my/mylist/123`)から番号を取り出す。
    public static func id(inLink input: String) -> String? {
        let pattern = /(?:nicovideo\.jp|nico\.ms)\/(?:(?:user\/[0-9]+|my)\/)?mylist\/(?:#\/)?([0-9]+)/
        return input.firstMatch(of: pattern).map { String($0.output.1) }
    }
}

extension NicoClient {
    private static let mylistsURL = "https://nvapi.nicovideo.jp/v1/users/me/mylists"

    /// 自分のマイリストの一覧。
    public func myMylists(page: Int = 1, pageSize: Int = 100) async throws -> MylistsPage {
        try await mylists(URLComponents(string: Self.mylistsURL)!, page: page, pageSize: pageSize)
    }

    /// 公開されている、ほかのユーザーのマイリストの一覧。
    public func userMylists(_ userID: String, page: Int = 1, pageSize: Int = 100) async throws -> MylistsPage {
        try await mylists(URLComponents(string: "https://nvapi.nicovideo.jp/v1/users/\(userID)/mylists")!,
                          page: page, pageSize: pageSize)
    }

    private func mylists(_ url: URLComponents, page: Int, pageSize: Int) async throws -> MylistsPage {
        var components = url
        components.queryItems = [
            .init(name: "sampleItemCount", value: "1"),
            .init(name: "pageSize", value: String(pageSize)),
            .init(name: "page", value: String(page)),
        ]
        return try await getNVAPI(components.url!) { try MylistsPage.parse($0) }
    }

    /// マイリストの中身。`isOwn` なら自分のもの(非公開を含む)、そうでなければ公開のものを読む。
    /// `sort` を省くと、そのマイリストに設定された順になる。
    public func mylist(_ id: String, isOwn: Bool, sort: MylistSort? = nil, page: Int = 1,
                       pageSize: Int = 100) async throws -> MylistPage {
        let base = isOwn ? "\(Self.mylistsURL)/\(id)" : "https://nvapi.nicovideo.jp/v2/mylists/\(id)"
        var components = URLComponents(string: base)!
        var items: [URLQueryItem] = [
            .init(name: "pageSize", value: String(pageSize)),
            .init(name: "page", value: String(page)),
        ]
        if let sort {
            items.append(.init(name: "sortKey", value: sort.key.rawValue))
            items.append(.init(name: "sortOrder", value: sort.order.rawValue))
        }
        components.queryItems = items
        return try await getNVAPI(components.url!) { try MylistPage.parse($0, page: page) }
    }

    /// 動画を追加する。`itemID` は ``VideoInfo/threadID``。
    public func addToMylist(_ mylistID: String, itemID: String) async throws {
        try await sendExpectingSuccess(addToMylistRequest(mylistID, itemID: itemID))
    }

    func addToMylistRequest(_ mylistID: String, itemID: String) -> URLRequest {
        var components = URLComponents(string: "\(Self.mylistsURL)/\(mylistID)/items")!
        components.queryItems = [.init(name: "itemId", value: itemID)]
        return mylistWriteRequest(components.url!, method: "POST")
    }

    /// 登録項目(``MylistItem/id``)を外す。
    public func removeFromMylist(_ mylistID: String, itemIDs: [String]) async throws {
        var components = URLComponents(string: "\(Self.mylistsURL)/\(mylistID)/items")!
        components.queryItems = [.init(name: "itemIds", value: itemIDs.joined(separator: ","))]
        try await sendExpectingSuccess(mylistWriteRequest(components.url!, method: "DELETE"))
    }

    /// `mylist.id` が空なら新しく作り、そうでなければ名前、説明、公開設定、並び順を書き換える。
    public func saveMylist(_ mylist: Mylist) async throws {
        try await sendExpectingSuccess(saveMylistRequest(mylist))
    }

    func saveMylistRequest(_ mylist: Mylist) -> URLRequest {
        let isNew = mylist.id.isEmpty
        let url = URL(string: isNew ? Self.mylistsURL : "\(Self.mylistsURL)/\(mylist.id)")!
        var request = mylistWriteRequest(url, method: isNew ? "POST" : "PUT")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let fields = [
            ("name", mylist.name), ("description", mylist.description), ("isPublic", mylist.isPublic ? "true" : "false"),
            ("defaultSortKey", mylist.defaultSort.key.rawValue), ("defaultSortOrder", mylist.defaultSort.order.rawValue),
        ]
        // URLComponentsは「+」をそのまま残し、フォームでは空白と読まれてしまうので、自分で符号化する。
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(fields.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
        return request
    }

    private func mylistWriteRequest(_ url: URL, method: String) -> URLRequest {
        var request = request(url, method: method)
        request.setValue(Self.baseURL, forHTTPHeaderField: "X-Request-With")
        return request
    }
}
