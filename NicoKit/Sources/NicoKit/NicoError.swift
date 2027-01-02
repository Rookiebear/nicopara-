import Foundation

public enum NicoError: Error, Sendable, Equatable {
    /// The API answered with an error, e.g. `FORBIDDEN` / `ADMINISTRATOR_DELETE_VIDEO`.
    case api(errorCode: String, reasonCode: String?)
    /// Unexpected HTTP status with an unreadable body.
    case http(status: Int)
    /// The response did not have the expected shape (the API may have changed).
    case decoding(String)
    case network(String)
    /// No domand delivery for this video (premium/paid/members only, or not delivered to guests).
    case notPlayable
}

extension NicoError {
    /// 動画のせいではなく、通信かサーバーの一時的な問題。時間をおけば通ることがある。
    public var isConnectionProblem: Bool {
        switch self {
        case .network: true
        case .http(let status): status >= 500
        default: false
        }
    }
}

extension NicoError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .api(let errorCode, let reasonCode):
            if let reasonCode, let message = Self.reasonMessages[reasonCode] { return message }
            return Self.errorMessages[errorCode] ?? "ニコニコからエラーが返りました：\(errorCode)"
        case .http(let status):
            return status >= 500 ? "ニコニコのサーバーが一時的に利用できません（\(status)）" : "通信に失敗しました（HTTP \(status)）"
        case .decoding(let detail):
            return "ニコニコからのデータを読み取れません。仕様が変わった可能性があります：\(detail)"
        case .network(let detail):
            return "通信エラー：\(detail)"
        case .notPlayable:
            return "この動画には再生できる画質がありません（会員登録、購入、ログインが必要な場合があります）"
        }
    }

    // Reason and error codes follow yt-dlp's niconico extractor.
    private static let reasonMessages: [String: String] = [
        "ADMINISTRATOR_DELETE_VIDEO": "動画は運営により削除されました",
        "RIGHT_HOLDER_DELETE_VIDEO": "動画は権利者の申し立てにより削除されました",
        "DELETED_CHANNEL_VIDEO": "チャンネルが閉鎖されたため、視聴できません",
        "DELETED_COMMUNITY_VIDEO": "コミュニティが削除されたため、視聴できません",
        "CHANNEL_MEMBER_ONLY": "チャンネル会員限定の動画です",
        "HARMFUL_VIDEO": "センシティブな内容のため、ログインが必要です",
        "HIDDEN_VIDEO": "動画は非公開に設定されています",
        "NOT_ALLOWED": "この動画を視聴する権限がありません",
        "PPV_VIDEO": "有料動画です",
        "PREMIUM_ONLY": "プレミアム会員限定の動画です",
        "DOMESTIC_VIDEO": "日本国内でのみ視聴できます",
        "HIGH_RISK_COUNTRY_VIDEO": "お住まいの地域では視聴できません",
    ]

    private static let errorMessages: [String: String] = [
        "FORBIDDEN": "ページを表示できません。リンクを確認してください",
        "INVALID_PARAMETER": "動画が存在しないか、削除されています",
        "NOT_FOUND": "動画が存在しないか、削除されています",
        "REACHED_LIMIT_BY_USER": "マイリスト全体の登録数が上限に達しています",
        "REACHED_LIMIT_BY_MYLIST": "このマイリストの登録数が上限に達しています",
        "CREATE_LIMIT_EXCEEDED": "作成できるマイリストの数が上限に達しています",
        "MAINTENANCE": "ニコニコはメンテナンス中です",
        "UNAUTHORIZED": "ログインの有効期限が切れました。もう一度ログインしてください",
    ]
}
