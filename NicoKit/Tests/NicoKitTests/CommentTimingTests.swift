import Testing
@testable import NicoKit

@Suite struct CommentTimingTests {
    private func comment(_ vposMs: Int, _ commands: [String] = []) -> NicoComment {
        NicoComment(id: "\(vposMs)\(commands)", number: 1, vposMs: vposMs, body: "x", commands: commands, nicoruCount: 0,
                    postedAt: nil, score: 0, fork: "main")
    }

    /// 流れるコメントは、投稿された時刻の1秒前に出始めて、4秒で抜ける。
    @Test func scrollStartsOneSecondEarly() {
        #expect(CommentTiming.range(of: comment(10_000)) == 9_000..<13_000)
        #expect(CommentTiming.range(of: comment(10_000), speed: 2) == 9_500..<11_500)
    }

    /// 上下に固定するコメントは、投稿された時刻ちょうどから3秒。流れる速さには左右されない。
    @Test func fixedStartsOnTime() {
        #expect(CommentTiming.range(of: comment(10_000, ["ue"])) == 10_000..<13_000)
        #expect(CommentTiming.range(of: comment(10_000, ["shita"]), speed: 2) == 10_000..<13_000)
    }

    /// どの速さでも、画面に出るはずのコメントが候補から漏れない。
    @Test(arguments: [0.5, 1, 2]) func candidatesCoverVisibleComments(speed: Double) {
        let comments = (0..<200).map { comment($0 * 100, $0.isMultiple(of: 2) ? ["ue"] : []) }
        for now in stride(from: 0.0, through: 22_000, by: 250) {
            let found = CommentTiming.candidates(in: comments, at: now, speed: speed)
            let visible = comments.indices.filter { CommentTiming.range(of: comments[$0], speed: speed).contains(now) }
            #expect(visible.allSatisfy(found.contains))
        }
    }

    @Test func noComments() {
        #expect(CommentTiming.candidates(in: [], at: 1_000).isEmpty)
    }
}
