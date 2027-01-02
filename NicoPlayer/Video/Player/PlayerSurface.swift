import NicoKit
import SwiftUI
import UIKit

/// Quality choices for the ⚙ menu. `nil` selection = 自动 (the player picks by network).
struct PlayerQualityOptions {
    var videos: [VideoInfo.Stream] = []
    var audios: [VideoInfo.Stream] = []
    var selectedVideo: String?
    var selectedAudio: String?
    var onSelect: ((_ video: String?, _ audio: String?) -> Void)?
}

/// Video plus Bilibili-style controls, used both inline and fullscreen (the same view, so
/// switching doesn't rebuild the picture).
///
/// - single tap: show / hide the controls (they hide by themselves after 3 s of playback)
/// - double tap: 左半分で10秒戻る、右半分で10秒進む
/// - long press: 2x (or 3x, 应用设置) while held, with a "2x 倍速中" pill
/// - swipe up / down: 縦向きでは上で全画面、下で小窓。全画面では下で縦向きに戻る
/// - drag left / right: 左へなぞると速く、右へなぞると遅くなる
/// - fullscreen, drag up / down at the edges: brightness (left) / volume (right)
struct PlayerSurface: View {
    let model: PlayerModel
    let title: String
    let isFullscreen: Bool
    /// Danmaku drawn over the picture (already filtered); counts are merged duplicates.
    var danmaku: [NicoComment] = []
    var danmakuCounts: [String: Int] = [:]
    /// Translations of top / bottom danmaku (comment ID → text), drawn as an extra local line.
    var danmakuTranslations: [String: String] = [:]
    /// 場面ごとのコメントの多さ(0〜1)。空なら出さない。
    var heat: [Double] = []
    var quality = PlayerQualityOptions()
    /// 途中で止まった再生を、同じ位置から読み込み直す。
    var isReloading = false
    var onReload: (() -> Void)?
    /// 縦向きだけ: 左上の「閉じる」。操作ボタンと一緒に出る。
    var onBack: (() -> Void)?
    /// 縦向きだけ: 映像を下へ引っ張って小窓にする操作。nilなら何もしない。
    var onPull: ((GestureSurface.Pull) -> Void)?
    /// 連続再生の前後の動画。移る先がなければnil。
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    /// 全画面だけ: コメントの入力欄を開く。
    var onComment: (() -> Void)?
    let onToggleFullscreen: () -> Void

    @Environment(AppSettings.self) private var settings
    @State private var controlsVisible = true
    @State private var menuOpen = false
    @State private var adjusting: Adjustment?
    @State private var adjustStart: Double = 0
    @State private var adjustmentTask: Task<Void, Never>?
    /// ダブルタップで送った秒数(戻るときは負)。続けて送ると足していく。
    @State private var skipped: Double?
    @State private var skippedTask: Task<Void, Never>?
    @State private var hideTask: Task<Void, Never>?
    @State private var showingDanmakuSettings = false

    private enum Adjustment: Equatable {
        case brightness(Double)
        case volume(Double)
        case rate(Float)
    }

