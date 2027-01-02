import Foundation
import Testing
@testable import NicoKit

/// 決まった返事を順に返す、にせの通信。外へは何も送らない。
private final class StubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply { case status(Int), failure(URLError.Code) }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [String: [Reply]] = [:]
    nonisolated(unsafe) private static var counts: [String: Int] = [:]

    static func prepare(_ host: String, _ list: [Reply]) { lock.withLock { replies[host] = list } }
    static func count(_ host: String) -> Int { lock.withLock { counts[host] ?? 0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        let reply: Reply = Self.lock.withLock {
            Self.counts[host, default: 0] += 1
            guard let list = Self.replies[host], let first = list.first else { return .status(200) }
            if list.count > 1 { Self.replies[host] = Array(list.dropFirst()) }
            return first
        }
        switch reply {
        case .status(let code):
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("ok".utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }
}

@Suite struct RetryTests {
    private let client: NicoClient = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return NicoClient(session: URLSession(configuration: configuration))
    }()

    private func send(_ host: String, method: String) async throws -> Int? {
        let request = client.request(URL(string: "https://\(host)/")!, method: method)
        return try await client.sendRaw(request).1?.statusCode
    }

    @Test func retriesReadingOnce() async throws {
        StubProtocol.prepare("lost.test", [.failure(.networkConnectionLost), .status(200)])
        #expect(try await send("lost.test", method: "GET") == 200)
        #expect(StubProtocol.count("lost.test") == 2)

        StubProtocol.prepare("busy.test", [.status(503), .status(200)])
        #expect(try await send("busy.test", method: "GET") == 200)
        #expect(StubProtocol.count("busy.test") == 2)
    }

    /// コメントの取得のように、POSTでも読むだけのものは、やり直す。
    @Test func retriesReadingWithPost() async throws {
        StubProtocol.prepare("read.test", [.status(503), .status(200)])
        let request = client.request(URL(string: "https://read.test/")!, method: "POST")
        let status = try await client.sendRaw(request, isReading: true).1?.statusCode
        #expect(status == 200)
        #expect(StubProtocol.count("read.test") == 2)
    }

    @Test func givesUpAfterSecondFailure() async {
        StubProtocol.prepare("down.test", [.failure(.networkConnectionLost)])
        await #expect(throws: NicoError.self) { try await send("down.test", method: "GET") }
        #expect(StubProtocol.count("down.test") == 2)
    }

    /// 投稿やいいねは、届いたかもしれないので、送り直さない。
    @Test func neverRetriesWriting() async throws {
        for method in ["POST", "DELETE"] {
            let lost = "lost-\(method.lowercased()).test", busy = "busy-\(method.lowercased()).test"
            StubProtocol.prepare(lost, [.failure(.networkConnectionLost)])
            await #expect(throws: NicoError.self) { try await send(lost, method: method) }
            #expect(StubProtocol.count(lost) == 1)
            StubProtocol.prepare(busy, [.status(503)])
            #expect(try await send(busy, method: method) == 503)
            #expect(StubProtocol.count(busy) == 1)
        }
    }

    /// 断られた返事と、時間切れは、やり直さない。
    @Test func keepsFinalAnswers() async throws {
        StubProtocol.prepare("missing.test", [.status(404)])
        #expect(try await send("missing.test", method: "GET") == 404)
        #expect(StubProtocol.count("missing.test") == 1)
        StubProtocol.prepare("slow.test", [.failure(.timedOut)])
        await #expect(throws: NicoError.self) { try await send("slow.test", method: "GET") }
        #expect(StubProtocol.count("slow.test") == 1)
    }

    @Test func tellsConnectionProblems() {
        #expect(NicoError.network("x").isConnectionProblem)
        #expect(NicoError.http(status: 503).isConnectionProblem)
        #expect(!NicoError.http(status: 404).isConnectionProblem)
        #expect(!NicoError.notPlayable.isConnectionProblem)
    }
}
