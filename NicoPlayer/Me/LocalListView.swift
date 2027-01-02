import NicoKit
import SwiftUI

/// 本地列表: filter by group, search titles, swipe to delete, move between groups,
/// export / import as a JSON file.
struct LocalListView: View {
    @Environment(LocalLibrary.self) private var library
    @Environment(ListenStore.self) private var listen
    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings
    @State private var group: String?   // nil = 全部
    @State private var searchText = ""
    @State private var showingGroups = false
    @State private var exporting: LocalListDocument?
    @State private var importing = false
    @State private var message: String?

    private var shown: [LocalLibrary.Item] {
        library.items.filter { item in
            (group == nil || item.group == group)
                && (searchText.isEmpty || item.video.title.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        groupChip(nil, title: "すべて \(library.items.count)")
                        ForEach(library.groups, id: \.self) { name in
                            groupChip(name, title: "\(library.displayName(name)) \(library.count(in: name))")
                        }
                    }
                }
                .listRowSeparator(.hidden)
            }

            let queue = PlaybackQueue(title: group.map(library.displayName) ?? "ローカルリスト",
                                      videos: shown.map(\.video), isContinuous: false)
            ForEach(shown) { item in
                VideoLink(id: item.video.id, queue: queue) { VideoRow(video: item.video) }
                    .swipeActions {
                        Button("削除", role: .destructive) { library.remove([item.id]) }
                    }
                    .contextMenu {
                        Menu("グループへ移動") {
                            ForEach(library.groups, id: \.self) { name in
                                Button {
                                    library.move(item.id, to: name)
                                } label: {
                                    if name == item.group {
                                        Label(library.displayName(name), systemImage: "checkmark")
                                    } else {
                                        Text(verbatim: library.displayName(name))
                                    }
                                }
                            }
                        }
                        Button("削除", systemImage: "trash", role: .destructive) { library.remove([item.id]) }
                    }
            }

            if shown.isEmpty {
                Text(library.items.isEmpty ? "ローカルリストは空です。動画ページから追加できます。" : "該当する動画はありません")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            }
            if let notice = library.loadNotice {
                Text(verbatim: notice).foregroundStyle(Theme.secondaryText).font(.footnote)
            }
            if let error = library.saveError {
                Text(error).foregroundStyle(.red).font(.footnote)
            }
        }
        .listStyle(.plain)
        // Always visible, not tucked away when the list scrolls.
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "タイトルを検索")
        .navigationTitle("ローカルリスト")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("音声で聴く", systemImage: "headphones") {
                    // The list as shown (current group and search).
                    listen.start(shown.map(\.video), title: group.map(library.displayName) ?? "ローカルリスト",
                                 client: account.client, audioPreference: settings.defaultAudioQuality)
                }
                .disabled(shown.isEmpty)
                Button("グループを管理", systemImage: "folder") { showingGroups = true }
                Button("書き出し", systemImage: "square.and.arrow.up") { export() }
                Button("読み込み", systemImage: "square.and.arrow.down") { importing = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .sheet(isPresented: $showingGroups) { GroupManager() }
        .fileExporter(
            isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
            document: exporting, contentType: .json,
            defaultFilename: "nicopara-ローカルリスト-\(Date().formatted(.iso8601.year().month().day()))"
        ) { result in
            if case .failure(let error) = result { message = "書き出しに失敗しました：\(error.localizedDescription)" }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            importFile(result)
        }
        .alert("ローカルリスト", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
    }

    private func groupChip(_ name: String?, title: String) -> some View {
        Button { group = name } label: {
            Text(title)
                .font(.footnote)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(group == name ? Color.white : Color.primary)
                .background(group == name ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func export() {
        do {
            exporting = LocalListDocument(data: try LocalLibrary.encoder.encode(library.exportArchive()))
        } catch {
            message = "書き出しに失敗しました：\(error.localizedDescription)"
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let added = try library.importArchive(Data(contentsOf: url))
            message = "読み込み完了：\(added) 件追加（既存はそのまま）"
        } catch {
            message = "読み込み失敗：nicopara のローカルリストファイルではありません（\(error.localizedDescription)）"
        }
    }
}

/// Create, rename and delete groups. Deleting a group moves its videos to 默认.
private struct GroupManager: View {
    @Environment(LocalLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var renaming: String?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("新しいグループ") {
                    HStack {
                        TextField("グループ名", text: $newName)
                        Button("追加") {
                            if library.addGroup(newName) { newName = "" }
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section {
                    ForEach(library.groups, id: \.self) { name in
                        HStack {
                            Text(verbatim: library.displayName(name))
                            Spacer()
                            Text("\(library.count(in: name))").foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            if name != LocalLibrary.defaultGroup {
                                Button("削除", role: .destructive) { library.deleteGroup(name) }
                                Button("名前を変更") {
                                    renameText = name
                                    renaming = name
                                }
                            }
                        }
                    }
                } footer: {
                    Text("グループを左にスワイプして名前変更・削除。削除すると動画は「デフォルト」に移ります。")
                }
            }
            .navigationTitle("グループを管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
            .alert("グループ名を変更", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("新しい名前", text: $renameText)
                Button("キャンセル", role: .cancel) {}
                Button("OK") {
                    if let old = renaming { library.renameGroup(old, to: renameText) }
                }
            }
        }
    }
}
