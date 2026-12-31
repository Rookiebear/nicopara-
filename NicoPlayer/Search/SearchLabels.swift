import Foundation
import NicoKit

// 検索の条件の名前。

extension SearchQuery.SortKey {
    var label: String {
        switch self {
        case .hotLikeAndMylist: "ニコニコで人気"
        case .personalized: "あなたへのおすすめ"
        case .registeredAt: "投稿日時"
        case .viewCount: "再生数"
        case .lastCommentTime: "コメント日時"
        case .likeCount: "いいね！数"
        case .commentCount: "コメント数"
        case .mylistCount: "マイリスト数"
        case .duration: "再生時間"
        }
    }
}

extension SearchQuery.SortOrder {
    var label: String {
        switch self {
        case .desc: "降順"
        case .asc: "昇順"
        }
    }

    var systemImage: String { self == .desc ? "arrow.down" : "arrow.up" }
}

extension SearchQuery.Kind {
    var label: String {
        switch self {
        case .any: "指定なし"
        case .user: "ユーザー"
        case .channel: "チャンネル"
        }
    }
}

extension SearchQuery.LengthRange {
    var label: String {
        switch self {
        case .any: "指定なし"
        case .under5Minutes: "5分以内"
        case .over20Minutes: "20分以上"
        }
    }
}

extension SearchQuery.PostedRange {
    var label: String {
        switch self {
        case .any: "指定なし"
        case .hour: "1時間以内"
        case .day: "24時間以内"
        case .week: "1週間以内"
        case .month: "1ヶ月以内"
        case .year: "1年以内"
        }
    }
}

extension SearchQuery.Genre {
    var label: String {
        switch self {
        case .all: "指定なし"
        case .entertainment: "エンタメ"
        case .radio: "ラジオ"
        case .musicSound: "音楽・サウンド"
        case .dance: "踊ってみた"
        case .animal: "動物"
        case .nature: "自然"
        case .cooking: "料理"
        case .travelingOutdoor: "旅行・アウトドア"
        case .vehicle: "乗り物"
        case .sports: "スポーツ"
        case .societyPoliticsNews: "社会・政治・時事"
        case .technologyCraft: "技術・工作"
        case .commentaryLecture: "解説・講座"
        case .anime: "アニメ"
        case .game: "ゲーム"
        case .other: "その他"
        case .r18: "例のソレ"
        }
    }
}

extension SearchQuery.Mode {
    var label: String { self == .keyword ? "キーワード" : "タグ" }
}

/// 並べ替えの項目と向きを1つにまとめたもの(「再生数が多い順」など)。
struct SearchSorting: Hashable {
    var key: SearchQuery.SortKey
    var order: SearchQuery.SortOrder

    static let all: [SearchSorting] = SearchQuery.SortKey.allCases.flatMap { key in
        key.isOrderable ? [SearchSorting(key: key, order: .desc), SearchSorting(key: key, order: .asc)]
            : [SearchSorting(key: key, order: .desc)]
    }

    var label: String {
        let descending = order == .desc
        return switch key {
        case .hotLikeAndMylist: "人気が高い順"
        case .personalized: "あなたへのおすすめ"
        case .registeredAt: descending ? "投稿日時が新しい順" : "投稿日時が古い順"
        case .viewCount: descending ? "再生数が多い順" : "再生数が少ない順"
        case .lastCommentTime: descending ? "コメントが新しい順" : "コメントが古い順"
        case .likeCount: descending ? "いいね！数が多い順" : "いいね！数が少ない順"
        case .commentCount: descending ? "コメント数が多い順" : "コメント数が少ない順"
        case .mylistCount: descending ? "マイリスト数が多い順" : "マイリスト数が少ない順"
        case .duration: descending ? "再生時間が長い順" : "再生時間が短い順"
        }
    }
}

extension SearchQuery {
    /// 履歴に出す条件。「キーワード、人気が高い順」の形。
    var conditionLabel: String {
        var parts = [mode.label, SearchSorting(key: sort, order: order).label]
        if hasFilters { parts.append("絞り込みあり") }
        return parts.joined(separator: "、")
    }
}
