import Foundation

/// Deterministic, per-book scheduling. Dates use local calendar days.
struct ReviewHarness {
    let today: Date
    let calendar: Calendar
    static let roundSize = 5

    let target: Double

    // Smooth the cross-book result towards a neutral prior. Count only the
    // first scheduled recall per card/day, never same-day rehearsal.
    init(at date: Date = Date(), calendar: Calendar = .current, history: [Card] = []) {
        self.calendar = calendar
        let day = calendar.startOfDay(for: date)
        today = day
        let cutoff = calendar.date(byAdding: .day, value: -60, to: day) ?? day
        var weight = 0.0
        var credit = 0.0
        for card in history {
            var prior: Date?
            for event in card.history where event.at >= cutoff && event.at <= date {
                let date = calendar.startOfDay(for: event.at)
                guard prior != date, event.early != true else { continue }
                prior = date
                let age = calendar.dateComponents([.day], from: date, to: day).day ?? 0
                let w = pow(0.5, Double(age) / 21)
                weight += w
                credit += w * (event.value == "想起来了" ? 1 : event.value == "有点模糊" ? 0.4 : 0)
            }
        }
        let success = (credit + 16) / (weight + 20)
        target = min(0.94, max(0.88, 0.90 + (0.8 - success) * 0.10))
    }

    struct Memory {
        // Stability is the number of days until modeled recall falls to 90%.
        var stability = 1.4
        var difficulty = 0.45
        var last: Date?
        func recall(after days: Int) -> Double {
            pow(0.9, Double(max(0, days)) / stability)
        }
        mutating func observe(_ value: String, day: Date, calendar: Calendar) {
            let gap = last.flatMap { calendar.dateComponents([.day], from: $0, to: day).day } ?? 1
            let effort = min(1.6, (1 - recall(after: gap)) / 0.1)
            switch value {
            case "想起来了":
                guard gap > 0 else { return }
                stability = min(90, stability * (1 + (1.65 - difficulty) * effort))
                difficulty = max(0.1, difficulty - 0.06 * effort)
            case "有点模糊":
                stability = max(1, min(5, stability * 0.55))
                difficulty = min(1, difficulty + 0.10)
            default:
                stability = 1
                difficulty = min(1, difficulty + 0.22)
            }
            last = day
        }
    }

    func memory(_ card: Card) -> Memory {
        var state = Memory()
        var daily: [(day: Date, grade: String)] = []
        let strength = ["需要重读": 0, "有点模糊": 1, "想起来了": 2]
        for event in card.history {
            let day = calendar.startOfDay(for: event.at)
            guard day <= today, let level = strength[event.value] else { continue }
            if event.early == true && level == 2 { continue }
            if let last = daily.last, day == last.day {
                if level < (strength[last.grade] ?? 2) { daily[daily.count - 1].grade = event.value }
            } else {
                daily.append((day, event.value))
            }
        }
        for (day, grade) in daily { state.observe(grade, day: day, calendar: calendar) }
        return state
    }

    func days(from date: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
    }
    func interval(for card: Card, grade: String) -> Int {
        guard grade == "想起来了" else { return 1 }
        if days(from: card.due) < 0 { return -days(from: card.due) }
        var state = memory(card)
        state.observe(grade, day: today, calendar: calendar)
        let distance = state.stability * log(target) / log(0.9)
        return max(1, min(90, Int(distance.rounded())))
    }

    func priority(_ card: Card) -> Int {
        let late = days(from: card.due)
        let state = memory(card)
        let recall = state.last.map { state.recall(after: days(from: $0)) } ?? 0.9
        let risk = Int(40 * (1 - recall) + 10 * state.difficulty)
        let weak = card.history.last?.value == "需要重读" ? 5 : 0
        return (late >= 0 ? 100 : 0) + min(365, late) + risk + weak
    }

    func reason(_ card: Card) -> String {
        let late = days(from: card.due)
        if late < 0 { return "提前练习 · 答对保留原计划" }
        if late > 0 { return "已逾期 \(late) 天" }
        guard let previous = card.history.last else { return "首次回想" }
        if previous.value != "想起来了" { return "上次\(previous.value) · 再巩固" }
        return "距上次回想 \(days(from: previous.at)) 天"
    }
    func round(_ cards: [Card]) -> [Card] {
        var remaining = cards
        var result: [Card] = []
        var weights = cards.map(priority)
        while !remaining.isEmpty && result.count < Self.roundSize {
            let previous = result.last
            var best = 0
            var highest = Int.min
            let needsUnseen =
                result.count == Self.roundSize - 1
                && result.allSatisfy { !$0.history.isEmpty }
                && remaining.contains { $0.history.isEmpty && days(from: $0.due) >= 0 }
            for (i, card) in remaining.enumerated() {
                if needsUnseen && (!card.history.isEmpty || days(from: card.due) < 0) { continue }
                let samePage = card.sources.first.map { $0.page == previous?.sources.first?.page } ?? false
                let sameNote = card.note != nil && card.note == previous?.note
                let score = weights[i] - (samePage || sameNote ? 9 : 0)
                if score > highest {
                    best = i
                    highest = score
                }
            }
            result.append(remaining.remove(at: best))
            weights.remove(at: best)
        }
        return result
    }
    struct Candidate {
        let card: Card
        let score: Int
        let reason: String
    }

