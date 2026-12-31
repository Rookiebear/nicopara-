import NicoKit
import SwiftUI

/// 自分の投稿動画。非公開と予約投稿も出る。
struct UploadsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab
    @AppStorage("uploadsSort") private var sort = UserVideoSort.registeredAt
    @AppStorage("uploadsOrder") private var order = SearchQuery.SortOrder.desc
    @State private var uploads: [UploadedVideo] = []
    @State private var totalCount: Int?
    @State private var isLoading = false
    @State private var error: String?
    /// 最後まで読み終えたログイン。動画から戻ったときに読み直さないために使う。
    @State private var loadedSession: String?
    /// 更新で最初から読み直したとき、前の読み込みの結果を捨てるための番号。
    @State private var generation = 0

    /// 一覧の応答にコメントの日時はないので、その並びは選べない。
    private static let sorts = UserVideoSort.allCases.filter { $0 != .lastCommentTime }

    var body: some View {
        Group {
            if account.isLoggedIn {
                list
            } else {
                LoginRequiredView(feature: "投稿動画").frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .navigationTitle("投稿動画")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        let shown = sorted
        let playable = shown.filter { $0.status != .deleted }.map(\.video)
        let queue = PlaybackQueue(title: "投稿動画", videos: playable, isContinuous: false)
        return List {
            HStack(spacing: 8) {
                if let totalCount { Text("\(totalCount)件").foregroundStyle(Theme.secondaryText) }
                Spacer(minLength: 0)
                sortMenu
                Button {
                    guard let first = playable.first else { return }
                    let continuous = PlaybackQueue(title: "投稿動画", videos: playable, isContinuous: true)
                    router.push(QueuedVideo(id: first.id, queue: continuous), in: currentTab)
                } label: {
                    Label("連続再生", systemImage: "play.square.stack").frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .disabled(playable.isEmpty)
            }
            .font(.subheadline)
            .foregroundStyle(Theme.text)
            .listRowBackground(Theme.background)

            ForEach(shown) { upload in
                VideoListRow(video: upload.video, memo: Self.note(upload.status), queue: queue)
            }
            ListStatus(error: error, isLoading: isLoading, isEmpty: totalCount != nil && uploads.isEmpty,
                       empty: "投稿動画はまだありません")
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await reload() }
        .task(id: account.client.userSession) {
            if loadedSession != account.client.userSession { await reload() }
        }
    }

    private var sortMenu: some View {
        Menu {
            ForEach(Self.sorts, id: \.self) { key in
                ForEach(SearchQuery.SortOrder.allCases, id: \.self) { direction in
                    Button {
                        sort = key
                        order = direction
                    } label: {
                        if key == sort && direction == order {
                            Label(key.label(direction), systemImage: "checkmark")
                        } else {
                            Text(key.label(direction))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(sort.label(order))
                Image(systemName: "arrowtriangle.down.fill").imageScale(.small)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
    }

    private var sorted: [UploadedVideo] {
        func value(_ upload: UploadedVideo) -> Double {
            let video = upload.video
            return switch sort {
            case .registeredAt, .lastCommentTime: video.registeredAt?.timeIntervalSince1970 ?? 0
            case .viewCount: Double(video.counts.view)
            case .commentCount: Double(video.counts.comment)
            case .likeCount: Double(video.counts.like)
            case .mylistCount: Double(video.counts.mylist)
            case .duration: Double(video.duration)
            }
        }
        return uploads.sorted { order == .desc ? value($0) > value($1) : value($0) < value($1) }
    }

    private static func note(_ status: UploadedVideo.Status) -> String? {
        switch status {
        case .published: nil
        case .hidden: "非公開"
        case .deleted: "削除済み"
        case .reserved(let date):
            date.map { "予約投稿：\($0.formatted(date: .numeric, time: .shortened))に公開" } ?? "予約投稿"
        }
    }

    /// 並べ替えを正しくするため、最後のページまで続けて読む。
    private func reload() async {
        let session = account.client.userSession
        generation += 1
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            var all: [UploadedVideo] = []
            var received = 0
            for page in 1...100 {
                let result = try await account.client.uploadedVideos(page: page)
                guard token == generation else { return }
                let known = Set(all.map(\.id))
                let fresh = result.videos.filter { !known.contains($0.id) }
                all += fresh
                received += result.receivedCount
                // 更新のときに一覧が縮んで見えないよう、前より増えたときだけ途中経過を出す。
                if all.count > uploads.count { uploads = all }
                totalCount = result.totalCount
                if result.receivedCount == 0 || fresh.isEmpty || received >= result.totalCount { break }
            }
            uploads = all
            loadedSession = session
            error = nil
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
