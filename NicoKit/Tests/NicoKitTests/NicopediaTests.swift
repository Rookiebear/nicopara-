import Foundation
import Testing
@testable import NicoKit

@Suite struct NicopediaTests {
    @Test func articleURLs() {
        #expect(Nicopedia.articleURL(for: "ゲーム")?.absoluteString == "https://dic.nicovideo.jp/a/%E3%82%B2%E3%83%BC%E3%83%A0")
        #expect(Nicopedia.articleURL(for: "VOICEROID+")?.absoluteString == "https://dic.nicovideo.jp/a/VOICEROID%2B")
        #expect(Nicopedia.articleURL(for: "Fate/Zero")?.absoluteString == "https://dic.nicovideo.jp/a/Fate%2FZero")
        #expect(Nicopedia.articleURL(for: "") == nil)
    }
}
