import SwiftUI

struct Chat: View {
    @Environment(Workspace.self) var w
    @FocusState var focused: Bool
    @LocalState var returnToEnd = 0
    @LocalState var following = true
    @LocalState var scrolling = false
    @LocalState var rename = false
    @LocalState var title = ""
    @LocalState var removal: RecordRemoval?
    var body: some View {
        @Bindable var w = w
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    w.list.toggle()
                    w.focusedMark = nil
                } label: {
                    Label(
                        w.list ? "返回对话" : "全部讨论", systemImage: w.list ? "chevron.left" : "clock.arrow.circlepath")
                }
                Spacer()
                if !following && !w.list {
                    Button("↓ 回到最新") { returnToEnd += 1 }.buttonStyle(.bordered).controlSize(.small)
                }
                Button {
                    w.start(w.focusedMark)
                } label: {
                    Label("新讨论", systemImage: "plus")
                }.disabled(!w.aiReady)
                if let d = w.thread, !w.list {
                    Menu {
                        Button("重命名") {
                            title = d.title
                            rename = true
                        }
                        Button(d.unresolved ? "标为已理解" : "标为待理解") { w.change(d.id) { $0.unresolved.toggle() } }
                        Button("在此处另开讨论") { w.start(d.sources.first) }.disabled(!w.aiReady)
                        Button("删除讨论…", role: .destructive) { removal = .discussion(d.id, d.title) }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 24, height: 24)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
            }.padding(.horizontal, 12).padding(.vertical, 9)
            if w.list {
                DiscussionList(removal: $removal)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if let d = w.thread {
                                if d.unresolved {
                                    Label("待理解", systemImage: "flag.fill").foregroundStyle(Color.amber)
                                }
                                ForEach(d.turns) { t in
                                    TurnView(d: d, t: t)
                                }
                            } else if w.sources.isEmpty {
                                VStack(spacing: 12) {
                                    Image(systemName: "text.viewfinder").font(.system(size: 32, weight: .light))
                                        .foregroundStyle(Color.pine)
                                    Text("从一段原文开始").font(.system(size: 18, weight: .semibold))
                                    Text(
                                        w.aiReady
                                            ? "选中文字，或用顶部的框选工具选取图表。也可以直接就当前页提问。"
                                            : "连接 AI 后，即可对选中的文字和图表提问。"
                                    ).multilineTextAlignment(.center).lineSpacing(5).foregroundStyle(Color.muted)
                                    Button("概括这一页的要点") {
                                        w.question = "请概括这一页的核心内容。"
                                        focused = true
                                    }.buttonStyle(ActionStyle(bordered: true)).disabled(!w.aiReady)
                                }.padding(.horizontal, 18).padding(.top, 94).frame(maxWidth: .infinity)
                            } else if let s = w.sources.first {
                                Quote(source: s)
                            }
                            Color.clear.frame(height: 1).id("end")
                        }.padding(.horizontal, 20).padding(.bottom, 8)
                    }
                    .onScrollPhaseChange { _, phase in
                        scrolling = phase == .interacting || phase == .decelerating || phase == .tracking
                    }
                    .onScrollGeometryChange(for: CGFloat.self) { geometry in
                        geometry.contentSize.height - geometry.visibleRect.maxY
                    } action: { _, gap in
                        if gap < 32 { following = true } else if scrolling { following = false }
                    }
                    .onChange(of: returnToEnd) {
                        following = true
                        proxy.scrollTo("end", anchor: .bottom)
                    }
                    .onChange(of: w.thread?.turns.last?.id, initial: true) {
                        following = true
                        proxy.scrollTo("end", anchor: .bottom)
                    }
                    .onScrollGeometryChange(for: CGFloat.self) {
                        $0.contentSize.height
                    } action: { _, _ in
                        if following && !scrolling {
                            Task { @MainActor in
                                await Task.yield()
                                if following && !scrolling { proxy.scrollTo("end", anchor: .bottom) }
                            }
                        }
                    }
                }
                if w.aiReady {
                    composer
                } else {
                    if w.sources.count > 1 { Attachments().padding(.horizontal, 18).padding(.bottom, 10) }
                    Rule()
                    HStack(spacing: 8) {
                        Text(w.thread == nil ? "提问…" : "继续追问…").foregroundStyle(Color.faint)
                            .accessibilityLabel("未连接 AI，提问已停用")
                        Spacer()
                        Button("设置 AI") { w.sheet = .settings }
                            .help("连接 API 后即可提问")
                    }.padding(.leading, 22).padding(.trailing, 13).frame(height: 54)
                }
            }
        }
        .alert("重命名讨论", isPresented: $rename) {
            TextField("标题", text: $title)
            Button("取消", role: .cancel) {}
            Button("保存") {
                if let id = w.active {
                    let text = title.clean
                    w.change(id) { $0.title = text }
                }
            }.disabled(title.clean.isEmpty)
        }
        .confirmRemoval($removal, workspace: w)
    }
    var composer: some View {
        @Bindable var w = w
        let waiting = w.active.map { w.busy.contains($0) } ?? false
        return VStack(alignment: .leading, spacing: 9) {
            if !w.sources.isEmpty { Attachments() }
            TextField(w.thread != nil ? "继续追问…" : "就第 \(w.position.page) 页提问…", text: $w.question, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 15)).lineLimit(2...6).focused($focused)
                .disabled(!w.aiReady)
                .onKeyPress(keys: [.return]) { key in
                    if key.modifiers.contains(.shift) { return .ignored }
                    w.send()
                    return .handled
                }
            HStack(spacing: 4) {
                Tool("magnifyingglass", "搜索并添加资料") { w.show(.search) }
                let hasImage = w.sources.contains { $0.area && $0.page == w.position.page }
                Menu {
                    Text("当前第 \(w.position.page) 页 · \(w.textStatus(w.position.page))")
                    Button("附上当前页图像") { w.attachImage() }
                    Button("框选图表或公式") {
                        w.area = true
                        w.selection = nil
                    }
                } label: {
                    Text(hasImage ? "本页已附图" : "本页未附图").font(.caption)
                }.menuStyle(.borderlessButton).fixedSize()
                Spacer(minLength: 2)
                ModelMenu(compact: true)
                if waiting, let id = w.active {
                    Button("停止生成") { w.replies[id]?.cancel() }
                        .buttonStyle(ActionStyle(bordered: true))
                } else {
                    Button {
                        w.send()
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(
                            .white
                        ).frame(width: 32, height: 32).background(
                            !w.aiReady || w.question.clean.isEmpty || waiting ? Color(hex: 0xb3c8c0) : .pine,
                            in: Circle())
                    }.buttonStyle(.plain).disabled(!w.aiReady || w.question.clean.isEmpty || waiting).help("发送 ↩")
                }
            }
        }.padding(13).background(Color.white, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12).stroke(
                    focused ? Color.pine.opacity(0.65) : Color(hex: 0xd6dfda), lineWidth: 1.2)
            )
            .padding(16)
            .onChange(of: w.chatFocus) { _, _ in focused = true }.onAppear {
                if w.thread == nil && !w.draft.isEmpty { focused = true }
            }
    }
}
struct Quote: View {
    @Environment(Workspace.self) var w
    var source: Source
    var body: some View {
        Button {
            w.go(source.page, source)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(source.label) · 第 \(source.page) 页")
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.amber)
                Text(source.excerpt.visibleExcerpt).font(.system(size: 14)).lineSpacing(5).lineLimit(4)
                    .multilineTextAlignment(
                        .leading)
                if source.area, let data = w.pdf?.crop(source), let img = NSImage(data: data) {
                    Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 110)
                }
            }
            .padding(.leading, 12).padding(.vertical, 2)
            .overlay(alignment: .leading) { Capsule().fill(Color(hex: 0xe9ca85)).frame(width: 3) }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct TurnView: View {
    @Environment(Workspace.self) var w
    var d: Discussion, t: Turn
    @LocalState var selected = ""
    var body: some View {
        if d.turns.first?.id == t.id, let first = t.inputs.first {
            Quote(source: first)
        } else if let i = d.turns.firstIndex(where: { $0.id == t.id }), i > 0 {
            let previous = d.turns[i - 1].inputs
            ForEach(t.inputs.filter { !previous.contains($0) }) { s in Quote(source: s) }
        }
        HStack {
            Spacer(minLength: 20)
            Text(t.deeper == true ? "继续查书 · " + t.question : t.question).font(.system(size: 15)).lineSpacing(4)
                .textSelection(.enabled).padding(.vertical, 12)
                .padding(.horizontal, 15).background(Color.minty, in: RoundedRectangle(cornerRadius: 15))
        }
        let live = w.live[t.id]
        VStack(alignment: .leading, spacing: 12) {
            let lookups = live?.lookups ?? []
            if let first = lookups.first {
                RetrievalRow(lookup: first, title: "首批资料")
            }
            if lookups.count > 1 {
                let batch = lookups[1]
                let extra = Retrieval(
                    id: batch.id, query: batch.query, results: lookups.dropFirst().flatMap(\.results),
                    indexed: batch.indexed, total: batch.total)
                RetrievalRow(lookup: extra, title: "补充资料")
            }
            if let query = live?.query {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在查找 \(query)").lineLimit(1)
                }.font(.system(size: 12)).foregroundStyle(Color.muted)
            }
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Color.pine)
                Text(t.modelName ?? "Sidenote AI").lineLimit(1).font(.system(size: 14, weight: .semibold))
                if t.engine.contains("示例") {
                    Text(t.engine).font(.system(size: 11)).foregroundStyle(Color.muted)
                }
            }
            if let source = (t.inputs + t.citations).first(where: { $0.uncertain }) {
                EvidenceWarning(source: source)
            }
            if let live, !live.text.isEmpty {
                if live.text.contains("\u{0060}\u{0060}\u{0060}mermaid") {
                    ProgressView("正在生成图解…").controlSize(.small)
                }
                Text(AttributedString(ReplyDiagram.prose(live.text).formattedReading)).font(.system(size: 16))
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !t.answer.isEmpty {
                let blocks = ReplyDiagram.blocks(t.answer)
                if blocks.isEmpty {
                    Text("这次没有生成可阅读的解释。").foregroundStyle(Color.muted)
                }
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .prose(let text):
                        SelectableText(
                            text: text, selection: $selected, citations: t.citations, question: t.question
                        )
                        .id(text).frame(maxWidth: .infinity)
                        .fixedSize(horizontal: false, vertical: true).clipped()
                    case .unavailable:
                        Text("图解格式不受支持，请参照正文。").foregroundStyle(Color.muted)
                    case .diagram(let source):
                        AnswerDiagram(source: source).id(source)
                        if !source.referencedPages.isEmpty {
                            let refs = t.citations.filter { source.referencedPages.contains($0.page) }
                            if !refs.isEmpty { SourceLinks(sources: refs) }
                        }
                    }
                }
            }
            if !t.answer.isEmpty && t.error == nil && live == nil {
                if !t.unsupportedPages.isEmpty {
                    Text("未找到对应原文 · 第 " + t.unsupportedPages.map(String.init).joined(separator: "、") + " 页")
                        .font(.caption).foregroundStyle(Color.amber)
                }
                HStack(spacing: 2) {
                    if t.citations.count > 1 {
                        Menu {
                            ForEach(t.citations) { source in
                                Button("第 \(source.page) 页") {
                                    w.cite(source, question: t.question, answer: ReplyDiagram.prose(t.answer))
                                }
                            }
                        } label: {
                            Text("引用 \(t.citations.count) 页")
                        }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(Color.pine)
                        Spacer()
                    }
                    if t.citations.count == 1, let source = t.citations.first {
                        Button("第 \(source.page) 页") {
                            w.cite(source, question: t.question, answer: ReplyDiagram.prose(t.answer))
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.pine).help(source.excerpt)
                        Spacer()
                    }
                    Button {
                        w.makeNote(
                            selected.isEmpty ? ReplyDiagram.prose(t.answer) : selected,
                            t.studySources, d, diagrams: selected.isEmpty ? ReplyDiagram.sources(t.answer) : []
                        )
                    } label: {
                        Text(selected.isEmpty ? "记笔记" : "摘录选段")
                    }
                    Button {
                        w.cardDraft = Card(
                            question: t.question.readingDraft, answer: ReplyDiagram.prose(t.answer).readingDraft,
                            sources: t.studySources, discussion: d.id)
                        w.sheet = .card
                    } label: {
                        Text("加入温故")
                    }
                    if t.citations.isEmpty { Spacer() }
                    Tool("doc.on.doc", "复制回答") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(t.answer, forType: .string)
                        w.notify("已复制回答")
                    }
                }
                if let sources = t.contextSources, !sources.isEmpty {
                    DisclosureGroup("参考资料 · \(sources.count)") {
                        SourceLinks(sources: sources).padding(.top, 6)
                    }.font(.system(size: 12)).foregroundStyle(Color.muted)
                }
                if t.id == d.turns.last?.id {
                    Button {
                        w.send(deepen: true)
                    } label: {
                        Label("继续查书", systemImage: "magnifyingglass")
                    }.disabled(!w.aiReady || w.busy.contains(d.id))
                }
            } else if let message = t.error {
                Text(message).foregroundStyle(Color.amber)
                if t.id == d.turns.last?.id {
                    Button("重新生成") { w.send(retry: true) }.buttonStyle(ActionStyle(bordered: true)).disabled(
                        !w.aiReady)
                }
            } else if t.id == d.turns.last?.id && w.busy.contains(d.id) {
                if live?.text.isEmpty != false && live?.query == nil {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("正在生成…").foregroundStyle(Color.muted)
                    }
                }
            } else if t.id == d.turns.last?.id {
                Button("生成中断，点击重试") { w.send(retry: true) }.disabled(!w.aiReady)
            }
        }.frame(maxWidth: 680, alignment: .leading)
    }
}
struct SelectableText: NSViewRepresentable {
    var text: String
    @Binding var selection: String
    var citations: [Source] = []
    var question = ""
    @Environment(Workspace.self) var w
    final class Delegate: NSObject, NSTextViewDelegate {
        var selection: Binding<String>
        var lastSize: CGSize?
        var jump: ((Int, Int) -> Void)?
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let page = Int(String(describing: link)) { jump?(page, charIndex) }
            return true
        }
        init(_ binding: Binding<String>) { selection = binding }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let v = notification.object as? NSTextView else { return }
            let range = v.selectedRange()
            if NSMaxRange(range) <= (v.string as NSString).length {
                selection.wrappedValue = (v.string as NSString).substring(with: range)
            }
        }
    }
    func makeCoordinator() -> Delegate { Delegate($selection) }
    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(usingTextLayoutManager: false)
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let styled = NSMutableAttributedString(attributedString: text.formattedReading)
        for match in String.pagePattern.matches(
            in: styled.string, range: NSRange(location: 0, length: styled.length))
        {
            let number = (styled.string as NSString).substring(with: match.range(at: 1))
            if citations.contains(where: { $0.page == Int(number) }) {
                styled.addAttribute(.link, value: number, range: match.range)
            }
        }
        view.linkTextAttributes = [
            .foregroundColor: NSColor(Color.pine), .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        let rendered = styled.string
        context.coordinator.jump = { page, offset in
            if let source = citations.first(where: { $0.page == page }) {
                w.cite(source, question: question, answer: rendered, offset: offset)
            }
        }
        view.textStorage?.setAttributedString(styled)
        view.delegate = context.coordinator
        return view
    }
    func updateNSView(_ nsView: NSTextView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 1 else { return nil }
        if let size = context.coordinator.lastSize, size.width == width { return size }
        let size = Self.measuredSize(nsView.attributedString(), width: width)
        context.coordinator.lastSize = size
        return size
    }

    // SwiftUI probes multiple widths. Measuring against the live text container
    // mutates its wrapping during layout and can leave the next row over the text.
    static func measuredSize(_ text: NSAttributedString, width: CGFloat) -> CGSize {
        let storage = NSTextStorage(attributedString: text)
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: floor(width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        manager.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(manager.usedRect(for: container).height) + 3)
    }
}
struct SourceLinks: View {
    @Environment(Workspace.self) var w
    @LocalState private var preview: Source?
    var sources: [Source]
    var body: some View {
        if !sources.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(sources) { s in
                        Button {
                            if w.sheet != nil { preview = s } else { w.go(s.page, s) }
                        } label: {
                            Label("第 \(s.page) 页", systemImage: "doc.text").font(.system(size: 12))
                        }.buttonStyle(ActionStyle(selected: true)).help(s.excerpt)
                    }
                }
            }.popover(item: $preview) { source in
                VStack(alignment: .leading, spacing: 10) {
                    Text("第 \(source.page) 页").fontWeight(.semibold)
                    if source.pageOnly {
                        Thumbnail(url: w.library.file(w.book.id), number: source.page).frame(height: 300)
                    } else {
                        ScrollView { Text(source.excerpt).lineSpacing(4).textSelection(.enabled) }.frame(
                            maxHeight: 260)
                    }
                }.padding(16).frame(width: 340)
            }
        }
    }
}
struct DiscussionList: View {
    @Environment(Workspace.self) var w
    @Binding var removal: RecordRemoval?
    @LocalState var pending = false
    var body: some View {
        let filtered = w.book.discussions.filter { d in
            (!pending || d.unresolved)
                && (w.focusedMark == nil || d.sources.contains(where: { $0.id == w.focusedMark?.id }))
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let s = w.focusedMark {
                    Quote(source: s)
                    HStack {
                        Button("在此提问") { w.start(s) }.disabled(!w.aiReady)
                        Button("记笔记") { w.makeNote(s.text, [s]) }
                        Button("查看全部") { w.focusedMark = nil }
                    }
                    ForEach(w.book.notes.filter { $0.sources.contains(where: { $0.id == s.id }) }) { note in
                        Button {
                            w.noteDraft = note
                            w.sheet = .note
                        } label: {
                            Label(note.title, systemImage: "note.text")
                        }
                    }
                }
                HStack {
                    Button("全部") { pending = false }.buttonStyle(ActionStyle(selected: !pending))
                    Button("待理解 · \(w.book.discussions.filter(\.unresolved).count)") { pending = true }
                        .buttonStyle(ActionStyle(selected: pending))
                }
                if filtered.isEmpty { Text("暂无相关讨论").foregroundStyle(Color.muted).padding() }
                ForEach(
                    Set(filtered.map { w.book.chapter($0.page) }).sorted { a, b in
                        (w.book.chapters.first { $0.title == a }?.page ?? 0)
                            < (w.book.chapters.first { $0.title == b }?.page ?? 0)
                    }, id: \.self
                ) { chapter in
                    Text(chapter).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted).padding(
                        .top, 8)
                    ForEach(filtered.filter { w.book.chapter($0.page) == chapter }) { d in
                        HStack {
                            Button {
                                w.openThread(d.id)
                            } label: {
                                HStack {
                                    Text(d.title).lineLimit(2)
                                    Spacer()
                                    Text("第 \(d.page) 页").foregroundStyle(Color.muted)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            RecordMenu(title: "管理讨论「\(d.title)」", actionTitle: "删除讨论…") {
                                removal = .discussion(d.id, d.title)
                            }
                        }.recordRow()

                    }
                }
            }.padding(.horizontal, 18)
        }
    }
}
struct LinkEditor: View {
    @Environment(Workspace.self) var w
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("加入已有讨论").font(.title2.bold())
                Spacer()
                Button("取消") { w.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            if let source = w.linkDraft {
                Quote(source: source)
                ScrollView {
                    ForEach(w.book.discussions) { d in
                        Button {
                            w.attach(source, to: d.id)
                        } label: {
                            HStack {
                                Text(d.title)
                                Spacer()
                                Text(d.id == w.active ? "当前讨论" : "第 \(d.page) 页").foregroundStyle(Color.pine)
                            }.recordRow()
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.frame(width: 420, height: 400)
    }
}

struct Attachments: View {
    @Environment(Workspace.self) var w
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(w.sources) { s in
                    HStack(spacing: 5) {
                        Menu {
                            Text(w.textStatus(s.page) + (s.area ? " · 已附图" : " · 图像未附"))
                            if !s.rects.isEmpty && !s.area {
                                Button("把选段原图一起附上") { w.attachImage(s) }
                            }
                            Button("查看第 \(s.page) 页") { w.go(s.page, s) }
                            Button("替换为当前页 · 第 \(w.position.page) 页") {
                                let replacement = Source(page: w.position.page)
                                if let id = w.active {
                                    w.change(id) { d in
                                        if let i = d.sources.firstIndex(where: { $0.id == s.id }) {
                                            d.sources[i] = replacement
                                        }
                                    }
                                } else if let i = w.draft.firstIndex(where: { $0.id == s.id }) {
                                    w.draft[i] = replacement
                                }
                            }
                            Button("移除附件") { remove(s.id) }
                        } label: {
                            let kind =
                                s.pageOnly
                                ? w.textStatus(s.page)
                                : s.area
                                    ? "图像" : s.suspectFormula ? "选段 · 疑似缺公式" : s.label == "原文" ? "选段" : s.label
                            Label("已附\(kind) · 第 \(s.page) 页", systemImage: "paperclip")
                        }.menuStyle(.borderlessButton).fixedSize().help(s.excerpt)
                    }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.pine).padding(7)
                        .background(Color.minty, in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
    }
    func remove(_ sourceID: UUID) {
        if let id = w.active {
            w.change(id) { discussion in discussion.sources.removeAll(where: { $0.id == sourceID }) }
        } else {
            w.draft.removeAll(where: { $0.id == sourceID })
        }
    }
}
