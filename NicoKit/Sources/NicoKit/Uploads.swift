import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 自分が投稿した動画。公開していないものも含む。
public struct UploadedVideo: Sendable, Equatable, Identifiable {
    public enum Status: Sendable, Equatable {
        case published, hidden, deleted
        /// 予約投稿。日時は公開の予定。
        case reserved(Date?)
    }

    public var video: VideoSummary
    public var status: Status

    public var id: VideoID { video.id }
}

public struct UploadedVideosPage: Sendable, Equatable {
    public var videos: [UploadedVideo]
    public var totalCount: Int
    /// 読み取れなかったものも含む、このページの件数。0なら続きはない。
    public var receivedCount: Int
}

extension UploadedVideosPage {
    static func parse(_ data: Data) throws -> UploadedVideosPage {
        struct Timer: Decodable {
            var status: String?
            var publishedAt: Date?
        }
        struct Item: Decodable {
            var isHidden: Bool?
            var isDeleted: Bool?
            var publishTimerDetail: Lenient<Timer>?
            var essential: EssentialVideo

            var status: UploadedVideo.Status {
                if isDeleted == true { return .deleted }
                if let timer = publishTimerDetail?.value, timer.status == "reserved" { return .reserved(timer.publishedAt) }
                return isHidden == true ? .hidden : .published
            }
        }
        struct Payload: Decodable {
            var totalCount: Int?
            var items: [Lenient<Item>]
        }
        let payload = try NVAPI.decode(Payload.self, from: data)
        return UploadedVideosPage(
            videos: payload.items.compactMap { item in
                guard let item = item.value, let video = item.essential.summary() else { return nil }
                return UploadedVideo(video: video, status: item.status)
            },
            totalCount: payload.totalCount ?? payload.items.count,
            receivedCount: payload.items.count
        )
    }
}

extension NicoClient {
    /// 自分の投稿動画。順番と1ページの件数は、サイトの決まりのまま受け取る。
    public func uploadedVideos(page: Int = 1) async throws -> UploadedVideosPage {
        var components = URLComponents(string: "https://nvapi.nicovideo.jp/v2/users/me/videos")!
        components.queryItems = [.init(name: "page", value: String(page))]
        return try await getNVAPI(components.url!) { try UploadedVideosPage.parse($0) }
    }
}
