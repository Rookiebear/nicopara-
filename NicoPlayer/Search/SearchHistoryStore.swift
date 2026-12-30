import Foundation
import NicoKit
import Observation

/// 保存した検索と検索履歴。端末の中だけに置く。
@MainActor @Observable
final class SearchHistoryStore {
    static let savedLimit = 10
    private static let historyLimit = 30

    private(set) var saved: [SearchQuery] = []
    private(set) var history: [SearchQuery] = []

    init() {
        saved = Self.load("savedSearches")
        history = Self.load("searchHistory")
    }

    /// 検索語と種類(キーワードかタグか)が同じものは1件にまとめ、いちばん新しい条件を残す。
    func record(_ query: SearchQuery) {
        history.removeAll { Self.isSame($0, query) }
        history.insert(query, at: 0)
        history = Array(history.prefix(Self.historyLimit))
        persist()
    }

    func isSaved(_ query: SearchQuery) -> Bool { saved.contains(query) }

    /// 保存と解除を切り替える。上限に達していて保存できなければfalse。
    func toggleSaved(_ query: SearchQuery) -> Bool {
        if saved.contains(query) {
            saved.removeAll { $0 == query }
        } else {
            guard saved.count < Self.savedLimit else { return false }
            saved.append(query)
        }
        persist()
        return true
    }

    func removeFromHistory(_ query: SearchQuery) {
        history.removeAll { $0 == query }
        persist()
    }

    func clearHistory() {
        history = []
        persist()
    }

    private static func isSame(_ a: SearchQuery, _ b: SearchQuery) -> Bool { a.mode == b.mode && a.text == b.text }

    private static func load(_ key: String) -> [SearchQuery] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SearchQuery].self, from: data)) ?? []
    }

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "savedSearches")
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: "searchHistory")
    }
}
