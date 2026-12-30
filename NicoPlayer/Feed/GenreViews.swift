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
                GenreRankingView(genre: selected, term: term)
                    .id(selected.key)
            } else if let error {
                ContentUnavailableView {
                    Label("排行榜", systemImage: "crown")
                } description: {
                    Text(verbatim: error)
                } actions: {
                    Button("重试") { Task { await load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle("排行榜")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("时间", selection: $term) {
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

    private func genreBar(_ selected: RankingGenre) -> some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(shown) { genre in
                            UnderlineTab(title: genre.chineseName, isSelected: genre == selected) {
                                selectedKey = genre.key
                            }
                            .id(genre.key)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                .onAppear { proxy.scrollTo(selected.key, anchor: .center) }
                .onChange(of: selected.key) { proxy.scrollTo(selected.key, anchor: .center) }
            }
            Divider().frame(height: 44)
            Menu {
                Picker("选择分区", selection: Binding(get: { selected.key }, set: { selectedKey = $0 })) {
                    ForEach(shown) { Label($0.chineseName, systemImage: $0.symbol).tag($0.key) }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("选择分区")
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

/// 1つのジャンルのランキング。
private struct GenreRankingView: View {
    let genre: RankingGenre
    let term: RankingTerm

    @Environment(AccountStore.self) private var account
    @State private var tag: String?
    @State private var videos: [VideoSummary] = []
    @State private var lastPage: RankingPage?
    @State private var isLoading = false
    @State private var error: String?
    @State private var loadedKey: String?

    private var key: String { "\(term.rawValue)|\(tag ?? "")" }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    VStack(alignment: .leading, spacing: 8) {
                        rankLabel(index + 1)
                        VideoLargeCard(video: video)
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
                        Text("这个时间范围里没有视频").foregroundStyle(Theme.secondaryText)
                    }
                }
                .font(.footnote)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
        }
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
                FilterChip(title: L("全部"), isSelected: tag == nil) { tag = nil }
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
            if rank <= 3 { Image(systemName: "crown.fill").font(.headline) }
            Text(verbatim: "\(rank)").font(.title.bold().monospacedDigit())
        }
        .foregroundStyle(Theme.rank(rank))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(format: L("第 %lld 名"), rank)))
    }

    private func reload() async {
        loadedKey = key
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await account.client.ranking(genre.key, term: term, tag: tag)
            videos = page.videos
            lastPage = page
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadNext() async {
        guard !isLoading, let lastPage, lastPage.hasNext else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await account.client.ranking(genre.key, term: term, tag: tag, page: lastPage.page + 1)
            let known = Set(videos.map(\.id))
            videos += page.videos.filter { !known.contains($0.id) }
            self.lastPage = page
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension RankingTerm {
    /// The site's 毎時 / 24時間 / 週間 / 月間 / 全期間.
    var label: String { L(chineseLabel) }

    private var chineseLabel: String {
        switch self {
        case .hour: "每小时"
        case .day: "24小时"
        case .week: "每周"
        case .month: "每月"
        case .total: "全部"
        }
    }
}

extension RankingGenre {
    /// Chinese name and SF Symbol by the site's label; unknown genres keep their own name.
    private static let names: [String: (String, String)] = [
        "総合": ("综合", "square.grid.2x2"),
        "ゲーム": ("游戏", "gamecontroller"),
        "アニメ": ("动画", "sparkles.tv"),
        "ボカロ": ("VOCALOID", "music.mic"),
        "音声合成実況・解説・劇場": ("合成音声实况・解说・剧场", "waveform"),
        "エンタメ": ("娱乐", "theatermasks"),
        "音楽": ("音乐", "music.note"),
        "歌ってみた": ("翻唱", "mic"),
        "踊ってみた": ("舞蹈", "figure.dance"),
        "演奏してみた": ("演奏", "guitars"),
        "解説・講座": ("解说・讲座", "graduationcap"),
        "料理": ("料理", "fork.knife"),
        "旅行・アウトドア": ("旅行・户外", "tent"),
        "自然": ("自然", "leaf"),
        "乗り物": ("交通工具", "car"),
        "技術・工作": ("技术・手工", "hammer"),
        "社会・政治・時事": ("社会・政治・时事", "newspaper"),
        "MMD": ("MMD", "cube"),
        "VTuber": ("VTuber", "person.crop.square"),
        "ラジオ": ("电台", "radio"),
        "スポーツ": ("体育", "sportscourt"),
        "動物": ("动物", "pawprint"),
        "その他": ("其他", "ellipsis.circle"),
        "例のソレ": ("例のソレ", "eye.slash"),
    ]

    /// Name in the app's language (Japanese shows the site's own name).
    var chineseName: String { Self.names[label].map { L($0.0) } ?? label }
    var symbol: String { Self.names[label]?.1 ?? (isImmoral ? "eye.slash" : "square.grid.2x2") }
}
