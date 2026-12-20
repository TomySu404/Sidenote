import PDFKit
import SwiftUI

@main struct SidenoteApp: App {
    @LocalState private var w = Workspace()
    var body: some Scene {
        Window("Sidenote", id: "reader") {
            RootView().environment(w).frame(minWidth: 1000, minHeight: 660)
                .preferredColorScheme(.light)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
                    _ in w.save()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
                    w.save()
                }
                .onOpenURL { if w.welcomed { w.add([$0]) } }
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1330, height: 850)
        .commands {
            CommandGroup(after: .help) {
                Button("重新查看使用引导") { w.startTour() }
                    .disabled(!w.welcomed || w.tour != nil || w.sheet != nil)
            }
            CommandGroup(replacing: .newItem) {
                Button("导入 PDF…") { w.choose() }.keyboardShortcut("o").disabled(
                    !w.welcomed || w.sheet != nil || w.tour != nil)
                Button("返回书架") { w.home() }.keyboardShortcut("l").disabled(
                    w.pdf == nil || w.sheet != nil || w.tour != nil)
                Button(w.focusedReading ? "恢复分栏" : "专注阅读") { w.toggleReading() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(w.pdf == nil || w.sheet != nil || w.tour != nil)
                Button("书内搜索") { w.show(.search) }.keyboardShortcut("f").disabled(
                    w.pdf == nil || w.sheet != nil || w.tour != nil)
                Button("新讨论") { w.start() }.keyboardShortcut("n").disabled(
                    !w.aiReady || w.pdf == nil || w.sheet != nil || w.tour != nil)
            }
            CommandGroup(replacing: .appSettings) {
                Button("AI 连接设置…") { w.sheet = .settings }.keyboardShortcut(",").disabled(
                    !w.welcomed || w.sheet != nil || w.tour != nil)
            }
        }
    }
}
struct RootView: View {
    @Environment(Workspace.self) var w
    var body: some View {
        @Bindable var w = w
        ZStack {
            Color.white
            Group {
                if !w.welcomed { Guide() } else if w.pdf == nil { Shelf() } else { Reader().id(w.book.id) }
            }
            .allowsHitTesting(w.tour == nil)
            .accessibilityHidden(w.tour != nil)
            if let tour = w.tour {
                TutorialScreen(tour: tour) { w.endTour() }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(item: $w.sheet) { sheet in
            Group {
                switch sheet {
                case .settings:
                    ModelSettings().frame(width: 440)
                case .card: CardEditor()
                case .note: NoteEditor()
                case .link: LinkEditor()
                }
            }.padding(28).background(Color.white).environment(w)
                .buttonStyle(ActionStyle()).foregroundStyle(Color.ink).tint(Color.pine)
        }
        .buttonStyle(ActionStyle()).foregroundStyle(Color.ink).tint(Color.pine)
        .overlay(alignment: .bottom) {
            if let text = w.toast {
                Text(text).padding(.horizontal, 18).padding(.vertical, 11).foregroundStyle(.white).background(
                    Color.ink, in: Capsule()
                ).padding(.bottom, 25).allowsHitTesting(false)
            }
        }
        .alert("Sidenote", isPresented: Binding(get: { w.error != nil }, set: { if !$0 { w.error = nil } })) {
            Button("好") { w.error = nil }
        } message: {
            Text(w.error ?? "")
        }
    }
}
struct Shelf: View {
    @Environment(Workspace.self) var w
    @LocalState var filter = ""
    @LocalState var targeted = false
    @LocalState var recovery = false
    @LocalState var removing: Book?
    @FocusState var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Brand(size: 20).padding(.leading, 90)
                Spacer()
                Tool("questionmark.circle", "使用引导") { w.startTour() }
                Tool("gearshape", w.aiReady ? "AI 连接设置" : "设置 AI") { w.sheet = .settings }
            }.padding(.trailing, 18).frame(height: 52)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 16) {
                        Text("我的书架").font(.system(size: 24, weight: .semibold))
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                            TextField("搜索书名", text: $filter).textFieldStyle(.plain).focused($searching)
                            if !filter.isEmpty {
                                Button {
                                    filter = ""
                                    searching = false
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }.buttonStyle(.plain).accessibilityLabel("清除搜索")
                            }
                        }.foregroundStyle(Color.muted).frame(width: 156).padding(.horizontal, 11)
                            .frame(height: 34).background(Color.fog, in: RoundedRectangle(cornerRadius: 8))
                        Button("最近删除") { recovery = true }
                        Button {
                            w.choose()
                        } label: {
                            Label("导入 PDF", systemImage: "plus")
                        }.buttonStyle(ActionStyle(primary: true)).help("选择文件或拖入书架  ⌘O")
                    }
                    if filter.clean.isEmpty, let book = w.books.first {
                        recent(book)
                    }
                    if !matches.isEmpty {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 160, maximum: 212), spacing: 26)],
                            alignment: .leading, spacing: 28
                        ) {
                            ForEach(matches) { book in
                                Button {
                                    w.open(book)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Thumbnail(url: w.library.file(book.id), number: 1)
                                            .padding(14).shadow(color: .ink.opacity(0.12), radius: 4, y: 2)
                                            .frame(maxWidth: .infinity).frame(height: 208)
                                            .background(Color.fog, in: RoundedRectangle(cornerRadius: 9))
                                        Text(book.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                        Text(details(book)).foregroundStyle(Color.muted).font(.system(size: 12))
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .overlay(alignment: .topTrailing) { actions(book).padding(7) }
                            }
                        }
                    } else if !filter.clean.isEmpty {
                        Text("没有找到这本书").foregroundStyle(Color.muted).frame(maxWidth: .infinity).padding(.top, 50)
                    } else {
                        Text(w.books.isEmpty ? "书架是空的。拖入 PDF 开始阅读。" : "拖入 PDF 即可添加到书架").font(.system(size: 13))
                            .foregroundStyle(Color.faint)
                            .frame(maxWidth: .infinity).padding(.top, 4)
                    }
                }.frame(maxWidth: 1040).padding(.horizontal, 64).padding(.top, 40)
                    .padding(.bottom, 34)
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $recovery) { RecoverySheet().environment(w) }
        .alert(
            "移到最近删除？",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { book in
            Button("取消", role: .cancel) {}
            Button("移到最近删除", role: .destructive) { w.trash(book) }
        } message: { book in
            Text(
                "《\(book.title)》的书架副本、阅读进度、\(book.notes.count) 条笔记、\(book.discussions.count) 条讨论和 \(book.cards.count) 道温故题会一起移到最近删除。导入前的原文件会保留。"
            )
        }
        .overlay { if targeted { RoundedRectangle(cornerRadius: 14).stroke(Color.pine, lineWidth: 3) } }
        .dropDestination(for: URL.self) { urls, _ in
            w.add(urls)
            return true
        } isTargeted: {
            targeted = $0
        }
    }

    private func actions(_ book: Book) -> some View {
        Menu {
            Button("移到最近删除…") { removing = book }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium))
                .frame(width: 26, height: 26)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("管理《\(book.title)》").help("管理文档")
    }

    private var matches: [Book] {
        let query = filter.clean
        if query.isEmpty { return Array(w.books.dropFirst()) }
        return w.books.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func details(_ book: Book) -> String {
        let duplicate = w.books.filter { $0.title == book.title }.count > 1
        let date = book.restoredAt ?? book.importedAt ?? w.library.file(book.id, "json").modified
        let stamp = date.formatted(.dateTime.year().month().day().hour().minute().second())
        let label = book.restoredAt != nil ? "恢复" : book.importedAt == nil ? "更新" : "导入"
        return
            (duplicate
            ? "\(label) \(stamp)\n\(book.discussions.count) 讨论 · \(book.notes.count) 笔记 · \(book.cards.count) 题\n"
            : "") + "第 \(book.position.page) / \(book.pages) 页"
            + (book.due.isEmpty ? "" : "   ·   \(book.due.count) 道待温故")
    }

    private func recent(_ book: Book) -> some View {
        HStack(spacing: 28) {
            Thumbnail(url: w.library.file(book.id), number: 1)
                .frame(width: 126, height: 168)
                .shadow(color: .ink.opacity(0.14), radius: 5, y: 3)
                .onTapGesture { w.open(book) }
            VStack(alignment: .leading, spacing: 11) {
                Text(book.title).font(.system(size: 23, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                Text((book.sample ? "示例书   ·   " : "") + details(book)).foregroundStyle(Color.muted)
                Button {
                    w.open(book)
                } label: {
                    HStack(spacing: 12) {
                        Text("继续阅读")
                        Image(systemName: "arrow.right")
                    }
                }.buttonStyle(ActionStyle(primary: true)).spotlight(.book).padding(.top, 12)
            }
            Spacer(minLength: 0)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.fog, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) { actions(book).padding(10) }
    }
}
struct Thumbnail: View {
    var url: URL
    var number: Int
    @LocalState private var result: NSImage?
    var body: some View {
        Group { if let result { Image(nsImage: result).resizable().scaledToFit() } else { Color.clear } }
            .task(id: url.absoluteString + "\(number)") {
                result = nil
                let image = await Self.load(url: url, number: number)
                if !Task.isCancelled { result = image }
            }
    }

    nonisolated static func load(url: URL, number: Int) async -> NSImage? {
        guard !Task.isCancelled, let document = PDFDocument(url: url),
            let page = document.page(at: number - 1)
        else { return nil }
        return page.thumbnail(of: NSSize(width: 300, height: 400), for: .cropBox)
    }
}
