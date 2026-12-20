import SwiftUI

struct ArchivedBook: Identifiable {
    let book: Book
    let folder: URL
    var id: UUID { book.id }
}

extension Library {
    private var archiveRoot: URL { root.appendingPathComponent("RecentlyDeleted") }
    func archive(_ item: Book) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: archiveRoot, withIntermediateDirectories: true)
        try moveToTrash(item) { package in
            try fm.moveItem(at: package, to: archiveRoot.appendingPathComponent(package.lastPathComponent))
        }
    }
    func archived() throws -> [ArchivedBook] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: archiveRoot.path) else { return [] }
        return try fm.contentsOfDirectory(at: archiveRoot, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "shiyedoc" }.sorted { $0.modified > $1.modified }
            .compactMap { folder in
                guard
                    let id = UUID(uuidString: String(folder.deletingPathExtension().lastPathComponent.suffix(36)))
                else { return nil }
                let json = folder.appendingPathComponent(file(id, "json").lastPathComponent)
                let book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: json))
                guard book.id == id else { throw StudyError("资料包标识不一致") }
                return ArchivedBook(book: book, folder: folder)
            }
    }
    func recover(_ entry: ArchivedBook) throws -> [Book] {
        let fm = FileManager.default
        for url in [file(entry.id), file(entry.id, "json")] {
            guard !fm.fileExists(atPath: url.path),
                fm.fileExists(atPath: entry.folder.appendingPathComponent(url.lastPathComponent).path)
            else { throw StudyError("文件缺失或书架中已有该记录，已停止恢复。") }
        }
        // A restart can finish unpacking the same way as Finder Put Back.
        try fm.moveItem(at: entry.folder, to: root.appendingPathComponent(entry.folder.lastPathComponent))
        return try load()
    }
}

struct RecoverySheet: View {
    @Environment(Workspace.self) var w
    @Environment(\.dismiss) var dismiss
    @LocalState private var entries: [ArchivedBook] = []
    @LocalState private var restored: Book?
    @LocalState private var failure = ""
    @LocalState private var discard: ArchivedBook?
    func refresh() {
        do { entries = try w.library.archived() } catch { failure = error.localizedDescription }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("最近删除").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("保留在本机，直到你恢复或移到系统废纸篓。").foregroundStyle(Color.muted)
            if let restored {
                HStack {
                    Text("已恢复《\(restored.title)》").lineLimit(1)
                    Spacer()
                    Button("撤销恢复") {
                        do {
                            try w.library.archive(restored)
                            w.books.removeAll { $0.id == restored.id }
                            self.restored = nil
                            refresh()
                        } catch { failure = error.localizedDescription }
                    }
                }.foregroundStyle(Color.pine)
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.amber) }
            ScrollView {
                if entries.isEmpty { Text("暂无已删除的书").padding(40) }
                ForEach(entries) { entry in
                    let b = entry.book
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(b.title).fontWeight(.medium).lineLimit(1)
                            Text("\(entry.folder.modified.formatted()) 移除 · 第 \(b.position.page) 页")
                            Text("\(b.discussions.count) 条讨论 · \(b.notes.count) 条笔记 · \(b.cards.count) 道温故题")
                        }
                        Spacer()
                        Button("恢复") {
                            do {
                                w.books = try w.library.recover(entry)
                                restored = w.books.first { $0.id == entry.id }
                                refresh()
                            } catch { failure = error.localizedDescription }
                        }.buttonStyle(ActionStyle(primary: true))
                        Tool("trash", "移到系统废纸篓") { discard = entry }
                    }.recordRow()
                }
            }
        }.padding(24).frame(width: 540, height: 410).onAppear { refresh() }
            .alert(
                "移到系统废纸篓？", isPresented: Binding(get: { discard != nil }, set: { if !$0 { discard = nil } }),
                presenting: discard
            ) { entry in
                Button("取消", role: .cancel) {}
                Button("移到废纸篓", role: .destructive) {
                    do {
                        try FileManager.default.trashItem(at: entry.folder, resultingItemURL: nil)
                        refresh()
                    } catch { failure = error.localizedDescription }
                }
            } message: {
                Text("《\($0.book.title)》将从最近删除移除。")
            }
    }
}
