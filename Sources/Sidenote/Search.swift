import SwiftUI

struct Hit: Identifiable {
    var id = UUID()
    var label: String
    var source: Source
}
struct Search: View {
    @Environment(Workspace.self) var w
    @FocusState var focus: Bool
    @LocalState var results: [Hit] = []
    @LocalState var expanded: UUID?
    @LocalState var preview: NSImage?
    @LocalState var loading = false
    @LocalState var limit = 40
    var body: some View {
        @Bindable var w = w
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                TextField("搜索关键词", text: $w.query).textFieldStyle(.plain).focused($focus)
                if !w.query.isEmpty { Tool("xmark.circle.fill", "清除") { w.query = "" } }
            }.padding(.horizontal, 12).frame(height: 40).background(
                Color.fog, in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 6) {
                Button("书内原文") { w.scope = 0 }.buttonStyle(ActionStyle(selected: w.scope == 0))
                Button("学习记录") { w.scope = 1 }.buttonStyle(ActionStyle(selected: w.scope != 0))
                Spacer()
                if w.scope != 0 {
                    Menu {
                        ForEach(Array(["全部", "圈选", "讨论", "笔记"].enumerated()), id: \.offset) { i, name in
                            Button(name) { w.scope = i + 1 }
                        }
                    } label: {
                        Label(["全部", "圈选", "讨论", "笔记"][w.scope - 1], systemImage: "line.3.horizontal.decrease")
                    }.menuStyle(.borderlessButton).fixedSize()
                }
            }
            if w.pages.count < w.book.pages {
                ProgressView(
                    "正在索引 \(w.pages.count) / \(w.book.pages) 页", value: Double(w.pages.count),
                    total: Double(w.book.pages)
                ).controlSize(.small)
            }
            if w.scope == 0 && w.emptyPages > w.ocrPages.count {
                HStack {
                    Text("有 \(w.emptyPages - w.ocrPages.count) 页无可索引文字").font(.caption).foregroundStyle(
                        Color.muted)
                    Spacer()
                    if w.pages.indices.contains(w.position.page - 1), !w.pages[w.position.page - 1].indexable {
                        Button(w.recognizing ? "识别中…" : "本页 OCR") { w.readScan() }.disabled(w.recognizing)
                    }
                }
            }
            if w.query.clean.isEmpty {
                Text(w.scope == 0 ? "输入关键词查找原文" : "查找圈选、讨论和笔记").foregroundStyle(Color.muted).lineSpacing(4)
                    .padding(.vertical, 12)
            } else if loading {
                ProgressView().controlSize(.small)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        results.isEmpty
                            ? (w.scope == 0 ? "已索引文字中没有匹配结果" : "没有匹配结果")
                            : "\(results.count) \(w.scope == 0 ? "页原文" : "条记录")"
                    )
                    .font(.system(size: 12)).foregroundStyle(Color.muted)
                    if !results.isEmpty {
                        PageDistribution(pages: results.map(\.source.page), total: w.book.pages)
                    }
                }.padding(.horizontal, 4)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results.prefix(limit)) { hit in
                        let s = hit.source
                        VStack(alignment: .leading, spacing: 9) {
                            Button {
                                expanded = expanded == hit.id ? nil : hit.id
                                preview = expanded == nil || w.scope != 0 ? nil : previewImage(for: located(s))
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        if !hit.label.isEmpty { Text(hit.label).lineLimit(1) }
                                        if !hit.label.isEmpty { Spacer() }
                                        Text("第 \(s.page) 页")
                                    }.font(.system(size: 12)).foregroundStyle(Color.pine)
                                    Text(
                                        highlight(
                                            s.text.shortPreview.snippet(
                                                w.query.clean, length: expanded == hit.id ? 650 : 110))
                                    )
                                    .lineSpacing(4).lineLimit(expanded == hit.id ? 14 : 3).multilineTextAlignment(
                                        .leading)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if expanded == hit.id {
                                if let preview {
                                    Button {
                                        w.go(s.page, located(s))
                                    } label: {
                                        Image(nsImage: preview).resizable().scaledToFit()
                                            .accessibilityLabel("查看第 \(s.page) 页原始版式")
                                    }.buttonStyle(.plain).help("定位原文")
                                }
                                if let id = s.note, let note = w.book.notes.first(where: { $0.id == id }) {
                                    SourceLinks(sources: note.sources)
                                }
                                if let id = s.thread, let d = w.book.discussions.first(where: { $0.id == id }) {
                                    SourceLinks(sources: d.sources)
                                }
                            }
                            HStack(spacing: 2) {
                                Button(s.note != nil ? "打开笔记" : s.thread != nil ? "打开讨论" : "定位原文") {
                                    if let id = s.note, let note = w.book.notes.first(where: { $0.id == id }) {
                                        w.noteDraft = note
                                        w.sheet = .note
                                    } else if let id = s.thread {
                                        w.openThread(id)
                                    } else {
                                        w.go(s.page, located(s))
                                    }
                                }
                                Button(w.active == nil ? "用于提问" : "加入当前讨论") {
                                    let ref = located(s)
                                    if let id = w.active { w.attach(ref, to: id) } else { w.start(ref) }
                                }.disabled(w.active == nil && !w.aiReady)
                            }
                        }.recordRow()
                    }
                    if results.count > limit { Button("显示更多") { limit += 40 } }
                }
            }
        }.padding(16)
            .task(id: w.searchFocus) {
                await Task.yield()
                guard !Task.isCancelled else { return }
                focus = true
            }
            .task(id: "\(w.scope)-\(w.pages.count)-\(w.ocrPages.count)-" + w.query) {
                let query = w.query.clean
                let scope = w.scope
                let book = w.book
                let pages = w.pages
                expanded = nil
                limit = 40
                results = []
                guard !query.isEmpty else {
                    loading = false
                    return
                }
                loading = true
                try? await Task.sleep(for: .milliseconds(170))
                if Task.isCancelled { return }
                let found = await Self.find(query, scope, book, pages)
                if !Task.isCancelled {
                    results = found
                    loading = false
                }
            }
    }
    func highlight(_ line: String) -> AttributedString {
        var a = AttributedString(line)
        if let r = a.range(of: w.query.clean, options: .caseInsensitive) {
            a[r].backgroundColor = Color(hex: 0xffe7a9)
        }
        return a
    }
    func previewImage(for source: Source) -> NSImage? {
        guard let pdf = w.pdf, let page = pdf.page(at: source.page - 1),
            let match = source.rects.first
        else { return nil }
        let bounds = page.bounds(for: .cropBox)
        let height = min(210, bounds.height)
        let y = min(bounds.maxY - height, max(bounds.minY, match.midY - height / 2))
        let region = CGRect(x: bounds.minX, y: y, width: bounds.width, height: height)
        guard let data = pdf.crop(Source(page: source.page, rects: [region], area: true)) else { return nil }
        return NSImage(data: data)
    }

    func located(_ s: Source) -> Source {
        guard w.scope == 0, let pdf = w.pdf else { return s }
        var ref = Source.locate(w.query.clean, page: s.page, document: pdf)
        if let lines = w.scanLines[s.page], let page = pdf.page(at: s.page - 1) {
            ref.ocr = true
            ref.rects = ScanLine.matches(w.query, lines: lines, page: page)
        }
        ref.text = s.text.snippet(w.query.clean, length: 320)
        return ref
    }
    nonisolated static func find(_ query: String, _ scope: Int, _ b: Book, _ pages: [String]) async -> [Hit] {
        var hits: [Hit] = []
        let needle = query.compact.lowercased()
        func add(_ label: String, _ source: Source) {
            if source.text.compact.lowercased().contains(needle) { hits.append(Hit(label: label, source: source)) }
        }
        if scope == 0 {
            for (i, text) in pages.enumerated() {
                add(b.chapters.isEmpty ? "" : b.chapter(i + 1), Source(page: i + 1, text: text.readingText))
            }
        }
        if scope == 1 || scope == 2 { for s in b.marks { add("圈选", s) } }
        if scope == 1 || scope == 3 {
            for d in b.discussions {
                let text =
                    d.title + "\n"
                    + d.turns.map { $0.question + "\n" + ReplyDiagram.prose($0.answer) }.joined(separator: "\n")
                add("讨论 · " + d.title, Source(page: d.page, text: text, thread: d.id))
            }
        }
        if scope == 1 || scope == 4 {
            for n in b.notes {
                add(
                    "笔记 · " + n.title,
                    Source(page: n.page, text: n.title + "\n" + n.body + "\n" + n.topic, note: n.id))
            }
        }
        return hits
    }
}

