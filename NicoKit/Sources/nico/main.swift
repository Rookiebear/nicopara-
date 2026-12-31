import Foundation
import NicoKit

// Usage: swift run nico <video URL or ID>
//        swift run nico me
// Set NICO_USER_SESSION to a user_session cookie value to act as that user.
let arguments = CommandLine.arguments.dropFirst()
let client = NicoClient(userSession: ProcessInfo.processInfo.environment["NICO_USER_SESSION"])

if arguments.first == "me" {
    do {
        let account = try await client.me()
        print("\(account.nickname)（ID \(account.id)）\(account.isPremium ? "プレミアム会員" : "一般会員")")
    } catch {
        print("失敗：\(error.localizedDescription)")
        exit(1)
    }
    exit(0)
}

if arguments.first == "recommend" {
    do {
        let batch = try await client.recommendations(limit: 20)
        for video in batch.videos {
            let reason = video.reasonTag.map { "  #\($0)" } ?? ""
            print("\(video.id)\t\(video.counts.view) 再生\t\(video.title)\(reason)")
        }
    } catch {
        print("失敗：\(error.localizedDescription)")
        exit(1)
    }
    exit(0)
}

guard let input = arguments.first, let id = VideoID(parsing: input) else {
    print("使い方：nico <動画のURLかID>(例: nico sm9)。nico me でログイン中のアカウントを表示")
    exit(2)
}

do {
    let info = try await client.videoInfo(id)
    let date = info.registeredAt.map { $0.formatted(date: .numeric, time: .shortened) } ?? "?"
    print("""
    ID：\(info.id)
    タイトル：\(info.title)
    投稿者：\(info.uploader?.name ?? "?")
    投稿日時：\(date)
    再生時間：\(info.duration / 60) 分 \(info.duration % 60) 秒
    再生 \(info.counts.view) · コメント \(info.counts.comment) · マイリスト \(info.counts.mylist) · いいね！ \(info.counts.like)
    視聴条件：\(info.access.rawValue)
    サムネイル：\(info.thumbnailURL?.absoluteString ?? "-")
    タグ：\(info.tags.joined(separator: "、"))
    画質：\(info.videoStreams.filter(\.isAvailable).compactMap(\.label).joined(separator: " / "))
    説明：
    \(info.descriptionText)
    """)
} catch {
    print("失敗：\(error.localizedDescription)")
    exit(1)
}
