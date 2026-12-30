import NicoKit
import SwiftUI

/// 我的: account on top, then the user's lists. 稍后观看 and 历史观看 sync with the account;
/// 本地列表 is local only.
struct MyView: View {
    @Environment(AccountStore.self) private var store
    @Environment(WatchLaterStore.self) private var watchLater
    @Environment(LocalLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    @State private var showingLogin = false
    @State private var confirmingLogout = false

    var body: some View {
        List {
            accountHeader
                .listRowBackground(Theme.background)
                .listRowSeparator(.hidden)
            groupDivider

            row("历史观看", icon: "clock.arrow.circlepath", route: .history)
            row("稍后观看", icon: "clock", route: .watchLater, count: watchLater.loaded ? watchLater.totalCount : nil)
            if store.isLoggedIn { row("我的列表", icon: "folder", route: .mylists) }
            row("本地列表", icon: "iphone", route: .localList, count: library.items.count)
            groupDivider

            if store.isLoggedIn {
                row("关注列表", icon: "person.2", route: .following)
                groupDivider
                row("账户设置", icon: "person.text.rectangle", route: .accountSettings)
            }
            row("应用设置", icon: "gearshape", route: .appSettings)

            if store.isLoggedIn {
                groupDivider
                Button("退出登录", role: .destructive) { confirmingLogout = true }
                    .frame(minHeight: 48)
                    .plainRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("我的")
        .refreshable {
            await store.refresh()
            await watchLater.reload(store.client)
        }
        .task(id: store.client.userSession) { await watchLater.loadIfNeeded(store.client) }
        // Every time 我的 shows (e.g. back from 账户设置 after changing the avatar).
        .onAppear { Task { await store.refresh() } }
        .confirmationDialog("退出登录？", isPresented: $confirmingLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { store.logOut() }
        }
        .sheet(isPresented: $showingLogin) { loginSheet }
    }

    private func row(_ title: LocalizedStringKey, icon: String, route: Route, count: Int? = nil) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.title3).frame(width: 28)
                Text(title).font(.body)
                Spacer(minLength: 0)
                if let count {
                    Text(verbatim: count.formatted()).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
            }
            .foregroundStyle(Theme.text)
            .frame(minHeight: 48)
        }
        .plainRow()
    }

    /// 項目の組を分ける線。
    private var groupDivider: some View {
        Theme.separator
            .frame(height: 1)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Theme.background)
            .listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var accountHeader: some View {
        if let account = store.account {
            HStack(spacing: 14) {
                AsyncImage(url: account.iconURL) { $0.resizable() } placeholder: { Color.secondary.opacity(0.2) }
                    .frame(width: 60, height: 60)
                    .clipShape(.circle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(account.nickname).font(.title3.bold())
                    Text(account.isPremium ? "高级会员" : "普通会员")
                        .font(.subheadline)
                        .foregroundStyle(account.isPremium ? .orange : .secondary)
                    Text("ID \(account.id)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        } else if store.isLoggedIn {
            // Logged in, profile not loaded yet (checking, or offline).
            if store.isChecking {
                HStack { ProgressView(); Text("正在确认登录状态…") }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if let error = store.lastError { Text(error).foregroundStyle(.red).font(.footnote) }
                    Button("重新加载账号信息") { Task { await store.refresh() } }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("未登录").font(.title3.bold())
                        Text("登录后可看个性化推荐、关注、稍后观看和历史").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Button("登录 Niconico") { showingLogin = true }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.accentFill)
                if let error = store.lastError {
                    Text(error).foregroundStyle(.red).font(.footnote)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var loginSheet: some View {
        NavigationStack {
            LoginWebView { session in
                showingLogin = false
                Task { await store.logIn(userSession: session) }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("登录 Niconico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingLogin = false }
                }
            }
        }
    }
}

private extension View {
    /// 線も枠もない、平らな1行。
    func plainRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Theme.background)
            .listRowSeparator(.hidden)
    }
}

/// Shown on pages that need an account when logged out.
struct LoginRequiredView: View {
    let feature: String

    var body: some View {
        ContentUnavailableView(
            "需要登录", systemImage: "person.crop.circle.badge.questionmark",
            description: Text("\(L(feature))需要登录 Niconico。请到「我的」页面登录。")
        )
    }
}
