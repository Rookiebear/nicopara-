import Testing
@testable import NicoKit

@Suite struct CommentHeatTests {
    private func comments(at seconds: [Int]) -> [NicoComment] {
        seconds.enumerated().map { index, second in
            NicoComment(id: "\(index)", number: index, vposMs: second * 1000, body: "x", commands: [], nicoruCount: 0,
                        postedAt: nil, score: 0, fork: "main")
        }
    }

    @Test func findsPeak() {
        // 200秒を100区間に分けるので、1区間は2秒。100秒は51番目の区間。
        let levels = CommentHeat.levels(comments(at: Array(repeating: 100, count: 30) + [10, 20, 30]), duration: 200)
        #expect(levels.count == 100)
        #expect(levels[50] == 1)
        #expect(levels[5] > 0 && levels[5] < 0.5)
        #expect(levels[80] == 0)
    }

    /// 動画の長さより後ろのコメントは、最後の区間に入れる。
    @Test func clampsLateComments() {
        let levels = CommentHeat.levels(comments(at: Array(repeating: 70, count: 30)), duration: 60)
        #expect(levels.count == 30)
        #expect(levels[29] == 1)
    }

    @Test func needsEnoughComments() {
        #expect(CommentHeat.levels(comments(at: [1, 2, 3]), duration: 60).isEmpty)
        #expect(CommentHeat.levels(comments(at: Array(repeating: 1, count: 30)), duration: 0).isEmpty)
    }
}
