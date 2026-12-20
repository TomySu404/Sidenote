import PDFKit
import Testing

@testable import Sidenote

private var sample: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Sample/山野观察笔记.pdf")
}
private func temporary() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

@Test func bookAndSourcesSurviveReopen() async throws {
    let root = temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    try library.prepare()
    var book = try library.add(sample, sample: true)
    let second = try library.add(sample)
    #expect(book.id != second.id)
    #expect(second.notes.isEmpty)
    #expect(book.chapters.count == 16)
    #expect(book.chapter(6) == "光与山色")
    #expect(book.marks.count == 2)
    let pdf = try #require(PDFDocument(url: sample))
    let extra = Source.locate("太阳接近地平线", page: 7, document: pdf)
    #expect(!extra.rects.isEmpty)
    book.discussions[0].sources.append(extra)
    book.position = Position(page: 7, fraction: 0.3)
    try library.save(book)
    let saved = try #require(library.load().first { $0.id == book.id })
    #expect(saved.discussions == book.discussions)
    #expect(saved.marks.map(\.page) == [6, 7, 8])
    #expect(saved.position == book.position)
    book.discussions = []
    try library.save(book)
    let after = try #require(library.load().first { $0.id == book.id })
    #expect(after.notes.first?.sources.first?.page == 6)
    #expect(after.notes.first?.body == saved.notes.first?.body)
    let records = await Search.find("蓝光", 1, saved, [])
    #expect(records.count >= 3)
    let pages = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
    let hits = await Search.find("蓝光", 0, saved, pages)
    #expect(hits.map(\.source.page) == [6, 7])
}

@Test func areaOnImageOnlyPage() throws {
    let page = try #require(
        PDFPage(
            image: NSImage(size: NSSize(width: 180, height: 100), flipped: false) { r in
                NSColor.blue.setFill()
                r.fill()
                return true
            }))
    let pdf = PDFDocument()
    pdf.insert(page, at: 0)
    #expect(page.string?.clean.isEmpty != false)
    let src = Source(page: 1, rects: [CGRect(x: 10, y: 10, width: 60, height: 45)], area: true)
    let crop = try #require(pdf.crop(src))
    let rep = try #require(NSBitmapImageRep(data: crop))
    #expect(rep.pixelsWide == 180)
    let pixel = try #require(rep.colorAt(x: 10, y: 10)?.usingColorSpace(.deviceRGB))
    #expect(pixel.blueComponent > pixel.redComponent)
    #expect(try JSONDecoder().decode(Source.self, from: JSONEncoder().encode(src)) == src)
}

@Test func intervalsAndPersistence() throws {
    let today = Calendar.current.startOfDay(for: Date())
    var card = Card(question: "问题", answer: "答案", sources: [], due: today)
    var day = today
    var intervals = [Int]()
    for _ in 0..<6 {
        card.rate("想起来了", at: day)
        intervals.append(ReviewHarness(at: card.due).days(from: day))
        day = card.due
    }
    #expect(intervals.first == 3)
    #expect(intervals.last! > intervals.first!)
    #expect(intervals.allSatisfy { (1...90).contains($0) })
    let next = card.due
    let rehearsal = next.adding(days: -1)
    let stability = ReviewHarness(at: rehearsal).memory(card).stability
    card.rate("想起来了", at: rehearsal)
    #expect(card.due == next)
    #expect(ReviewHarness(at: rehearsal).memory(card).stability == stability)
    card.rate("需要重读", at: rehearsal)
    for _ in 0..<4 { card.rate("需要重读", at: rehearsal) }
    let afterFailure = ReviewHarness(at: rehearsal).memory(card)
    #expect(afterFailure.stability == 1)
    #expect(card.due == rehearsal.adding(days: 1))
    #expect(ReviewHarness(at: rehearsal, history: [card]).target >= 0.88)
    #expect(try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(card)) == card)
}

@Test func keywordRetrievalAndHistory() {
    let turns = (1...14).map { Turn(question: "问题\($0)", answer: "回答\($0)") }
    let d = Discussion(title: "本页", sources: [], turns: turns)
    let runner = Harness(config: ModelConfig(), pages: ["蓝光", "山脉", "蓝光进入眼睛"], thread: d)
    #expect(runner.rankedPages("蓝光", near: 1, excluding: [1]) == [3, 2])
    #expect(!runner.history.contains("问题1 → 回答1"))
    #expect(runner.history.contains("问题8 → 回答8"))
    #expect(runner.history.contains("答：回答13"))
    #expect(!runner.history.contains("问题14"))
}

