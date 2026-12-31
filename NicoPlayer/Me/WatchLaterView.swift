import NicoKit
import SwiftUI

/// 稍后观看: the account's あとで見る, newest added first. Swipe to remove (synced).
struct WatchLaterView: View {
    @Environment(AccountStore.self) private var account
    @Environment(WatchLaterStore.self) private var store

    var body: some View {
        Group {
            if !account.isLoggedIn {
                LoginRequiredView(feature: "あとで見る")
            } else {
                let queue = PlaybackQueue(title: "あとで見る", videos: store.items.map(\.video), isContinuous: false)
                List {
                    if store.loaded {
                        Text("\(store.totalCount) 件・ニコニコアカウントと同期")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(Theme.background)
                    }
                    ForEach(store.items) { item in
                        VideoListRow(video: item.video, memo: item.memo, queue: queue)
                            .swipeActions {
                                Button("削除", role: .destructive) {
                                    Task { await store.remove([item], account.client) }
                                }
                            }
                    }
                    if let error = store.error {
                        Text(error).foregroundStyle(.red).font(.footnote).listRowBackground(Theme.background)
                    } else if store.isLoading && store.items.isEmpty {
                        HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Theme.background)
                    } else if store.loaded && store.items.isEmpty {
                        Text("あとで見るは空です。動画ページから追加できます。").foregroundStyle(.secondary).font(.footnote)
                            .listRowBackground(Theme.background)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Theme.background)
                .refreshable { await store.reload(account.client) }
                .task { await store.loadIfNeeded(account.client) }
            }
        }
        .navigationTitle("あとで見る")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// アカウントの視聴履歴。新しい順で、見た日ごとに区切る。
struct HistoryView: View {
    @Environment(AccountStore.self) private var account
    @State private var items: [HistoryItem] = []
    @State private var cursor: String?
    @State private var loaded = false
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        Group {
            if !account.isLoggedIn {
                LoginRequiredView(feature: "視聴履歴")
            } else {
                List {
                    let days = DayGroup.split(items) { $0.lastViewedAt }
                    ForEach(days) { day in
                        Section {
                            ForEach(day.items) { item in
                                VideoListRow(video: item.video, showsOwner: true)
                                    .onAppear {
                                        if item.id == items.last?.id { Task { await loadMore() } }
                                    }
                            }
                        } header: {
                            // 視聴日が1つも分からないときは、見出しを出さない。
                            if days.count > 1 || day.date != .distantPast {
                                DayHeader(date: day.date).listRowInsets(EdgeInsets())
                            }
                        }
                    }
                    if let error {
                        Text(error).foregroundStyle(.red).font(.footnote).textSelection(.enabled)
                            .listRowBackground(Theme.background)
                    } else if isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Theme.background)
                    } else if loaded && items.isEmpty {
                        Text("視聴履歴はまだありません").foregroundStyle(.secondary).font(.footnote)
                            .listRowBackground(Theme.background)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Theme.background)
                .refreshable { await reload() }
                .task { if !loaded { await reload() } }
            }
        }
        .navigationTitle("視聴履歴")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await account.client.watchHistory()
            items = page.items
            cursor = page.nextCursor
            loaded = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoading, let cursor else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await account.client.watchHistory(cursor: cursor)
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            self.cursor = page.nextCursor
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
