import BackgroundTasks
import NicoKit
import UserNotifications

/// フォロー新着をときどき確かめて、端末の中で通知する。サーバーからのプッシュ通知ではなく、
/// いつ確かめるかはiOSが決めるので、時刻は保証されない。
@MainActor
enum FollowNotifier {
    /// `xtool-Info.plist` の `BGTaskSchedulerPermittedIdentifiers` と同じ値にする。
    nonisolated static let taskID = "io.github.rookiebear.nicopara.follow"

    /// 通知の許可を求める。許可されなければfalse。
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// 次の確認を頼む。早くても30分後。
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
    }

    static func run(_ store: FollowStore, _ client: NicoClient, enabled: Bool) async {
        guard enabled, client.isLoggedIn else { return }
        schedule()
        await store.checkNew(client)
        let uploads = store.takeUnnotified()
        guard let first = uploads.first else { return }
        let content = UNMutableNotificationContent()
        if uploads.count == 1 {
            content.title = first.uploaderName
            content.body = first.title
        } else {
            content.title = L("关注动态")
            content.body = String(localized: "有 \(uploads.count) 个新视频")
        }
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: first.id, content: content, trigger: nil)
        )
    }
}
