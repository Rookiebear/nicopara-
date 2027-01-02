import Foundation
import NicoKit
import Observation
import SwiftUI

/// 動画ごとに、どこまで見たか。続きからの再生と、サムネイルの下端の線に使う。
/// 端末の中だけに保存し、公式アプリやサイトとは同期しない。
@MainActor @Observable
final class WatchProgressStore {
    private struct Entry: Codable {
        var position: Double
        var duration: Double
        var updatedAt: Date

        /// 残りがわずかなら、最後まで見たものとして扱う。
        var isFinished: Bool { position >= duration - min(max(3, duration * 0.05), 60) }
    }

    /// 1つの動画の、見た割合。動画ごとに分けて、再生中の動画の線だけが描き直されるようにする。
    @MainActor @Observable
    final class Mark {
        fileprivate(set) var fraction: Double?

        fileprivate init(_ fraction: Double?) { self.fraction = fraction }
    }

    private static let key = "watchProgress"
    private static let limit = 500
    /// 500件をまとめて書き出すので、再生中は間を空ける。
    private static let saveInterval = Duration.seconds(30)

    @ObservationIgnored private var entries: [String: Entry]
    @ObservationIgnored private var marks: [String: Mark] = [:]
    /// まだ書き出していない変更があるとき、次に書き出す予定。
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        entries = data.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// 開いてすぐ閉じただけのとき(5秒未満)は、前の記録を残す。
    func record(_ id: VideoID, position: Double, duration: Double) {
        guard duration > 0, position.isFinite, duration.isFinite else { return }
        let entry = Entry(position: position, duration: duration, updatedAt: Date())
        guard position >= 5 || entry.isFinished else { return }
        entries[id.rawValue] = entry
        marks[id.rawValue]?.fraction = Self.watched(entry)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.updatedAt < $1.value.updatedAt }) {
            entries[oldest.key] = nil
            marks[oldest.key]?.fraction = nil
        }
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: Self.saveInterval)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// 書き出していない変更があれば、すぐに書き出す。アプリを離れるときに呼ぶ。
    func saveNow() {
        guard let pendingSave else { return }
        pendingSave.cancel()
        self.pendingSave = nil
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }

    /// 続きから始める位置。見ていないか、最後まで見た動画なら先頭。
    func resumePosition(for id: VideoID) -> Double {
        guard let entry = entries[id.rawValue], !entry.isFinished else { return 0 }
        return entry.position
    }

    /// 見た割合(0〜1)。見ていなければnil。
    func fraction(for id: VideoID) -> Double? {
        if let mark = marks[id.rawValue] { return mark.fraction }
        let mark = Mark(entries[id.rawValue].map(Self.watched))
        marks[id.rawValue] = mark
        return mark.fraction
    }

    private static func watched(_ entry: Entry) -> Double {
        entry.isFinished ? 1 : min(entry.position / entry.duration, 1)
    }
}

/// サムネイルの下端に重ねる、見たところまでの青い線。
struct WatchedLine: View {
    let id: VideoID

    @Environment(WatchProgressStore.self) private var progress

    var body: some View {
        if let fraction = progress.fraction(for: id) {
            GeometryReader { geometry in
                Theme.seekBar.frame(width: geometry.size.width * fraction)
            }
            .frame(height: 3)
            .background(.black.opacity(0.5))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