@Test func rejectMissingKeyAndInsecureRemoteURL() async {
    await #expect(throws: StudyError.self) { try await ModelConfig().test() }
    await #expect(throws: StudyError.self) {
        try await ModelConfig(endpoint: "http://example.com/v1", key: "invalid").test()
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
func testLoopbackAPI() async throws {
    var config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1/", key: "invalid").normalized
    #expect(config.endpoint.hasSuffix("/chat/completions"))
    await #expect(throws: StudyError.self) { try await config.test() }
    config.key = "local-test"
    config.model = "invalid"
    await #expect(throws: StudyError.self) { try await config.test() }
    config.model = "qa"
    try await config.test()
    let source = Source(page: 6, text: String(repeating: "蓝光和云层", count: 18))
    let d = Discussion(title: "本页", sources: [source], turns: [Turn(question: "蓝光检索测试", inputs: [source])])
    let runner = Harness(config: config, pages: ["山谷中的溪流", "", "", "", "", source.text], thread: d)
    let turn = try await runner.answer()
    #expect(turn.engine.contains("已查本书"))
    #expect(turn.citations.map(\.page) == [6])
    #expect(turn.answer.contains("本地测试回复"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
func streamingRetrievalHasSeparateEvidenceAndText() async throws {
    let config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "qa", key: "local-test").normalized
    let pages = (1...20).map { "植物与泥土，第 \($0) 页的观察记录。" }
    let thread = Discussion(
        title: "概念", sources: [], turns: [Turn(question: "哈密顿算符的对易关系", readingPage: 1)])
    var runner = Harness(config: config, pages: pages, thread: thread)
    var fragments: [String] = []
    let turn = try await runner.answer { update in
        if case .text(let text) = update { fragments.append(text) }
    }
    #expect(turn.lookups?.map { $0.results.map(\.page) } == [Array(1...8), Array(9...16), Array(17...20)])
    #expect(fragments.count > 1)
    #expect(fragments.joined() == turn.answer)
    #expect(turn.answer == "已收到补充资料 [p.16]")
    #expect(turn.citations.map(\.page) == [16])

    runner.config.model = "json-only"
    runner.thread.turns[0].question = "植物与泥土"
    let enough = try await runner.answer()
    #expect(enough.lookups?.first?.results.count == 8)
    #expect(enough.lookups?.count == 1)
    #expect(enough.answer.contains("本地测试回复"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] != nil))
@MainActor func offlineReviewAndPosition() throws {
    let w = Workspace()
    w.welcomed = true
    try w.library.prepare()
    var book = try w.library.add(sample, sample: true)
    book.cards[0].due = Date().adding(days: -3)
    book.cards.append(Card(question: "二", answer: "答", sources: [], due: Date().adding(days: -2)))
    w.open(book)
    #expect(!w.aiReady)
    #expect(w.reminder)
    w.start()
    w.question = "离线不会提交"
    w.send()
    #expect(w.thread == nil)
    w.go(7)
    w.beginReview(w.book.due)
    #expect(!w.reminder && !w.revealed)
    w.rate("需要重读")
    #expect(w.position.page == 6)
    w.finishReview()
    #expect(w.position.page == 7)
    #expect(w.book.due.count == 1)
    w.home()
    let reloaded = try #require(w.books.first { $0.id == book.id })
    #expect(reloaded.position.page == 7)
    #expect(reloaded.due.count == 1)
    #expect(reloaded.unfinished.count == 1)
    w.open(reloaded)
    w.beginReview(w.book.unfinished)
    #expect(w.current?.question == "二")
    w.rate("想起来了")
    #expect(w.book.unfinished.isEmpty)
    #expect(w.roundSummary == 1)
    w.home()
}

@Test(
    .enabled(
        if: ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] != nil
            && ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
@MainActor func retryUsesOriginalQuestionAndSources() async throws {
    let w = Workspace()
    w.welcomed = true
    try w.library.prepare()
    let b = try w.library.add(sample, sample: true)
    w.open(b)
    w.config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "qa", key: "bad").normalized
    w.question = "追问蓝光"
    w.send()
    for _ in 0..<200 where !w.busy.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    let failed = try #require(w.thread?.turns.last)
    #expect(failed.error?.contains("401") == true)
    #expect(failed.question == "追问蓝光")
    #expect(failed.inputs.first?.page == 6)
    w.config?.key = "local-test"
    w.send(retry: true)
    for _ in 0..<200 where !w.busy.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    let reply = try #require(w.thread?.turns.last)
    #expect(reply.error == nil)
    #expect(!reply.answer.isEmpty)
    #expect(reply.id == failed.id)
    #expect(reply.inputs == failed.inputs)
    #expect(w.thread?.turns.count == 2)
    w.home()
}

@Test @MainActor func tutorialUsesDisposablePracticeData() throws {
    let tour = try #require(Walkthrough(url: sample))
    let demo = tour.demo
    #expect(demo.isDemo && !demo.aiReady)
    #expect(demo.pdf == nil && tour.step == .book)
    tour.move(-1)
    #expect(tour.step == .book)
    tour.move(1)
    #expect(demo.pdf === tour.document)
    #expect(demo.jump.target?.page == 6)
    tour.move(1)
    #expect(demo.selection == tour.quote)
    tour.move(1)
    #expect(demo.noteDraft.body == tour.quote.text)
    tour.move(1)
    #expect(demo.panel == .notes)
    #expect(demo.book.notes.count == tour.sample.notes.count + 1)
    #expect(demo.books[0].notes == tour.sample.notes)
    tour.move(-1)
    tour.move(1)
    #expect(demo.book.notes.count == tour.sample.notes.count + 1)
    tour.move(1)
    #expect(demo.panel == .review && demo.session.isEmpty)
    tour.move(1)
    #expect(demo.current != nil && !demo.revealed)
    tour.move(1)
    #expect(demo.revealed && tour.step == .finish)
    tour.move(1)
    #expect(tour.step == .finish)
    for _ in 1..<TourStep.allCases.count { tour.move(-1) }
    #expect(tour.step == .book && demo.pdf == nil)
    #expect(demo.book.cards == tour.sample.cards)
}

@Test func hintsFitInsideWindowWithoutCoveringTargets() {
    for size in [
        CGSize(width: 1000, height: 660), CGSize(width: 1330, height: 850), CGSize(width: 1920, height: 1000),
    ] {
        let bounds = CGRect(origin: .zero, size: size)
        for rect in [
            CGRect(x: 96, y: 244, width: 116, height: 34),
            CGRect(x: 253, y: size.height * 0.65, width: 435, height: 24),
            CGRect(x: size.width - 98, y: 60, width: 79, height: 53),
            CGRect(x: size.width / 2 + 127, y: size.height - 90, width: 100, height: 35),
            CGRect(x: size.width - 332, y: 315, width: 300, height: 70),
        ] {
            let layout = HintLayout(bounds: size, rect: rect)
            #expect(bounds.contains(layout.card))
            #expect(!layout.target.intersects(layout.card))
        }
    }
}

@Test @MainActor func longReplyFitsAfterRepeatedResizing() {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 5
    style.paragraphSpacing = 3
    let answer = NSAttributedString(
        string: String(repeating: "蓝光与山色 · A2R\n请结合原文解释这项实验的结论和前提，如何理解实验结果？[p.6][p.7]\n\n", count: 15) + "最后一行。",
        attributes: [.font: NSFont.systemFont(ofSize: 15), .paragraphStyle: style])
    let storage = NSTextStorage(attributedString: answer)
    let layout = NSLayoutManager()
    storage.addLayoutManager(layout)
    let container = NSTextContainer()
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    for width: CGFloat in [300, 480, 344, 630, 310, 300] {
        container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let size = SelectableText.measuredSize(answer, width: width)
        #expect(size.height >= layout.usedRect(for: container).height)
    }
}

@Test @MainActor func importedCoverAndReaderResizing() async throws {
    let root = temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    try library.prepare()
    let imported = try library.add(sample)
    let url = library.file(imported.id)
    let cover = try #require(await Thumbnail.load(url: url, number: 1))
    #expect(cover.size.width > 0 && cover.size.height > 0)
    #expect(await Thumbnail.load(url: url, number: 999) == nil)
    let w = Workspace(isDemo: true)
    w.pdf = PDFDocument(url: url)
    w.book = imported
    w.go(6)
    let scroll = BookScroll(w)
    for width: CGFloat in [370, 900, 580, 1200, 425] {
        scroll.frame = CGRect(x: 0, y: 0, width: width, height: 620)
        scroll.arrange()
        #expect(scroll.paper.frames.count == imported.pages)
        #expect(abs(scroll.contentView.bounds.minY - scroll.paper.frames[5].minY + 22) < 2)
        #expect(scroll.paper.frames[5].maxX <= width)
    }
}

@Test func citationsRecoverRangesAndRejectMissingPages() {
    let sources = (1...8).map { Source(page: $0, text: "依据 \($0)") }
    var turn = Turn(
        question: "A2R", answer: "[p.1–2, p.4]、[p.5]、[p.4–6] 和第 20 页",
        citations: [sources[4], sources[5]],
        lookups: [Retrieval(query: "A2R", results: sources, indexed: 8, total: 8)])
    turn.reconcileCitations()
    #expect(turn.citations.map(\.page) == [1, 2, 4, 5, 6])
    #expect(turn.unsupportedPages == [20])
    #expect("## 标题\n- **词条**\n1. 结论".readingDraft == "标题\n•  词条\n1. 结论")
    #expect("use\nthe gen-\neration.Our".readingText == "use the generation. Our")
    #expect("well-known".readingText == "well-known")
}

@Test @MainActor func returningFromCitationsAndFocusRestoresReading() throws {
    let w = Workspace(isDemo: true)
    let document = try #require(PDFDocument(url: sample))
    w.pdf = document
    w.book = Book.example(document)
    w.left = true
    w.right = true
    w.toggleReading()
    #expect(!w.left && !w.right)
    w.toggleReading()
    #expect(w.left && w.right)
    let start = Position(page: 4, fraction: 0.47)
    w.position = start
    w.go(6, Source(page: 6, text: "波长较短的蓝光比红光更容易被空气分子散射。"))
    #expect(w.jump.target?.rects.isEmpty == false)
    w.go(7, Source(page: 7))
    #expect(w.back == start)
    w.restore(try #require(w.back))
    #expect(w.position == start)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
@MainActor func cancelledAnswerCanRetryInPlace() async throws {
    let w = Workspace()
    w.welcomed = true
    try w.library.prepare()
    w.open(try w.library.add(sample))
    w.config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "qa", key: "local-test").normalized
    w.question = "蓝光"
    w.send()
    let id = try #require(w.active)
    let turn = try #require(w.thread?.turns.last?.id)
    w.replies[id]?.cancel()
    await w.replies[id]?.value
    #expect(w.thread?.turns.last?.error == "已停止生成")
    #expect(w.live.isEmpty && w.busy.isEmpty)
    w.send(retry: true)
    await w.replies[id]?.value
    #expect(w.thread?.turns.last?.id == turn)
    #expect(w.thread?.turns.last?.answer.isEmpty == false)
    w.home()
}

@Test func memoryRiskUsesActualHistoryAndRoundInterleavesSources() {
    let day = Calendar.current.startOfDay(for: Date())
    let scheduled = day.adding(days: -1)
    let strong = Card(
        question: "A", answer: "A", sources: [Source(page: 5)], due: scheduled,
        history: (1...8).map { Grade(at: day.adding(days: $0 * 6 - 53), value: "想起来了") })
    let weak = Card(
        question: "B", answer: "B", sources: [Source(page: 5)], due: scheduled,
        history: (1...4).map { Grade(at: day.adding(days: $0 - 5), value: "需要重读") })
    var alternate = weak
    alternate.id = UUID()
    alternate.sources = [Source(page: 9)]
    let planner = ReviewHarness(at: day)
    #expect(planner.memory(weak).difficulty > planner.memory(strong).difficulty)
    #expect(planner.memory(strong).recall(after: 3) > planner.memory(strong).recall(after: 10))
    #expect(ReviewHarness(at: day, history: [weak]).target > ReviewHarness(at: day, history: [strong]).target)
    #expect(planner.round([strong, weak, alternate]).map(\.id) == [weak.id, alternate.id, strong.id])
}

@Test func excerptAndMathVisibility() {
    #expect("Let\n\u{fffc}\nand\n\u{fffc}".hasExtractionGap)
    #expect(!"\u{fffc}\n ".indexable)
    #expect("No Place Like Home\n\n\nA guide.".shortPreview == "No Place Like Home A guide.")
    #expect(#"若 \(p(x)\ne 0\)，则 $q(x)=x^2$。"#.mathNotation == "若 p(x)≠ 0，则 q(x)=x²。")
    #expect(#"\(\lim_{n} x_i \to \infty\)"#.mathNotation == "limₙ xᵢ → ∞")
}

@Test func modelSlotsDecodeLegacyAndPreserveSeparateModels() throws {
    let config = ModelConfig(model: "legacy", key: "mock")
    let legacy = try ModelSlots.decode(JSONEncoder().encode(config))
    #expect(legacy.slots.first?.title == "legacy")
    #expect(legacy.slots.first?.config == config)
    let store = ModelSlots(slots: [
        ModelSlot(name: "快答", config: config), ModelSlot(name: "出题", config: ModelConfig(model: "other")),
    ])
    #expect(try ModelSlots.decode(JSONEncoder().encode(store)) == store)
    let oversized = ModelSlots(slots: (1...6).map { ModelSlot(name: "槽位 \($0)", config: config) })
    #expect(throws: StudyError.self) { try oversized.save() }
}

@Test func adaptiveQuestionCandidatesUseFocusAndRepeatedLapses() {
    let today = Calendar.current.startOfDay(for: Date())
    let focused = Note(title: "散射", body: "光的散射受波长影响。", sources: [Source(page: 9)])
    let other = Note(title: "颜色", body: "不同波长有不同颜色。", sources: [Source(page: 1)])
    let turns = (1...4).map { Turn(question: "原理 \($0)", readingPage: 9) }
    var book = Book(
        title: "阅读样本", pages: 10, discussions: [Discussion(title: "原理", sources: [Source(page: 9)], turns: turns)],
        notes: [other, focused])
    let planner = ReviewHarness(at: today)
    #expect(planner.candidate(in: book, page: 1, pageText: "")?.card.note == focused.id)
    let original = Card(
        question: "检验条件", answer: "示例答案", sources: [Source(page: 5)],
        history: (7...10).map { Grade(at: today.adding(days: -$0), value: "需要重读") }.reversed())
    book.cards = [original]
    let candidate = planner.candidate(in: book, page: 1, pageText: "")
    #expect(candidate?.card.variantOf == original.id)
    if let variant = candidate?.card { book.cards.append(variant) }
    #expect(planner.candidate(in: book, page: 1, pageText: "")?.card.variantOf == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
func generatedQuestionKeepsEvidenceAndRejectsDuplicates() async throws {
    let config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "qa", key: "local-test").normalized
    let seed = Card(question: "山色", answer: "蓝光更容易散射。", sources: [Source(page: 6)])
    let result = try await ReviewHarness.generate(from: seed, with: config)
    #expect(result.question == "为什么远山偏蓝？")
    #expect(result.sources == seed.sources)
    await #expect(throws: StudyError.self) {
        try await ReviewHarness.generate(from: seed, with: config, avoiding: [result])
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
@MainActor func nextQuestionUsesSelectedModelSlot() async throws {
    let w = Workspace()
    w.welcomed = true
    try w.library.prepare()
    w.open(try w.library.add(sample))
    let config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "qa", key: "local-test").normalized
    var fallback = config
    fallback.model = "json-only"
    let first = ModelSlot(name: "快速问答", config: config)
    let second = ModelSlot(name: "精读", config: fallback)
    try await w.saveModels(ModelSlots(slots: [first, second]), selected: first.id)
    w.question = "蓝光"
    w.send()
    let id = try #require(w.active)
    w.selectModel(second.id)
    await w.replies[id]?.value
    #expect(w.thread?.turns.last?.modelName == first.name)
    w.question = "再解释蓝光"
    w.send()
    await w.replies[id]?.value
    #expect(w.thread?.turns.last?.modelName == second.name)
    try await w.saveModels(ModelSlots(slots: [first]), selected: second.id)
    #expect(w.selectedModelID == first.id)
    w.home()
}

@Test func trashedDocumentRestoresAsOnePackage() throws {
    let root = temporary()
    let fm = FileManager.default
    defer { try? fm.removeItem(at: root) }
    let library = Library(root: root.appendingPathComponent("Library"))
    let trash = root.appendingPathComponent("Trash")
    try library.prepare()
    try fm.createDirectory(at: trash, withIntermediateDirectories: false)
    let one = try library.add(sample, sample: true)
    let two = try library.add(sample)
    #expect(throws: StudyError.self) {
        try library.moveToTrash(one) { _ in throw StudyError("模拟废纸篓错误") }
    }
    #expect(try library.load().count == 2)
    #expect(fm.fileExists(atPath: library.file(one.id).path))
    try library.moveToTrash(one) { folder in
        try fm.moveItem(at: folder, to: trash.appendingPathComponent(folder.lastPathComponent))
    }
    #expect(try library.load().map(\.id) == [two.id])
    #expect(fm.fileExists(atPath: sample.path))
    #expect(!fm.fileExists(atPath: library.file(one.id).path))
    let bundle = try #require(try fm.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).first)
    #expect(try fm.contentsOfDirectory(at: bundle, includingPropertiesForKeys: nil).count == 2)
    try fm.moveItem(at: bundle, to: library.root.appendingPathComponent(bundle.lastPathComponent))
    let restored = try #require(try library.load().first { $0.id == one.id })
    #expect(restored.notes == one.notes)
    #expect(restored.discussions == one.discussions)
    #expect(restored.cards == one.cards)
    #expect(fm.fileExists(atPath: library.file(one.id).path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] != nil))
@MainActor func removingRecordsPreservesIndependentEvidence() throws {
    let w = Workspace()
    w.welcomed = true
    try w.library.prepare()
    w.open(try w.library.add(sample, sample: true))
    let note = try #require(w.book.notes.first)
    let discussion = try #require(w.book.discussions.first)
    let source = try #require(note.sources.first)
    w.book.cards[0].note = note.id
    w.book.cards[0].discussion = discussion.id
    w.book.cards[0].sources = [source]
    w.book.cards.append(Card(question: "另一题", answer: "答案", sources: [source]))
    w.openThread(discussion.id)
    w.remove(.discussion(discussion.id, discussion.title))
    #expect(w.active == nil)
    #expect(w.book.discussions.count == 1)
    #expect(w.book.notes.first?.sources == note.sources)
    #expect(w.book.notes.first?.discussions.isEmpty == true)
    #expect(w.book.cards.first?.discussion == nil)
    w.remove(.note(note.id, note.title))
    #expect(w.book.notes.isEmpty)
    #expect(w.book.cards.first?.note == nil)
    #expect(w.book.cards.first?.sources == [source])
    w.beginReview(w.book.cards)
    let card = try #require(w.current)
    w.revealed = true
    w.remove(.card(card.id, card.question))
    #expect(w.current?.id != card.id)
    #expect(!w.revealed)
    #expect(w.book.unfinished.count == 1)
    w.home()
    #expect(w.books.first(where: { $0.id == w.book.id })?.cards.count == 1)
}

@Test func automatedDiagramsPreserveProseAndRejectRemoteContent() {
    let source = "flowchart TD\nA[\"圈选\"] --> B[\"提问\"]"
    let reply =
        "先圈选一段原文。[p.4]\n\n\u{0060}\u{0060}\u{0060}mermaid\n\(source)\n\u{0060}\u{0060}\u{0060}\n\n然后结合上下文追问。"
    #expect(ReplyDiagram.blocks(reply) == [.prose("先圈选一段原文。[p.4]"), .diagram(source), .prose("然后结合上下文追问。")])
    #expect(ReplyDiagram.prose("说明\n\u{0060}\u{0060}\u{0060}mermaid\n\(source)") == "说明")
    #expect(!ReplyDiagram.isSupported(source + "\nclick A \"https://example.com\""))
    #expect(!ReplyDiagram.isSupported("flowchart TD\n%%{init: {securityLevel:'loose'}}%%\nA --> B"))
    #expect(
        ReplyDiagram.blocks(reply + "\n\n" + reply).filter { if case .diagram = $0 { true } else { false } }.count
            == 1)
}

@Test @MainActor func bundledMermaidRendersInWebKit() async throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Diagrams/diagram.html")
    let diagrams = [
        "flowchart TD\nA[\"圈选原文\"] --> B[\"结合上下文提问\"]",
        "sequenceDiagram\nparticipant U as 读者\nparticipant A as 助手\nU->>A: 提问\nA-->>U: 说明",
    ]
    for source in diagrams {
        let image = try #require(await DiagramRenderer.image(for: source, document: file))
        let data = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        var paleGreen = 0
        var darkInk = 0
        var solid = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                    pixel.alphaComponent > 0.98
                else { continue }
                solid += 1
                if pixel.redComponent > 0.86, pixel.greenComponent > 0.92,
                    pixel.greenComponent > pixel.redComponent + 0.015,
                    pixel.blueComponent > 0.9
                {
                    paleGreen += 1
                }
                if pixel.redComponent < 0.35, pixel.greenComponent < 0.46,
                    pixel.blueComponent < 0.39
                {
                    darkInk += 1
                }
            }
        }
        #expect(paleGreen > 20, "查到 \(paleGreen) 个浅绿填充像素")
        #expect(darkInk > 8 && darkInk * 4 < solid, "深色文字不能覆盖大部分图形")
    }
}

