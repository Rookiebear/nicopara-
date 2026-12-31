import NicoKit
import SwiftUI

/// 应用设置.
struct AppSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(TranslationStore.self) private var translator
    @State private var cleared = false
    @State private var notificationsDenied = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("外観") {
                AccentPicker()
            }

            Section("コメント") {
                NavigationLink("コメント設定") {
                    DanmakuSettingsForm()
                        .navigationTitle("コメント設定")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }

            Section("再生") {
                Toggle("動画を開いたら自動再生", isOn: $settings.autoplay)
                Toggle("次の動画を自動再生", isOn: $settings.autoplayNext)
                Toggle("ループ再生", isOn: $settings.loopPlayback)
                Toggle("ホームに戻るとピクチャ・イン・ピクチャ", isOn: $settings.autoPictureInPicture)
                Toggle("PiPにコメントを表示", isOn: $settings.pictureInPictureComments)
                if settings.pictureInPictureComments {
                    Text("このPiPの小窓には、再生・停止ボタンが出ません。止めるときはアプリに戻ってください。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Toggle("動画ページを閉じても小さく再生", isOn: $settings.miniPlayer)
                Toggle("モバイル通信では低画質にする", isOn: $settings.savesCellularData)
                Picker("長押し倍速", selection: $settings.boostRate) {
                    Text(verbatim: "2x").tag(2.0)
                    Text(verbatim: "3x").tag(3.0)
                }
                Picker("デフォルト画質", selection: $settings.defaultVideoQuality) {
                    Text("自動").tag("auto")
                    ForEach(["1080", "720", "480", "360", "144"], id: \.self) { Text(verbatim: "\($0)p").tag($0) }
                }
                Picker("デフォルト音質", selection: $settings.defaultAudioQuality) {
                    Text("自動").tag("auto")
                    Text("最高").tag("high")
                    Text("最低").tag("low")
                }
            }

            Section {
                Toggle("フォロー新着を通知（試験中）", isOn: Binding(
                    get: { settings.followNotifications }, set: { setNotifications($0) }
                ))
            } header: {
                Text("フォロー新着")
            } footer: {
                if notificationsDenied {
                    Text("通知が許可されていません。iPhoneの「設定」で許可してください。")
                } else {
                    Text("いつ確認するかはiOSが決めるため、数時間遅れたり、届かなかったりします。確実なのは、アプリを開いたときの未読の数です。")
                }
            }

            Section("翻訳") {
                Toggle("翻訳を表示", isOn: $settings.translationEnabled)
                Picker("翻訳先", selection: $settings.translationTarget) {
                    ForEach(AppSettings.targets, id: \.code) { Text(verbatim: $0.name).tag($0.code) }
                }
            }

            Section {
                Button(cleared ? "削除しました" : "キャッシュを削除") {
                    translator.clear()
                    URLCache.shared.removeAllCachedResponses()
                    cleared = true
                }
                .disabled(cleared)
                LabeledContent("バージョン") { Text(verbatim: Self.version) }
            }
        }
        .navigationTitle("アプリ設定")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// オンにするときに、通知の許可を求める。断られたらオフのままにする。
    private func setNotifications(_ enabled: Bool) {
        guard enabled else {
            settings.followNotifications = false
            FollowNotifier.cancel()
            return
        }
        Task {
            let allowed = await FollowNotifier.requestPermission()
            notificationsDenied = !allowed
            settings.followNotifications = allowed
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

/// 强调色: preset swatches plus a free colour picker.
private struct AccentPicker: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("アクセントカラー")
            HStack(spacing: 10) {
                ForEach(AppSettings.accentPresets, id: \.self) { hex in
                    Button {
                        settings.accentHex = hex
                    } label: {
                        Circle()
                            .fill(Color(hex: hex) ?? .blue)
                            .frame(width: 26, height: 26)
                            .overlay {
                                if settings.accentHex.uppercased() == hex.uppercased() {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker("", selection: Binding(
                    get: { settings.accentColor },
                    set: { settings.accentHex = $0.hexString }
                ), supportsOpacity: false)
                .labelsHidden()
            }
        }
        .padding(.vertical, 4)
    }
}

/// 弹幕设置, shared by 应用设置 and the player's ⚙ menu (one set of settings).
struct DanmakuSettingsForm: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("表示") {
                Toggle("コメントを表示", isOn: $settings.danmakuEnabled)
                percentSlider("不透明度", value: $settings.danmakuOpacity, in: 0.2...1, step: 0.05)
                percentSlider("文字サイズ", value: $settings.danmakuScale, in: 0.5...2, step: 0.05)
                percentSlider("表示範囲", value: $settings.danmakuArea, in: 0.25...1, step: 0.25)
                percentSlider("速度", value: $settings.danmakuSpeed, in: 0.5...2, step: 0.05)
                Picker("同時表示数", selection: $settings.danmakuMaxOnScreen) {
                    Text(verbatim: "20").tag(20)
                    Text(verbatim: "40").tag(40)
                    Text(verbatim: "80").tag(80)
                    Text("無制限").tag(500)
                }
                Picker("縁取り", selection: $settings.danmakuStroke) {
                    Text("影").tag(DanmakuSettings.Stroke.shadow)
                    Text("縁取り").tag(DanmakuSettings.Stroke.outline)
                    Text("なし").tag(DanmakuSettings.Stroke.none)
                }
            }

            Section("非表示") {
                Toggle("固定コメント（上・下）", isOn: $settings.hideFixed)
                Toggle("流れるコメント", isOn: $settings.hideScrolling)
                Toggle("かんたんコメント", isOn: $settings.hideEasy)
                Toggle("投稿者コメント", isOn: $settings.hideOwner)
                Toggle("重複コメントをまとめる", isOn: $settings.mergeDuplicates)
                if settings.mergeDuplicates {
                    Toggle("回数 ×N を表示", isOn: $settings.countDuplicates)
                }
                Picker("共有NGレベル", selection: $settings.ngLevel) {
                    Text("なし").tag(NGLevel.none)
                    Text("弱").tag(NGLevel.weak)
                    Text("中").tag(NGLevel.medium)
                    Text("強").tag(NGLevel.strong)
                }
                NavigationLink {
                    NGWordsView()
                } label: {
                    LabeledContent("NGワード") { Text(verbatim: "\(settings.ngWords.count)") }
                }
                NavigationLink {
                    NGUsersView()
                } label: {
                    LabeledContent("NGユーザー") { Text(verbatim: "\(settings.ngUsers.count)") }
                }
                Toggle("アカウントのNG設定を使う", isOn: $settings.syncAccountNG)
            }
        }
    }

    private func percentSlider(_ title: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>,
                               step: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "\(Int((value.wrappedValue * 100).rounded()))%")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
    }
}

/// 端末内でNGにしたユーザーの一覧と解除。追加はコメント一覧の長押しから行う。
private struct NGUsersView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        List {
            Section {
                if settings.ngUsers.isEmpty {
                    Text("NGにしたユーザーはいません").foregroundStyle(.secondary)
                }
                ForEach(settings.ngUsers) { user in
                    HStack {
                        Text(verbatim: "「\(user.sample)」").lineLimit(2)
                        Spacer()
                        Button("解除") { settings.ngUsers.removeAll { $0.id == user.id } }
                            .buttonStyle(.borderless)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            } footer: {
                Text("コメントの一覧で行を長押しすると追加できます。名前は公開されていないため、追加したときのコメントを表示しています。この端末だけに保存します。")
            }
        }
        .navigationTitle("NGユーザー")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 端末内のNGワードの追加、一覧、削除。
private struct NGWordsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var draft = ""
    @FocusState private var isEditing: Bool

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isDuplicate: Bool { settings.hasNGWord(draft) }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("NGワードを入力", text: $draft)
                        .focused($isEditing)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit(add)
                    Button("追加", action: add).disabled(trimmed.isEmpty || isDuplicate)
                }
                .frame(minHeight: 44)
                if !trimmed.isEmpty, isDuplicate {
                    Text("すでに追加されています").font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("この言葉を含むコメントを、映像の上と一覧の両方で隠します。大文字と小文字、全角と半角は区別しません。この端末だけに保存します。")
            }

            if !settings.ngWords.isEmpty {
                Section {
                    ForEach(settings.ngWords, id: \.self) { word in
                        HStack {
                            Text(verbatim: word)
                            Spacer()
                            Button { remove(word) } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                                    .frame(width: 44, height: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text(verbatim: "「\(word)」を削除"))
                        }
                        .swipeActions { Button("削除", role: .destructive) { remove(word) } }
                    }
                }
            }
        }
        .navigationTitle("NGワード")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        guard !trimmed.isEmpty, !isDuplicate else { return }
        settings.addNGWord(trimmed)
        draft = ""
        isEditing = true
    }

    private func remove(_ word: String) { settings.ngWords.removeAll { $0 == word } }
}
