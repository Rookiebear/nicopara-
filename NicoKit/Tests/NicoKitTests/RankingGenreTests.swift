import Foundation
import Testing
@testable import NicoKit

@Suite struct RankingGenreTests {
    /// 動画のジャンルとランキングのジャンルは別の分類で、名前が違うものがある。
    @Test func findsRankingForVideoGenre() throws {
        let body = Data("""
        {"meta":{"status":200},"data":{"items":[
          {"featuredKey":"wq76qdin","label":"音楽","isEnabledTrendTag":true,"isMajorFeatured":true,"isTopLevel":true,"isImmoral":false,"isEnabled":true,"trendTags":[]},
          {"featuredKey":"4w3p65pf","label":"スポーツ","isEnabledTrendTag":true,"isMajorFeatured":true,"isTopLevel":true,"isImmoral":false,"isEnabled":true,"trendTags":[]}
        ]}}
        """.utf8)
        let genres = try RankingGenre.parseList(body)
        #expect(RankingGenre.find(key: nil, label: "音楽・サウンド", in: genres)?.key == "wq76qdin")
        #expect(RankingGenre.find(key: nil, label: "スポーツ", in: genres)?.key == "4w3p65pf")
        #expect(RankingGenre.find(key: "4w3p65pf", label: "別の名前", in: genres)?.key == "4w3p65pf")
        #expect(RankingGenre.find(key: nil, label: "ない名前", in: genres) == nil)
    }
}
