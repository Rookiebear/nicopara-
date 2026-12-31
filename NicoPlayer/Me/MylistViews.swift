import NicoKit
import SwiftUI

/// 自分のマイリストの一覧。
struct MyMylistsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(MylistStore.self) private var store
    @State private var showingEditor = false

    var body: some View {
        Group {
            if !account.isLoggedIn {
                LoginRequiredView(feature: "マイリスト").frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.mylists) { mylist in
                        NavigationLink(value: Route.mylist(mylist, isOwn: true)) { MylistRow(mylist: mylist) }
                            .listRowBackground(Theme.background)
                    }
                    ListStatus(error: store.error, isLoading: store.isLoading && store.mylists.isEmpty,
                               isEmpty: store.loaded && store.mylists.isEmpty, empty: "マイリストはまだありません")
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { await store.reload(account.client) }
                .task(id: account.client.userSession) { await store.loadIfNeeded(account.client) }
                .toolbar {
                    Button { showingEditor = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("マイリストを作成")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .navigationTitle("マイリスト")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEditor) { MylistEditor(mylist: Mylist(id: "")) { _ in } }
    }
}

/// 一覧の1行。先頭の動画のサムネイル、名前、件数、公開か非公開か。
struct MylistRow: View {
    let mylist: Mylist

    var body: some View {
        HStack(spacing: 12) {
            Theme.surface
                .frame(width: 96, height: 54)
                .overlay {
                    if let url = mylist.thumbnailURL {
                        CoverImage(url: url)
                    } else {
                        Image(systemName: "folder").foregroundStyle(Theme.secondaryText)
                    }
                }
                .clipShape(.rect(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: mylist.name).font(.body).foregroundStyle(Theme.text).lineLimit(2)
                HStack(spacing: 8) {
                    Text("\(mylist.itemsCount)件")
                    Label(mylist.isPublic ? "公開" : "非公開", systemImage: mylist.isPublic ? "globe" : "lock.fill")
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(minHeight: 64)
    }
}

/// マイリストの中身。自分のものなら、削除と編集ができる。
struct MylistView: View {
    let isOwn: Bool

    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @Environment(ListenStore.self) private var listen
    @Environment(MylistStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab
    @State private var mylist: Mylist
    @State private var items: [MylistItem] = []
    @State private var lastPage: MylistPage?
    /// nilなら、そのマイリストに設定された順。
    @State private var sort: MylistSort?
    @State private var loadedSort: MylistSort??
    @State private var isLoading = false
    @State private var isPreparing = false
    @State private var error: String?
    @State private var showingEditor = false
    /// 並べ替えや更新で最初から読み直したとき、前の読み込みの結果を捨てるための番号。
    @State private var generation = 0

    init(mylist: Mylist, isOwn: Bool) {
        self.isOwn = isOwn
        _mylist = State(initialValue: mylist)
    }

    var body: some View {
        let queue = PlaybackQueue(title: mylist.name, videos: items.map(\.video), isContinuous: false)
        List {
            VStack(alignment: .leading, spacing: 8) {
                if !mylist.description.isEmpty {
                    Text(verbatim: mylist.description).font(.subheadline).foregroundStyle(Theme.text)
                }
                HStack(spacing: 8) {
                    Text("\(mylist.itemsCount)件")
                    if let owner = mylist.ownerName { Text(verbatim: owner).lineLimit(1) }
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                playButtons
                sortMenu
            }
            .padding(.vertical, 8)
            .listRowBackground(Theme.background)

            ForEach(items) { item in
                VideoListRow(video: item.video, memo: item.memo, queue: queue)
                    .swipeActions {
                        if isOwn { Button("削除", role: .destructive) { remove(item) } }
                    }
                    .onAppear {
                        if item.id == items.last?.id { Task { await loadNext() } }
                    }
            }
            ListStatus(error: error, isLoading: isLoading, isEmpty: lastPage != nil && items.isEmpty, empty: "このマイリストに動画はありません")
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(Text(verbatim: mylist.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isOwn {
                Button("編集") { showingEditor = true }.disabled(lastPage == nil)
            }
        }
        .refreshable { await reload() }
        .task(id: sort) { if loadedSort != .some(sort) { await reload() } }
        .sheet(isPresented: $showingEditor) {
            MylistEditor(mylist: mylist) { saved in
                mylist = saved
            }
        }
    }

    private var playButtons: some View {
        HStack(spacing: 12) {
            Button {
                Task {
                    guard let videos = await loadAll(), let first = videos.first else { return }
                    router.push(QueuedVideo(id: first.id, queue: PlaybackQueue(title: mylist.name, videos: videos, isContinuous: true)),
                                in: currentTab)
                }
            } label: {
                Label("連続再生", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentFill)
            Button {
                Task {
                    guard let videos = await loadAll() else { return }
                    listen.start(videos, title: mylist.name, client: account.client,
                                 audioPreference: settings.defaultAudioQuality)
                }
            } label: {
                Label("音声で聴く", systemImage: "headphones").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
        }
        .font(.subheadline)
        .disabled(items.isEmpty || isPreparing)
        .overlay { if isPreparing { ProgressView() } }
    }

    private var sortMenu: some View {
        Menu {
            Picker("並び替え", selection: Binding(get: { sort ?? mylist.defaultSort }, set: { sort = $0 })) {
                ForEach(MylistSort.all, id: \.self) { Text(verbatim: $0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: (sort ?? mylist.defaultSort).label)
                Image(systemName: "arrowtriangle.down.fill").imageScale(.small)
            }
            .font(.subheadline)
            .foregroundStyle(Theme.text)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
    }

    // MARK: 読み込み

    private func reload() async {
        loadedSort = .some(sort)
        generation += 1
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let page = try await account.client.mylist(mylist.id, isOwn: isOwn, sort: sort)
            guard token == generation else { return }
            mylist = page.mylist
            items = page.items
            lastPage = page
            error = nil
        } catch {
            guard token == generation else { return }
            self.error = error.localizedDescription
        }
    }

    /// 続きを読む。読めたらtrue。
    @discardableResult
    private func loadNext() async -> Bool {
        guard !isLoading, let lastPage, lastPage.hasNext else { return false }
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let page = try await account.client.mylist(mylist.id, isOwn: isOwn, sort: sort, page: lastPage.page + 1)
            guard token == generation else { return false }
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            self.lastPage = page
            error = nil
            return true
        } catch {
            if token == generation { self.error = error.localizedDescription }
            return false
        }
    }

    /// 再生を始める前に、残りのページも読む。途中で失敗したら、読めたところまでで始める。
    private func loadAll() async -> [VideoSummary]? {
        guard !isPreparing else { return nil }
        isPreparing = true
        defer { isPreparing = false }
        for _ in 0..<20 where lastPage?.hasNext == true {
            // スクロールによる読み込みと重なったら、終わるのを待つ。
            while isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            guard lastPage?.hasNext == true, await loadNext() else { break }
        }
        return items.isEmpty ? nil : items.map(\.video)
    }

    private func remove(_ item: MylistItem) {
        Task {
            do {
                try await store.remove(item, from: mylist.id, account.client)
                items.removeAll { $0.id == item.id }
                mylist.itemsCount = max(0, mylist.itemsCount - 1)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// マイリストの作成と編集。
struct MylistEditor: View {
    let onSaved: (Mylist) -> Void

    @Environment(AccountStore.self) private var account
    @Environment(MylistStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Mylist
    @State private var isSaving = false
    @State private var error: String?

    init(mylist: Mylist, onSaved: @escaping (Mylist) -> Void) {
        self.onSaved = onSaved
        _draft = State(initialValue: mylist)
    }

    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名前", text: $draft.name)
                    TextField("説明", text: $draft.description, axis: .vertical).lineLimit(3...8)
                }
                Section {
                    Toggle("公開", isOn: $draft.isPublic)
                    Picker("最初の並び順", selection: $draft.defaultSort) {
                        ForEach(MylistSort.all.filter(\.key.canBeDefault), id: \.self) { Text(verbatim: $0.label).tag($0) }
                    }
                } footer: {
                    Text("公開にすると、だれでもこのマイリストを見られます。")
                }
                if let error { Text(verbatim: error).font(.footnote).foregroundStyle(.red) }
            }
            .disabled(isSaving)
            .navigationTitle(draft.id.isEmpty ? "マイリストを作成" : "マイリストを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.disabled(name.isEmpty || isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        draft.name = name
        Task {
            defer { isSaving = false }
            do {
                try await store.save(draft, account.client)
                onSaved(draft)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// 動画をどのマイリストに追加するかを選ぶシート。
struct AddToMylistSheet: View {
    let video: VideoID

    @Environment(AccountStore.self) private var account
    @Environment(MylistStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var savingID: String?
    @State private var added: Set<String> = []
    @State private var error: String?
    @State private var showingEditor = false

    var body: some View {
        NavigationStack {
            List {
                Button { showingEditor = true } label: {
                    Label("マイリストを作成", systemImage: "plus").frame(minHeight: 44)
                }
                if let error { Text(verbatim: error).font(.footnote).foregroundStyle(.red) }
                ForEach(store.mylists) { mylist in
                    Button { add(to: mylist) } label: {
                        HStack {
                            MylistRow(mylist: mylist)
                            Spacer()
                            if savingID == mylist.id {
                                ProgressView()
                            } else if added.contains(mylist.id) {
                                Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel("追加済み")
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(savingID != nil || added.contains(mylist.id))
                }
                ListStatus(error: store.error, isLoading: store.isLoading && store.mylists.isEmpty,
                           isEmpty: store.loaded && store.mylists.isEmpty, empty: "マイリストはまだありません")
            }
            .listStyle(.plain)
            .navigationTitle("マイリストに追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
            .task { await store.loadIfNeeded(account.client) }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showingEditor) { MylistEditor(mylist: Mylist(id: "")) { _ in } }
    }

    private func add(to mylist: Mylist) {
        guard savingID == nil else { return }
        savingID = mylist.id
        Task {
            defer { savingID = nil }
            do {
                try await store.add(video, to: mylist, account.client)
                added.insert(mylist.id)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// 一覧の終わりに出す、エラー、読み込み中、空の表示。
struct ListStatus: View {
    let error: String?
    let isLoading: Bool
    let isEmpty: Bool
    let empty: String

    var body: some View {
        Group {
            if let error {
                Text(verbatim: error).foregroundStyle(.red)
            } else if isLoading {
                ProgressView()
            } else if isEmpty {
                Text(verbatim: empty).foregroundStyle(Theme.secondaryText)
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity)
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.background)
    }
}

extension MylistSort {
    /// サイトの `sort-kinds` の言い方に合わせる。
    var label: String {
        let descending = order == .desc
        let text = switch key {
        case .addedAt: descending ? "登録が新しい順" : "登録が古い順"
        case .title: descending ? "タイトル降順" : "タイトル昇順"
        case .mylistComment: descending ? "メモ降順" : "メモ昇順"
        case .registeredAt: descending ? "投稿日時が新しい順" : "投稿日時が古い順"
        case .viewCount: descending ? "再生数が多い順" : "再生数が少ない順"
        case .lastCommentTime: descending ? "コメントが新しい順" : "コメントが古い順"
        case .commentCount: descending ? "コメント数が多い順" : "コメント数が少ない順"
        case .likeCount: descending ? "いいね！数が多い順" : "いいね！数が少ない順"
        case .mylistCount: descending ? "マイリスト数が多い順" : "マイリスト数が少ない順"
        case .duration: descending ? "再生時間が長い順" : "再生時間が短い順"
        }
        return text
    }
}
