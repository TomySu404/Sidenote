import Foundation
import PDFKit
import Security

struct ModelConfig: Codable, Equatable {
    var endpoint = "https://api.openai.com/v1/chat/completions"
    var model = "gpt-4.1-mini"
    var key = ""
    var normalized: ModelConfig {
        var address = endpoint.clean
        while address.hasSuffix("/") { address.removeLast() }
        if address.hasSuffix("/v1") { address += "/chat/completions" }
        return ModelConfig(endpoint: address, model: model.clean, key: key.clean)
    }
    func test() async throws {
        guard !key.clean.isEmpty else { throw StudyError("请填写 API Key。") }
        _ = try await generate("你正在执行连接测试。", "请只回复 OK。")
    }
    func generate(
        _ system: String, _ prompt: String, images: [Data] = [], onText: ((String) async -> Void)? = nil
    ) async throws -> String {
        guard let url = URL(string: endpoint.clean), url.host != nil,
            url.scheme == "https"
                || (url.scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host ?? "")),
            !model.clean.isEmpty
        else { throw StudyError("请检查模型名称和接口地址，非本机地址需使用 HTTPS。") }
        try ContextBudget.validate(system: system, prompt: prompt, images: images.count)
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.clean.isEmpty { request.setValue("Bearer " + key.clean, forHTTPHeaderField: "Authorization") }
        var content: [[String: Any]] = [["type": "text", "text": prompt]]
        for data in images {
            content.append([
                "type": "image_url", "image_url": ["url": "data:image/png;base64," + data.base64EncodedString()],
            ])
        }
        let messages: [[String: Any]] = [
            ["role": "system", "content": system + ContextBudget.systemSuffix],
            ["role": "user", "content": images.isEmpty ? prompt as Any : content as Any],
        ]
        var payload: [String: Any] = ["model": model.clean, "messages": messages]
        if onText != nil {
            payload["stream"] = true
            request.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        if let onText {
            let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
            try Self.check(response)
            if response.mimeType?.lowercased() != "application/json" {
                return try await Self.readStream(bytes, onText: onText)
            }
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            return try Self.readJSON(data)
        }
        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        try Self.check(response)
        return try Self.readJSON(data)
    }

    private static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw StudyError("认证失败（\(code)），请检查 API Key 和模型访问权限。") }
        if code == 404 { throw StudyError("接口或模型不存在（404），请检查地址和模型名称。") }
        if code == 429 { throw StudyError("服务暂时限流或额度不足（429），请检查账户后重试。") }
        guard (200..<300).contains(code) else { throw StudyError("模型服务返回 \(code)，请检查接口、模型权限和密钥。") }
    }

    private static func readJSON(_ data: Data) throws -> String {
        struct Response: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        guard
            let result = try? JSONDecoder().decode(Response.self, from: data).choices.first?.message.content.clean,
            !result.isEmpty
        else { throw StudyError("未收到有效回答，请检查模型是否兼容 Chat Completions。") }
        return result
    }

    private static func readStream(
        _ bytes: URLSession.AsyncBytes, onText: (String) async -> Void
    ) async throws -> String {
        struct Chunk: Decodable {
            struct Choice: Decodable {
                struct Delta: Decodable { let content: String? }
                let delta: Delta?
                let finish_reason: String?
            }
            let choices: [Choice]?
            let error: Failure?
            struct Failure: Decodable { let message: String? }
        }
        var text = ""
        var pending = ""
        var finished = false
        var lastUpdate = ContinuousClock.now
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if line.hasPrefix("{") && text.isEmpty { return try readJSON(Data(line.utf8)) }
            guard line.hasPrefix("data:") else { continue }
            let payload = String(line.dropFirst(5)).clean
            if payload == "[DONE]" {
                finished = true
                break
            }
            let chunk = try JSONDecoder().decode(Chunk.self, from: Data(payload.utf8))
            if let error = chunk.error { throw StudyError(error.message ?? "模型服务中断了回复。") }
            guard let choice = chunk.choices?.first else { continue }
            if choice.finish_reason != nil { finished = true }
            guard let delta = choice.delta?.content, !delta.isEmpty else { continue }
            text += delta
            pending += delta
            if lastUpdate.duration(to: .now) >= .milliseconds(35) || pending == text {
                await onText(pending)
                pending = ""
                lastUpdate = .now
            }
        }
        if !pending.isEmpty { await onText(pending) }
        guard finished, !text.clean.isEmpty else { throw StudyError("模型回复中断，可重新生成。") }
        return text.clean
    }
}
struct Harness {
    var config: ModelConfig
    var pages: [String]
    var thread: Discussion
    var imagesByPage: [Int: [Data]] = [:]
    var ocrPages = Set<Int>()
    var indexedCount: Int?
    var totalPages: Int?

