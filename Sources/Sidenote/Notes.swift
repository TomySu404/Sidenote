import SwiftUI

struct Notes: View {
    @Environment(Workspace.self) var w
    @LocalState var topics = false
    @LocalState var removal: RecordRemoval?
    func group(_ n: Note) -> String { topics ? (n.topic.isEmpty ? "未设主题" : n.topic) : w.book.chapter(n.page) }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("章节") { topics = false }.buttonStyle(ActionStyle(selected: !topics))
                Button("主题") { topics = true }.buttonStyle(ActionStyle(selected: topics))
                Spacer()
                Button {
                    w.makeNote("", [Source(page: w.position.page)])
                } label: {
                    Label("新笔记", systemImage: "plus")
                }
            }.padding(14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if w.book.notes.isEmpty {
                        Text("选中书中文字，点「记笔记」即可摘录。").foregroundStyle(Color.muted).padding(.vertical, 26)
                    }
                    ForEach(Set(w.book.notes.map(group)).sorted(), id: \.self) { name in
                        Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted).padding(
                            .top, 6)
                        ForEach(w.book.notes.filter { group($0) == name }) { note in
                            VStack(alignment: .leading, spacing: 7) {
                                Button {
                                    w.noteDraft = note
                                    w.sheet = .note
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if note.diagrams?.isEmpty == false {
                                            Label("含图解", systemImage: "chart.xyaxis.line").font(.caption)
                                                .foregroundStyle(Color.pine)
                                        }
                                        Text(note.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                                        Text(AttributedString(note.body.formattedReading)).foregroundStyle(
                                            Color.muted
                                        )
                                        .lineSpacing(4).lineLimit(4)
                                    }.multilineTextAlignment(.leading).frame(
                                        maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain)
                                HStack {
                                    Button("第 \(note.page) 页 · 查看原文") { w.go(note.page, note.sources.first) }
                                        .buttonStyle(.plain).foregroundStyle(Color.pine)
                                    Spacer()
                                    Button("编辑") {
                                        w.noteDraft = note
                                        w.sheet = .note
                                    }
                                    RecordMenu(title: "管理笔记「\(note.title)」", actionTitle: "删除笔记…") {
                                        removal = .note(note.id, note.title)
                                    }
                                }.font(.system(size: 12))
                            }.recordRow()
                        }
                    }
                }.padding(.horizontal, 18).padding(.bottom, 20)
            }
        }.confirmRemoval($removal, workspace: w)
    }
}
struct NoteEditor: View {
    @Environment(Workspace.self) var w
    @LocalState var append: UUID?
    @LocalState var choice: TextSelection?
    @LocalState var suggestion = ""
    @LocalState var proof: Source?
    @LocalState var recognizingFormula = false
    @LocalState var running = false
    @LocalState var failure = ""
    @LocalState var removal: RecordRemoval?
    var existing: Bool { w.book.notes.contains { $0.id == w.noteDraft.id } }
    var body: some View {
        @Bindable var w = w
        let n = w.noteDraft
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(existing ? "编辑笔记" : "记笔记").font(.title2.bold())
                Spacer()
                if !existing && !w.book.notes.isEmpty {
                    Picker("", selection: $append) {
                        Text("新建笔记").tag(nil as UUID?)
                        ForEach(w.book.notes) { item in Text("追加到 · " + item.title).tag(Optional(item.id)) }
                    }.labelsHidden().frame(width: 210)
                }
                ModelMenu(compact: true).disabled(running)
                if existing {
                    RecordMenu(title: "管理笔记", actionTitle: "删除笔记…") { removal = .note(n.id, n.title) }
                }
                Button("取消") { w.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            if append == nil {
                TextField("标题", text: $w.noteDraft.title).field()
                HStack {
                    Label(w.book.chapter(n.page), systemImage: "book.closed").lineLimit(1)
                    TextField("自建主题（可选）", text: $w.noteDraft.topic).field()
                }
            }
            SourceLinks(sources: n.sources)
            if let diagrams = n.diagrams, !diagrams.isEmpty {
                Button("查看图解 · \(diagrams.count)") { showDiagrams = true }
                    .sheet(isPresented: $showDiagrams) {
                        VStack {
                            ScrollView {
                                ForEach(diagrams, id: \.self) { AnswerDiagram(source: $0) }
                            }
                            Button("完成") { showDiagrams = false }.keyboardShortcut(.cancelAction)
                        }.padding().frame(width: 580, height: 470)
                    }
            }
            if let source = n.sources.first(where: { !$0.rects.isEmpty && ($0.suspectFormula || $0.area) }) {
                HStack {
                    Text("文字可能遗漏公式，请对照原图校订").font(.caption).foregroundStyle(Color.amber)
                    Spacer()
                    Button("查看原图") { showingOriginal = true }
                        .popover(isPresented: $showingOriginal) { OriginalImage(source: source) }
                    Button(recognizingFormula ? "识别中…" : "AI 识别公式") { transcribe(source) }
                        .disabled(!w.aiReady || running)
                        .help("将选区截图发送到已连接的视觉模型，结果需核对")
                }
            }
            if !n.discussions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(n.discussions, id: \.self) { id in
                            let d = w.book.discussions.first { $0.id == id }
                            Button {
                                save()
                                w.openThread(id)
                            } label: {
                                Label(d?.title ?? "原讨论已删除", systemImage: "bubble.left")
                            }.disabled(d == nil)
                        }
                    }
                }
            }
            TextEditor(text: $w.noteDraft.body, selection: $choice).font(.system(size: 15)).lineSpacing(5)
                .scrollContentBackground(.hidden).padding(10)
                .frame(height: suggestion.isEmpty ? 212 : 130).background(
                    Color.fog, in: RoundedRectangle(cornerRadius: 10))
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.amber) }
            if !suggestion.isEmpty {
                HStack {
                    if let proof { ProofPanel(source: proof).frame(width: 380) }
                    ScrollView {
                        Text(AttributedString(suggestion.mathNotation.formattedReading)).textSelection(.enabled)
                            .tile(.minty)
                    }.frame(maxWidth: .infinity)
                }.frame(height: proof == nil ? 90 : 200)
                HStack {
                    Button("放弃建议") { suggestion = "" }
                    Button("采用建议") {
                        w.noteDraft.body = suggestion.mathNotation.readingDraft
                        suggestion = ""
                    }.buttonStyle(ActionStyle(selected: true))
                }
            }
            HStack(spacing: 2) {
                Button {
                    ask()
                } label: {
                    Label("提问", systemImage: "bubble.left")
                }.disabled(!w.aiReady || n.body.clean.isEmpty || running || append != nil)
                Button {
                    rewrite()
                } label: {
                    Label(running ? "改写中…" : "AI 改写", systemImage: "sparkles")
                }.disabled(!w.aiReady || n.body.clean.isEmpty || running || append != nil)
                Button("加入温故") {
                    save()
                    w.makeCard(n)
                }.disabled(n.body.clean.isEmpty || append != nil)
                Spacer()
                Button(append == nil ? "保存笔记" : "追加笔记") { save() }.buttonStyle(ActionStyle(primary: true))
                    .spotlight(.save)
                    .disabled(n.body.clean.isEmpty && !n.sources.contains(where: \.area))
            }
            if !w.aiReady { Text("在右上角设置中连接 API 后，可选中笔记提问或改写。").font(.caption).foregroundStyle(Color.muted) }
        }.frame(width: !suggestion.isEmpty && proof != nil ? 820 : 490).confirmRemoval($removal, workspace: w)
    }
    func save() {
        var note = w.noteDraft
        if note.title.clean.isEmpty {
            note.title = note.body.clean.isEmpty ? "第 \(note.page) 页框选" : note.body.clean.short(24)
        }
        if let i = w.book.notes.firstIndex(where: { $0.id == append }) {
            var old = w.book.notes[i]
            if let diagrams = note.diagrams {
                let existing = old.diagrams ?? []
                old.diagrams = existing + diagrams.filter { !existing.contains($0) }
            }
            old.body += "\n\n" + note.body
            old.sources += note.sources.filter { !old.sources.contains($0) }
            old.discussions += note.discussions.filter { !old.discussions.contains($0) }
            note = old
        }
        w.book.notes.removeAll { $0.id == note.id }
        w.book.notes.insert(note, at: 0)
        w.save()
        w.sheet = nil
        w.notify("笔记已保存")
    }
    func ask() {
        let n = w.noteDraft
        var content = n.body
        if let choice, case .selection(let range) = choice.indices, !range.isEmpty {
            content = String(content[range])
        }
        save()
        w.start(Source(page: n.page, text: content, note: n.id))
        w.draft += n.sources
        w.question = "请结合原文检查这段理解，指出需要修正或补充的地方。"
    }
    @LocalState private var showDiagrams = false
    @LocalState private var showingOriginal = false
    func transcribe(_ source: Source) {
        guard let config = w.config, let doc = w.pdf, let data = source.snapshot(in: doc) else {
            failure = "无法截取选区，请重新框选。"
            return
        }
        failure = ""
        proof = source
        recognizingFormula = true
        running = true
        Task {
            defer {
                recognizingFormula = false
                running = false
            }
            do {
                suggestion = try await config.generate(
                    "按图转写选区中的正文与公式，保留原变量和条件，使用 Unicode 数学符号。看不清的字符标为〔待核对〕，禁止猜测。",
                    "仅识别原图中与下列摘录有关的内容：" + source.text.visibleExcerpt.short(800), images: [data])
            } catch { failure = error.localizedDescription }
        }
    }
    func rewrite() {
        guard let config = w.config else { return }
        proof = nil
        let text = w.noteDraft.body
        running = true
        failure = ""
        Task {
            defer { running = false }
            do { suggestion = try await config.generate("保留原意，把笔记改写得简洁清晰。仅输出改写正文。", text) } catch {
                failure = error.localizedDescription
            }
        }
    }
}
