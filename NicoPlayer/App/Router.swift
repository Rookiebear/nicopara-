import NicoKit
import Observation
import SwiftUI

/// Tabs and their navigation stacks, owned by the app so the video page's ⌂ button can
/// close every pushed page and jump to 首页 (Bilibili's "home" button).
@MainActor @Observable
final class Router {
    enum Tab: Hashable { case feed, ranking, search, follow, me }

    var tab: Tab = .feed
    var feedPath = NavigationPath()
    var rankingPath = NavigationPath()
    var searchPath = NavigationPath()
    var followPath = NavigationPath()
    var mePath = NavigationPath()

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