@Test func archiveReimportRecoverUndoAndCollision() throws {
    let root = temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    try library.prepare()
    var old = try library.add(sample, sample: true)
    old.position = Position(page: 7, fraction: 0.33)
    old.pendingReview = old.cards.map(\.id)
    try library.save(old)
    try library.archive(old)
    let fresh = try library.add(sample)
    let archived = try #require(try library.archived().first)
    #expect(try library.load().map(\.id) == [fresh.id])
    #expect(archived.book.notes == old.notes)
    try library.save(old)
    #expect(throws: StudyError.self) { try library.recover(archived) }
    #expect(try library.archived().count == 1)
    try FileManager.default.removeItem(at: library.file(old.id, "json"))
    let restored = try library.recover(archived)
    let book = try #require(restored.first { $0.id == old.id })
    #expect(book.restoredAt != nil && fresh.importedAt != nil)
    #expect(book.position == old.position && book.unfinished == old.cards)
    #expect(book.title == fresh.title && restored.count == 2)
    #expect(book.discussions == old.discussions && book.notes == old.notes)
    try library.archive(book)
    #expect(try library.load().map(\.id) == [fresh.id])
    #expect(try library.archived().first?.id == old.id)
}

@Test @MainActor func citationAmbiguityClearsPreviousHighlight() throws {
    let w = Workspace(isDemo: true)
    let doc = try #require(PDFDocument(url: sample))
    w.book = Book.example(doc)
    w.pdf = doc
    let source = try #require(w.book.discussions.first?.sources.first)
    #expect(!source.rects.isEmpty)
    w.cite(source, question: "无匹配", answer: "未知资料 [p.6]")
    #expect(w.jump.target?.rects.isEmpty == true)
    #expect(w.toast?.contains("无法确定") == true)
    let text = "馆藏机构 [p.1]。数字副本制作于2013–2014年 [p.1]"
    let offset = (text as NSString).range(of: "p.1", options: .backwards).location
    #expect(text.citationContext(page: 1, offset: offset).contains("2013"))
    #expect(!text.citationContext(page: 1, offset: offset).contains("馆藏"))
}

