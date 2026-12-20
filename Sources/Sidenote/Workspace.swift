import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum Panel: String, CaseIterable {
    case chat = "讨论"
    case notes = "笔记"
    case search = "搜索"
    case review = "温故"

}
enum Sheet: String, Identifiable {
    case settings, note, card, link
    var id: String { rawValue }
}
struct Jump {
    var id = UUID()
    var position: Position
    var target: Source?
}
@MainActor @Observable final class Workspace {
    let library = Library()
    var config: ModelConfig?
    var modelSlots = ModelSlots()
    var selectedModelID: UUID?
    var selectedModel: ModelSlot? { modelSlots.slots.first { $0.id == selectedModelID } }
    var loadingModels = false
    var savingModels = false
    var modelLoadError: String?
    func loadModels() {
        guard !loadingModels, !isDemo else { return }
        loadingModels = true
        modelLoadError = nil
        Task {
            defer { loadingModels = false }
            do {
                modelSlots = try await Task.detached { try ModelSlots.load() }.value
                let stored = UserDefaults.standard.string(forKey: "selectedAIModel").flatMap(
                    UUID.init(uuidString:))
                selectModel(stored)
            } catch {
                modelLoadError = error.localizedDescription
            }
        }
    }
    func selectModel(_ id: UUID?) {
        let slot = modelSlots.slots.first { $0.id == id } ?? modelSlots.slots.first
        selectedModelID = slot?.id
        config = slot?.config
        if ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] == nil {
            UserDefaults.standard.set(slot?.id.uuidString, forKey: "selectedAIModel")
        }
    }
    func saveModels(_ store: ModelSlots, selected: UUID?) async throws {
        guard !savingModels, !loadingModels else { throw StudyError("请等待当前模型设置操作完成。") }
        savingModels = true
        defer { savingModels = false }
        try await Task.detached { try store.save() }.value
        modelSlots = store
        selectModel(selected)
    }
    var tour: Walkthrough?
    let isDemo: Bool
    var practiceRect: CGRect?
    var welcomed =
        ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] == nil
        && UserDefaults.standard.bool(forKey: "welcomed")
    var aiReady: Bool { config != nil }
    func enter(guided: Bool = true) {
        if ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] == nil {
            UserDefaults.standard.set(true, forKey: "welcomed")
        }
        welcomed = true
        loadLibrary()
        if guided { startTour() } else { endTour() }
    }
    var books: [Book] = []
    var book = Book(title: "", pages: 0)
    var pdf: PDFDocument?
    var panel = Panel.chat
    var right = true
    var left = false
    var area = false
    var list = false
    var scale: CGFloat = 1
    var position = Position()
    var jump = Jump(position: Position())
    var back: Position?
    var selection: Source?
    var selectionPoint = CGPoint.zero
    var focusedMark: Source?
    var active: UUID?
    var draft: [Source] = []
    var question = ""
    var chatFocus = 0
    var noteDraft = Note(title: "", body: "", sources: [])
    var cardDraft = Card(question: "", answer: "", sources: [])
    var linkDraft: Source?
    var sheet: Sheet?
    var error: String?
    var toast: String?
    @ObservationIgnored var replies: [UUID: Task<Void, Never>] = [:]
    var busy = Set<UUID>()
    var focusedReading = false
    var savedPanels = (left: false, right: true)
    func toggleReading() {
        if focusedReading {
            (left, right) = savedPanels
        } else {
            savedPanels = (left, right || !left)
            left = false
            right = false
        }
        focusedReading.toggle()
        selection = nil
    }
    var live: [UUID: LiveAnswer] = [:]
    var reminder = false
    var session: [UUID] = []
    var roundAnswered = 0
    var roundSummary: Int?
    var planner = ReviewHarness()
    func refreshPlan() {
        let otherCards = books.filter { $0.id != book.id }.flatMap(\.cards)
        planner = ReviewHarness(history: otherCards + book.cards)
    }
    var revealed = false
    var reread: Card?
    var origin: Position?
    var searchFocus = 0
    var query = ""
    var scope = 0
    var pages: [String] = []
    var scanLines: [Int: [ScanLine]] = [:]
    var ocrPages = Set<Int>()
    var recognizing = false
    var emptyPages = 0
    @ObservationIgnored var indexTask: Task<Void, Never>?
    @ObservationIgnored var saveTask: Task<Void, Never>?
    var thread: Discussion? { book.discussions.first { $0.id == active } }
    var sources: [Source] { thread?.sources ?? draft }
    var current: Card? { book.cards.first { $0.id == session.first } }

    init(isDemo: Bool = false) {
        self.isDemo = isDemo
        if isDemo { return }
        if ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] == nil { loadModels() }
        if welcomed {
            loadLibrary()
            if !UserDefaults.standard.bool(forKey: "finishedWalkthrough") { startTour() }
        }
    }
    func loadLibrary() {
        do {
            let wasNew = !FileManager.default.fileExists(atPath: library.root.path)
            books = try library.load()
            if wasNew, books.isEmpty, let url = Bundle.main.url(forResource: "山野观察笔记", withExtension: "pdf") {
                books = [try library.add(url, sample: true)]
            }
        } catch { self.error = error.localizedDescription }
    }
    func notify(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if toast == text { toast = nil }
        }
    }
    func save() {
        guard !isDemo, pdf != nil else { return }
        book.position = origin ?? position
        if let i = books.firstIndex(where: { $0.id == book.id }) { books[i] = book }
        do { try library.save(book) } catch { self.error = error.localizedDescription }
    }
    func scrolled(_ next: Position) {
        guard !isDemo else { return }
        guard next != position else { return }
        position = next
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { save() }
        }
    }
    func choose() {
        guard !isDemo, tour == nil else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf]
        p.allowsMultipleSelection = true
        if p.runModal() == .OK { add(p.urls) }
    }
    func add(_ urls: [URL]) {
        guard welcomed, !isDemo, tour == nil else { return }
        var first: Book?
        for url in urls {
            do {
                let item = try library.add(url)
                books.insert(item, at: 0)
                if first == nil { first = item }
            } catch { self.error = error.localizedDescription }
        }
        if let first { open(first) }
    }
    func trash(_ item: Book) {
        guard !isDemo, tour == nil, pdf == nil, books.contains(where: { $0.id == item.id }) else { return }
        do {
            try library.archive(item)
            books.removeAll { $0.id == item.id }
            for discussion in item.discussions { replies[discussion.id]?.cancel() }
            notify("已移到最近删除")
        } catch { self.error = "无法移到最近删除。\(error.localizedDescription)" }
    }
    func home() {
        save()
        indexTask?.cancel()
        pdf = nil
        selection = nil
        reminder = false
        session = []
        roundSummary = nil
        origin = nil
        reread = nil
        loadLibrary()
    }
    func open(_ item: Book) {
        guard welcomed else { return }
        save()
        let url = library.file(item.id)
        guard let doc = PDFDocument(url: url) else {
            error = "找不到这本书的 PDF 文件。"
            return
        }
        book = item
        refreshPlan()
        focusedReading = false
        for i in book.discussions.indices {
            for j in book.discussions[i].turns.indices {
                book.discussions[i].turns[j].reconcileCitations()
            }
        }
        position = item.position
        jump = Jump(position: position)
        back = nil
        pdf = doc
        panel = !aiReady && item.discussions.isEmpty ? .notes : .chat
        right = true
        scale = 1
        area = false
        list = false
        selection = nil
        focusedMark = nil
        active = item.discussions.first(where: { d in d.sources.contains { $0.page == position.page } })?.id
        draft = []
        question = ""
        query = ""
        scope = 0
        session = []
        roundSummary = nil
        origin = nil
        reread = nil
        reminder = !item.due.isEmpty || !item.unfinished.isEmpty
        pages = []
        scanLines = [:]
        ocrPages = []
        recognizing = false
        emptyPages = 0
        indexTask?.cancel()
        indexTask = Task.detached(priority: .utility) { [weak self] in
            guard let document = PDFDocument(url: url) else { return }
            var batch: [String] = []
            for i in 0..<document.pageCount {
                if Task.isCancelled { return }
                batch.append(autoreleasepool { document.page(at: i)?.string ?? "" })
                if batch.count == 10 || i + 1 == document.pageCount {
                    await self?.indexed(batch, id: item.id)
                    batch = []
                }
            }
        }
    }
    func indexed(_ batch: [String], id: UUID) {
        if book.id == id && !Task.isCancelled {
            emptyPages += batch.filter { !$0.indexable }.count
            pages.append(contentsOf: batch)
        }
    }
    func show(_ next: Panel) {
        if focusedReading { toggleReading() }
        right = true
        panel = next
        if next == .review { refreshPlan() }
        if next == .search { searchFocus += 1 }
        selection = nil
    }
    func go(_ page: Int, _ target: Source? = nil, remember: Bool = true, query: String? = nil) {
        guard (1...max(1, book.pages)).contains(page) else { return }
        if remember && (target == nil || back == nil) { back = position }
        selection = nil
        position = Position(page: page)
        let located = pdf.flatMap {
            target?.highlighted(in: $0, query: query ?? "")
        }
        jump = Jump(position: position, target: located ?? target)
    }
    func restore(_ pos: Position) {
        back = nil
        position = pos
        jump = Jump(position: pos)
    }
    func openThread(_ id: UUID) {
        guard book.discussions.contains(where: { $0.id == id }) else {
            notify("原讨论已删除")
            return
        }
        if active != id { question = "" }
        active = id
        list = false
        focusedMark = nil
        draft = []
        show(.chat)
    }
    func start(_ source: Source? = nil) {
        active = nil
        question = ""
        draft = source.map { [$0] } ?? []
        list = false
        focusedMark = nil
        show(.chat)
        chatFocus += 1
    }
    func attach(_ source: Source, to id: UUID) {
        change(id) { d in
            if !d.sources.contains(where: {
                $0.id == source.id
                    || ($0.page == source.page && $0.text == source.text && $0.rects == source.rects)
            }) {
                d.sources.append(source)
            }
        }
        openThread(id)
        sheet = nil
        chatFocus += 1
    }
    func change(_ id: UUID, _ update: (inout Discussion) -> Void) {
        guard let i = book.discussions.firstIndex(where: { $0.id == id }) else { return }
        update(&book.discussions[i])
        save()
    }
    func send(retry: Bool = false, deepen: Bool = false) {
        guard let config, let pdf else { return }
        var d = thread ?? Discussion(title: question.clean.short(34), sources: draft)
        guard !busy.contains(d.id) else { return }
        if !retry {
            let query = deepen ? d.turns.last?.question ?? "" : question.clean
            guard !query.isEmpty else { return }
            if d.sources.isEmpty { d.sources = [Source(page: position.page)] }
            d.turns.append(Turn(question: query, inputs: d.sources, readingPage: position.page, deeper: deepen))
            if !deepen { question = "" }
            draft = []
        }
        guard var t = d.turns.last else { return }
        t.error = nil
        t.modelName = selectedModel?.title ?? config.model
        t.answer = ""
        t.lookups = nil
        d.turns[d.turns.count - 1] = t
        let pending = t
        book.discussions.removeAll { $0.id == d.id }
        book.discussions.insert(d, at: 0)
        active = d.id
        busy.insert(d.id)
        save()
        let id = book.id
        let did = d.id
        var texts = pages
        for page in Set(t.inputs.map(\.page) + [t.readingPage].compactMap { $0 })
        where page > pages.count && page <= book.pages {
            if page > texts.count { texts += Array(repeating: "", count: page - texts.count) }
            texts[page - 1] = pdf.page(at: page - 1)?.string ?? ""
        }
        var imagesByPage: [Int: [Data]] = [:]
        for input in t.inputs where input.area {
            if let image = input.snapshot(in: pdf) { imagesByPage[input.page, default: []].append(image) }
        }
        let runner = Harness(
            config: config, pages: texts, thread: d, imagesByPage: imagesByPage, ocrPages: ocrPages,
            indexedCount: pages.count,
            totalPages: book.pages)
        replies[did] = Task {
            var result = pending
            do {
                result = try await runner.answer { update in
                    await MainActor.run {
                        var current = self.live[pending.id] ?? LiveAnswer()
                        switch update {
                        case .text(let fragment): current.text += fragment
                        case .searching(let query): current.query = query
                        case .retrieved(let lookup):
                            current.query = nil
                            current.lookups.append(lookup)
                        }
                        self.live[pending.id] = current
                    }
                }
            } catch {
                result.error = Task.isCancelled ? "已停止生成" : error.localizedDescription
                result.lookups = live[t.id]?.lookups
                result.answer = live[t.id]?.text.clean ?? ""
            }
            live.removeValue(forKey: t.id)
            replies[did] = nil
            busy.remove(did)
            if book.id == id && self.pdf != nil {
                change(did) { thread in
                    if let j = thread.turns.firstIndex(where: { $0.id == t.id }) { thread.turns[j] = result }
                }
            } else if let i = books.firstIndex(where: { $0.id == id }),
                let j = books[i].discussions.firstIndex(where: { $0.id == did }),
                let k = books[i].discussions[j].turns.firstIndex(where: { $0.id == t.id })
            {
                books[i].discussions[j].turns[k] = result
                do { try library.save(books[i]) } catch { self.error = error.localizedDescription }
            }
        }
    }
    func makeNote(_ text: String, _ sources: [Source], _ discussion: Discussion? = nil, diagrams: [String] = []) {
        let draftText = discussion == nil ? text.readingText.visibleExcerpt : text.readingDraft
        noteDraft = Note(
            title: discussion?.title ?? draftText.clean.short(18), body: draftText,
            diagrams: diagrams.isEmpty ? nil : diagrams, sources: sources,
            discussions: discussion.map { [$0.id] } ?? [])
        selection = nil
        sheet = .note
    }
    func makeCard(_ note: Note) {
        cardDraft = Card(
            question: "如何用自己的话解释「\(note.title)」？", answer: note.body.readingDraft, sources: note.sources,
            note: note.id,
            discussion: note.discussions.first)
        sheet = .card
    }
    func beginReview(_ cards: [Card]) {
        guard !cards.isEmpty else { return }
        reminder = false
        roundSummary = nil
        roundAnswered = 0
        show(.review)
        session = (book.unfinished.isEmpty ? planner.round(cards) : book.unfinished).map(\.id)
        book.pendingReview = session
        save()
        revealed = false
        reread = nil
        origin = position
    }
    func rate(_ grade: String) {
        guard let i = book.cards.firstIndex(where: { $0.id == session.first }) else { return }
        refreshPlan()
        roundAnswered += 1
        book.cards[i].rate(grade, using: planner)
        refreshPlan()
        session.removeFirst()
        book.pendingReview = session.isEmpty ? nil : session
        revealed = false
        save()
        if grade == "需要重读" {
            let c = book.cards[i]
            reread = c
            if let s = c.sources.first { go(s.page, s, remember: false) }
        } else if session.isEmpty {
            completeRound()
        }
    }
    func completeRound() {
        roundSummary = roundAnswered
        finishReview()
    }
    func finishReview() {
        if let origin { restore(origin) }
        origin = nil
        reread = nil
        session = []
        revealed = false
    }
}
extension PDFDocument {
    func crop(_ s: Source) -> Data? {
        guard let page = page(at: s.page - 1), let box = s.rects.first else { return nil }
        let r = box.applying(page.transform(for: .cropBox))
        guard r.isFinite else { return nil }
        let k = min(3, 1400 / max(r.width, r.height))
        guard
            let ctx = CGContext(
                data: nil, width: max(1, Int(r.width * k)), height: max(1, Int(r.height * k)), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(r)
        page.renderPage(in: ctx)
        guard let image = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
