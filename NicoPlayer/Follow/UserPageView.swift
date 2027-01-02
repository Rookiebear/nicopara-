import NicoKit
import SwiftUI

/// An uploader's page: avatar and name, then their videos in the order picked (as on the site:
/// 7 sort keys, each either way; remembered across pages and launches).
struct UserPageView: View {
    let user: NicoUser

    @Environment(AccountStore.self) private var account
    @AppStorage("userVideoSort") private var sort = UserVideoSort.registeredAt
    @AppStorage("userVideoOrder") private var order = SearchQuery.SortOrder.desc
    @State private var profile: NicoUser?
    @State private var videos: [VideoSummary] = []
    @State private var lastPage: UserVideosPage?
    @State private var isLoading = false
    @State private var error: String?
    /// The sort the list was loaded with; coming back from a video must not reload it.
    @State private var loadedSort: String?
    /// 並べ替えて読み直したとき、前の読み込みの結果を捨てるための番号。
    @State private var generation = 0

    private var shown: NicoUser { profile ?? user }

    var body: some View {
        let queue = PlaybackQueue(title: "\(shown.nickname)の投稿動画", videos: videos, isContinuous: false)
        List {
            Section {
                HStack(spacing: 14) {
                    AsyncImage(url: shown.iconURL) { $0.resizable() } placeholder: { Color.secondary.opacity(0.2) }
                        .frame(width: 60, height: 60)
                        .clipShape(.circle)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text(shown.nickname).font(.title3.bold())
                            if shown.isPremium {
                                Image(systemName: "crown.fill").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        if let lastPage {
                            Text("投稿 \(lastPage.totalCount) 件").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("ID \(shown.id)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                ForEach(videos) { video in
                    VideoLink(id: video.id, queue: queue) { VideoRow(video: video) }
                        .onAppear {
                            if video.id == videos.last?.id { Task { await loadNext() } }
                        }
                }
                if let error {
                    Text(error).foregroundStyle(.red).font(.footnote)
                } else if isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if lastPage?.totalCount == 0 {
                    Text("まだ投稿がありません").foregroundStyle(.secondary).font(.footnote)
                }
            } header: {
                HStack {
                    Text("投稿動画")
                    Spacer()
                    Menu {
                        ForEach(UserVideoSort.allCases, id: \.self) { key in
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
                        Label(sort.label(order), systemImage: "arrow.up.arrow.down").font(.footnote)
                    }
                }
                .textCase(nil)
            }
        }
        .navigationTitle(shown.nickname)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: sortKey) {
            if loadedSort != sortKey { await reload() }
        }
    }

    private var sortKey: String { "\(sort.rawValue)-\(order.rawValue)" }

    private func reload() async {
        loadedSort = sortKey
        generation += 1
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        // The profile is a nicety (icon, premium); the video list is what matters.
        if profile == nil { profile = try? await account.client.user(user.id) }
        do {
            let page = try await account.client.userVideos(user.id, sort: sort, order: order)
            guard token == generation else { return }
            videos = page.videos
            lastPage = page
            error = nil
        } catch {
            guard token == generation else { return }
            // 読み込みの途中で画面を離れたときは、戻ったときに読み直す。
            if Task.isCancelled {
                loadedSort = nil
                return
            }
            self.error = error.localizedDescription
        }
    }

    private func loadNext() async {
        guard !isLoading, let lastPage, lastPage.canLoadMore else { return }
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let page = try await account.client.userVideos(user.id, sort: sort, order: order, page: lastPage.page + 1)
            guard token == generation else { return }
            let known = Set(videos.map(\.id))
            videos += page.videos.filter { !known.contains($0.id) }
            self.lastPage = page
            error = nil
        } catch {
            guard token == generation else { return }
            self.error = error.localizedDescription
        }
    }
}

extension UserVideoSort {
    /// The site's wording, e.g. 投稿日时：新→旧.
    func label(_ order: SearchQuery.SortOrder) -> String {
        let (name, high, low): (String, String, String) = switch self {
        case .registeredAt: ("投稿日時", "新しい順", "古い順")
        case .viewCount: ("再生数", "多い順", "少ない順")
        case .lastCommentTime: ("コメント日時", "新しい順", "古い順")
        case .commentCount: ("コメント数", "多い順", "少ない順")
        case .likeCount: ("いいね！数", "多い順", "少ない順")
        case .mylistCount: ("マイリスト数", "多い順", "少ない順")
        case .duration: ("再生時間", "長い順", "短い順")
        }
        return "\(name)：\(order == .desc ? high : low)"
    }
}