@Test @MainActor func imageDraftNeedsVerificationAndTextStillEntersQueue() throws {
    let w = Workspace(isDemo: true)
    let scan = Source(page: 3, area: true)
    let draft = Card(question: "手稿中的词语？", answer: "未经核对的解释", sources: [scan])
    w.receiveGenerated(draft)
    #expect(w.sheet == .card && w.cardDraft == draft && w.book.cards.isEmpty)
    w.sheet = nil
    let clean = Card(question: "普通问题", answer: "普通答案", sources: [Source(page: 2)])
    w.receiveGenerated(clean)
    #expect(w.sheet == nil && w.book.cards == [clean])
    let candidate = try #require(w.planner.candidate(in: w.book, page: 3, pageText: "artist", ocrPages: [3]))
    let reloaded = try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(candidate.card))
    #expect(reloaded.checkSource?.ocr == true)
    #expect(ReviewHarness.prompt(for: reloaded).contains("待核对"))
}

@Test @MainActor func malformedDiagramDoesNotBreakNextAnswer() async throws {
    let file = sample.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Diagrams/diagram.html")
    let fence = String(repeating: "\u{0060}", count: 3)
    let broken = "flowchart TD\nA[\"broken"
    let reply = "前文\n\(fence)mermaid\n\(broken)\n\(fence)\n后续正文 [p.6]"
    #expect(ReplyDiagram.prose(reply) == "前文\n\n后续正文 [p.6]")
    #expect(
        ReplyDiagram.blocks(reply.replacingOccurrences(of: broken, with: "unsupported")).contains(.unavailable))
    #expect(ReplyDiagram.isSupported(broken))
    let failed = await DiagramRenderer.image(for: broken, document: file)
    #expect(failed == nil)
    var turn = Turn(question: "为什么", answer: reply, inputs: [Source(page: 6)])
    turn.reconcileCitations()
    #expect(turn.citations.map(\.page) == [6])
    let source = "flowchart TD\nA[\"记录每天的光照变化数据并制定观察计划\"] --> B[\"核对计划\"]"
    let image = try #require(await DiagramRenderer.image(for: source, document: file))
    #expect(image.size.height > 0 && image.size.width < 660)
    let text = reply.replacingOccurrences(of: broken, with: source)
    let w = Workspace(isDemo: true)
    w.makeNote(
        ReplyDiagram.prose(text), turn.citations, Discussion(title: "测试", sources: []),
        diagrams: ReplyDiagram.sources(text))
    let note = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(w.noteDraft))
    #expect(note.diagrams == [source] && !note.body.contains("flowchart"))
    #expect(
        ZoomableImage.bounded(
            CGSize(width: 300, height: -300), image: CGSize(width: 400, height: 100),
            viewport: CGSize(width: 200, height: 200)) == CGSize(width: 100, height: 0))
}

