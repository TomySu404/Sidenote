import AppKit
import PDFKit
import SwiftUI

extension String {
    var readingText: String {
        replacingOccurrences(
            of: #"([a-zA-Z]{2,})[-­][ \t]*\r?\n[ \t]*([a-z]{2,})"#,
            with: "$1$2", options: .regularExpression
        )
        .replacingOccurrences(of: #"(?<=[A-Za-z])\r?\n(?=[a-z])"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: #"([a-z][.!?])([A-Z][a-z])"#, with: "$1 $2", options: .regularExpression)
    }

    static let pagePattern = try! NSRegularExpression(
        pattern:
            #"(?i)(?<![a-z0-9])(?:pp?\.\s*|第\s*(?=\d+(?:\s*[-–—~至]\s*\d+)?\s*页))([0-9]{1,6})(?:\s*[-–—~至]\s*(?:p\.?\s*)?([0-9]{1,6}))?(?:\s*页)?"#
    )
    var referencedPages: [Int] {
        let ns = self as NSString
        var pages = [Int]()
        var seen = Set<Int>()
        for match in Self.pagePattern.matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            guard let first = Int(ns.substring(with: match.range(at: 1))), first > 0 else { continue }
            let end = match.range(at: 2)
            let last = end.location == NSNotFound ? first : Int(ns.substring(with: end)) ?? first
            guard last >= first, last - first < 100 else { continue }
            for page in first...last where seen.insert(page).inserted { pages.append(page) }
        }
        return pages
    }

