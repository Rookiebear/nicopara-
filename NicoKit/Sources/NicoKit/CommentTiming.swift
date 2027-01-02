/// コメントを画面に出す時刻の決まり。単位はすべてミリ秒で、動画の再生位置で数える。
///
/// 流れるコメントは、公式のプレイヤーと同じく、投稿された時刻の1秒前に右端から出始める。
/// 投稿された時刻ちょうどに出し始めると、場面より遅れて見える。
public enum CommentTiming {
    /// 流れるコメントが、画面の右端から左端へ抜けるまで。
    public static let scrollMs = 4000.0
    /// 流れるコメントが、投稿された時刻よりどれだけ前に出始めるか。
    public static let leadMs = 1000.0
    /// 上下に固定するコメントが出ている長さ。
    public static let fixedMs = 3000.0

    /// 画面に出ている間。`speed` は流れる速さの倍率で、上下に固定するコメントには効かない。
    /// 速さを変えても、投稿された時刻にいる位置は変わらない。
    public static func range(of comment: NicoComment, speed: Double = 1) -> Range<Double> {
        let time = Double(comment.vposMs)
        guard comment.position == .scroll else { return time..<(time + fixedMs) }
        let speed = max(speed, 0.1)
        return (time - leadMs / speed)..<(time + (scrollMs - leadMs) / speed)
    }

    /// `now` に画面へ出ている可能性があるコメントの番号。`comments` は時刻の順に並んでいること。
    public static func candidates(in comments: [NicoComment], at now: Double, speed: Double = 1) -> Range<Int> {
        let speed = max(speed, 0.1)
        let start = firstIndex(in: comments, from: now - max(fixedMs, (scrollMs - leadMs) / speed))
        let end = firstIndex(in: comments, from: now + leadMs / speed + 1)
        return start..<max(start, end)
    }

    /// 時刻が `time` 以降の、最初のコメントの番号。
    private static func firstIndex(in comments: [NicoComment], from time: Double) -> Int {
        var low = 0, high = comments.count
        while low < high {
            let middle = (low + high) / 2
            if Double(comments[middle].vposMs) < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