@Test func formulaPreviewAndPageBudget() {
    let formula = #"\[\lim_{x \to a}\frac{p(x)}{q(x)}=\frac{p(a)}{q(a)}, q(a)\neq 0\]"#
    #expect(formula.mathNotation.contains("lim(x → a)"))
    #expect(formula.mathNotation.contains("≠") && !formula.mathNotation.contains("\\"))
    #expect(#"\(\unknown{x}\)"#.mathNotation == #"\(\unknown{x}\)"#)
    let text = String(repeating: "abc ", count: 1030) + "Outcome: solar noon."
    let h = Harness(
        config: ModelConfig(), pages: [text, text],
        thread: Discussion(title: "", sources: [], turns: [Turn(question: "说明", readingPage: 1)]))
    #expect(h.excerpt(page: 1, matching: "说明") == text)
    #expect(h.excerpt(page: 2, matching: "说明").count <= 1602)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_READER_FIXTURES"] == "1"))
@MainActor func readerReportedBinderAndEarth() throws {
    let binder = try #require(
        PDFDocument(
            url: URL.downloadsDirectory.appendingPathComponent("Richard Morris Hunt manuscript binder 2.pdf")))
    let w = Workspace(isDemo: true)
    w.pdf = binder
    w.book = Book(title: "Binder", pages: binder.pageCount)
    let previous = Source.locate("American Institute of Architects", page: 1, document: binder)
    w.position = Position(page: 2, fraction: 0.42)
    w.cite(previous, question: "数字副本制作时间？", answer: "这份数字副本制作于2013–2014年 [p.1]。")
    let rect = try #require(w.jump.target?.rects.first)
    let expected = try #require(Source.locate("2013-2014", page: 1, document: binder).rects.first)
    let old = try #require(previous.rects.first)
    #expect(rect.intersects(expected) && !rect.intersects(old))
    #expect(w.back == Position(page: 2, fraction: 0.42))
    let earth = try #require(
        PDFDocument(url: URL.downloadsDirectory.appendingPathComponent("earth-observation-camp-508.pdf")))
    let text = try #require(earth.page(at: 4)?.string)
    let h = Harness(
        config: ModelConfig(), pages: Array(repeating: text, count: 5),
        thread: Discussion(title: "", sources: [], turns: [Turn(question: "三步", readingPage: 5)]))
    #expect(h.excerpt(page: 5, matching: "三步").contains("estimate solar noon and the time of day."))
}

