import SwiftUI
import UIKit

/// 画面全体で使う色と寸法。ダークの値は公式アプリの画面から測った近似値で、
/// ライトはiOS標準の色を使う。
enum Theme {
    /// 画面の背景。
    static let background = adaptive(dark: 0x181818, light: .systemBackground)
    /// 背景より一段上の面(検索欄、件数の行、カード)。
    static let surface = adaptive(dark: 0x242424, light: .secondarySystemBackground)
    /// 選んでいないチップ。
    static let chip = adaptive(dark: 0x2C2C2C, light: .secondarySystemFill)
    /// 行の間の区切り線と、区画の間の帯。
    static let separator = adaptive(dark: 0x343438, light: .separator)
    static let text = adaptive(dark: 0xDCDCDC, light: .label)
    /// 日付や件数など、補助の文字。
    static let secondaryText = adaptive(dark: 0x999999, light: rgb(0x666666))
    /// 塗りに使うアクセント色。上に白い文字を置く。
    static let accentFill = Color(uiColor: rgb(0x2864C4))
    /// 文字とアイコンに使うアクセント色。塗りの色のままでは、暗い背景で読みにくい。
    static let accent = adaptive(dark: 0x4AA8FF, light: rgb(0x2864C4))
    /// 「1時間前」などの新しさ。
    static let fresh = adaptive(dark: 0xD7594D, light: rgb(0xC0392B))
    /// 「有料」の印。上に黒い文字を置く。
    static let paid = Color(uiColor: rgb(0xF8E464))
    static let seekBar = Color(uiColor: rgb(0x387CF4))
    static let badge = Color(uiColor: rgb(0x383838))

    /// ランキングの順位の色(1から数える)。
    static func rank(_ rank: Int) -> Color {
        switch rank {
        case 1: adaptive(dark: 0xD8B854, light: rgb(0x8A6D1B))
        case 2: adaptive(dark: 0x7898B4, light: rgb(0x4F6F8C))
        case 3: adaptive(dark: 0xC08A60, light: rgb(0x8C5A32))
        default: secondaryText
        }
    }

    private static func adaptive(dark: UInt32, light: UIColor) -> Color {
        let darkColor = rgb(dark)
        return Color(uiColor: UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark ? darkColor : light
        })
    }

    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1
        )
    }
}

/// 丸い切り替えボタン。見た目の高さは32で、押せる範囲は44を確保する。
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(AppSettings.self) private var settings

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.white : Theme.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 32)
                .background(isSelected ? settings.accentFill : Theme.chip, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 下線で現在地を示す、横に並んだタブの1つ。
struct UnderlineTab: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(AppSettings.self) private var settings

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(isSelected ? Theme.text : Theme.secondaryText)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    Capsule().fill(isSelected ? settings.accentFill : .clear).frame(height: 4)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
