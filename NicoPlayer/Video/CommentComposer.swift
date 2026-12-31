import NicoKit
import SwiftUI

/// コメントの入力欄。動画ページの下端と、全画面の下端で使う。
/// 文字を打っている間は、色、位置、大きさの選択肢を上に出す。
struct CommentComposer: View {
    let page: VideoPageModel
    /// 縦向きだけ: 右端の件数を押したとき。
    var onShowComments: (() -> Void)?
    /// 全画面だけ: 投稿できたときと、閉じるとき。
    var onFinish: (() -> Void)?

    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @FocusState private var isFocused: Bool

    private var isFullscreen: Bool { onFinish != nil }

    var body: some View {
        VStack(spacing: 0) {
            Theme.separator.frame(height: 1)
            if isFocused || isFullscreen { decorations }
            if let error = page.postError {
                Text(verbatim: error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            }
            HStack(spacing: 8) {
                field
                if isFocused || isFullscreen || !page.draft.body.isEmpty {
                    sendButton
                } else if let onShowComments {
                    countButton(onShowComments)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .background(Theme.background)
        .onAppear { if isFullscreen { isFocused = true } }
    }

    // MARK: 入力欄

    /// コメントできない理由。できるならnil。
    private var blockedReason: String? {
        guard account.isLoggedIn else { return "ログインするとコメントできます" }
        guard let info = page.info else { return nil }
        return info.postTarget == nil || info.commentSource == nil ? "この動画にはコメントできません" : nil
    }

    private var isEnabled: Bool {
        blockedReason == nil && page.info != nil && page.player != nil && !page.isPosting
    }

    private var field: some View {
        @Bindable var page = page
        return HStack(spacing: 8) {
            TextField(blockedReason ?? "コメント入力", text: $page.draft.body)
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .focused($isFocused)
                .submitLabel(.send)
                .onSubmit(send)
                .disabled(!isEnabled)
            if page.draft.length > CommentDraft.maxLength - 15 {
                Text(verbatim: "\(page.draft.length)/\(CommentDraft.maxLength)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(page.draft.length > CommentDraft.maxLength ? Color.red : Theme.secondaryText)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 36)
        .background(Theme.chip, in: .capsule)
        .frame(minHeight: 44)
    }

    private var sendButton: some View {
        Button(action: send) {
            Group {
                if page.isPosting {
                    ProgressView()
                } else {
                    Image(systemName: "paperplane.fill").font(.subheadline).foregroundStyle(.white)
                }
            }
            .frame(width: 36, height: 36)
            .background(canSend ? settings.accentFill : Theme.chip, in: .circle)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel("コメントを投稿")
    }

    private func countButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "text.bubble").font(.body)
                if let info = page.info {
                    Text(verbatim: VideoCard.compact(info.counts.comment)).font(.footnote.monospacedDigit()).lineLimit(1)
                }
            }
            .foregroundStyle(Theme.text)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("コメント一覧を開く")
    }

    private var canSend: Bool { isEnabled && page.draft.isPostable }

    /// 押したときの再生位置に投稿する。送っている間は、もう一度押しても送らない。
    private func send() {
        guard canSend else { return }
        isFocused = false
        Task {
            if await page.postComment(account.client) { onFinish?() }
        }
    }

    // MARK: 飾り

    /// 縦向きは2段、縦の余裕がない全画面は1段に並べる。
    private var decorations: some View {
        let layout = isFullscreen
            ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 4))
        return layout {
            HStack(spacing: 0) {
                colors
                Button {
                    isFocused = false
                    onFinish?()
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("入力を閉じる")
            }
            HStack(spacing: 12) {
                positions
                sizes
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var colors: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(CommentDraft.colors, id: \.self) { color in
                    Button { page.draft.color = color } label: { swatch(color) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Self.colorNames[color] ?? color)
                        .accessibilityAddTraits(page.draft.color == color ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func swatch(_ color: String) -> some View {
        let value = CommentDraft.rgb(color)
        let fill = Color(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
        return Circle()
            .fill(fill)
            .overlay { Circle().stroke(Theme.separator, lineWidth: 1) }
            .frame(width: 24, height: 24)
            .padding(4)
            .overlay {
                if page.draft.color == color { Circle().stroke(settings.accentColor, lineWidth: 2) }
            }
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }

    private var positions: some View {
        @Bindable var page = page
        return Picker("位置", selection: $page.draft.position) {
            Text("上").tag(NicoComment.Position.top)
            Text("流れる").tag(NicoComment.Position.scroll)
            Text("下").tag(NicoComment.Position.bottom)
        }
        .pickerStyle(.segmented)
    }

    private var sizes: some View {
        @Bindable var page = page
        return Picker("大きさ", selection: $page.draft.size) {
            Text("大").tag(NicoComment.Size.big)
            Text("中").tag(NicoComment.Size.medium)
            Text("小").tag(NicoComment.Size.small)
        }
        .pickerStyle(.segmented)
    }

    private static let colorNames: [String: String] = [
        "white": "白", "red": "赤", "pink": "ピンク", "orange": "オレンジ", "yellow": "黄",
        "green": "緑", "cyan": "水色", "blue": "青", "purple": "紫", "black": "黒",
    ]
}