@Test func scanMatchSpansLinesWithoutGuessingWords() throws {
    let doc = try #require(PDFDocument(url: sample))
    let page = try #require(doc.page(at: 0))
    let lines = [
        ScanLine(text: "An artiste", box: CGRect(x: 0.2, y: 0.7, width: 0.4, height: 0.05)),
        ScanLine(text: "in Paris", box: CGRect(x: 0.2, y: 0.6, width: 0.4, height: 0.05)),
    ]
    #expect(ScanLine.matches("artists", lines: lines, page: page).isEmpty)
    #expect(ScanLine.matches("artist", lines: lines, page: page).count == 1)
    let hits = ScanLine.matches("ARTISTE in", lines: lines, page: page)
    #expect(hits.count == 2 && hits.allSatisfy { page.bounds(for: .cropBox).contains($0) })
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_READER_FIXTURES"] == "1"))
func binderScanKeepsSearchLocation() async throws {
    let doc = try #require(
        PDFDocument(
            url: URL.downloadsDirectory.appendingPathComponent("Richard Morris Hunt manuscript binder 2.pdf")))
    let page = try #require(doc.page(at: 2))
    let bounds = page.bounds(for: .cropBox)
    let data = try #require(doc.crop(Source(page: 3, rects: [bounds], area: true)))
    let lines = try await PageOCR.recognize(data)
    let word = try #require(lines.first { $0.text.indexable }?.text)
    let hits = ScanLine.matches(word, lines: lines, page: page)
    #expect(!hits.isEmpty && hits.allSatisfy { bounds.intersects($0) })
    print("Binder OCR artist matches", ScanLine.matches("artist", lines: lines, page: page).count)
}

