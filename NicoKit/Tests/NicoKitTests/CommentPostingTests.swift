import Foundation
import Testing
@testable import NicoKit

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

/// 送る内容の組み立てと、返事の読み取りだけを確かめる。通信はしない。
/// 項目名は、公式サイトの公開コード(2026-12-31)で確かめたもの。
@Suite struct CommentPostingTests {
    private let client = NicoClient(userSession: "dummy")
    private let server = URL(string: "https://public.nvcomment.nicovideo.jp")!

    private func json(_ request: URLRequest) throws -> NSDictionary {
        let body = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: body) as? NSDictionary)
    }

    @Test func findsPostTarget() throws {
        let info = try VideoInfo.parse(watchResponse: fixture("watch-sm9"))
        #expect(info.postTarget == CommentPostTarget(threadID: "1173108780", fork: "main", is184Forced: false))
    }

    @Test func buildsPost() throws {
        var draft = CommentDraft()
        draft.body = "てすと"
        draft.color = "red"
        draft.position = .top
        draft.size = .big
        let video = try #require(VideoID(parsing: "sm9"))
        var target = CommentPostTarget(threadID: "12", fork: "main", is184Forced: false)
        let request = try client.postRequest(draft, to: target, of: video, server: server, vposMs: 1500, key: "k")
        #expect(request.url?.absoluteString == "https://public.nvcomment.nicovideo.jp/v1/threads/12/comments?pc=1")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(try json(request) == [
            "videoId": "sm9", "commands": ["big", "ue", "red", "184"], "body": "てすと", "vposMs": 1500, "postKey": "k",
        ] as NSDictionary)

        // 匿名が強制される動画では「184」を付けず、初期値の飾りは送らない。
        target.is184Forced = true
        let plain = try client.postRequest(CommentDraft(), to: target, of: video, server: server, vposMs: 0, key: "k")
        #expect(try json(plain)["commands"] as? [String] == [])
    }

    @Test func limitsBody() {
        var draft = CommentDraft()
        #expect(!draft.isPostable)
        draft.body = " 　"
        #expect(!draft.isPostable)
        draft.body = String(repeating: "あ", count: 75)
        #expect(draft.isPostable)
        draft.body += "あ"
        #expect(!draft.isPostable)
    }

    @Test func buildsNicoru() throws {
        let comments = try NicoComment.parse(threads: fixture("threads-sm9"))
        let comment = try #require(comments.first { $0.fork == "easy" })
        #expect(comment.threadID == "1173108780")
        #expect(comment.canNicoru)
        #expect(comment.nicoruID == nil)
        #expect(!comment.isMine)
        let video = try #require(VideoID(parsing: "sm9"))
        let request = try client.nicoruRequest(comment, of: video, server: server, key: "k")
        #expect(request.url?.absoluteString == "https://public.nvcomment.nicovideo.jp/v1/threads/1173108780/nicorus?pc=1")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(try json(request) == [
            "videoId": "sm9", "fork": "easy", "no": comment.number, "content": comment.body, "nicoruKey": "k",
        ] as NSDictionary)

        let cancel = client.cancelNicoruRequest("34")
        #expect(cancel.url?.absoluteString == "https://nvapi.nicovideo.jp/v1/users/me/nicoru/send/34")
        #expect(cancel.httpMethod == "DELETE")
        #expect(cancel.value(forHTTPHeaderField: "X-Request-With") == "nicovideo")
    }

    @Test func readsAnswers() throws {
        let key = Data(#"{"meta":{"status":200},"data":{"postKey":"k","challenge":{"isRequired":false,"siteKey":null}}}"#.utf8)
        #expect(try NicoClient.parsePostKey(key) == "k")
        let challenge = Data(#"{"meta":{"status":200},"data":{"postKey":"k","challenge":{"isRequired":true,"siteKey":"s"}}}"#.utf8)
        #expect(throws: CommentError.verificationRequired) { try NicoClient.parsePostKey(challenge) }
        let nicoru = Data(#"{"meta":{"status":201},"data":{"nicoruId":"56","nicoruCount":7}}"#.utf8)
        #expect(try NicoClient.parseNicoru(nicoru) == NicoruResult(id: "56", count: 7))
    }

    /// 断られたのか、届いたか分からないのかを区別する。
    @Test func separatesRejectedFromUnconfirmed() {
        let limited = Data(#"{"meta":{"status":429,"errorCode":"TOO_MANY_REQUESTS"}}"#.utf8)
        #expect(throws: CommentError.rejected(code: "TOO_MANY_REQUESTS")) {
            try NicoClient.outcome(status: 429, limited) { try NicoClient.parseNicoru($0) }
        }
        #expect(throws: CommentError.rejected(code: "HTTP 403")) {
            try NicoClient.outcome(status: 403, Data("x".utf8)) { try NicoClient.parseNicoru($0) }
        }
        for status in [200, 502] {
            #expect(throws: CommentError.unconfirmed) {
                try NicoClient.outcome(status: status, Data("x".utf8)) { try NicoClient.parseNicoru($0) }
            }
        }
    }
}
