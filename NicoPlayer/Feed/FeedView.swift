import NicoKit
import SwiftUI

/// ホーム。上端にアプリ名と設定、下におすすめを1列で並べる。
struct HomeView: View {
    var body: some View {
        FeedView()
            .background(Theme.background)
            .navigationTitle("首页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text(verbatim: "") }
                ToolbarItem(placement: .topBarLeading) {
                    Text(verbatim: "nicopara")
                        .font(.title2.bold())
                        .foregroundStyle(Theme.text)
                        .fixedSize()
                        .accessibilityAddTraits(.isHeader)
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.appSettings) { Image(systemName: "gearshape.fill") }
                        .accessibilityLabel("应用设置")
                }
            }
    }
}

/// Home: the site's recommendations, personalized when logged in. The content lives in
/// ``FeedStore`` and only changes on pull to refresh; scrolling to the end appends more.
struct FeedView: View {
    @Environment(AccountStore.self) private var account
    @Environment(FeedStore.self) private var feed

    var body: some View {
        ScrollView {
            if !account.isLoggedIn {
                Text("未登录：显示的是通用推荐。登录后是你的个性化推荐。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
            }

            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(feed.videos) { video in
                    VideoLargeCard(video: video)
                        .onAppear {
                            if video.id == feed.videos.last?.id { Task { await feed.loadMore(account.client) } }
                        }
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)

            footer.padding(.vertical, 20)
        }
        .refreshable { await feed.refresh(account.client) }
        // Runs again on every appearance; it only fetches when there is no feed yet
        // or the login changed.
        .task(id: account.client.userSession) { await feed.loadIfNeeded(account.client) }
    }

    @ViewBuilder private var footer: some View {
        if let error = feed.error {
            VStack(spacing: 8) {
                Text(error).foregroundStyle(.red).font(.footnote)
                Button("重试") {
                    Task {
                        if feed.videos.isEmpty {
                            await feed.refresh(account.client)
                        } else {
                            await feed.loadMore(account.client)
                        }
                    }
                }
            }
        } else if feed.isLoadingMore || feed.videos.isEmpty {
            ProgressView()
        } else if feed.reachedEnd {
            Text("暂时没有更多推荐了，下拉刷新试试").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