    static func tokens(_ text: String) -> Set<String> {
        var result = Set<String>()
        for part in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if part.allSatisfy(\.isASCII) {
                result.insert(String(part))
                continue
            }
            for pair in zip(part, part.dropFirst()) { result.insert(String([pair.0, pair.1])) }
            if part.count == 1 { result.insert(String(part)) }
        }
        return result.subtracting([
            "什么", "怎么", "这个", "为什", "可以", "的是", "如何", "一个", "解释", "一下", "为什么", "这里", "哪些", "书中", "全书", "请问",
        ])
    }
    func rankedPages(_ query: String, near page: Int, excluding: Set<Int>) -> [Int] {
        let terms = Self.tokens(query)
        return pages.enumerated().compactMap { index, text -> (page: Int, score: Int)? in
            guard !excluding.contains(index + 1), !text.clean.isEmpty else { return nil }
            return (index + 1, Self.tokens(text).intersection(terms).count)
        }.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return (abs(lhs.page - page), lhs.page) < (abs(rhs.page - page), rhs.page)
        }.map(\.page)
    }

    static let batchSize = 8
    static let pageLimit = 128
    func excerptLimit(_ page: Int) -> Int {
        page == thread.turns.last?.readingPage ? 6000 : 1600
    }
    func excerpt(page: Int, matching query: String, budget: Int? = nil) -> String {
        guard pages.indices.contains(page - 1) else { return "" }
        let text = pages[page - 1]
        let limit = budget ?? excerptLimit(page)
        if text.count <= limit { return text }
        let terms = Self.tokens(query)
        let anchor =
            text.components(separatedBy: .newlines).max {
                Self.tokens($0).intersection(terms).count < Self.tokens($1).intersection(terms).count
            } ?? ""
        return text.snippet(String(anchor.prefix(60)), length: limit)
    }
    var history: String {
        let previous = thread.turns.dropLast().filter { $0.error == nil && !$0.answer.isEmpty }
        let terms = Self.tokens(thread.turns.last?.question ?? "")
        let older = previous.dropLast(min(previous.count, 5)).suffix(30).filter {
            !terms.isDisjoint(with: Self.tokens($0.question))
        }.suffix(3).map {
            $0.question.short(160) + " → " + ReplyDiagram.prose($0.answer).short(280)
        }.joined(separator: "\n")
        let recent = previous.suffix(5).map {
            "问：" + $0.question.short(400) + "\n答：" + ReplyDiagram.prose($0.answer).short(850)
        }
        .joined(separator: "\n")
        return "早期摘记：\n" + older + "\n近期对话：\n" + recent
    }
    func answer(onUpdate: ((AnswerUpdate) async -> Void)? = nil) async throws -> Turn {
        guard var turn = thread.turns.last else { throw StudyError("没有待回答的问题。") }
        let question = turn.question
        let currentPage = turn.readingPage ?? thread.page
        let earlier = thread.turns.dropLast().filter { $0.error == nil && !$0.answer.isEmpty }
        let previous = earlier.last
        let indexed = indexedCount ?? pages.count
        let total = totalPages ?? pages.count
        let keepOut =
            turn.deeper == true
            ? Set(
                earlier.filter { $0.question == question }.flatMap {
                    ($0.lookups ?? []).flatMap(\.results).map(\.page)
                })
            : []
        let removed = Set((previous?.inputs ?? []).map(\.id)).subtracting(turn.inputs.map(\.id))
        let priorSources = (previous?.citations ?? []).filter {
            !removed.contains($0.id) && !keepOut.contains($0.page)
        }
        let bookInputs = turn.inputs.filter { $0.note == nil && $0.thread == nil }
        let records = turn.inputs.filter { $0.note != nil || $0.thread != nil }
        let followUp = ["刚才", "这里", "这一步", "上一", "再解释"].contains(where: question.contains)
        let retrievalQuery = followUp ? question + " " + (previous?.question ?? "") : question
        let anchors = bookInputs.map(\.page) + [currentPage] + priorSources.map(\.page)
        var seen = Set<Int>()
        let pinned = anchors.filter { $0 > 0 && $0 <= total && seen.insert($0).inserted }
        let candidates = pinned + rankedPages(retrievalQuery, near: currentPage, excluding: seen.union(keepOut))

        var excerpts: [Int: String] = [:]
        var clipped = Set<Int>()
        let terms = Self.tokens(question)
        let explicitPageQuestion = ["这一页", "本页", "选中", "框选", "这段"].contains(where: question.contains)
        var coverage = Set<String>()
        var lookups: [Retrieval] = []
        await onUpdate?(.searching(question))
        // Use the same excerpts for local coverage and the final model request.
        for start in stride(from: 0, to: min(candidates.count, Self.pageLimit), by: Self.batchSize) {
            try Task.checkCancellation()
            var matches: [Source] = []
            for page in candidates.dropFirst(start).prefix(min(Self.batchSize, Self.pageLimit - start)) {
                try Task.checkCancellation()
                let explicit = bookInputs.first { $0.page == page && !$0.pageOnly }
                let limit = start < 16 || page == currentPage ? excerptLimit(page) : 240
                let text = excerpt(page: page, matching: retrievalQuery, budget: limit)
                var source = explicit ?? Source(page: page)
                if ocrPages.contains(page) { source.ocr = true }
                if source.text.clean.isEmpty { source.text = text }
                guard !source.text.isEmpty || source.area else { continue }
                excerpts[page] = text
                if pages.indices.contains(page - 1), pages[page - 1].count > limit { clipped.insert(page) }
                matches.append(source)
                coverage.formUnion(Self.tokens(source.text).intersection(terms))
            }
            let batch = Retrieval(query: question, results: matches, indexed: indexed, total: total)
            lookups.append(batch)
            await onUpdate?(.retrieved(batch))
            if explicitPageQuestion
                && matches.contains(where: {
                    $0.page == currentPage || !$0.rects.isEmpty || imagesByPage[$0.page]?.isEmpty == false
                })
            {
                break
            }
            if !terms.isEmpty && coverage.count * 2 >= terms.count { break }
        }

        let sources = lookups.flatMap(\.results)
        let attached = bookInputs.filter { !$0.pageOnly }.map { source in
            let selection = source.text.visibleExcerpt
            let kind = source.area ? "框选" : "划选"
            return "[p.\(source.page)] 用户\(kind)开始\n\(selection.short(1800))\n用户\(kind)结束"
                + (selection.count > 1800 ? "（应用截短了选段）" : "")
        }.joined(separator: "\n")
        let currentText = pages.indices.contains(currentPage - 1) ? pages[currentPage - 1] : ""
        let gap = currentText.hasExtractionGap || bookInputs.contains(where: \.suspectFormula)
        let recordText = records.prefix(4).map { "\($0.label) · \($0.excerpt.short(900))" }.joined(separator: "\n")
        let rules = """
            你是精读助手。围绕当前问题回答，历史用于理解追问。书中内容以提供的原文或框选图为依据。
            引用书中论述时用 [p.6] 格式标出实际页码。区分原文、学习记录、推断和自拟示例。
            资料不足时根据已有材料回复，并说明仍缺哪些依据。不要编造页码或出处。
            用户问选段范围或是否截断时，只按用户划选开始与结束之间的内容回答；另页和附近文字只能标为补充。
            区分选段、阅读页、检索页。附图按 PDF 资料中注明的页码顺序排列。没有附图就不能断言颜色、位置或图中细节。
            遇到缺图、公式、变量、条件或 OCR 不确定时，逐项注明无法确认，严禁用常识补写字母、函数名、符号或条件。
            图片和 OCR 的转写均属待核对，手稿中含糊的词标为〔待核对〕，不要当成准确引文。应用截短不代表原件缺失。
            若限定本页，其他页不能作为依据。请用简明的 Unicode 数学记号。
            当问题涉及多步骤流程、条件分支或角色交互，且画图能明显减少理解成本时，自动附一张 Mermaid 图。普通解释只输出文字。
            简短正文和引用放在图外，图块独立成行，以三个反引号加 mermaid 开始，以三个反引号结束。
            图块首行只用 flowchart TD、flowchart LR 或 sequenceDiagram。节点标签控制在十个汉字内，按完整词组命名，加双引号，页码仅写在图外，最多八个节点。
            图中只用材料支持的步骤，省略样式、链接和外部资源。文字应独立说明要点，图不承担唯一证据。
            """
        func assemble(_ evidence: String, _ dialogue: String) -> String {
            """
            当前问题：\(question)
            阅读位置：第 \(currentPage) 页
            检索覆盖：已索引 \(indexed) / \(total) 页，本轮选入 \(sources.count) 页。
            \(turn.deeper == true ? "用户希望继续查找新材料，请指出本轮找到的新依据。" : "")

            阅读页文字可用：\(currentText.indexable ? "是" : "否")。疑似提取缺口：\(gap ? "是，请特别核实变量和公式" : "未检测到")。
            用户选段：
            \(attached)

            PDF 资料（独立于用户选段）：
            \(evidence)

            显式附加的学习记录：
            \(recordText)

            \(dialogue)
            """
        }
        let images = sources.flatMap { imagesByPage[$0.page] ?? [] }
        let prior = history
        var prompt = ""
        // Shrink lower-ranked excerpts first, keeping all selected page labels.
        // Avoid cutting the question or silently losing an explicit attachment.
        for (extraLimit, firstLimit, historyLimit, readingLimit) in [
            (1600, 1600, Int.max, 6000), (120, 900, Int.max, 6000), (60, 400, 2400, 6000),
            (32, 160, 900, 3000), (12, 48, 0, 600),
        ] {
            try Task.checkCancellation()
            let evidence = sources.enumerated().map { index, source in
                let p = source.page
                let text = excerpts[p] ?? ""
                let limit = p == currentPage ? readingLimit : index < Self.batchSize ? firstLimit : extraLimit
                let scope = p == currentPage ? "阅读页" : "检索页"
                let state = ocrPages.contains(p) ? "OCR 可能有误" : text.indexable ? "文字片段" : "无可读文字"
                let count = imagesByPage[p]?.count ?? 0
                let shortened = clipped.contains(p) || text.count > limit
                let label = shortened ? "（应用截取片段）" : ""
                return "[p.\(p)] \(scope)\(label) · \(state) · 附图 \(count) 张\n\(text.short(limit).visibleExcerpt)"
            }.joined(separator: "\n\n")
            let dialogue = prior.count > historyLimit ? "历史已节选：\n" + prior.suffix(historyLimit) : prior
            prompt = assemble(evidence, dialogue)
            if ContextBudget.cost(system: rules, prompt: prompt, images: images.count) <= ContextBudget.maximum {
                break
            }
        }
        try Task.checkCancellation()
        turn.answer = try await config.generate(rules, prompt, images: images) { delta in
            await onUpdate?(.text(delta))
        }
        turn.error = nil
        turn.lookups = lookups
        turn.contextSources = Array(records.prefix(4))
        turn.citations = []
        turn.reconcileCitations()
        turn.engine = "AI · 已查本书"
        return turn
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
