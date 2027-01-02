import Foundation

/// 動画のどの場面にコメントが多いか。シークバーの上のグラフに使う。
public enum CommentHeat {
    /// これより少ないと、盛り上がりとは言えないので出さない。
    static let minimumComments = 20

    /// 動画を等しい長さに区切り、区間ごとのコメントの多さを0〜1で返す。コメントが少なければ空。
    public static func levels(_ comments: [NicoComment], duration: Int) -> [Double] {
        guard duration > 0, comments.count >= minimumComments else { return [] }
        // 短い動画で区切りすぎると、ただのぎざぎざになるので、1区間は2秒以上にする。
        let count = min(max(duration / 2, 2), 100)
        let length = Double(duration) * 1000 / Double(count)
        var counts = [Double](repeating: 0, count: count)
        for comment in comments where comment.vposMs >= 0 {
            counts[min(Int(Double(comment.vposMs) / length), count - 1)] += 1
        }
        // 隣の区間と混ぜて、山の形をなめらかにする。
        let smoothed = counts.indices.map { index in
            (counts[max(index - 1, 0)] + counts[index] * 2 + counts[min(index + 1, count - 1)]) / 4
        }
        guard let highest = smoothed.max(), highest > 0 else { return [] }
        // 1か所だけ飛び抜けていても、ほかの山が見えるように、平方根で差を縮める。
        return smoothed.map { ($0 / highest).squareRoot() }
    }
}
