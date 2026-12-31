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
    private var videoLevels: [Tab: Set<Int>] = [:]

    /// 動画ページが初めて表示されたときに呼ぶ。何枚目かを返す。
    func noteVideo(in tab: Tab) -> Int {
        let level = self[tab].count
        videoLevels[tab, default: []].insert(level)
        return level
    }

    /// タブに重なっている画面の数。
    func depth(in tab: Tab) -> Int { self[tab].count }

    /// 一番上の画面が動画ページか。
    func isVideoOnTop(in tab: Tab) -> Bool { videoLevels[tab]?.contains(self[tab].count) == true }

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
    case uploads
    case mylist(Mylist, isOwn: Bool)
    case series(SeriesRef, current: VideoID?)
    /// 1つのジャンルのランキング。キーが分からなければ名前で探す。
    case genreRanking(key: String?, label: String)
    case accountSettings
    case appSettings
}

/// 開いた動画の前後に並ぶ動画(マイリスト、シリーズ、ランキング、検索結果など)。
struct PlaybackQueue: Hashable {
    struct Item: Hashable, Identifiable {
        var id: VideoID
        var title: String
        var thumbnailURL: URL?
        var duration: Int
    }

    var title: String
    var items: [Item]
    /// 「連続再生」で始めたか。falseなら一覧から開いただけなので、終わったあと次へ進むかは設定に従う。
    var isContinuous: Bool

    init(title: String, videos: [VideoSummary], isContinuous: Bool) {
        self.title = title
        self.isContinuous = isContinuous
        var known = Set<VideoID>()
        items = videos.filter { known.insert($0.id).inserted }.map {
            Item(id: $0.id, title: $0.title, thumbnailURL: $0.thumbnailURL, duration: $0.duration)
        }
    }

    func item(_ step: Int, from id: VideoID) -> Item? {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + step) else { return nil }
        return items[index + step]
    }
}

/// 並びの中の1本を開くときの行き先。
struct QueuedVideo: Hashable {
    var id: VideoID
    var queue: PlaybackQueue
}

extension EnvironmentValues {
    /// Which tab's stack a view is in, for ⌂ and for pushing.
    @Entry var currentTab: Router.Tab = .feed
}

/// 検索結果の行き先。検索タブでは、続けて検索できるように検索欄を付ける。
private struct SearchDestination: View {
    let query: SearchQuery
    @Environment(\.currentTab) private var currentTab

    var body: some View {
        if currentTab == .search {
            SearchScreen(submitted: query)
        } else {
            SearchResultsView(initial: query)
                .navigationTitle(query.mode == .tag ? "#\(query.text)" : query.text)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

extension View {
    /// 下部タブを出す。動画ページから開いた画面では、はっきり指定しないと隠れたままになる。
    fileprivate func showsTabBar() -> some View { toolbar(.visible, for: .tabBar) }

    /// Where links inside any tab lead.
    func nicoDestinations() -> some View {
        navigationDestination(for: VideoID.self) { VideoPage(id: $0) }
            .navigationDestination(for: QueuedVideo.self) { VideoPage(id: $0.id, queue: $0.queue) }
            .navigationDestination(for: NicoUser.self) { UserPageView(user: $0).showsTabBar() }
            .navigationDestination(for: SearchQuery.self) { SearchDestination(query: $0).showsTabBar() }
            .navigationDestination(for: Route.self) { route in
                Group {
                    switch route {
                    case .watchLater: WatchLaterView()
                    case .history: HistoryView()
                    case .localList: LocalListView()
                    case .following: FollowingListView()
                    case .mylists: MyMylistsView()
                    case .uploads: UploadsView()
                    case .mylist(let mylist, let isOwn): MylistView(mylist: mylist, isOwn: isOwn)
                    case .series(let series, let current): SeriesView(series: series, current: current)
                    case .genreRanking(let key, let label): GenreRankingPage(key: key, label: label)
                    case .accountSettings: AccountSettingsView()
                    case .appSettings: AppSettingsView()
                    }
                }
                .showsTabBar()
            }
    }
}
