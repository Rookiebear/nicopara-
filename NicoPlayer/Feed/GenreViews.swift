import NicoKit
import SwiftUI

/// ランキング。上にジャンルのタブと人気タグ、下に順位つきの大きいカードを並べる。
/// 成人向けのジャンル(例のソレ)は、ログインしていて、サイトが返したときだけ出す。
struct RankingView: View {
    @Environment(AccountStore.self) private var account
    @AppStorage("rankingTerm") private var term = RankingTerm.day
    @AppStorage("rankingGenre") private var selectedKey = ""
    @State private var genres: [RankingGenre] = []
    @State private var loadedSession: String??
    @State private var error: String?

    private var shown: [RankingGenre] {
        account.isLoggedIn ? genres : genres.filter { !$0.isImmoral }
    }

    private var selected: RankingGenre? {
        shown.first { $0.key == selectedKey } ?? shown.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if let selected {
                genreBar(selected)
                pages(selected)
            } else if let error {
                ContentUnavailableView {
                    Label("ランキング", systemImage: "crown")
                } description: {
                    Text(verbatim: error)
                } actions: {
                    Button("再試行") { Task { await load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle("ランキング")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("期間", selection: $term) {
                        ForEach(RankingTerm.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.down")
                        Text(verbatim: term.label)
                    }
                    .font(.subheadline)
                }
            }
        }
        .task(id: account.client.userSession) {
            if loadedSession != .some(account.client.userSession) { await load() }
        }
    }

    /// ジャンルごとのページ。横になぞると隣のジャンルへ移る。
    private func pages(_ selected: RankingGenre) -> some View {
        GeometryReader { geometry in
            TabView(selection: Binding(get: { selected.key }, set: { selectedKey = $0 })) {
                ForEach(shown) { genre in
                    // 一覧は下部タブの裏まで伸ばし、最後の動画が隠れない分だけ下を空ける。
                    GenreRankingView(genre: genre, term: term, bottomMargin: geometry.safeAreaInsets.bottom)
                        .tag(genre.key)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private func genreBar(_ selected: RankingGenre) -> some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(shown) { genre in
                            UnderlineTab(title: genre.name, isSelected: genre == selected) {
                                selectedKey = genre.key
                            }
                            .id(genre.key)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                .onAppear { proxy.scrollTo(selected.key, anchor: .center) }
                .onChange(of: selected.key) {
                    withAnimation { proxy.scrollTo(selected.key, anchor: .center) }
                }
            }
            Divider().frame(height: 44)
            Menu {
                Picker("ジャンルを選ぶ", selection: Binding(get: { selected.key }, set: { selectedKey = $0 })) {
                    ForEach(shown) { Label($0.name, systemImage: $0.symbol).tag($0.key) }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("ジャンルを選ぶ")
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1).allowsHitTesting(false) }
    }

    private func load() async {
        loadedSession = .some(account.client.userSession)
        do {
            genres = try await account.client.rankingGenres()
            error = nil
        } catch {
            self.error = error.localizedDescription
            loadedSession = nil
        }
    }
}

/// 動画の詳細から開く、1つのジャンルだけのランキング。
struct GenreRankingPage: View {
    let key: String?
    let label: String

    @Environment(AccountStore.self) private var account
    @AppStorage("rankingTerm") private var term = RankingTerm.day
    @State private var genre: RankingGenre?
    @State private var error: String?

    var body: some View {
        Group {
            if let genre {
                GenreRankingView(genre: genre, term: term, bottomMargin: 0)
            } else if let error {
                ContentUnavailableView("ランキングを開けませんでした", systemImage: "crown", description: Text(verbatim: error))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle(Text(verbatim: "\(genre?.label ?? label)ランキング"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if genre == nil { await load() } }
    }

    private func load() async {
        do {
            let genres = try await account.client.rankingGenres().filter { account.isLoggedIn || !$0.isImmoral }
            genre = RankingGenre.find(key: key, label: label, in: genres)
            error = genre == nil ? "「\(label)」のランキングはありません。" : nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// 1つのジャンルのランキング。
private struct GenreRankingView: View {
    let genre: RankingGenre
    let term: RankingTerm
    let bottomMargin: CGFloat

    @Environment(AccountStore.self) private var account
    @State private var tag: String?
    @State private var videos: [VideoSummary] = []
    @State private var lastPage: RankingPage?
    @State private var isLoading = false
    @State private var error: String?
    @State private var loadedKey: String?
    /// 期間やタグを変えて読み直したとき、前の読み込みの結果を捨てるための番号。
    @State private var generation = 0

    private var key: String { "\(term.rawValue)|\(tag ?? "")" }

    var body: some View {
        let queue = PlaybackQueue(title: "\(genre.name)のランキング", videos: videos, isContinuous: false)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    VStack(alignment: .leading, spacing: 8) {
                        rankLabel(index + 1)
                        VideoLargeCard(video: video, queue: queue)
                    }
                    .onAppear {
                        if video.id == videos.last?.id { Task { await loadNext() } }
                    }
                }
                Group {
                    if let error {
                        Text(verbatim: error).foregroundStyle(.red)
                    } else if isLoading {
                        ProgressView()
                    } else if lastPage != nil, videos.isEmpty {
                        Text("この期間の動画はありません").foregroundStyle(Theme.secondaryText)
                    }
                }
                .font(.footnote)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
        }
        .contentMargins(.bottom, bottomMargin, for: .scrollContent)
        .refreshable { await reload() }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !genre.trendTags.isEmpty { tagBar }
        }
        // 期間かタグが変わったときだけ読み直す。動画から戻ったときは読み直さない。
        .task(id: key) { if loadedKey != key { await reload() } }
    }

    private var tagBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "すべて", isSelected: tag == nil) { tag = nil }
                ForEach(genre.trendTags, id: \.self) { name in
                    FilterChip(title: name, isSelected: tag == name) { tag = name }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.background)
    }

    private func rankLabel(_ rank: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "crown.fill").font(.headline)
            Text(verbatim: "\(rank)").font(.title.bold().monospacedDigit())
        }
        .foregroundStyle(Theme.rank(rank))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(rank)位"))
    }

    private func reload() async {
        loadedKey = key
        generation += 1
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let page = try await account.client.ranking(genre.key, term: term, tag: tag)
            guard token == generation else { return }
            videos = page.videos
            lastPage = page
            error = nil
        } catch {
            guard token == generation else { return }
            // 読み込みの途中で隣のジャンルへ移ったときは、戻ったときに読み直す。
            if Task.isCancelled {
                loadedKey = nil
                return
            }
            self.error = error.localizedDescription
        }
    }

    private func loadNext() async {
        guard !isLoading, let lastPage, lastPage.hasNext else { return }
        let token = generation
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let page = try await account.client.ranking(genre.key, term: term, tag: tag, page: lastPage.page + 1)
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

extension RankingTerm {
    /// The site's 毎時 / 24時間 / 週間 / 月間 / 全期間.
    var label: String {
        switch self {
        case .hour: "毎時"
        case .day: "24時間"
        case .week: "週間"
        case .month: "月間"
        case .total: "すべて"
        }
    }
}

extension RankingGenre {
    /// サイトのジャンル名に付けるアイコン。知らないジャンルには共通のアイコンを使う。
    private static let symbols: [String: String] = [
        "総合": "square.grid.2x2",
        "ゲーム": "gamecontroller",
        "アニメ": "sparkles.tv",
        "ボカロ": "music.mic",
        "音声合成実況・解説・劇場": "waveform",
        "エンタメ": "theatermasks",
        "音楽": "music.note",
        "歌ってみた": "mic",
        "踊ってみた": "figure.dance",
        "演奏してみた": "guitars",
        "解説・講座": "graduationcap",
        "料理": "fork.knife",
        "旅行・アウトドア": "tent",
        "自然": "leaf",
        "乗り物": "car",
        "技術・工作": "hammer",
        "社会・政治・時事": "newspaper",
        "MMD": "cube",
        "VTuber": "person.crop.square",
        "ラジオ": "radio",
        "スポーツ": "sportscourt",
        "動物": "pawprint",
        "その他": "ellipsis.circle",
        "例のソレ": "eye.slash",
    ]

    var name: String { label }
    var symbol: String { Self.symbols[label] ?? (isImmoral ? "eye.slash" : "square.grid.2x2") }
}