    private static let rates: [Float] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2]

    var body: some View {
        ZStack {
            Color.black
            PlayerLayerView(model: model, autoPictureInPicture: settings.autoPictureInPicture,
                            pictureInPictureDanmaku: pictureInPictureDanmaku)
                .scaleEffect(x: model.isMirrored ? -1 : 1)
            if settings.danmakuEnabled, !danmaku.isEmpty {
                DanmakuOverlay(model: model, comments: danmaku, counts: danmakuCounts,
                               translations: danmakuTranslations, settings: settings.danmaku)
            }

            GestureSurface(
                onSingleTap: { setControls(visible: !controlsVisible) },
                onDoubleTap: { isRightHalf in skip(isRightHalf ? 10 : -10) },
                onLongPress: { began in began ? model.beginBoost() : model.endBoost() },
                onPan: pan,
                onPull: pull,
                adjustsAtEdges: isFullscreen
            )

            if model.isBuffering, !model.isBoosted, model.failure == nil {
                ProgressView().tint(.white).controlSize(.large)
            }

            if controlsVisible {
                controls.transition(.opacity)
            }

            if let failure = model.failure { failurePanel(failure) }

            VStack {
                if model.isBoosted {
                    Label("\(model.boostRate.formatted())倍速再生中", systemImage: "forward.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.6), in: .capsule)
                        .padding(.top, isFullscreen ? 24 : 10)
                        .transition(.opacity)
                }
                Spacer()
            }
            .allowsHitTesting(false)

            if let skipped {
                skipHUD(skipped).allowsHitTesting(false).transition(.opacity)
            }

            if let adjusting {
                adjustmentHUD(adjusting).allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controlsVisible)
        .animation(.easeInOut(duration: 0.15), value: model.isBoosted)
        .onChange(of: model.isPlaying) { scheduleHide() }
        .onChange(of: showingDanmakuSettings) { scheduleHide() }
        .onAppear { scheduleHide() }
        .alert("PiPのコメント", isPresented: isShowingPictureInPictureFailure) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(verbatim: model.pictureInPictureFailure ?? "")
        }
        .sheet(isPresented: $showingDanmakuSettings) {
            NavigationStack {
                DanmakuSettingsForm()
                    .navigationTitle("コメント設定")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完了") { showingDanmakuSettings = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var isShowingPictureInPictureFailure: Binding<Bool> {
        Binding(get: { model.pictureInPictureFailure != nil },
                set: { if !$0 { model.pictureInPictureFailure = nil } })
    }

    private var pictureInPictureDanmaku: DanmakuContent? {
        guard settings.pictureInPictureComments, settings.danmakuEnabled else { return nil }
        return DanmakuContent(comments: danmaku, counts: danmakuCounts, translations: danmakuTranslations,
                              settings: settings.danmaku)
    }

    // MARK: Controls

    @ViewBuilder private var controls: some View {
        Group {
            if isFullscreen { fullscreenControls } else { inlineControls }
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    /// 縦向き。上段に閉じる・PiP・倍速・コメント・設定、中央に再生と10秒送り、下段に時間と全画面。
    private var inlineControls: some View {
        ZStack {
            Color.black.opacity(0.4).allowsHitTesting(false)

            // 再生できなくなったときは、ここに理由と「再読み込み」が出る。
            if model.failure == nil { inlineCenter }

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if let onBack { PlayerCloseButton(action: onBack) }
                    Spacer()
                    pictureInPictureButton
                    rateMenu
                    danmakuToggle
                    settingsMenu
                }
                .padding(.horizontal, 4)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    PlayerTime(model: model)
                    Spacer()
                    fullscreenButton
                }
                .padding(.leading, 12)
                .padding(.trailing, 4)
                PlayerSeekBar(model: model, heat: heat, onScrubStart: { hideTask?.cancel() }, onScrubEnd: scheduleHide)
            }
        }
    }

    /// 中央の、再生と10秒送り、並びの前後。
    private var inlineCenter: some View {
        HStack(spacing: isQueued ? 12 : 32) {
            if isQueued { queueButton("backward.end.fill", label: "前の動画", action: onPrevious) }
            skipButton(-10, icon: "gobackward.10", label: "10秒戻る")
            Button { model.togglePlay(); scheduleHide() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.largeTitle)
                    .frame(width: 64, height: 64)
                    .contentShape(.rect)
            }
            .accessibilityLabel(model.isPlaying ? "一時停止" : "再生")
            skipButton(10, icon: "goforward.10", label: "10秒進む")
            if isQueued { queueButton("forward.end.fill", label: "次の動画", action: onNext) }
        }
    }

    /// 再生が途中で止まったときの、理由と「再読み込み」。
    private func failurePanel(_ message: String) -> some View {
        VStack(spacing: 6) {
            Text(verbatim: message).font(.footnote).lineLimit(3).multilineTextAlignment(.center)
            if let onReload {
                Button(action: onReload) {
                    Text("再読み込み")
                        .opacity(isReloading ? 0 : 1)
                        .overlay { if isReloading { ProgressView().tint(.white) } }
                        .frame(minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.accentFill)
                .disabled(isReloading)
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(.black.opacity(0.75), in: .rect(cornerRadius: 10))
        .frame(maxWidth: 320)
    }

    private var fullscreenControls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button(action: onToggleFullscreen) { controlIcon("chevron.left") }
                    .accessibilityLabel("全画面を終了")
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer()
                pictureInPictureButton
                settingsMenu
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 4)
            .background(.linearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Button { model.togglePlay(); scheduleHide() } label: {
                    controlIcon(model.isPlaying ? "pause.fill" : "play.fill")
                }
                .accessibilityLabel(model.isPlaying ? "一時停止" : "再生")
                if isQueued {
                    queueButton("backward.end.fill", label: "前の動画", action: onPrevious)
                    queueButton("forward.end.fill", label: "次の動画", action: onNext)
                }
                PlayerProgress(model: model, heat: heat, onScrubStart: { hideTask?.cancel() }, onScrubEnd: scheduleHide)
                danmakuToggle
                if settings.showsCommentButton, let onComment { commentButton(onComment) }
                fullscreenButton
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 4)
            .background(.linearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        }
    }

    /// 映像の上のボタンの絵。押せる範囲を44×44にそろえる。
    private func controlIcon(_ name: String) -> some View {
        Image(systemName: name).font(.title3).frame(width: 44, height: 44).contentShape(.rect)
    }

    private func skipButton(_ seconds: Double, icon: String, label: LocalizedStringKey) -> some View {
        Button {
            model.seek(to: model.currentTime + seconds)
            scheduleHide()
        } label: {
            Image(systemName: icon).font(.title).frame(width: 48, height: 48).contentShape(.rect)
        }
        .accessibilityLabel(label)
    }

    private var isQueued: Bool { onPrevious != nil || onNext != nil }

    private func queueButton(_ icon: String, label: LocalizedStringKey, action: (() -> Void)?) -> some View {
        Button { action?() } label: { controlIcon(icon) }
            .disabled(action == nil)
            .opacity(action == nil ? 0.4 : 1)
            .accessibilityLabel(label)
    }

    private var danmakuToggle: some View {
        Button {
            settings.danmakuEnabled.toggle()
            scheduleHide()
        } label: {
            controlIcon(settings.danmakuEnabled ? "text.bubble.fill" : "text.bubble")
        }
        .accessibilityLabel(settings.danmakuEnabled ? "コメントを非表示" : "コメントを表示")
    }

    private func commentButton(_ action: @escaping () -> Void) -> some View {
        Button {
            setControls(visible: false)
            action()
        } label: {
            Text("コメント入力")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .overlay { Capsule().stroke(.white, lineWidth: 1) }
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
    }

    private var fullscreenButton: some View {
        Button(action: onToggleFullscreen) {
            controlIcon(isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        }
        .accessibilityLabel(isFullscreen ? "全画面を終了" : "全画面")
    }

    /// 「▶×1.0」。押すと速さを選べる。
    private var rateMenu: some View {
        Menu {
            Picker("再生速度", selection: Binding(get: { model.playbackRate }, set: { model.playbackRate = $0 })) {
                ForEach(Self.rates, id: \.self) { Text(verbatim: Self.rateText($0)).tag($0) }
            }
            // メニューが開いている間は、操作ボタンを消さない。
            .onAppear {
                menuOpen = true
                hideTask?.cancel()
            }
            .onDisappear {
                menuOpen = false
                scheduleHide()
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "play.fill").imageScale(.small)
                Text(verbatim: Self.rateText(model.playbackRate)).monospacedDigit()
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(.white, lineWidth: 1.5) }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("再生速度")
        .accessibilityValue(Text(verbatim: Self.rateText(model.playbackRate)))
    }

    private static func rateText(_ rate: Float) -> String {
        "×" + rate.formatted(.number.precision(.fractionLength(1...2)))
    }

    @ViewBuilder private var pictureInPictureButton: some View {
        if model.isPictureInPicturePossible {
            Button { model.togglePictureInPicture() } label: {
                controlIcon("pip.enter")
            }
            .accessibilityLabel("ピクチャ・イン・ピクチャ")
        }
    }

    /// ⚙: speed, quality, sound quality, loop, picture in picture, danmaku settings.
    private var settingsMenu: some View {
        Menu {
            // 縦向きでは、倍速とPiPは専用のボタンにある。
            if isFullscreen {
                Picker("再生速度", selection: Binding(get: { model.playbackRate }, set: { model.playbackRate = $0 })) {
                    ForEach(Self.rates, id: \.self) { rate in
                        Text(rate == 1 ? "標準" : "\(rate.formatted())x").tag(rate)
                    }
                }
                .pickerStyle(.menu)
            }

            if !quality.videos.isEmpty, let onSelect = quality.onSelect {
                Picker("画質", selection: Binding(get: { quality.selectedVideo ?? "" },
                                                set: { onSelect($0.isEmpty ? nil : $0, quality.selectedAudio) })) {
                    Text("自動").tag("")
                    ForEach(quality.videos, id: \.id) { stream in
                        Text(qualityLabel(stream)).tag(stream.id).selectionDisabled(!stream.isAvailable)
                    }
                }
                .pickerStyle(.menu)
            }
            if quality.audios.count > 1, let onSelect = quality.onSelect {
                Picker("音質", selection: Binding(get: { quality.selectedAudio ?? "" },
                                                set: { onSelect(quality.selectedVideo, $0.isEmpty ? nil : $0) })) {
                    Text("自動").tag("")
                    ForEach(quality.audios, id: \.id) { stream in
                        Text(audioLabel(stream)).tag(stream.id).selectionDisabled(!stream.isAvailable)
                    }
                }
                .pickerStyle(.menu)
            }

            Picker("ループ再生", selection: Binding(get: { settings.loopPlayback }, set: { settings.loopPlayback = $0 })) {
                Text("オン").tag(true)
                Text("オフ").tag(false)
            }
            .pickerStyle(.menu)
            if onComment != nil {
                Toggle("コメント入力ボタン", isOn: Binding(get: { settings.showsCommentButton },
                                                     set: { settings.showsCommentButton = $0 }))
            }
            Toggle("左右反転", isOn: Binding(get: { model.isMirrored }, set: { model.isMirrored = $0 }))
            Button("コメント設定") { showingDanmakuSettings = true }
                // Menu content appears / disappears with the open menu: keep the controls
                // (and so the menu) on screen meanwhile.
                .onAppear {
                    menuOpen = true
                    hideTask?.cancel()
                }
                .onDisappear {
                    menuOpen = false
                    scheduleHide()
                }
        } label: {
            controlIcon("gearshape.fill")
        }
        .accessibilityLabel("再生設定")
    }

    private func qualityLabel(_ stream: VideoInfo.Stream) -> String {
        let name = stream.label ?? stream.height.map { "\($0)p" } ?? stream.id
        return stream.isAvailable ? name : "\(name) 🔒"
    }

    private func audioLabel(_ stream: VideoInfo.Stream) -> String {
        let name = stream.bitRate.map { "\(Int((Double($0) / 1000).rounded())) kbps" } ?? stream.id
        return stream.isAvailable ? name : "\(name) 🔒"
    }

    private func adjustmentHUD(_ adjustment: Adjustment) -> some View {
        Group {
            switch adjustment {
            case .rate(let rate):
                Text(verbatim: Self.rateText(rate)).font(.title2.monospacedDigit().weight(.semibold))
            case .brightness(let value), .volume(let value):
                let isBrightness = if case .brightness = adjustment { true } else { false }
                VStack(spacing: 8) {
                    Image(systemName: isBrightness ? "sun.max.fill" : (value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                        .font(.title2)
                    Text("\(isBrightness ? "明るさ" : "音量") \(Int((value * 100).rounded()))%").font(.footnote.monospacedDigit())
                    ProgressView(value: value).tint(.white).frame(width: 110)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.black.opacity(0.65), in: .rect(cornerRadius: 12))
    }

    /// 送った側の半分の中央に、秒数を出す。
    private func skipHUD(_ seconds: Double) -> some View {
        HStack(spacing: 0) {
            if seconds > 0 { Color.clear }
            VStack(spacing: 4) {
                Image(systemName: seconds > 0 ? "forward.fill" : "backward.fill").font(.title2)
                Text("\(seconds > 0 ? "+" : "-")\(Int(abs(seconds).rounded())) 秒")
                    .font(.footnote.monospacedDigit().weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(.black.opacity(0.65), in: .rect(cornerRadius: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if seconds < 0 { Color.clear }
        }
    }

    // MARK: Behaviour

    private func skip(_ seconds: Double) {
        model.seek(to: model.currentTime + seconds)
        // 同じ向きに続けたときは合計を、向きを変えたときは新しい秒数を出す。
        let previous = skipped ?? 0
        skipped = previous * seconds > 0 ? previous + seconds : seconds
        skippedTask?.cancel()
        skippedTask = Task {
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { skipped = nil }
        }
        scheduleHide()
    }

    private func setControls(visible: Bool) {
        menuOpen = false
        controlsVisible = visible
        if visible { scheduleHide() }
    }

    /// Hide the controls after 3 s while playing; keep them while paused, scrubbing, or while
    /// the ⚙ menu or danmaku settings are open.
    private func scheduleHide() {
        hideTask?.cancel()
        guard controlsVisible, model.isPlaying, !menuOpen, !showingDanmakuSettings else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, model.isPlaying, !model.isScrubbing, !menuOpen, !showingDanmakuSettings
            else { return }
            controlsVisible = false
        }
    }

    private func pull(_ update: GestureSurface.Pull) {
        // なぞっている間は、操作ボタンを隠す。
        if controlsVisible { setControls(visible: false) }
        // 切り替わる向き(縦向きでは上、全画面では下)を+にした距離と速さ。
        let sign: CGFloat = isFullscreen ? 1 : -1
        let distance = update.translation.height * sign
        let speed = update.velocity.height * sign
        if update.phase == .ended, distance > 60 || (distance > 15 && speed > 600) {
            onToggleFullscreen()
        } else if !isFullscreen {
            onPull?(update)
        }
    }

    private func pan(_ update: GestureSurface.PanUpdate) {
        guard let progress = update.progress else {
            adjustmentTask?.cancel()
            adjustmentTask = Task {
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled else { return }
                adjusting = nil
            }
            return
        }
        adjustmentTask?.cancel()
        switch update.kind {
        case .rate:
            // 40pt動かすと、倍速メニューの1段ぶん変える。1回のなぞりで変わるのは1段だけで、
            // 続けて変えるには指を離してからもう一度なぞる。指を離しても、その速さのまま。
            if update.began { adjustStart = Double(model.playbackRate) }
            let start = Self.rates.firstIndex { $0 >= Float(adjustStart) } ?? Self.rates.count - 1
            let step = min(max(Int(progress / 40), -1), 1)
            let index = min(max(start + step, 0), Self.rates.count - 1)
            let rate = Self.rates[index]
            if model.playbackRate != rate {
                model.playbackRate = rate
                UISelectionFeedbackGenerator().selectionChanged()
            }
            adjusting = .rate(rate)
        case .brightness:
            guard isFullscreen else { return }
            if update.began { adjustStart = ScreenBrightness.value }
            let value = min(max(adjustStart + progress * 1.2, 0), 1)
            ScreenBrightness.value = value
            adjusting = .brightness(value)
        case .volume:
            guard isFullscreen else { return }
            if update.began { adjustStart = SystemVolume.shared.value }
            let value = min(max(adjustStart + progress * 1.2, 0), 1)
            if !SystemVolume.shared.set(value) {
                // Fallback: the app's own volume, if the system slider is unavailable.
                model.player.volume = Float(value)
            }
            adjusting = .volume(value)
        }
    }
}

/// Time, progress bar and length. Its own view so the time ticking (several times a second)
/// only redraws this, not the rest of the controls; redrawing the ⚙ menu made it flicker.
private struct PlayerProgress: View {
    let model: PlayerModel
    let heat: [Double]
    let onScrubStart: () -> Void
    let onScrubEnd: () -> Void
    @State private var scrubValue: Double = 0

    var body: some View {
        HStack(spacing: 10) {
            Text(PlayerModel.format(model.isScrubbing ? scrubValue : model.currentTime))
                .font(.footnote.monospacedDigit())

            Slider(
                value: Binding(
                    get: { model.isScrubbing ? scrubValue : model.currentTime },
                    set: { scrubValue = $0 }
                ),
                in: 0...max(model.duration, 1)
            ) { editing in
                if editing {
                    scrubValue = model.currentTime
                    model.isScrubbing = true
                    onScrubStart()
                } else {
                    model.seek(to: scrubValue)
                    model.isScrubbing = false
                    onScrubEnd()
                }
            }
            // 山の底を、つまみの通る線に合わせる。
            .background { HeatGraph(levels: heat).frame(height: 18).offset(y: -10) }

            Text(PlayerModel.format(model.duration))
                .font(.footnote.monospacedDigit())
        }
    }
}

/// 「0:12 / 4:13」。時間が進むたびに描き直すのは、この部品だけにする。
private struct PlayerTime: View {
    let model: PlayerModel

    var body: some View {
        Text(verbatim: "\(PlayerModel.format(model.currentTime)) / \(PlayerModel.format(model.duration))")
            .font(.footnote.monospacedDigit())
    }
}

/// 映像の下端に、画面の幅いっぱいに置くシークバー。
/// 線は細いが、上に透明な余白を足して触りやすくする。
private struct PlayerSeekBar: View {
    let model: PlayerModel
    let heat: [Double]
    let onScrubStart: () -> Void
    let onScrubEnd: () -> Void
    /// ドラッグ中の位置(0〜1)。離すまで再生位置は変えない。
    @State private var dragged: Double?

    private var played: Double {
        dragged ?? (model.duration > 0 ? min(max(model.currentTime / model.duration, 0), 1) : 0)
    }

    /// 今の位置から続けて読み込めているところまでの割合。
    private var buffered: Double {
        guard model.duration > 0, let ranges = model.player.currentItem?.loadedTimeRanges else { return 0 }
        let current = ranges.map(\.timeRangeValue).first {
            $0.start.seconds <= model.currentTime + 0.5 && $0.end.seconds >= model.currentTime
        }
        return min(max((current?.end.seconds ?? 0) / model.duration, 0), 1)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .bottomLeading) {
                Color.clear
                HeatGraph(levels: heat).frame(height: 24).offset(y: -4)
                Rectangle().fill(.white.opacity(0.3)).frame(height: 4)
                Rectangle().fill(.white.opacity(0.6)).frame(width: width * buffered, height: 4)
                Rectangle().fill(Theme.seekBar).frame(width: width * played, height: 4)
                Circle().fill(Theme.seekBar)
                    .frame(width: 16, height: 16)
                    // 丸(16)の中心を、線(4)の中心に合わせる。下の6は映像の外にはみ出す。
                    .offset(x: min(max(width * played - 8, 0), max(width - 16, 0)), y: 6)
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragged == nil {
                            model.isScrubbing = true
                            onScrubStart()
                        }
                        dragged = min(max(value.location.x / max(width, 1), 0), 1)
                    }
                    .onEnded { _ in
                        if let dragged { model.seek(to: dragged * model.duration) }
                        dragged = nil
                        model.isScrubbing = false
                        onScrubEnd()
                    }
            )
        }
        .frame(height: 28)
        .overlay(alignment: .top) {
            if let dragged {
                Text(verbatim: PlayerModel.format(dragged * model.duration))
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.7), in: .rect(cornerRadius: 6))
                    .offset(y: -48)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("再生位置")
        .accessibilityValue(Text(verbatim: PlayerModel.format(model.currentTime)))
        .accessibilityAdjustableAction { direction in
            model.seek(to: model.currentTime + (direction == .increment ? 10 : -10))
        }
    }
}

/// 映像の左上に置く、下向きの「閉じる」ボタン。
struct PlayerCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.down")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("戻る")
    }
}
