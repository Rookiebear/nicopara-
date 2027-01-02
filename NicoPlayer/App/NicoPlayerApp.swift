import AVFoundation
import SwiftUI
import UIKit

@main
struct NicoPlayerApp: App {
    // Decides allowed orientations: portrait, or landscape while the player is fullscreen.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var router = Router()
    @State private var account = AccountStore()
    @State private var feed = FeedStore()
    @State private var follow = FollowStore()
    @State private var watchLater = WatchLaterStore()
    @State private var library = LocalLibrary()
    @State private var settings = AppSettings()
    @State private var translator = TranslationStore()
    @State private var listen = ListenStore()
    @State private var searchHistory = SearchHistoryStore()
    @State private var mylists = MylistStore()
    @State private var mini = MiniPlayerStore()
    @State private var network = NetworkStatus()
    @State private var progress = WatchProgressStore()
    /// マイページのタブに出す、自分のアイコン。
    @State private var avatar: UIImage?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Play sound even when the ring/silent switch is on silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // サムネイルなどを端末に残す量の上限。超えた分は、古いものから消える。
        URLCache.shared = URLCache(memoryCapacity: 8 << 20, diskCapacity: 50 << 20)
    }

    var body: some Scene {
        WindowGroup {
            @Bindable var router = router
            @Bindable var listen = listen
            TabView(selection: $router.tab) {
                Tab("ホーム", systemImage: "tv", value: Router.Tab.feed) {
                    NavigationStack(path: $router.feedPath) { HomeView().nicoDestinations() }
                        .environment(\.currentTab, .feed)
                }
                Tab("ランキング", systemImage: "crown", value: Router.Tab.ranking) {
                    NavigationStack(path: $router.rankingPath) { RankingView().nicoDestinations() }
                        .environment(\.currentTab, .ranking)
                }
                Tab("検索", systemImage: "magnifyingglass", value: Router.Tab.search) {
                    NavigationStack(path: $router.searchPath) { SearchScreen().nicoDestinations() }
                        .environment(\.currentTab, .search)
                }
                Tab("フォロー新着", systemImage: "star", value: Router.Tab.follow) {
                    NavigationStack(path: $router.followPath) { FollowView().nicoDestinations() }
                        .environment(\.currentTab, .follow)
                }
                .badge(follow.unreadCount)
                Tab(value: Router.Tab.me) {
                    NavigationStack(path: $router.mePath) { MyView().nicoDestinations() }
                        .environment(\.currentTab, .me)
                } label: {
                    Label {
                        Text("マイページ")
                    } icon: {
                        if let avatar { Image(uiImage: avatar) } else { Image(systemName: "person.crop.circle") }
                    }
                }
            }
            // スクロールしても、下部タブを縮めない。
            .tabBarMinimizeBehavior(.never)
            // 听视频: the page full screen; when closed while playing, a small bar above the tabs.
            .overlay(alignment: .bottom) {
                ListenMiniBar().padding(.bottom, 74)
            }
            .overlay { MiniPlayer() }
            // 音声だけの再生を始めたら、小さいプレイヤーは止める。
            .onChange(of: listen.isPlaying) { if listen.isPlaying { mini.close() } }
            .fullScreenCover(isPresented: $listen.isPresented) {
                ListenView().tint(settings.accentColor)
            }
            // The stores go on last so everything above (tabs, mini bar, covers) can see them.
            .environment(router)
            .environment(account)
            .environment(feed)
            .environment(follow)
            .environment(watchLater)
            .environment(library)
            .environment(settings)
            .environment(translator)
            .environment(listen)
            .environment(searchHistory)
            .environment(mylists)
            .environment(mini)
            .environment(network)
            .environment(progress)
            .tint(settings.accentColor)
            .environment(\.locale, Locale(identifier: "ja_JP"))
            .task {
                await account.refresh()
                await follow.checkNewIfStale(account.client)
            }
            .task(id: account.account?.iconURL) { avatar = await TabAvatar.load(account.account?.iconURL) }
            // Back from the background (e.g. after changing the avatar on the website): reload
            // the account so 我的 shows the new nickname / avatar.
            .onChange(of: scenePhase) {
                if scenePhase != .active { progress.saveNow() }
                switch scenePhase {
                case .active:
                    Task {
                        await account.refresh()
                        await follow.checkNewIfStale(account.client)
                    }
                case .background:
                    if settings.followNotifications { FollowNotifier.schedule() }
                default: break
                }
            }
        }
        .backgroundTask(.appRefresh(FollowNotifier.taskID)) { [follow, account, settings] in
            await FollowNotifier.run(follow, account.client, enabled: settings.followNotifications)
        }
    }
}

/// 下部タブに置く大きさに丸く切り抜いたアイコン。タブは画像を自動で縮めない。
@MainActor
private enum TabAvatar {
    static func load(_ url: URL?) async -> UIImage? {
        guard let url, let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: 26, height: 26)
        return UIGraphicsImageRenderer(size: bounds.size).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            image.draw(in: bounds)
        }
        .withRenderingMode(.alwaysOriginal)
    }
}
