import Foundation
import Testing
@testable import NicoKit

@Suite struct NicoLinkTests {
    private func link(_ text: String) throws -> NicoLink { NicoLink(try #require(URL(string: text))) }

    @Test func opensNiconicoPagesInApp() throws {
        let video = try #require(VideoID(parsing: "sm9"))
        #expect(try link("https://www.nicovideo.jp/watch/sm9") == .video(video))
        #expect(try link("https://www.nicovideo.jp/watch/sm9?from=30") == .video(video))
        #expect(try link("https://nico.ms/sm9") == .video(video))
        #expect(try link("https://www.nicovideo.jp/mylist/7354219") == .mylist("7354219"))
        #expect(try link("https://www.nicovideo.jp/user/4/mylist/12") == .mylist("12"))
        #expect(try link("https://www.nicovideo.jp/user/4/series/34") == .series("34"))
        #expect(try link("https://www.nicovideo.jp/series/34") == .series("34"))
        #expect(try link("https://www.nicovideo.jp/user/4/video") == .user("4"))
    }

    @Test func leavesOthersToTheWeb() throws {
        for text in ["https://ynjn.jp/app/title/1180", "https://live.nicovideo.jp/watch/lv1",
                     "https://example.com/?u=nicovideo.jp/watch/sm9", "https://www.nicovideo.jp/watch/1173108780",
                     "https://www.nicovideo.jp/"] {
            let url = try #require(URL(string: text))
            #expect(NicoLink(url) == .web(url))
        }
    }

    @Test func keepsLinksInDescriptions() {
        let html = " 前<br>a &amp; b→<a href=\"https://www.nicovideo.jp/watch/sm9\" class=\"watch\">sm9</a>　"
            + "<a target=\"_blank\" href=\"/mylist/1?a=1&amp;b=2\">mylist/1</a><a href=\"#\">x</a> <a href=\"javascript:a\">y</a> "
        #expect(HTMLText.linked(html) == [
            LinkedText(text: "前\na & b→"),
            LinkedText(text: "sm9", link: URL(string: "https://www.nicovideo.jp/watch/sm9")),
            LinkedText(text: "　"),
            LinkedText(text: "mylist/1", link: URL(string: "https://www.nicovideo.jp/mylist/1?a=1&b=2")),
            LinkedText(text: "x"),
            LinkedText(text: " "),
            LinkedText(text: "y"),
        ])
        #expect(HTMLText.linked("").isEmpty)
        #expect(HTMLText.linked("  <br> ").isEmpty)
    }
}
