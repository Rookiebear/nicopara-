import SwiftUI

/// 同じ日のものをまとめた区切り。フォロー新着と視聴履歴で共通。
struct DayGroup<Item>: Identifiable {
    let date: Date
    var items: [Item]
    var id: Date { date }

    /// 新しい順に並んだ一覧を日ごとに分ける。日時のないものは直前の日に入れる。
    /// 最初から日時がなければ `.distantPast` の区切りに入れる。
    static func split(_ items: [Item], by date: (Item) -> Date?) -> [DayGroup] {
        let calendar = Calendar.current
        var result: [DayGroup] = []
        for item in items {
            let day = date(item).map(calendar.startOfDay(for:)) ?? result.last?.date ?? .distantPast
            if let index = result.firstIndex(where: { $0.date == day }) {
                result[index].items.append(item)
            } else {
                result.append(DayGroup(date: day, items: [item]))
            }
        }
        return result
    }
}

/// 「今日」「昨日」「12月31日 木」のような日付の見出し。
struct DayHeader: View {
    let date: Date

    var body: some View {
        Group {
            if Calendar.current.isDateInToday(date) {
                Text("今日")
            } else if Calendar.current.isDateInYesterday(date) {
                Text("昨日")
            } else if date == .distantPast {
                Text("以前")
            } else {
                Text(date, format: .dateTime.month().day().weekday())
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .padding(.horizontal, 16)
        .background(Theme.surface)
        .accessibilityAddTraits(.isHeader)
    }
}
