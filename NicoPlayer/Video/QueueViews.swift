import NicoKit
import SwiftUI

/// 動画を開くリンク。`queue` があれば、開いた先でその並びの前後の動画へ移れる。
struct VideoLink<Content: View>: View {
    let id: VideoID
    let queue: PlaybackQueue?
    @ViewBuilder let label: () -> Content

    var body: some View {
        if let queue {
            NavigationLink(value: QueuedVideo(id: id, queue: queue), label: label)
        } else {
            NavigationLink(value: id, label: label)
        }
    }
}

/// 動画ページの下端に浮かべる「次：題名」の帯。押すと並びを開く。
struct NextVideoBar: View {
    let queue: PlaybackQueue
    let current: VideoID
    let onSelect: (VideoID) -> Void

    @State private var showingQueue = false

    var body: some View {
        Button { showingQueue = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.square.stack").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    if let next = queue.item(1, from: current) {
                        Text(verbatim: "次：\(next.title)").font(.subheadline.weight(.semibold)).lineLimit(1)
                    } else {
                        Text("リストの最後の動画です").font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    Text(verbatim: "\(queue.title)・\(queue.items.count)件")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.subheadline)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(Theme.chip, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("再生リストを開きます")
        .sheet(isPresented: $showingQueue) {
            QueueSheet(queue: queue, current: current) { id in
                showingQueue = false
                if id != current { onSelect(id) }
            }
        }
    }
}

/// 並んでいる動画の一覧。今の動画の位置から表示し、押すとその動画へ移る。
private struct QueueSheet: View {
    let queue: PlaybackQueue
    let current: VideoID
    let onSelect: (VideoID) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(queue.items) { item in
                    Button { onSelect(item.id) } label: { row(item) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(item.id == current ? Theme.chip : Theme.background)
                        .id(item.id)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
            .background(Theme.background)
            .navigationTitle(Text(verbatim: queue.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ item: PlaybackQueue.Item) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Theme.surface
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { CoverImage(url: item.thumbnailURL) }
                .overlay(alignment: .bottomTrailing) { DurationBadge(seconds: item.duration) }
                .overlay(alignment: .bottom) { WatchedLine(id: item.id) }
                .clipShape(.rect(cornerRadius: 4))
                .frame(width: 112)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if item.id == current {
                    Label("再生中", systemImage: "play.fill").font(.footnote).foregroundStyle(Theme.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