/// A compact map of match density in evenly spaced ranges of PDF pages.
struct PageDistribution: View {
    let pages: [Int]
    let total: Int

    var body: some View {
        let count = min(32, max(1, total))
        let groups = Dictionary(grouping: Set(pages)) { page in
            min(count - 1, max(0, (page - 1) * count / max(1, total)))
        }
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<count, id: \.self) { index in
                let hits = groups[index]?.count ?? 0
                Capsule().fill(hits == 0 ? Color.line : Color.pine.opacity(min(1, 0.55 + Double(hits) * 0.13)))
                    .frame(height: hits > 0 ? 7 : 2)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 10)
        .accessibilityLabel("命中页在全书中的分布，共 \(Set(pages).count) 页")
        .help("从左到右对应全书页序，绿色表示有命中")
    }
}

struct RetrievalRow: View {
    @Environment(Workspace.self) var w
    let lookup: Retrieval
    let title: String
    @LocalState private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                    Text(title)
                    Spacer(minLength: 4)
                    Text(lookup.results.isEmpty ? "无命中" : "\(lookup.results.count) 页")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9))
                }
                .foregroundStyle(Color.muted).font(.system(size: 12))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("检索 \(lookup.query)，\(lookup.results.count) 页")
            if !lookup.results.isEmpty {
                PageDistribution(pages: lookup.results.map(\.page), total: lookup.total)
            }
            if expanded {
                Text(lookup.query).font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(2)
                if lookup.indexed < lookup.total {
                    Text("已查 \(lookup.indexed) / \(lookup.total) 页")
                        .font(.system(size: 11)).foregroundStyle(Color.muted)
                }
                ForEach(lookup.results) { source in
                    Button {
                        w.go(source.page, source)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("第 \(source.page) 页", systemImage: "arrow.up.right")
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.pine)
                            Text(source.text).font(.system(size: 12)).lineSpacing(3)
                                .multilineTextAlignment(.leading).lineLimit(3)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).recordRow()
                }
            }
        }
        .padding(9).background(Color.fog, in: RoundedRectangle(cornerRadius: 8))
    }
}
