import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 投稿する前のコメント。
public struct CommentDraft: Sendable, Equatable {
    /// 本文の上限。公式サイトの入力欄と同じ(UTF-16で数える)。
    public static let maxLength = 75
    /// だれでも選べる色。公式サイトの並びと同じ。ほかの色はプレミアム会員限定なので出さない。
    public static let colors = [
        "white", "red", "pink", "orange", "yellow", "green", "cyan", "blue", "purple", "black",
    ]

    public var body = ""
    public var color = "white"
    public var position = NicoComment.Position.scroll
    public var size = NicoComment.Size.medium

    public init() {}

    public var length: Int { body.utf16.count }

    public var isPostable: Bool {
        length <= Self.maxLength && !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// サイトに送るコマンド。初期値のままのものは送らない。
    var commands: [String] {
        var commands: [String] = []
        switch size {
        case .big: commands.append("big")
        case .small: commands.append("small")
        case .medium: break
        }
        switch position {
        case .top: commands.append("ue")
        case .bottom: commands.append("shita")
        case .scroll: break
        }
        if color != "white" { commands.append(color) }
        return commands
    }

    /// 選択肢に出す色(0xRRGGBB)。
    public static func rgb(_ color: String) -> UInt32 { NicoComment.namedColors[color] ?? 0xFFFFFF }
}

/// 新しいコメントの投稿先。
public struct CommentPostTarget: Sendable, Equatable {
    public var threadID: String
    public var fork: String
    /// trueなら、サイト側で必ず匿名になる。
    public var is184Forced: Bool
}

/// ニコるの結果。
public struct NicoruResult: Sendable, Equatable {
    /// 取り消すときに使う番号。
    public var id: String
    public var count: Int
}

/// コメントの投稿と、ニコるの失敗。
public enum CommentError: Error, Sendable, Equatable {
    /// この動画には投稿先がない。
    case unavailable
    /// 人間かどうかの確認を求められた。アプリでは回避しない。
    case verificationRequired
    /// 送ったあとに返事を受け取れず、届いたか分からない。
    case unconfirmed
    /// サイトが断った。
    case rejected(code: String)
}

extension CommentError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unavailable: "この動画にはコメントできません"
        case .verificationRequired: "ニコニコから、人間かどうかの確認を求められました。公式のサイトかアプリから投稿してください"
        case .unconfirmed: "送信の結果を確認できませんでした。届いている場合があるので、もう一度送る前に動画を開き直して確かめてください"
        case .rejected(let code): Self.messages[code] ?? "ニコニコに断られました（\(code)）"
        }
    }

    private static let messages: [String: String] = [
        "UNAUTHORIZED": "ログインの有効期限が切れました。もう一度ログインしてください",
        "FORBIDDEN": "この操作は許可されていません",
        "NOT_ALLOWED": "この操作は許可されていません",
        "PREMIUM_ONLY": "プレミアム会員だけが使える機能です",
        "INVALID_PARAMETER": "送った内容が受け付けられませんでした",
        "INVALID_TOKEN": "投稿の準備に失敗しました。もう一度お試しください",
        "EXPIRED_TOKEN": "投稿の準備の期限が切れました。もう一度お試しください",
        "NOT_FOUND": "コメントか動画が見つかりません。削除された可能性があります",
        "TOO_MANY_REQUESTS": "短い時間に続けて送りすぎています。時間をおいてお試しください",
        "BANNED": "このアカウントではコメントできません",
        "BOT_USER": "このアカウントではコメントできません",
        "MAINTENANCE": "ニコニコはメンテナンス中です",
        "INTERNAL_SERVER_ERROR": "ニコニコのサーバーでエラーが起きました",
    ]
}

extension NicoClient {
    /// コメントを1回だけ投稿する。失敗しても送り直さない。返すのは、一覧に足すための自分のコメント。
    public func postComment(_ draft: CommentDraft, to info: VideoInfo, at seconds: Double) async throws -> NicoComment {
        guard let source = info.commentSource, let target = info.postTarget else { throw CommentError.unavailable }
        let key = try await commentKey("post", target.threadID, fork: nil) { try Self.parsePostKey($0) }
        let vposMs = max(0, Int(seconds * 1000))
        let request = try postRequest(draft, to: target, of: info.id, server: source.server, vposMs: vposMs, key: key)
        let posted = try await sendOnce(request) { try NVAPI.decode(PostedComment.self, from: $0) }
        return NicoComment(
            id: posted.id.value, number: posted.no, vposMs: vposMs, body: draft.body,
            commands: Self.commands(draft, to: target), nicoruCount: 0, postedAt: Date(), score: 0,
            fork: target.fork, threadID: target.threadID, isMine: true
        )
    }

    /// コメントをニコる。失敗しても送り直さない。
    public func sendNicoru(_ comment: NicoComment, of info: VideoInfo) async throws -> NicoruResult {
        guard let source = info.commentSource, comment.canNicoru else { throw CommentError.unavailable }
        let key = try await commentKey("nicoru", comment.threadID, fork: comment.fork) {
            try NVAPI.decode(NicoruKey.self, from: $0).nicoruKey
        }
        let request = try nicoruRequest(comment, of: info.id, server: source.server, key: key)
        return try await sendOnce(request) { try Self.parseNicoru($0) }
    }