    func candidate(in book: Book, page: Int, pageText: String, ocrPages: Set<Int> = []) -> Candidate? {
        let coveredNotes = Set(book.cards.compactMap(\.note))
        let coveredDiscussions = Set(book.cards.compactMap(\.discussion))
        let variants = Set(book.cards.compactMap(\.variantOf))
        let coverage = Dictionary(grouping: book.cards) { $0.sources.first?.page ?? 0 }
        let active = book.discussions.filter { !$0.unresolved }
        var questionsAtPage: [Int: Set<String>] = [:]
        for discussion in book.discussions {
            for turn in discussion.turns where turn.error == nil {
                let location = turn.readingPage ?? turn.inputs.first?.page ?? discussion.page
                questionsAtPage[location, default: []].insert(turn.question.compact.lowercased())
            }
        }
        func weight(_ location: Int) -> Int {
            let questions = min(5, questionsAtPage[location]?.count ?? 0)
            return min(20, 4 * questions) + max(0, 5 - abs(location - page))
                + (coverage[location] == nil ? 14 : -3 * min(5, coverage[location]?.count ?? 0))
        }
        var candidates: [Candidate] = []
        for note in book.notes where !coveredNotes.contains(note.id) && note.body.indexable {
            let seed = Card(
                question: note.title, answer: note.body, sources: note.sources,
                note: note.id, discussion: note.discussions.first)
            candidates.append(
                Candidate(
                    card: seed, score: 27 + weight(note.page),
                    reason: "还没练过的笔记"))
        }
        for discussion in active where !coveredDiscussions.contains(discussion.id) {
            guard
                let turn = discussion.turns.last(where: {
                    $0.error == nil && $0.answer.indexable && !$0.citations.isEmpty
                })
            else { continue }
            let seed = Card(
                question: turn.question, answer: ReplyDiagram.prose(turn.answer), sources: turn.studySources,
                discussion: discussion.id)
            let location = turn.readingPage ?? discussion.page
            candidates.append(Candidate(card: seed, score: 22 + weight(location), reason: "讨论过但还没练过"))
        }
        for card in book.cards where card.variantOf == nil && !variants.contains(card.id) {
            guard let last = card.history.last, days(from: last.at) >= 1,
                last.value != "想起来了", card.answer.indexable, !card.sources.isEmpty
            else { continue }
            let history = card.history.filter { $0.early != true }.suffix(8)
            let misses = Set(history.filter { $0.value != "想起来了" }.map { calendar.startOfDay(for: $0.at) }).count
            guard misses >= 2 else { continue }
            let age = min(14, days(from: last.at))
            let seed = Card(
                question: card.question, answer: card.answer, sources: card.sources,
                note: card.note, discussion: card.discussion, variantOf: card.id)
            candidates.append(
                Candidate(
                    card: seed, score: 36 + min(misses, 6) * 4 + age,
                    reason: "多次没记牢，换个角度"))
        }
        if pageText.indexable && coverage[page] == nil {
            let seed = Card(
                question: "当前页的要点", answer: pageText.short(2_000),
                sources: [Source(page: page, text: pageText.short(600))])
            candidates.append(Candidate(card: seed, score: 8 + weight(page), reason: "当前页还没有温故题"))
        }
        guard let chosen = candidates.max(by: { $0.score < $1.score }) else { return nil }
        var card = chosen.card
        for i in card.sources.indices where ocrPages.contains(card.sources[i].page) {
            card.sources[i].ocr = true
        }
        return Candidate(
            card: card, score: chosen.score, reason: chosen.reason + (card.checkSource == nil ? "" : " · 需核对原图"))
    }

    static func generate(from seed: Card, with config: ModelConfig, avoiding cards: [Card] = []) async throws
        -> Card
    {
        let nearby = cards.filter {
            let page = seed.sources.first?.page
            return (page != nil && $0.sources.first?.page == page)
                || (seed.note != nil && seed.note == $0.note)
                || (seed.discussion != nil && seed.discussion == $0.discussion)
        }
        let questions = nearby.prefix(8).map { $0.question.short(170) }.joined(separator: "\n")
        let result = try await config.generate(instructions, prompt(for: seed) + "\n已有题目（避免重复）：\n" + questions)
        try Task.checkCancellation()
        if result.clean == "INSUFFICIENT" { throw StudyError("这份材料暂时无法独立成题。") }
        let parts = result.components(separatedBy: "|||").map { $0.clean.readingDraft }
        guard parts.count == 2, parts[0].indexable, parts[1].indexable else {
            throw StudyError("模型返回了不完整的题目，请重试。")
        }
        func normalized(_ value: String) -> String { value.lowercased().filter { $0.isLetter || $0.isNumber } }
        guard !cards.contains(where: { normalized($0.question) == normalized(parts[0]) }) else {
            throw StudyError("生成的题目已经存在，可以换个模型再试。")
        }
        var card = seed
        card.question = parts[0]
        card.answer = parts[1]
        return card
    }

    static func prompt(for card: Card) -> String {
        let evidence = card.sources.prefix(3).map { "[p.\($0.page)] " + $0.text.visibleExcerpt.short(600) }
            .joined(separator: "\n")
        return """
            \(card.checkSource == nil ? "" : "识别材料待核对，讨论中的说法不可当作准确引文，不考无法核对的词义。")
            原问题：\(card.question.short(500))
            参考内容：\(card.answer.short(3_500))
            可核对的材料：\(evidence)
            改编题：\(card.variantOf == nil ? "否" : "是。保留知识点，改用反例、条件判断或应用。")
            """
    }
    static let instructions = """
        为延迟回想设计一道独立成题的短问答。只考一个可核对的知识点，优先考条件、因果、易混区别或应用。改编题必须与已有题考法不同，核对同一个薄弱点。
        在题干写出对象、背景和必要条件，去掉“根据第4项”“上文”“这里”“这一页”等依赖页面的指代。
        题干不要泄露答案。答案给出核心要点。材料有缺口时不猜公式、变量或条件，只考有依据的部分。
        若没有可独立验证的要点，只输出 INSUFFICIENT。否则题干和答案用三个竖线 ||| 分隔，不要标签。
        """
}