@Test func diagramPageMustHaveSupportingEvidence() {
    let fence = String(repeating: "\u{0060}", count: 3)
    let text = "\(fence)mermaid\nflowchart TD\nA[\"读图 [p.3]\"] --> B[\"核对 [p.7]\"]\n\(fence)"
    var turn = Turn(question: "说明", answer: text, inputs: [Source(page: 3, area: true)])
    turn.reconcileCitations()
    #expect(turn.citations.map(\.page) == [3])
    #expect(turn.studySources.count == 1 && turn.studySources[0].uncertain)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
func retrievalCapsUniquePagesAndSendsLastExcerpt() async throws {
    let config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "depth-test", key: "local-test")
        .normalized
    let pages = (1...150).map { "marker\($0) " + String(repeating: "内容", count: 300) }
    let turn = Turn(question: "unmatched", inputs: [Source(page: 1), Source(page: 1)], readingPage: 1)
    let runner = Harness(config: config, pages: pages, thread: Discussion(title: "", sources: [], turns: [turn]))
    let result = try await runner.answer()
    let batches = try #require(result.lookups)
    #expect(batches.count == 16 && batches.allSatisfy { $0.results.count == 8 })
    #expect(batches.flatMap(\.results).map(\.page) == Array(1...128))
    #expect(result.citations.map(\.page) == [128])
    #expect(batches.last!.results.last!.text.count <= 242)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
func retrievalStopsWhenCumulativeCoverageIsEnough() async throws {
    let config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "qa", key: "local-test").normalized
    let pages = Array(repeating: "alpha", count: 16) + Array(repeating: "beta", count: 120)
    let turn = Turn(question: "alpha beta gamma delta", readingPage: 1)
    let runner = Harness(config: config, pages: pages, thread: Discussion(title: "", sources: [], turns: [turn]))
    let result = try await runner.answer()
    #expect(result.lookups?.map { $0.results.count } == [8, 8, 8])
}

