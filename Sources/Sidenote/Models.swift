import Foundation
import PDFKit

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var compact: String { components(separatedBy: .whitespacesAndNewlines).joined() }
    func short(_ n: Int) -> String { count > n ? prefix(n) + "…" : self }
    func snippet(_ keyword: String, length: Int = 180) -> String {
        guard let m = range(of: keyword, options: .caseInsensitive) else { return short(length) }
        let start = index(m.lowerBound, offsetBy: -length / 3, limitedBy: startIndex) ?? startIndex
        return (start == startIndex ? "" : "…") + String(self[start...]).short(length)
    }
}
struct Source: Identifiable, Codable, Equatable {
    var id = UUID()
    var page: Int
    var text = ""
    var rects: [CGRect] = []
    var area = false
    var note: UUID?
    var thread: UUID?
    var ocr: Bool?
    var uncertain: Bool { area || ocr == true || text.hasExtractionGap }
    var pageOnly: Bool { rects.isEmpty && text.isEmpty && !area && note == nil && thread == nil }
    var label: String { note != nil ? "笔记" : thread != nil ? "讨论" : area ? "框选区域" : "原文" }
    var excerpt: String { text.isEmpty ? (area ? "第 \(page) 页的框选区域" : "第 \(page) 页") : text }
    static func locate(_ text: String, page: Int, document: PDFDocument) -> Source {
        var source = Source(page: page, text: text)
        guard let pdf = document.page(at: page - 1), let str = pdf.string else { return source }
        let ns = str as NSString
        var range = ns.range(of: text, options: .caseInsensitive)
        if range.location == NSNotFound {
            // PDF text lines can contain whitespace absent from the search term.
            let parts = text.compact.map { NSRegularExpression.escapedPattern(for: String($0)) }
            if !parts.isEmpty, parts.count <= 200 {
                range = ns.range(
                    of: parts.joined(separator: #"(?:[-­][ \t]*\r?\n)?\s*"#),
                    options: [.regularExpression, .caseInsensitive])
            }
        }
        if range.location != NSNotFound, let selection = pdf.selection(for: range) {
            source.rects = selection.selectionsByLine().map { $0.bounds(for: pdf) }.filter { $0.isFinite }
        }
        return source
    }
}
extension CGRect {
    var isFinite: Bool { !isNull && !isInfinite && width > 0 && height > 0 }
}
struct Retrieval: Identifiable, Codable, Equatable {
    var id = UUID()
    var query: String
    var results: [Source]
    var indexed: Int
    var total: Int
}
struct LiveAnswer {
    var text = ""
    var query: String?
    var lookups: [Retrieval] = []
}
enum AnswerUpdate {
    case text(String)
    case searching(String)
    case retrieved(Retrieval)
}
struct Turn: Identifiable, Codable, Equatable {
    var modelName: String?
    var id = UUID()
    var question: String
    var bookSearch = false
    var answer = ""
    var citations: [Source] = []
    var engine = ""
    var error: String?
    var inputs: [Source] = []
    var readingPage: Int?
    var deeper: Bool?
    var lookups: [Retrieval]?
    var contextSources: [Source]?
    var studySources: [Source] {
        var sources = citations.isEmpty ? inputs : citations
        for input in inputs where input.uncertain && !sources.contains(where: { $0.id == input.id }) {
            sources.append(input)
        }
        return sources
    }
}
struct Discussion: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var sources: [Source]
    var turns: [Turn] = []
    var unresolved = false
    var page: Int { sources.first?.page ?? turns.first?.inputs.first?.page ?? 1 }
}
struct Note: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var body: String
    var diagrams: [String]?
    var topic = ""
    var sources: [Source]
    var discussions: [UUID] = []
    var page: Int { sources.first?.page ?? 1 }
}
struct Grade: Codable, Equatable {
    var at: Date
    var value: String
    var early: Bool?
    var interval: Int?
}
struct Card: Codable, Identifiable, Equatable {
    var id = UUID()
    var question: String
    var answer: String
    var sources: [Source]
    var due = Calendar.current.startOfDay(for: Date()).adding(days: 1)
    var history: [Grade] = []
    var note: UUID?
    var discussion: UUID?
    var variantOf: UUID?
    var generatedBy: String?
    mutating func rate(_ value: String, at date: Date = Date(), using schedule: ReviewHarness? = nil) {
        let planner = schedule ?? ReviewHarness(at: date)
        let next = planner.interval(for: self, grade: value)
        history.append(Grade(at: date, value: value, early: planner.days(from: due) < 0, interval: next))
        due = planner.today.adding(days: next)
    }
}
extension Date {
    func adding(days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: self)! }
}
struct Chapter: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var page: Int
    var depth: Int
}
struct Position: Codable, Equatable {
    var page = 1
    var fraction: CGFloat = 0
}
struct Book: Identifiable, Codable {
    var id = UUID()
    var title: String
    var pages: Int
    var position = Position()
    var chapters: [Chapter] = []
    var discussions: [Discussion] = []
    var notes: [Note] = []
    var cards: [Card] = []
    var importedAt: Date?
    var restoredAt: Date?
    var sample = false
    var pendingReview: [UUID]?
    var unfinished: [Card] { (pendingReview ?? []).compactMap { id in cards.first { $0.id == id } } }
    var marks: [Source] {
        var seen = Set<UUID>()
        return (discussions.flatMap(\.sources) + notes.flatMap(\.sources) + cards.flatMap(\.sources))
            .filter { (!$0.rects.isEmpty || $0.pageOnly) && seen.insert($0.id).inserted }
    }
    var due: [Card] { cards.filter { $0.due <= Date() }.sorted { $0.due < $1.due } }
    func chapter(_ p: Int) -> String { chapters.last { $0.page <= p && $0.depth == 0 }?.title ?? "未分章" }
    static func outline(_ doc: PDFDocument) -> [Chapter] {
        var result: [Chapter] = []
        func walk(_ parent: PDFOutline, _ level: Int) {
            guard level < 12 else { return }
            for i in 0..<parent.numberOfChildren {
                guard let child = parent.child(at: i) else { continue }
                let dest = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                if let page = dest?.page, let title = child.label, doc.index(for: page) < doc.pageCount {
                    result.append(Chapter(title: title, page: doc.index(for: page) + 1, depth: level))
                }
                walk(child, level + 1)
            }
        }
        if let root = doc.outlineRoot { walk(root, 0) }
        return result
    }
    static func example(_ doc: PDFDocument) -> Book {
        var book = Book(
            title: "山野观察笔记", pages: doc.pageCount, position: Position(page: 6), chapters: outline(doc),
            sample: true)
        let quote = Source.locate("波长较短的蓝光比红光更容易被空气分子散射。", page: 6, document: doc)
        let question = "为什么远处的山看起来是蓝色的？"
        let explanation = """
            关键在于山和你之间的那一层空气。

            **光的散射**　阳光穿过空气时，蓝光更容易被空气分子散射。一部分蓝光从侧面进入你的眼睛。

            **距离的影响**　山越远，视线穿过的空气就越多。沿途散射来的蓝光叠加在山本身的颜色上，远山就显得更蓝、更淡。
            """
        let turn = Turn(question: question, answer: explanation, citations: [quote], engine: "示例", inputs: [quote])
        let thread = Discussion(title: question, sources: [quote], turns: [turn])
        let leaf = Source.locate("涟漪改变了水面各处的朝向", page: 8, document: doc)
        book.discussions = [
            thread,
            Discussion(
                title: "为什么水面上的倒影会破碎？", sources: [leaf],
                turns: [
                    Turn(
                        question: "为什么水面上的倒影会破碎？", answer: "水面上每一小块的朝向都在改变。它们把不同方向的光反射到眼睛里，原本连贯的图像就散开了。",
                        citations: [leaf], engine: "示例", inputs: [leaf])
                ], unresolved: true),
        ]
        book.notes = [
            Note(
                title: "空气如何改变山色", body: "视线穿过的空气越多，沿途散射来的蓝光越明显，远山看起来越淡。", topic: "光与色彩", sources: [quote],
                discussions: [thread.id])
        ]
        book.cards = [
            Card(
                question: "同一片树林，近看是绿色，远看却偏蓝，为什么？", answer: book.notes[0].body, sources: [quote],
                note: book.notes[0].id, discussion: thread.id)
        ]
        return book
    }
}
struct Library {
    let root: URL
    init(root: URL? = nil) {
        let path = ProcessInfo.processInfo.environment["SHIYE_LIBRARY"].map { URL(fileURLWithPath: $0) }
        self.root = root ?? path ?? URL.applicationSupportDirectory.appendingPathComponent("Shiye")
    }
    func file(_ id: UUID, _ ext: String = "pdf") -> URL { root.appendingPathComponent(id.uuidString + "." + ext) }
    func prepare() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    func save(_ book: Book) throws {
        try JSONEncoder().encode(book).write(to: file(book.id, "json"), options: .atomic)
    }
    func load() throws -> [Book] {
        try prepare()
        let fm = FileManager.default
        let items = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        for item in items where item.pathExtension == "shiyedoc" {
            try restorePackage(item)
            if let id = UUID(uuidString: String(item.deletingPathExtension().lastPathComponent.suffix(36))),
                var restored = try? JSONDecoder().decode(Book.self, from: Data(contentsOf: file(id, "json")))
            {
                restored.restoredAt = Date()
                try save(restored)
            }
        }
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.pathExtension == "json" }.sorted { $0.modified > $1.modified }
            .map { try JSONDecoder().decode(Book.self, from: Data(contentsOf: $0)) }
    }

    /// Keep the PDF and records together so Finder's Put Back restores both.
    func moveToTrash(
        _ book: Book,
        move: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws {
        let fm = FileManager.default
        let title = String(book.title.prefix(45)).map { "/:\0".contains($0) ? "-" : $0 }
        let folder = root.appendingPathComponent("\(String(title))-\(book.id.uuidString).shiyedoc")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            for source in [file(book.id), file(book.id, "json")] where fm.fileExists(atPath: source.path) {
                try fm.moveItem(at: source, to: folder.appendingPathComponent(source.lastPathComponent))
            }
            try move(folder)
        } catch {
            do { try restorePackage(folder) } catch { throw StudyError("无法移入废纸篓，资料仍保存在Sidenote书库中。") }
            throw error
        }
    }

    private func restorePackage(_ folder: URL) throws {
        let fm = FileManager.default
        let items = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for item in items where ["pdf", "json"].contains(item.pathExtension) {
            let stem = item.deletingPathExtension().lastPathComponent
            guard UUID(uuidString: stem) != nil else { continue }
            try fm.moveItem(at: item, to: root.appendingPathComponent(item.lastPathComponent))
        }
        if try fm.contentsOfDirectory(atPath: folder.path).isEmpty { try fm.removeItem(at: folder) }
    }

    func add(_ url: URL, sample: Bool = false) throws -> Book {
        guard url.pathExtension.lowercased() == "pdf", let pdf = PDFDocument(url: url), !pdf.isLocked,
            pdf.pageCount > 0
        else {
            throw StudyError("无法读取这份 PDF，请检查文件是否损坏或已加密。")
        }
        var book =
            sample
            ? Book.example(pdf)
            : Book(
                title: url.deletingPathExtension().lastPathComponent, pages: pdf.pageCount,
                chapters: Book.outline(pdf))
        book.importedAt = Date()
        try FileManager.default.copyItem(at: url, to: file(book.id))
        try save(book)
        return book
    }
}
extension URL {
    var modified: Date {
        (try? resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
struct StudyError: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
