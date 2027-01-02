import Foundation
import Testing
@testable import NicoKit

@Suite struct SafeJSONFileTests {
    /// テストごとに別の空のフォルダを使う。
    private func makeURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "nicokit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "list.json")
    }

    private func value(_ loaded: SafeJSONFile<[String]>.Loaded) -> [String]? {
        switch loaded {
        case .loaded(let value), .recovered(let value): value
        case .empty, .unreadable: nil
        }
    }

    @Test func savesAndLoads() throws {
        let url = try makeURL()
        var file = SafeJSONFile<[String]>(url: url)
        guard case .empty = file.load() else { Issue.record("空のはず"); return }
        try file.save(["a"])
        guard case .loaded(let loaded) = file.load() else { Issue.record("読めるはず"); return }
        #expect(loaded == ["a"])
    }

    /// 壊れたファイルは控えから戻し、次に保存しても元のファイルを消さない。
    @Test func recoversFromBackup() throws {
        let url = try makeURL()
        var file = SafeJSONFile<[String]>(url: url)
        try file.save(["a", "b"])
        _ = file.load() // ここで控えができる
        try Data("壊れた".utf8).write(to: url)

        var reopened = SafeJSONFile<[String]>(url: url)
        guard case .recovered(let recovered) = reopened.load() else { Issue.record("控えから戻るはず"); return }
        #expect(recovered == ["a", "b"])
        try reopened.save(["a", "b", "c"])
        let saved = value(reopened.load())
        #expect(saved == ["a", "b", "c"])

        let names = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        let kept = try #require(names.first { $0.contains("unreadable") })
        let data = try Data(contentsOf: url.deletingLastPathComponent().appending(path: kept))
        #expect(String(decoding: data, as: UTF8.self) == "壊れた")
    }

    /// 控えもないときも、元のファイルは別の名前で残る。
    @Test func keepsUnreadableFile() throws {
        let url = try makeURL()
        try Data("壊れた".utf8).write(to: url)
        var file = SafeJSONFile<[String]>(url: url)
        guard case .unreadable = file.load() else { Issue.record("読めないはず"); return }
        try file.save(["new"])
        let names = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(names.contains { $0.contains("unreadable") })
        let saved = value(file.load())
        #expect(saved == ["new"])
    }
}