@Test func contextTokenizerMatchesReferenceAndRejectsOverflow() throws {
    #expect(ContextBudget.maximum == 36_000)
    #expect(ContextBudget.count("你好，拾页！Hello World 123456 😊") == 11)
    #expect(ContextBudget.count(String(repeating: "长文本的检索与阅读。", count: 100)) == 800)
    #expect(ContextBudget.count("I'm testing GPT-4.1...") == 8)
    let text = String(repeating: " abc", count: 35000)
    try ContextBudget.validate(system: "", prompt: text, images: 0)
    #expect(throws: StudyError.self) { try ContextBudget.validate(system: "", prompt: text, images: 1) }
    #expect(throws: StudyError.self) { try ContextBudget.validate(system: "", prompt: text + text, images: 0) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SHIYE_MOCK"] == "1"))
func contextBudgetKeepsQuestionSelectionCurrentPageAndLastHit() async throws {
    let config = ModelConfig(endpoint: "http://127.0.0.1:18762/v1", model: "budget-test", key: "local-test")
        .normalized
    let dense = String(repeating: "龘", count: 1550)
    var pages = (1...128).map { "marker\($0) " + dense }
    pages[0] += " currentend"
    let turn = Turn(question: "questionmarker", inputs: [Source(page: 1, text: "selectionmarker")], readingPage: 1)
    let runner = Harness(config: config, pages: pages, thread: Discussion(title: "", sources: [], turns: [turn]))
    let result = try await runner.answer()
    #expect(result.answer == "完整 [p.128]")
    #expect(result.lookups?.count == 16)
}

@Test @MainActor func echoVectorDiagramPreservesLabelsAtDisplayScales() async throws {
    let file = sample.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Diagrams/diagram.html")
    let source = """
        flowchart TD
        A["固定源侧结构"] --> B["运行仲裁系统"]
        B --> C["对齐输出证据"]
        C --> D["计算六项指标"]
        D --> E["盲重建验证"]
        D --> F["决策效用验证"]
        """
    let image = try #require(await DiagramRenderer.image(for: source, document: file))
    let rep = try #require(image.representations.first as? NSPDFImageRep)
    // WebKit's embedded font maps 齐 to the CJK radical ⻬, which NFKC leaves unchanged.
    let text = try #require(
        PDFDocument(data: rep.pdfRepresentation)?.string?.compact.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "⻬", with: "齐"))
    for label in ["固定源侧结构", "运行仲裁系统", "对齐输出证据", "计算六项指标", "盲重建验证", "决策效用验证"] {
        #expect(text.contains(label))
    }
    let size = DiagramSurface.inlineSize(image.size, width: 660)
    #expect(size.height > 245 && size.height <= 480)
    #expect(DiagramSurface.inlineSize(image.size, width: 220).width <= 220)
    let surface = DiagramSurface.Surface(frame: CGRect(origin: .zero, size: size))
    surface.artwork = image
    for factor in [1, 2, 4] {
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * factor, pixelsHigh: Int(size.height) * factor,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(factor), y: CGFloat(factor))
        surface.draw(surface.bounds)
        NSGraphicsContext.restoreGraphicsState()
        var ink = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                if let c = bitmap.colorAt(x: x, y: y), c.alphaComponent > 0.95, c.greenComponent < 0.45 {
                    ink += 1
                }
            }
        }
        #expect(ink > 40 * factor * factor)
    }
}

@Test @MainActor func echoWideChainReflows() async throws {
    let file = sample.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Diagrams/diagram.html")
    let source = "flowchart LR\nA[\"收集观测数据\"] --> B[\"整理观测数据\"] --> C[\"比较不同计划\"] --> D[\"完成分析报告\"]"
    let image = try #require(await DiagramRenderer.image(for: source, document: file))
    #expect(image.size.width < image.size.height)
}
