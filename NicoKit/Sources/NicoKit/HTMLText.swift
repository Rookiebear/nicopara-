import Foundation

/// 説明文を、リンクかどうかで区切った1切れ。
public struct LinkedText: Sendable, Hashable {
    public var text: String
    public var link: URL?

    public init(text: String, link: URL? = nil) {
        self.text = text
        self.link = link
    }
}

/// Minimal HTML-to-text for video descriptions. Foundation's HTML importer is not
/// available on Linux, and descriptions only use a few simple tags.
enum HTMLText {
    static func plain(_ html: String) -> String {
        strip(html).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 文字に直しながら、`<a href="…">` の行き先を残す。
    static func linked(_ html: String) -> [LinkedText] {
        let anchor = /<a\s[^>]*?href\s*=\s*"([^"]*)"[^>]*>(.*?)<\/a>/.ignoresCase().dotMatchesNewlines()
        var parts: [LinkedText] = []
        var rest = html[...]
        while let match = rest.firstMatch(of: anchor) {
            parts.append(LinkedText(text: strip(String(rest[..<match.range.lowerBound]))))
            parts.append(LinkedText(text: strip(String(match.output.2)), link: webURL(strip(String(match.output.1)))))
            rest = rest[match.range.upperBound...]
        }
        parts.append(LinkedText(text: strip(String(rest))))
        parts.removeAll { $0.text.isEmpty }
        // 前後の空白だけを落とす。途中の空白は、投稿者が入れた区切りなので残す。
        if let first = parts.first {
            parts[0].text = String(first.text.drop { $0.isWhitespace })
        }
        if var last = parts.last {
            while last.text.last?.isWhitespace == true { last.text.removeLast() }
            parts[parts.count - 1] = last
        }
        parts.removeAll { $0.text.isEmpty }
        return parts
    }

    /// ウェブのページだけを行き先にする。
    private static func webURL(_ href: String) -> URL? {
        guard !href.isEmpty, !href.hasPrefix("#"),
              let url = URL(string: href, relativeTo: URL(string: "https://www.nicovideo.jp/"))?.absoluteURL,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    private static func strip(_ html: String) -> String {
        var text = html.replacing(/<br\s*\/?>/.ignoresCase(), with: "\n")
        text = text.replacing(/<[^>]+>/, with: "")
        let entities = [
            "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " ",
        ]
        for (entity, character) in entities {
            text = text.replacing(entity, with: character)
        }
        // Last, so "&amp;lt;" becomes "&lt;" and not "<".
        return text.replacing("&amp;", with: "&")
    }
}
