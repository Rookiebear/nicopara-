import Foundation

/// ニコニコ大百科の記事。
public enum Nicopedia {
    /// 単語記事のURL。記事がなければ、サイトが「記事がない」というページを出す。
    public static func articleURL(for word: String) -> URL? {
        // 「+」や「/」を含むタグもあるので、記号はすべて符号化する。
        var allowed = CharacterSet(charactersIn: "a"..."z")
        allowed.insert(charactersIn: "A"..."Z")
        allowed.insert(charactersIn: "0"..."9")
        allowed.insert(charactersIn: "-._~")
        guard !word.isEmpty, let encoded = word.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://dic.nicovideo.jp/a/\(encoded)")
    }
}
