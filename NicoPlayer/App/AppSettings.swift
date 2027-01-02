import Foundation
import NicoKit
import Observation
import SwiftUI

/// 应用设置, saved in UserDefaults. Each property writes itself back on change.
@MainActor @Observable
final class AppSettings {
    private let defaults = UserDefaults.standard

    // MARK: 弹幕 · 显示
    var danmakuEnabled: Bool { didSet { save(danmakuEnabled, "danmakuEnabled") } }
    var danmakuOpacity: Double { didSet { save(danmakuOpacity, "danmakuOpacity") } }
    /// Font size, 0.5–2.0.
    var danmakuScale: Double { didSet { save(danmakuScale, "danmakuScale") } }
    /// Fraction of the picture height danmaku may use: 0.25 / 0.5 / 0.75 / 1.
    var danmakuArea: Double { didSet { save(danmakuArea, "danmakuArea") } }
    /// Scroll speed, 0.5–2.0 (1 = the site's 4 seconds across).
    var danmakuSpeed: Double { didSet { save(danmakuSpeed, "danmakuSpeed") } }
    var danmakuMaxOnScreen: Int { didSet { save(danmakuMaxOnScreen, "danmakuMaxOnScreen") } }
    var danmakuStroke: DanmakuSettings.Stroke { didSet { save(danmakuStroke.rawValue, "danmakuStroke") } }

    /// 全画面の右下に「コメント入力」を出す。
    var showsCommentButton: Bool { didSet { save(showsCommentButton, "showsCommentButton") } }

    /// シークバーの上に、コメントの多い場面のグラフを出す。
    var showsHeatGraph: Bool { didSet { save(showsHeatGraph, "showsHeatGraph") } }

    // MARK: 弹幕 · 屏蔽
    var hideFixed: Bool { didSet { save(hideFixed, "hideFixed") } }
    var hideScrolling: Bool { didSet { save(hideScrolling, "hideScrolling") } }
    var hideEasy: Bool { didSet { save(hideEasy, "hideEasy") } }
    var hideOwner: Bool { didSet { save(hideOwner, "hideOwner") } }
    var mergeDuplicates: Bool { didSet { save(mergeDuplicates, "mergeDuplicates") } }
    var countDuplicates: Bool { didSet { save(countDuplicates, "countDuplicates") } }
    var ngLevel: NGLevel { didSet { save(ngLevel.rawValue, "ngLevel") } }
    /// 端末内のNGワード。追加した順。
    var ngWords: [String] { didSet { save(ngWords, "ngWords") } }
    /// 端末内でNGにしたユーザー。追加した順。アカウントのNG設定とは別に持つ。
    var ngUsers: [NGUser] { didSet { save((try? JSONEncoder().encode(ngUsers)) ?? Data(), "ngUsers") } }
    var syncAccountNG: Bool { didSet { save(syncAccountNG, "syncAccountNG") } }

    // MARK: 播放
    var autoplay: Bool { didSet { save(autoplay, "autoplay") } }
    var boostRate: Double { didSet { save(boostRate, "boostRate") } }
    var loopPlayback: Bool { didSet { save(loopPlayback, "loopPlayback") } }
    var autoplayNext: Bool { didSet { save(autoplayNext, "autoplayNext") } }
    var autoPictureInPicture: Bool { didSet { save(autoPictureInPicture, "autoPictureInPicture") } }
    /// PiPの小窓にもコメントを流す。
    var pictureInPictureComments: Bool { didSet { save(pictureInPictureComments, "pictureInPictureComments") } }
    /// "auto", or a height like "720".
    var defaultVideoQuality: String { didSet { save(defaultVideoQuality, "defaultVideoQuality") } }
    /// モバイル通信のときだけ、いちばん低い画質で始める。
    var savesCellularData: Bool { didSet { save(savesCellularData, "savesCellularData") } }
    /// フォロー新着を端末内の通知で知らせる。
    var followNotifications: Bool { didSet { save(followNotifications, "followNotifications") } }
    /// 動画ページを閉じても、小さいプレイヤーで再生を続ける。
    var miniPlayer: Bool { didSet { save(miniPlayer, "miniPlayer") } }
    /// "auto", "high" or "low".
    var defaultAudioQuality: String { didSet { save(defaultAudioQuality, "defaultAudioQuality") } }