    var mathNotation: String {
        guard contains("$") || contains("\\") else { return self }
        let expression = try! NSRegularExpression(
            pattern: #"(?s)\\\((.+?)\\\)|\\\[(.+?)\\\]|\$\$(.+?)\$\$|(?<!\$)\$([^\s$][^$\n]*?)\$"#)
        var rendered = self
        let matches = expression.matches(in: self, range: NSRange(startIndex..., in: self))
        let symbols = [
            "lim": "lim", "to": "→", "rightarrow": "→", "infty": "∞", "neq": "≠", "ne": "≠",
            "leq": "≤", "geq": "≥", "times": "×", "cdot": "·", "pm": "±",
            "in": "∈", "alpha": "α", "beta": "β", "pi": "π", "sum": "∑",
            "int": "∫", "Delta": "Δ", "theta": "θ", "sqrt": "√",
        ]
        let superscripts = Dictionary(uniqueKeysWithValues: zip("0123456789+-n", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ"))
        let subscripts = Dictionary(uniqueKeysWithValues: zip("0123456789+-in", "₀₁₂₃₄₅₆₇₈₉₊₋ᵢₙ"))
        for match in matches.reversed() {
            guard let span = Range(match.range, in: rendered),
                let value = (1...4).compactMap({ Range(match.range(at: $0), in: rendered) }).first
            else { continue }
            var body = String(rendered[value])
            body = body.replacingOccurrences(
                of: #"\\(?:left|right|displaystyle)\b"#, with: "", options: .regularExpression)
            body = body.replacingOccurrences(
                of: #"\\lim\s*_\{([^{}]*(?:\\to\b|\\rightarrow\b|→)[^{}]*)\}"#, with: "lim($1) ",
                options: .regularExpression)
            body = body.replacingOccurrences(
                of: #"\\frac\s*\{([^{}]+)\}\s*\{([^{}]+)\}"#,
                with: "($1)⁄($2)", options: .regularExpression)
            for (source, target) in symbols {
                body = body.replacingOccurrences(
                    of: "\\\\" + source + "(?![A-Za-z])",
                    with: target, options: .regularExpression)
            }
            let scripts = try! NSRegularExpression(pattern: #"([_^])(?:\{([^{}]+)\}|([0-9a-z]))"#)
            for script in scripts.matches(in: body, range: NSRange(body.startIndex..., in: body)).reversed() {
                guard let full = Range(script.range, in: body),
                    let kind = Range(script.range(at: 1), in: body),
                    let content = Range(script.range(at: 2), in: body) ?? Range(script.range(at: 3), in: body)
                else { continue }
                let map = body[kind] == "^" ? superscripts : subscripts
                let chars = body[content].compactMap { map[$0] }
                if chars.count == body[content].count { body.replaceSubrange(full, with: String(chars)) }
            }
            // Keep unsupported commands verbatim so a complex expression remains recoverable.
            if !body.contains("\\") { rendered.replaceSubrange(span, with: body) }
        }
        return rendered
    }

    var formattedReading: NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, raw) in components(separatedBy: "\n").enumerated() {
            var line = raw.mathNotation
            let heading = line.prefix(while: { $0 == "#" }).count
            let title = (1...6).contains(heading) && line.dropFirst(heading).first == " "
            if title { line = String(line.dropFirst(heading + 1)) }
            line = line.replacingOccurrences(of: #"^(\s*)[-*+]\s+"#, with: "$1•  ", options: .regularExpression)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 6
            paragraph.paragraphSpacing = title ? 7 : 3
            if index > 0 { result.append(NSAttributedString(string: "\n")) }
            let parts = line.components(separatedBy: "**")
            for (i, part) in parts.enumerated() {
                let bold = i % 2 == 1 && i < parts.count - 1
                let literal = i % 2 == 1 && !bold ? "**" + part : part
                result.append(
                    NSAttributedString(
                        string: literal,
                        attributes: [
                            .font: NSFont.systemFont(
                                ofSize: title ? 18 : 16, weight: title || bold ? .semibold : .regular),
                            .foregroundColor: NSColor(Color.ink), .paragraphStyle: paragraph,
                        ]))
            }
        }
        return result
    }
    var readingDraft: String { formattedReading.string }
}

extension Turn {
    mutating func reconcileCitations() {
        let pages = ([ReplyDiagram.prose(answer)] + ReplyDiagram.sources(answer)).joined(separator: "\n")
            .referencedPages
        guard !pages.isEmpty else { return }
        let sources =
            citations + (lookups ?? []).flatMap(\.results) + inputs.filter { $0.note == nil && $0.thread == nil }
        citations = pages.compactMap { page in sources.first { $0.page == page } }
    }
    var unsupportedPages: [Int] {
        let supported = Set(citations.map(\.page))
        return ReplyDiagram.prose(answer).referencedPages.filter { !supported.contains($0) }
    }
}

extension String {
    func citationContext(page: Int, offset: Int? = nil) -> String {
        let ns = self as NSString
        let hits = Self.pagePattern.matches(in: self, range: NSRange(location: 0, length: ns.length))
        guard
            let hit = hits.first(where: { match in
                if let offset { return NSLocationInRange(offset, match.range) }
                return ns.substring(with: match.range).referencedPages.contains(page)
            })
        else { return "" }
        let prefix = ns.substring(to: hit.range.location)
        let before = prefix.split(whereSeparator: { "。！？\n".contains($0) }).last.map(String.init) ?? ""
        if before.clean.count > 2 { return String(before.suffix(220)) }
        return String(
            ns.substring(from: NSMaxRange(hit.range)).prefix(while: { !"。！？\n".contains($0) }).prefix(180))
    }
}

extension Workspace {
    func cite(_ source: Source, question: String, answer: String, offset: Int? = nil) {
        var target = source
        let context = answer.citationContext(page: source.page, offset: offset)
        if let page = pdf?.page(at: source.page - 1), let text = page.string, text.indexable {
            target.text = text
            target.rects = []
            target.area = false
        }
        go(source.page, target, query: context + " " + question)
        if jump.target?.rects.isEmpty != false { notify("已定位到第 \(source.page) 页，无法确定具体段落") }
    }
}

extension Source {
    func highlighted(in document: PDFDocument, query: String) -> Source {
        guard rects.isEmpty, note == nil, thread == nil, !text.isEmpty else { return self }
        func keywords(_ text: String) -> Set<String> {
            Harness.tokens(text).union(
                text.split(whereSeparator: { !$0.isASCII || (!$0.isLetter && !$0.isNumber) }).map {
                    $0.lowercased()
                })
        }
        let terms = keywords(query).filter {
            $0.count >= 2
                && !["the", "of", "in", "to", "is", "and", "for", "on", "this", "that", "are"].contains($0)
        }
        var best = 0
        var match: String?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.clean.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
            guard line.count >= 2 else { continue }
            let score =
                terms.isEmpty && query.isEmpty && line == text
                ? 1
                : keywords(line).intersection(terms).reduce(0) { score, word in
                    score + (word.count >= 4 && word.allSatisfy(\.isNumber) ? 8 : min(5, word.count))
                }
            if score > best {
                best = score
                match = line
            } else if score == best {
                match = nil
            }
        }
        guard let match, best > 0 else { return self }
        var copy = self
        copy.rects = Source.locate(String(match.prefix(120)), page: page, document: document).rects
        return copy
    }
}
