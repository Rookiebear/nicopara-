import NicoKit
import Observation
import SwiftUI

/// Tabs and their navigation stacks, owned by the app so the video page's ⌂ button can
/// close every pushed page and jump to 首页 (Bilibili's "home" button).
@MainActor @Observable
final class Router {
    enum Tab: Hashable { case feed, ranking, search, follow, me }

    var tab: Tab = .feed
    var feedPath = NavigationPath() { didSet { forgetVideos(above: feedPath.count, in: .feed) } }
    var rankingPath = NavigationPath() { didSet { forgetVideos(above: rankingPath.count, in: .ranking) } }
    var searchPath = NavigationPath() { didSet { forgetVideos(above: searchPath.count, in: .search) } }
    var followPath = NavigationPath() { didSet { forgetVideos(above: followPath.count, in: .follow) } }
    var mePath = NavigationPath() { didSet { forgetVideos(above: mePath.count, in: .me) } }

    /// ⌂: empty the stack the user is in and the 推荐 stack, then show 推荐.
    func goHome(from origin: Tab) {
        switch origin {
        case .feed: break
        case .ranking: rankingPath = NavigationPath()
        case .search: searchPath = NavigationPath()
        case .follow: followPath = NavigationPath()
        case .me: mePath = NavigationPath()
        }
        feedPath = NavigationPath()
        tab = .feed
    }

    /// 各タブで、何枚目が動画ページか。続けて開いた動画ページを、まとめて閉じるために使う。
    @ObservationIgnored private var videoLevels: [Tab: Set<Int>] = [:]

    /// 動画ページが表示されたときに呼ぶ。
    func noteVideo(in tab: Tab) {
        videoLevels[tab, default: []].insert(self[tab].count)
    }

    /// 一番上から続いている動画ページをすべて閉じ、その前に見ていた画面に戻る。
    func closeVideos(in tab: Tab) {
        let count = self[tab].count
        guard count > 0 else { return }
        var level = count - 1
        while level > 0, videoLevels[tab]?.contains(level) == true { level -= 1 }
        self[tab].removeLast(count - level)
    }

    private func forgetVideos(above count: Int, in tab: Tab) {
        videoLevels[tab] = videoLevels[tab]?.filter { $0 <= count }
    }

    private subscript(tab: Tab) -> NavigationPath {
        get {
            switch tab {
            case .feed: feedPath
            case .ranking: rankingPath
            case .search: searchPath
            case .follow: followPath
            case .me: mePath
            }
        }
        set {
            switch tab {
            case .feed: feedPath = newValue
            case .ranking: rankingPath = newValue
            case .search: searchPath = newValue
            case .follow: followPath = newValue
            case .me: mePath = newValue
            }
        }
    }

    func push(_ value: some Hashable, in tab: Tab) {
        switch tab {
        case .feed: feedPath.append(value)
        case .ranking: rankingPath.append(value)
        case .search: searchPath.append(value)
        case .follow: followPath.append(value)
        case .me: mePath.append(value)
        }
    }
}

/// Pages reached by value, besides `VideoID`, `NicoUser` and `SearchQuery`.
enum Route: Hashable {
    case watchLater
    case history
    case localList
    case following
    case mylists
    case mylist(Mylist, isOwn: Bool)
    case series(SeriesRef, current: VideoID?)
    case accountSettings
    case appSettings
}

/// 連続再生の並び(マイリスト、シリーズ)。
struct PlaybackQueue: Hashable {
    var title: String
    var ids: [VideoID]

    func video(_ step: Int, from id: VideoID) -> VideoID? {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return nil }
        return ids[index + step]
    }
}

/// 連続再生で開く動画。
struct QueuedVideo: Hashable {
    var id: VideoID
    var queue: PlaybackQueue
}

extension EnvironmentValues {
    /// Which tab's stack a view is in, for ⌂ and for pushing.
    @Entry var currentTab: Router.Tab = .feed
}

extension View {
    /// Where links inside any tab lead.
    func nicoDestinations() -> some View {
        navigationDestination(for: VideoID.self) { VideoPage(id: $0) }
            .navigationDestination(for: QueuedVideo.self) { VideoPage(id: $0.id, queue: $0.queue) }
            .navigationDestination(for: NicoUser.self) { UserPageView(user: $0) }
            .navigationDestination(for: SearchQuery.self) { query in
                SearchResultsView(initial: query)
                    .navigationTitle(query.mode == .tag ? "#\(query.text)" : query.text)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .watchLater: WatchLaterView()
                case .history: HistoryView()
                case .localList: LocalListView()
                case .following: FollowingListView()
                case .mylists: MyMylistsView()
                case .mylist(let mylist, let isOwn): MylistView(mylist: mylist, isOwn: isOwn)
                case .series(let series, let current): SeriesView(series: series, current: current)
                case .accountSettings: AccountSettingsView()
                case .appSettings: AppSettingsView()
                }
            }
    }
}