    // MARK: 翻译
    var translationEnabled: Bool { didSet { save(translationEnabled, "translationEnabled") } }
    var translationTarget: String { didSet { save(translationTarget, "translationTarget") } }

    // MARK: 外观
    /// "#RRGGBB".
    var accentHex: String { didSet { save(accentHex, "accentHex") } }
    /// Languages offered for translation (Google codes).
    static let targets: [(code: String, name: String)] = [
        ("ja", "日本語"), ("en", "英語"), ("zh-CN", "中国語(簡体字)"), ("zh-TW", "中国語(繁体字)"), ("ko", "韓国語"),
    ]

    static let defaultAccentHex = "#2864C4"
    static let accentPresets: [String] = [defaultAccentHex, "#FB7299", "#FF9500", "#34C759", "#AF52DE", "#FF3B30", "#5AC8FA", "#8E8E93"]

    init() {
        defaults.register(defaults: [
            "danmakuEnabled": true, "danmakuOpacity": 0.92, "danmakuScale": 1.0, "danmakuArea": 1.0,
            "danmakuSpeed": 1.0, "danmakuMaxOnScreen": 80, "danmakuStroke": "shadow",
            "showsCommentButton": true, "showsHeatGraph": true,
            "hideFixed": false, "hideScrolling": false, "hideEasy": false, "hideOwner": false,
            "mergeDuplicates": false, "countDuplicates": true, "ngLevel": "medium", "syncAccountNG": true,
            "autoplay": true, "boostRate": 2.0, "loopPlayback": false, "autoplayNext": false, "autoPictureInPicture": true,
            "pictureInPictureComments": false,
            "savesCellularData": false, "miniPlayer": true, "followNotifications": false,
            "defaultVideoQuality": "auto", "defaultAudioQuality": "auto",
            "translationEnabled": false, "translationTarget": "ja",
            "accentHex": Self.defaultAccentHex,
        ])
        danmakuEnabled = defaults.bool(forKey: "danmakuEnabled")
        danmakuOpacity = defaults.double(forKey: "danmakuOpacity")
        danmakuScale = defaults.double(forKey: "danmakuScale")
        danmakuArea = defaults.double(forKey: "danmakuArea")
        danmakuSpeed = defaults.double(forKey: "danmakuSpeed")
        danmakuMaxOnScreen = defaults.integer(forKey: "danmakuMaxOnScreen")
        danmakuStroke = DanmakuSettings.Stroke(rawValue: defaults.string(forKey: "danmakuStroke") ?? "") ?? .shadow
        showsCommentButton = defaults.bool(forKey: "showsCommentButton")
        showsHeatGraph = defaults.bool(forKey: "showsHeatGraph")
        hideFixed = defaults.bool(forKey: "hideFixed")
        hideScrolling = defaults.bool(forKey: "hideScrolling")
        hideEasy = defaults.bool(forKey: "hideEasy")
        hideOwner = defaults.bool(forKey: "hideOwner")
        mergeDuplicates = defaults.bool(forKey: "mergeDuplicates")
        countDuplicates = defaults.bool(forKey: "countDuplicates")
        ngLevel = NGLevel(rawValue: defaults.string(forKey: "ngLevel") ?? "") ?? .medium
        ngWords = defaults.stringArray(forKey: "ngWords") ?? []
        ngUsers = defaults.data(forKey: "ngUsers").flatMap { try? JSONDecoder().decode([NGUser].self, from: $0) } ?? []
        syncAccountNG = defaults.bool(forKey: "syncAccountNG")
        autoplay = defaults.bool(forKey: "autoplay")
        boostRate = defaults.double(forKey: "boostRate")
        loopPlayback = defaults.bool(forKey: "loopPlayback")
        autoplayNext = defaults.bool(forKey: "autoplayNext")
        autoPictureInPicture = defaults.bool(forKey: "autoPictureInPicture")
        pictureInPictureComments = defaults.bool(forKey: "pictureInPictureComments")
        savesCellularData = defaults.bool(forKey: "savesCellularData")
        followNotifications = defaults.bool(forKey: "followNotifications")
        miniPlayer = defaults.bool(forKey: "miniPlayer")
        defaultVideoQuality = defaults.string(forKey: "defaultVideoQuality") ?? "auto"
        defaultAudioQuality = defaults.string(forKey: "defaultAudioQuality") ?? "auto"
        translationEnabled = defaults.bool(forKey: "translationEnabled")
        translationTarget = defaults.string(forKey: "translationTarget") ?? "ja"
        accentHex = defaults.string(forKey: "accentHex") ?? Self.defaultAccentHex
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    /// 大文字と小文字、全角と半角だけが違う言葉は、同じものとして扱う。
    func hasNGWord(_ word: String) -> Bool {
        let folded = DanmakuFilter.folded(word)
        return ngWords.contains { DanmakuFilter.folded($0) == folded }
    }

    /// 空の言葉と、すでにある言葉は加えない。
    func addNGWord(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !hasNGWord(trimmed) else { return }
        ngWords.append(trimmed)
    }

    func addNGUser(_ id: String, sample: String) {
        guard !id.isEmpty, !ngUsers.contains(where: { $0.id == id }) else { return }
        ngUsers.append(NGUser(id: id, sample: sample))
    }

    var danmaku: DanmakuSettings {
        DanmakuSettings(opacity: danmakuOpacity, scale: danmakuScale, maxOnScreen: danmakuMaxOnScreen,
                        area: danmakuArea, speed: danmakuSpeed, stroke: danmakuStroke)
    }

    /// 文字とアイコンに使う色。初期値のときは、暗い背景でも読める明るい青にする。
    var accentColor: Color {
        accentHex.uppercased() == Self.defaultAccentHex ? Theme.accent : Color(hex: accentHex) ?? Theme.accent
    }

    /// ボタンや選択中のチップの塗りに使う色。
    var accentFill: Color { Color(hex: accentHex) ?? Theme.accentFill }

    /// What 屏蔽 hides; `ng` is the account's NG list when syncing.
    func filterOptions(ng: [NGItem]) -> DanmakuFilterOptions {
        var options = DanmakuFilterOptions()
        options.ngLevel = ngLevel
        options.hideEasy = hideEasy
        options.hideOwner = hideOwner
        options.hideFixed = hideFixed
        options.hideScrolling = hideScrolling
        options.mergeDuplicates = mergeDuplicates
        options.countDuplicates = countDuplicates
        options.ng = syncAccountNG ? ng : []
        options.ngWords = ngWords
        options.ngUserIDs = Set(ngUsers.map(\.id))
        return options
    }

    /// The streams to ask for first, from 默认画质 / 默认音质.
    func defaultSelection(for info: VideoInfo, isCellular: Bool) -> HLSSelection {
        var selection = HLSSelection()
        if savesCellularData, isCellular {
            selection.videoID = info.videoStreams.filter(\.isAvailable).min { ($0.bitRate ?? .max) < ($1.bitRate ?? .max) }?.id
            selection.audioID = info.audioStreams.filter(\.isAvailable).min { ($0.bitRate ?? .max) < ($1.bitRate ?? .max) }?.id
            return selection
        }
        if defaultVideoQuality != "auto", let height = Int(defaultVideoQuality) {
            // The best available quality not above the preferred one.
            selection.videoID = info.videoStreams
                .filter { $0.isAvailable && ($0.height ?? 0) <= height }
                .max { ($0.height ?? 0) < ($1.height ?? 0) }?.id
        }
        let audios = info.audioStreams.filter(\.isAvailable).sorted { ($0.bitRate ?? 0) < ($1.bitRate ?? 0) }
        switch defaultAudioQuality {
        case "high": selection.audioID = audios.last?.id
        case "low": selection.audioID = audios.first?.id
        default: break
        }
        return selection
    }
}

/// 端末内でNGにしたユーザー。IDは匿名の文字列で見分けられないので、選んだコメントを一緒に残す。
struct NGUser: Codable, Hashable, Identifiable {
    var id: String
    var sample: String
}

extension Color {
    /// From "#RRGGBB".
    init?(hex: String) {
        let digits = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(rgb: value)
    }

    /// "#RRGGBB" in sRGB.
    var hexString: String {
        let resolved = UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channel(red), channel(green), channel(blue))
    }
}