    /// ニコるを取り消す。
    public func cancelNicoru(_ nicoruID: String) async throws {
        _ = try await sendOnce(cancelNicoruRequest(nicoruID)) { try NVAPI.decodeStatus(from: $0) }
    }

    // MARK: - 送る内容(テストでは送らずに中身だけを確かめる)

    func postRequest(_ draft: CommentDraft, to target: CommentPostTarget, of video: VideoID, server: URL,
                     vposMs: Int, key: String) throws -> URLRequest {
        struct Body: Encodable {
            var videoId: String
            var commands: [String]
            var body: String
            var vposMs: Int
            var postKey: String
        }
        return try nvCommentRequest(
            server, "v1/threads/\(target.threadID)/comments",
            Body(videoId: video.rawValue, commands: Self.commands(draft, to: target), body: draft.body,
                 vposMs: vposMs, postKey: key)
        )
    }

    func nicoruRequest(_ comment: NicoComment, of video: VideoID, server: URL, key: String) throws -> URLRequest {
        struct Body: Encodable {
            var videoId: String
            var fork: String
            var no: Int
            var content: String
            var nicoruKey: String
        }
        return try nvCommentRequest(
            server, "v1/threads/\(comment.threadID)/nicorus",
            Body(videoId: video.rawValue, fork: comment.fork, no: comment.number, content: comment.body, nicoruKey: key)
        )
    }

    func cancelNicoruRequest(_ nicoruID: String) -> URLRequest {
        let url = URL(string: "https://nvapi.nicovideo.jp/v1/users/me/nicoru/send")!.appending(path: nicoruID)
        var request = request(url, method: "DELETE")
        request.setValue("nicovideo", forHTTPHeaderField: "X-Request-With")
        return request
    }

    /// サイトと同じく、匿名が強制されない動画では「184」を付けて匿名にする。
    private static func commands(_ draft: CommentDraft, to target: CommentPostTarget) -> [String] {
        draft.commands + (target.is184Forced ? [] : ["184"])
    }

    /// コメントのサーバーへの書き込み。本人かどうかは鍵で分かるので、ログインのCookieは送らない。
    private func nvCommentRequest(_ server: URL, _ path: String, _ body: some Encodable) throws -> URLRequest {
        let url = server.appending(path: path).appending(queryItems: [URLQueryItem(name: "pc", value: "1")])
        var request = request(url, method: "POST")
        request.setValue(nil, forHTTPHeaderField: "Cookie")
        request.setValue("text/plain;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.baseURL, forHTTPHeaderField: "Origin")
        request.setValue("\(Self.baseURL)/", forHTTPHeaderField: "Referer")
        request.setValue("others", forHTTPHeaderField: "X-Client-Os-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    // MARK: - 返事の読み取り

    private struct PostedComment: Decodable {
        var id: LooseID
        var no: Int
    }

    private struct NicoruKey: Decodable { var nicoruKey: String }

    static func parsePostKey(_ data: Data) throws -> String {
        struct Payload: Decodable {
            struct Challenge: Decodable { var isRequired: Bool? }
            var postKey: String
            var challenge: Challenge?
        }
        let payload = try NVAPI.decode(Payload.self, from: data)
        if payload.challenge?.isRequired == true { throw CommentError.verificationRequired }
        return payload.postKey
    }

    static func parseNicoru(_ data: Data) throws -> NicoruResult {
        struct Payload: Decodable {
            var nicoruId: LooseID
            var nicoruCount: Int
        }
        let payload = try NVAPI.decode(Payload.self, from: data)
        return NicoruResult(id: payload.nicoruId.value, count: payload.nicoruCount)
    }

    /// 書き込みに使う鍵。使い回さず、毎回受け取る。ここで失敗したときは、まだ何も書き込んでいない。
    private func commentKey<T>(_ kind: String, _ threadID: String, fork: String?,
                               _ decode: (Data) throws -> T) async throws -> T {
        var items = [URLQueryItem(name: "threadId", value: threadID)]
        if let fork { items.append(URLQueryItem(name: "fork", value: fork)) }
        items.append(URLQueryItem(name: "pc", value: "1"))
        let url = URL(string: "https://nvapi.nicovideo.jp/v1/comment/keys/\(kind)")!.appending(queryItems: items)
        do {
            return try await getNVAPI(url, decode)
        } catch NicoError.api(let code, _) {
            throw CommentError.rejected(code: code)
        }
    }

    /// 書き込みを1回だけ送る。届いたか分からない失敗と、断られた失敗を分ける。
    private func sendOnce<T>(_ request: URLRequest, _ decode: (Data) throws -> T) async throws -> T {
        guard let (data, response) = try? await sendRaw(request) else { throw CommentError.unconfirmed }
        return try Self.outcome(status: response?.statusCode, data, decode)
    }

    static func outcome<T>(status: Int?, _ data: Data, _ decode: (Data) throws -> T) throws -> T {
        do {
            return try decode(data)
        } catch NicoError.api(let code, _) {
            throw CommentError.rejected(code: code)
        } catch {
            if let status, (400..<500).contains(status) { throw CommentError.rejected(code: "HTTP \(status)") }
            throw CommentError.unconfirmed
        }
    }
}
