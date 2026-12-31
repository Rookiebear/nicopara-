import Foundation

/// 説明文などのリンクの行き先。アプリの中で開けるものを見分け、ほかはウェブのページとして扱う。
public enum NicoLink: Sendable, Hashable {
    case video(VideoID)
    case mylist(String)
    case series(String)
    case user(String)
    case web(URL)

    public init(_ url: URL) {
        self = Self.inApp(url) ?? .web(url)
    }

    private static func inApp(_ url: URL) -> NicoLink? {
        let parts = url.path.split(separator: "/").map(String.init)
        switch url.host?.lowercased() {
        case "nicovideo.jp", "www.nicovideo.jp", "sp.nicovideo.jp":
            guard parts.count >= 2 else { return nil }
            if parts[0] == "watch" { return video(parts[1]) }
            // user/番号/mylist/番号 のように、投稿者の下にあるもの。
            if parts[0] == "user", parts.count >= 4, let inside = numbered(parts[2], parts[3]) { return inside }
            return numbered(parts[0], parts[1])
        case "nico.ms":
            if parts.count == 1 { return video(parts[0]) }
            return parts.count >= 2 ? numbered(parts[0], parts[1]) : nil
        default:
            return nil
        }
    }

    private static func video(_ text: String) -> NicoLink? {
        guard let id = VideoID(parsing: text), id.rawValue == text else { return nil }
        return .video(id)
    }

    private static func numbered(_ kind: String, _ number: String) -> NicoLink? {
        guard !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return switch kind {
        case "mylist": .mylist(number)
        case "series": .series(number)
        case "user": .user(number)
        default: nil
        }
    }
}
