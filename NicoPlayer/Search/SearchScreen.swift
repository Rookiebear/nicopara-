import NicoKit
import SwiftUI

/// 検索タブ。最初の画面は保存した検索と履歴、`submitted` があれば、その結果を出す。
/// 検索するたびに結果の画面を積むので、左端からのスワイプで一つ前の結果に戻れる。
/// 動画のリンクや `sm…` の番号を入れると、その動画を開ける。
struct SearchScreen: View {
    @Environment(Router.self) private var router
    @Environment(SearchHistoryStore.self) private var history
    @Environment(\.currentTab) private var currentTab
    @Environment(\.dismiss) private var dismiss
    private let submitted: SearchQuery?
    @State private var text: String
    @State private var mode: SearchQuery.Mode
    /// 検索タブで、この画面が何枚目か。
    @State private var level: Int?
    @FocusState private var isEditing: Bool

    /// 中身を残しておく、手前の画面の枚数。
    private static let keptPages = 10

    /// 何枚も検索を重ねて、ずっと奥に隠れた画面か。
    private var isFarBehind: Bool {
        guard let level else { return false }
        return router.searchPath.count - level > Self.keptPages
    }

    init(submitted: SearchQuery? = nil) {
        self.submitted = submitted
        _text = State(initialValue: submitted?.text ?? "")
        _mode = State(initialValue: submitted?.mode ?? .keyword)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The video a pasted link or ID points to; nil for ordinary search words.
    private var linkedVideo: VideoID? {
        guard let id = VideoID(parsing: trimmed) else { return nil }
        let isLink = trimmed.contains("nicovideo.jp/watch/") || trimmed.contains("nico.ms/")
        return isLink || trimmed == id.rawValue ? id : nil
    }

    /// 貼り付けたリンクが指すマイリスト。
    private var linkedMylist: Mylist? { Mylist.id(inLink: trimmed).map { Mylist(id: $0) } }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            if isEditing, let linkedMylist {
                Button { open(linkedMylist) } label: {
                    Label("マイリスト \(linkedMylist.id) を開く", systemImage: "folder")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 16)
                }
            }
            if isEditing, let linkedVideo {
                Button { open(linkedVideo) } label: {
                    Label("動画 \(linkedVideo.rawValue) を開く", systemImage: "play.rectangle")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 16)
                }
            }
            ZStack {
                // 入力の途中でも結果は残しておき、やめたときや戻ってきたときに同じ位置から見られるようにする。
                if isFarBehind {
                    // 重ねすぎて重くならないよう、奥の結果は片付ける。近くまで戻ると読み直す。
                    Color.clear
                } else if let submitted {
                    SearchResultsView(initial: submitted).accessibilityHidden(isEditing)
                } else {
                    SearchHistoryList { run($0) }
                }
                if isEditing { typingHelp }
            }
            .frame(maxHeight: .infinity)
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            if isEditing || submitted != nil { modeSwitch }
        }
        .navigationTitle("検索")
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if level == nil { level = router.searchPath.count } }
    }

    /// 入力の途中に、結果や履歴の上に重ねる一覧。何も打っていなければ履歴、打っていれば予測候補。
    @ViewBuilder private var typingHelp: some View {
        if trimmed.isEmpty {
            if submitted != nil {
                SearchHistoryList { run($0) }.background(Theme.background)
            }
        } else if linkedVideo == nil, linkedMylist == nil {
            SuggestionList(typed: trimmed, onSelect: submit) { text = $0 }.background(Theme.background)
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            if submitted != nil || isEditing {
                Button {
                    // 入力の途中なら入力をやめるだけ、そうでなければ一つ前の画面へ戻る。
                    if isEditing { stopTyping() } else { dismiss() }
                } label: {
                    Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("戻る")
            }
            HStack(spacing: 0) {
                TextField("キーワード・タグを入力", text: $text)
                    .font(.body)
                    .focused($isEditing)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit {
                        if let linkedVideo {
                            open(linkedVideo)
                        } else if let linkedMylist {
                            open(linkedMylist)
                        } else {
                            submit(trimmed)
                        }
                    }
                if !text.isEmpty {
                    Button {
                        text = ""
                        isEditing = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("消去")
                }
            }
            .padding(.leading, 12)
            .frame(minHeight: 44)
            .background(Theme.surface, in: .rect(cornerRadius: 6))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// 画面の下に浮かせる「キーワード / タグ」。結果が出ているときは、同じ言葉で検索し直す。
    private var modeSwitch: some View {
        HStack(spacing: 0) {
            modeButton(.keyword, icon: "character.bubble")
            modeButton(.tag, icon: "tag.fill")
        }
        .background(Theme.chip, in: .capsule)
        .padding(.bottom, 8)
    }

    private func modeButton(_ value: SearchQuery.Mode, icon: String) -> some View {
        Button {
            guard mode != value else { return }
            mode = value
            if !isEditing, let submitted { submit(submitted.text) }
        } label: {
            Label(value.label, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(mode == value ? Color.white : Theme.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(mode == value ? Theme.accentFill : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    private func submit(_ words: String) {
        guard !words.isEmpty else { return }
        // 今出ている結果と同じ検索なら、画面を増やさない。
        if let submitted, submitted.text == words, submitted.mode == mode {
            stopTyping()
        } else {
            run(SearchOptions.query(mode: mode, text: words))
        }
    }

    private func run(_ query: SearchQuery) {
        history.record(query)
        router.push(query, in: currentTab)
        stopTyping()
    }

    /// 入力をやめ、検索欄をこの画面の検索語に戻す。
    private func stopTyping() {
        isEditing = false
        text = submitted?.text ?? ""
        mode = submitted?.mode ?? mode
    }

    private func open(_ mylist: Mylist) {
        isEditing = false
        router.push(Route.mylist(mylist, isOwn: false), in: currentTab)
    }

    private func open(_ video: VideoID) {
        isEditing = false
        router.push(video, in: currentTab)
    }
}

/// 保存した検索と検索履歴。行を押すと、そのときの条件で検索する。
private struct SearchHistoryList: View {
    let onSelect: (SearchQuery) -> Void

    @Environment(SearchHistoryStore.self) private var store
    @State private var isEditing = false
    @State private var showingLimit = false
    @State private var confirmingClear = false

    var body: some View {
        List {
            if !store.saved.isEmpty {
                heading("保存した検索") {
                    Text(verbatim: "\(store.saved.count)/\(SearchHistoryStore.savedLimit)")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                ForEach(store.saved, id: \.self) { row($0, canDelete: false) }
            }
            if !store.history.isEmpty {
                heading("検索履歴") {
                    Button(isEditing ? "完了" : "編集") { isEditing.toggle() }
                        .font(.subheadline)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(Theme.text)
                }
                if isEditing {
                    Button("検索履歴をすべて削除", role: .destructive) { confirmingClear = true }
                        .frame(minHeight: 44)
                        .listRowBackground(Theme.background)
                }
                ForEach(store.history, id: \.self) { row($0, canDelete: isEditing) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if store.saved.isEmpty, store.history.isEmpty {
                ContentUnavailableView("ニコニコを検索", systemImage: "magnifyingglass",
                                       description: Text("動画リンクを貼るか sm 番号を入力すると直接開けます。"))
            }
        }
        .alert("保存できる検索は10件までです", isPresented: $showingLimit) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("先に、保存した検索のピンを1つ外してください。")
        }
        .confirmationDialog("検索履歴をすべて削除しますか？", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("検索履歴をすべて削除", role: .destructive) {
                store.clearHistory()
                isEditing = false
            }
        }
    }

    private func heading(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            Text(title).font(.title3.bold()).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .padding(.top, 16)
        .listRowBackground(Theme.background)
    }

    private func row(_ query: SearchQuery, canDelete: Bool) -> some View {
        HStack(spacing: 0) {
            Button { onSelect(query) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: query.text).font(.body).foregroundStyle(Theme.text).lineLimit(1)
                    Text(verbatim: query.conditionLabel)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            if canDelete {
                Button { store.removeFromHistory(query) } label: {
                    Image(systemName: "trash").foregroundStyle(.red).frame(width: 44, height: 44).contentShape(.rect)
                }
                .accessibilityLabel("削除")
            } else {
                let saved = store.isSaved(query)
                Button {
                    if !store.toggleSaved(query) { showingLimit = true }
                } label: {
                    Image(systemName: "pin.fill")
                        .rotationEffect(.degrees(45))
                        .foregroundStyle(saved ? Theme.accent : Theme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel(saved ? "検索の保存を解除" : "検索を保存")
            }
        }
        // 1行にボタンが2つあるので、それぞれだけが反応するようにする。
        .buttonStyle(.borderless)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 8))
        .listRowBackground(Theme.background)
    }
}

/// 入力の途中で出す予測候補。行を押すと検索し、右の矢印を押すと検索欄に入れるだけで続きを打てる。
private struct SuggestionList: View {
    let typed: String
    let onSelect: (String) -> Void
    let onFill: (String) -> Void

    @Environment(AccountStore.self) private var account
    @State private var words: [String] = []
    @State private var error: String?

    var body: some View {
        List {
            ForEach(words, id: \.self) { row($0) }
            if let error {
                Text(verbatim: error).font(.footnote).foregroundStyle(.red).listRowBackground(Theme.background)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // キーボードを閉じると候補も消えるので、スクロールでは閉じない。
        .scrollDismissesKeyboard(.never)
        .task(id: typed) {
            // 打っている間は待ち、手が止まってから聞く。
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                let found = try await account.client.searchSuggestions(typed)
                guard !Task.isCancelled else { return }
                var seen = Set<String>()
                words = found.filter { seen.insert($0).inserted }
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                words = []
                self.error = error.localizedDescription
            }
        }
    }

    private func row(_ word: String) -> some View {
        HStack(spacing: 0) {
            Button { onSelect(word) } label: {
                Text(verbatim: word)
                    .font(.subheadline)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            Button { onFill(word) } label: {
                Image(systemName: "arrow.up.left")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("「\(word)」を検索欄に入れる")
        }
        // 1行にボタンが2つあるので、それぞれだけが反応するようにする。
        .buttonStyle(.borderless)
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Theme.background)
        .listRowSeparatorTint(Theme.separator)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

/// 1回の検索の結果。並べ替えと絞り込みを変えると最初から読み直し、次の検索にも引き継ぐ。
struct SearchResultsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(SearchHistoryStore.self) private var history
    @State private var query: SearchQuery
    @State private var videos: [VideoSummary] = []
    @State private var lastPage: SearchPage?
    @State private var isLoading = false
    @State private var error: String?
    @State private var showingFilters = false
    @State private var loadedKey: TaskKey?
    /// 条件を変えて読み直したとき、前の読み込みの結果を捨てるための番号。
    @State private var generation = 0
    @State private var isPreparing = false
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab

    init(initial: SearchQuery) {
        _query = State(initialValue: initial)
    }

    var body: some View {
        let queue = PlaybackQueue(title: queueTitle, videos: videos, isContinuous: false)
        VStack(spacing: 0) {
            resultBar
            List {
                if let tags = lastPage?.relatedTags, !tags.isEmpty {
                    relatedTags(tags)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Theme.background)
                }
                ForEach(videos) { video in
                    VideoListRow(video: video, queue: queue)
                        .onAppear {
                            if video.id == videos.last?.id { Task { await loadNext() } }
                        }
                }
                Group {
                    if let error {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: error).foregroundStyle(.red).font(.footnote)
                            Button("再試行") {
                                Task {
                                    if videos.isEmpty { await reload() } else { await loadNext() }
                                }
                            }
                        }
                    } else if isLoading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if lastPage?.totalCount == 0 {
                        Text("見つかりませんでした").font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Theme.background)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .contentMargins(.top, 0, for: .scrollContent)
            .refreshable { await reload() }
        }
        .background(Theme.background)
        // Reload when the query or login changes, but not when coming back from a video.
        .task(id: TaskKey(query: query, loggedIn: account.isLoggedIn)) {
            let key = TaskKey(query: query, loggedIn: account.isLoggedIn)
            if loadedKey != key { await reload() }
        }
        .onChange(of: query) {
            SearchOptions.remember(query)
            history.record(query)
        }
        .sheet(isPresented: $showingFilters) { SearchFilterSheet(query: $query) }
    }

    /// Reload when the query changes, or when logging in/out (おすすめ is personal).
    private struct TaskKey: Equatable {
        var query: SearchQuery
        var loggedIn: Bool
    }

    private var queueTitle: String { "「\(query.text)」の検索結果" }

    /// 100件ほど読んでから、今の並び順で先頭から続けて再生する。
    private func playAll() async {
        isPreparing = true
        defer { isPreparing = false }
        let key = loadedKey
        while videos.count < 100, lastPage?.canLoadMore == true {
            while isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            let count = videos.count
            await loadNext()
            if videos.count == count { break }
        }
        // 待っている間に条件が変わったら、始めない。
        guard key == loadedKey, let first = videos.first else { return }
        router.push(QueuedVideo(id: first.id, queue: PlaybackQueue(title: queueTitle, videos: videos, isContinuous: true)),
                    in: currentTab)
    }

    /// 件数、並べ替え、絞り込み、連続再生。
    private var resultBar: some View {
        HStack(spacing: 0) {
            if let lastPage {
                Text("\(lastPage.totalCount.formatted()) 件")
                    .font(.footnote)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Menu {
                Picker("並び替え", selection: sorting) {
                    ForEach(SearchSorting.all, id: \.self) { Text(verbatim: $0.label).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: sorting.wrappedValue.label).lineLimit(1)
                    Image(systemName: "arrowtriangle.down.fill").imageScale(.small)
                }
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .padding(.trailing, 12)
            Divider().frame(height: 24)
            Button { showingFilters = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(query.hasFilters ? Theme.accent : Theme.text)
                    .overlay(alignment: .topTrailing) {
                        // 色だけに頼らず、点でも絞り込み中だと示す。
                        if query.hasFilters { Circle().fill(Theme.accent).frame(width: 8, height: 8).offset(x: 6, y: -4) }
                    }
                    .frame(width: 48, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(query.hasFilters ? "絞り込み（適用中）" : "絞り込み")
            Button { Task { await playAll() } } label: {
                VStack(spacing: 2) {
                    Image(systemName: "play.square.stack").font(.subheadline)
                    Text("連続再生").font(.footnote).lineLimit(1).fixedSize()
                }
                .foregroundStyle(Theme.text)
                .opacity(isPreparing ? 0 : 1)
                .overlay { if isPreparing { ProgressView() } }
                .padding(.horizontal, 8)
                .frame(minWidth: 64, minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(videos.isEmpty || isPreparing)
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .background(Theme.surface)
    }

    private var sorting: Binding<SearchSorting> {
        Binding(
            get: { SearchSorting(key: query.sort, order: query.sort.isOrderable ? query.order : .desc) },
            set: { value in
                // 2つを続けて変えると読み直しが2回走るので、まとめて入れ替える。
                var changed = query
                changed.sort = value.key
                changed.order = value.order
                query = changed
            }
        )
    }

    private func relatedTags(_ tags: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    NavigationLink(value: SearchOptions.query(mode: .tag, text: tag)) {
                        Label { Text(verbatim: tag) } icon: { Image(systemName: "tag") }
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(Theme.chip, in: .capsule)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
    }

    // MARK: Loading

    private func reload() async {
        loadedKey = TaskKey(query: query, loggedIn: account.isLoggedIn)
        generation += 1
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let page = try await account.client.search(query)
            guard token == generation else { return }
            videos = page.videos
            lastPage = page
            error = nil
        } catch {
            guard token == generation else { return }
            // 読み込みの途中で画面を離れたときは、戻ったときに読み直す。
            if Task.isCancelled {
                loadedKey = nil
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
            let page = try await account.client.search(query, page: lastPage.page + 1)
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

/// 絞り込み。「適用」を押すまで検索し直さない。
private struct SearchFilterSheet: View {
    @Binding var query: SearchQuery
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SearchQuery
    @State private var useStart = false
    @State private var useEnd = false
    @State private var start = Date()
    @State private var end = Date()

    init(query: Binding<SearchQuery>) {
        _query = query
        _draft = State(initialValue: query.wrappedValue)
    }

    private static var japan: Date.ISO8601FormatStyle {
        var style = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        style = style.year().month().day().dateSeparator(.dash)
        return style
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    optionPicker("動画種別", $draft.kind, SearchQuery.Kind.allCases, \.label)
                    optionPicker("再生時間", $draft.length, SearchQuery.LengthRange.allCases, \.label)
                    optionPicker("投稿日時", $draft.posted, SearchQuery.PostedRange.allCases, \.label)
                    optionPicker("ジャンル", $draft.genre, SearchQuery.Genre.allCases, \.label)
                }
                Section {
                    Toggle("開始日", isOn: $useStart)
                    if useStart {
                        DatePicker("開始", selection: $start, in: ...Date(), displayedComponents: .date)
                    }
                    Toggle("終了日", isOn: $useEnd)
                    if useEnd {
                        DatePicker("終了", selection: $end, in: ...Date(), displayedComponents: .date)
                    }
                } footer: {
                    Text("日本時間の投稿日で絞り込みます（Web版の開始日・終了日と同じ）。")
                }
                Section {
                    Button("絞り込みをリセット") {
                        draft.kind = .any
                        draft.length = .any
                        draft.posted = .any
                        draft.genre = .all
                        useStart = false
                        useEnd = false
                    }
                }
            }
            .navigationTitle("絞り込み")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("適用") {
                        draft.startDate = useStart ? start.formatted(Self.japan) : nil
                        draft.endDate = useEnd ? end.formatted(Self.japan) : nil
                        query = draft
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let s = query.startDate, let date = try? Self.japan.parse(s) { useStart = true; start = date }
                if let e = query.endDate, let date = try? Self.japan.parse(e) { useEnd = true; end = date }
            }
        }
        .presentationDetents([.large])
    }

    private func optionPicker<Option: Hashable>(
        _ title: LocalizedStringKey, _ selection: Binding<Option>, _ cases: [Option], _ label: KeyPath<Option, String>
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(cases, id: \.self) { Text(verbatim: $0[keyPath: label]).tag($0) }
        }
    }
}
