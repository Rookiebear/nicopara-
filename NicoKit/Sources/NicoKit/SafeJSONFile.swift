import Foundation

/// 失うと困るデータを、端末の中の1つのJSONファイルに保存する。
///
/// 読めなかったファイルを、空の内容で上書きしないためのもの。正しく読めるたびに控えを残し、
/// 読めないときは控えから戻す。読めなかった元のファイルは消さず、次に保存するときに別の名前で残す。
public struct SafeJSONFile<Value: Codable> {
    public enum Loaded {
        /// まだ何も保存していない。
        case empty
        case loaded(Value)
        /// 元のファイルが読めないか、なくなっていたので、控えから戻した。
        case recovered(Value)
        /// 元のファイルも控えも読めない。
        case unreadable
    }

    private let url: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    /// 元のファイルが読めないまま残っている。
    private var hasUnreadableFile = false

    public init(url: URL, encoder: JSONEncoder = JSONEncoder(), decoder: JSONDecoder = JSONDecoder()) {
        self.url = url
        self.encoder = encoder
        self.decoder = decoder
    }

    var backupURL: URL { url.appendingPathExtension("backup") }

    public mutating func load() -> Loaded {
        let exists = FileManager.default.fileExists(atPath: url.path)
        if exists, let data = try? Data(contentsOf: url), let value = try? decoder.decode(Value.self, from: data) {
            hasUnreadableFile = false
            try? data.write(to: backupURL, options: .atomic)
            return .loaded(value)
        }
        hasUnreadableFile = exists
        if let data = try? Data(contentsOf: backupURL), let value = try? decoder.decode(Value.self, from: data) {
            return .recovered(value)
        }
        return exists ? .unreadable : .empty
    }

    public mutating func save(_ value: Value) throws {
        let data = try encoder.encode(value)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if hasUnreadableFile {
            // よけられなければ、上書きせずに失敗させる。
            let name = "\(url.lastPathComponent).unreadable-\(Int(Date().timeIntervalSince1970))"
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
            hasUnreadableFile = false
        }
        try data.write(to: url, options: .atomic)
    }
}
