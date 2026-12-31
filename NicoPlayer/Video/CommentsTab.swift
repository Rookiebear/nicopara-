import NicoKit
import SwiftUI

/// コメントの一覧。映像の下を覆うシートで、行を押すとその場面へ移る。
/// With 沉浸式翻译 on, each danmaku gets its translation underneath, fetched on demand for the
/// 20 before and after wherever the user scrolls.
struct CommentsPanel: View {
    enum Sort: String, CaseIterable {
        case timeline = "再生時間順"
        case hot = "人気"
        case newest = "新着"
    }

    let page: VideoPageModel
    /// The danmaku to list, with NG / pools already filtered (弹幕设置 → 屏蔽).
    let comments: [NicoComment]
    let onSeek: (Double) -> Void
    let onClose: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(TranslationStore.self) private var translator
    @State private var sort = Sort.timeline

    private var sorted: [NicoComment] {
        switch sort {
        case .hot: comments.sorted { ($0.nicoruCount, $0.vposMs) > ($1.nicoruCount, $1.vposMs) }
        case .newest: comments.sorted { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
        case .timeline: comments
        }
    }

    var body: some View {
        let shown = sorted
        VStack(spacing: 0) {
            header
            List {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, comment in
                    Button { onSeek(Double(comment.vposMs) / 1000) } label: {
                        CommentRow(comment: comment, translation: translation(of: comment))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(CommentRow.background(nicoru: comment.nicoruCount))
                    .onAppear { translateAround(index, in: shown) }
                }
                if !page.commentsLoaded {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let error = page.commentsError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                } else if comments.isEmpty {
                    Text("コメントはまだありません").font(.footnote).foregroundStyle(.secondary)
                }
                if settings.translationEnabled, let error = translator.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
        }
        .background(Theme.background)
        .accessibilityAction(.escape) { onClose() }
    }

    /// つまみ、件数、並べ替え、閉じるボタン。ここを下へ引いても閉じる。
    private var header: some View {
        VStack(spacing: 0) {
            Capsule().fill(Theme.secondaryText).frame(width: 40, height: 4).padding(.top, 8)
            HStack(spacing: 8) {
                Text("コメント").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if page.commentsLoaded {
                    Text(verbatim: comments.count.formatted()).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Menu {
                    Picker("並び替え", selection: $sort) {
                        ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: sort.rawValue)
                        Image(systemName: "arrowtriangle.down.fill").imageScale(.small)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.text)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("閉じる")
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
        }
        .background(Theme.surface)
        .gesture(
            DragGesture(minimumDistance: 12).onEnded { value in
                if value.translation.height > 48 { onClose() }
            }
        )
    }

    private func translation(of comment: NicoComment) -> String? {
        guard settings.translationEnabled else { return nil }
        return translator.translation(of: comment.body, to: settings.translationTarget)
    }

    /// Translates the 20 danmaku before and after `index` that are not cached yet.
    private func translateAround(_ index: Int, in comments: [NicoComment]) {
        guard settings.translationEnabled else { return }
        let target = settings.translationTarget
        if translator.isTranslated(comments[index].body, to: target) { return }
        let range = max(0, index - 20)..<min(comments.count, index + 21)
        let texts = comments[range].map(\.body)
        Task { await translator.request(texts, to: target) }
    }
}

private struct CommentRow: View {
    let comment: NicoComment
    let translation: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: comment.body).font(.subheadline).foregroundStyle(Theme.text)
                if let translation {
                    Text(verbatim: translation).font(.footnote).foregroundStyle(metaColor)
                }
                HStack(spacing: 12) {
                    Text(verbatim: PlayerModel.format(Double(comment.vposMs) / 1000)).monospacedDigit()
                    if let date = comment.postedAt {
                        Text(verbatim: date.formatted(date: .numeric, time: .omitted))
                    }
                    if comment.fork == "owner" { Text("投稿者") }
                }
                .font(.footnote)
                .foregroundStyle(metaColor)
            }
            Spacer(minLength: 0)
            if comment.nicoruCount > 0 {
                StatLabel(icon: "hand.thumbsup", value: "\(comment.nicoruCount)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(metaColor)
            }
        }
        .contentShape(.rect)
    }

    /// 黄色い背景の上では、灰色の文字が読みにくいので本文と同じ色にする。
    private var metaColor: Color { comment.nicoruCount > 0 ? Theme.text : Theme.secondaryText }

    /// ニコるの数が多いほど、黄色を濃くする。文字が読める濃さで止める。
    static func background(nicoru: Int) -> some View {
        Theme.background.overlay(Theme.paid.opacity(nicoru > 0 ? min(0.05 * log2(Double(nicoru) + 1), 0.25) : 0))
    }
}

/// A series (合集) in order, the current video highlighted.
struct SeriesView: View {
    let series: SeriesRef
    let current: VideoID?

    @Environment(AccountStore.self) private var account
    @Environment(Router.self) private var router
    @Environment(\.currentTab) private var currentTab
    @State private var isPreparing = false
    @State private var entries: [SeriesPage.Entry] = []
    @State private var lastPage: SeriesPage?
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        List {
            if let lastPage {
                Text("全 \(lastPage.totalCount) 本").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                NavigationLink(value: entry.video.id) {
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(entry.order)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(entry.id == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .frame(width: 30, alignment: .trailing)
                        VideoRow(video: entry.video)
                    }
                }
                .listRowBackground(entry.id == current ? Rectangle().fill(.tint.opacity(0.12)) : nil)
                .onAppear {
                    if entry.id == entries.last?.id { Task { await loadNext() } }
                }
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.footnote)
            } else if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .listStyle(.plain)
        .navigationTitle(series.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { Task { await playAll() } } label: {
                if isPreparing { ProgressView() } else { Label("連続再生", systemImage: "play.square.stack") }
            }
            .disabled(entries.isEmpty || isPreparing)
        }
        .task { if lastPage == nil { await load(page: 1) } }
    }

    /// 残りのページを読んでから、今の動画(なければ先頭)から順に再生する。
    private func playAll() async {
        isPreparing = true
        defer { isPreparing = false }
        for _ in 0..<20 where lastPage?.canLoadMore == true {
            while isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            let count = entries.count
            await loadNext()
            if entries.count == count { break }
        }
        var ids: [VideoID] = []
        for entry in entries where !ids.contains(entry.video.id) { ids.append(entry.video.id) }
        guard let start = current.flatMap({ ids.contains($0) ? $0 : nil }) ?? ids.first else { return }
        router.push(QueuedVideo(id: start, queue: PlaybackQueue(title: series.title, ids: ids)), in: currentTab)
    }

    private func loadNext() async {
        guard let lastPage, lastPage.canLoadMore else { return }
        await load(page: lastPage.page + 1)
    }

    private func load(page: Int) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await account.client.series(series.id, page: page)
            entries = page == 1 ? result.entries : entries + result.entries
            lastPage = result
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
