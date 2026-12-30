import Foundation

/// 動画の一覧で使う、件数と再生時間の書き方。
enum VideoCard {
    /// 12345 → "1.2万", like Chinese video sites.
    static func compact(_ count: Int) -> String {
        if Localization.language == .english {
            if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
            if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000) }
            return String(count)
        }
        if count >= 100_000_000 {
            return String(format: Localization.language == .japanese ? "%.1f億" : "%.1f亿", Double(count) / 100_000_000)
        }
        if count >= 10_000 { return String(format: "%.1f万", Double(count) / 10_000) }
        return String(count)
    }

    static func duration(_ seconds: Int) -> String {
        let format: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(seconds).formatted(.time(pattern: format))
    }
}
