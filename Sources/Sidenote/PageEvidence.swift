import CoreML
import PDFKit
import SwiftUI
import Vision

extension String {
    var hasExtractionGap: Bool {
        contains("\u{fffc}") || contains("\u{fffd}")
            || range(of: #"(?i)\b(?:let|and|then,?)\s*\n\s*\n"#, options: .regularExpression) != nil
    }
    var indexable: Bool { contains { $0.isLetter || $0.isNumber } }
    var visibleExcerpt: String {
        replacingOccurrences(of: "\u{fffc}", with: "〔缺图或公式〕")
            .replacingOccurrences(of: "\u{fffd}", with: "〔缺字〕")
    }
    var shortPreview: String {
        visibleExcerpt.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).clean
    }
}

extension Source {
    var suspectFormula: Bool {
        text.hasExtractionGap
            || text.range(of: #"(?i)theorem\s+\d+|定理\s*\d+|polynomial functions"#, options: .regularExpression)
                != nil
    }
    func snapshot(in document: PDFDocument) -> Data? {
        guard let page = document.page(at: page - 1), !rects.isEmpty else { return nil }
        var region = rects.reduce(CGRect.null) { $0.union($1) }
        let bounds = page.bounds(for: .cropBox)
        if !area {
            region = region.insetBy(dx: -5, dy: -5)
            if suspectFormula {
                region = CGRect(
                    x: bounds.minX, y: region.minY - 80, width: bounds.width, height: region.height + 90)
            }
        }
        var copy = self
        copy.rects = [region.intersection(bounds)]
        return document.crop(copy)
    }
}

struct ScanLine: Sendable {
    let text: String
    let box: CGRect
    static func matches(_ text: String, lines: [ScanLine], page: PDFPage) -> [CGRect] {
        let query = text.compact.lowercased()
        guard !query.isEmpty else { return [] }
        let parts = lines.map { $0.text.compact.lowercased() }
        let combined = parts.joined() as NSString
        let match = combined.range(of: query)
        guard match.location != NSNotFound else { return [] }
        var offset = 0
        var result: [CGRect] = []
        for (line, part) in zip(lines, parts) {
            let range = NSRange(location: offset, length: part.utf16.count)
            if NSIntersectionRange(match, range).length > 0 { result.append(line.pdfRect(page)) }
            offset += range.length
        }
        return result
    }
    func pdfRect(_ page: PDFPage) -> CGRect {
        let transform = page.transform(for: .cropBox)
        let bounds = page.bounds(for: .cropBox).applying(transform)
        return CGRect(
            x: bounds.minX + box.minX * bounds.width, y: bounds.minY + box.minY * bounds.height,
            width: box.width * bounds.width, height: box.height * bounds.height
        ).applying(transform.inverted())
    }
}
enum PageOCR {
    static func recognize(_ data: Data) async throws -> [ScanLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        for (stage, devices) in try request.supportedComputeStageDevices {
            if let cpu = devices.first(where: {
                if case .cpu = $0 { return true }
                return false
            }) {
                request.setComputeDevice(cpu, for: stage)
            }
        }
        try VNImageRequestHandler(data: data).perform([request])
        return (request.results ?? []).compactMap { result in
            result.topCandidates(1).first.map { ScanLine(text: $0.string, box: result.boundingBox) }
        }
    }
}
extension Workspace {
    func textStatus(_ page: Int) -> String {
        if ocrPages.contains(page) { return "OCR · 待核对" }
        guard pages.indices.contains(page - 1) else { return "索引中" }
        let text = pages[page - 1]
        if !text.indexable { return "无可索引文字" }
        return text.hasExtractionGap ? "文字可能缺图或公式" : "文本可读"
    }
    func readScan() {
        let page = position.page
        guard !recognizing, let pdf, let bounds = pdf.page(at: page - 1)?.bounds(for: .cropBox),
            let data = pdf.crop(Source(page: page, rects: [bounds], area: true))
        else { return }
        recognizing = true
        Task {
            defer { if self.pdf === pdf { recognizing = false } }
            do {
                let lines = try await PageOCR.recognize(data)
                let text = lines.map(\.text).joined(separator: "\n")
                guard self.pdf === pdf, pages.indices.contains(page - 1) else { return }
                guard text.indexable else {
                    notify("未识别出文字，可以框选原图")
                    return
                }
                pages[page - 1] = text
                scanLines[page] = lines
                ocrPages.insert(page)
                notify("第 \(page) 页已加入本次搜索，识别结果请对照原图")
            } catch { if self.pdf === pdf { notify("识别失败，可以框选原图") } }
        }
    }
    func attachImage(_ source: Source? = nil) {
        guard let pdf, let bounds = pdf.page(at: position.page - 1)?.bounds(for: .cropBox) else { return }
        var image = source ?? Source(page: position.page, rects: [bounds])
        image.area = true
        if let id = active {
            change(id) { d in
                d.sources.removeAll { $0.id == image.id || ($0.page == image.page && $0.pageOnly) }
                if !d.sources.contains(where: { $0.page == image.page && $0.area && $0.rects == image.rects }) {
                    d.sources.append(image)
                }
            }
        } else {
            draft.removeAll { $0.id == image.id || ($0.page == image.page && $0.pageOnly) }
            draft.append(image)
        }
        show(.chat)
        list = false
    }
}

struct PageStatus: View {
    @Environment(Workspace.self) var w
    var body: some View {
        let p = w.position.page
        Menu {
            Text("PDF 第 \(p) 页 · \(w.textStatus(p))")
            if let label = w.pdf?.page(at: p - 1)?.label, label != String(p) { Text("文档页码 \(label)") }
            if w.ocrPages.contains(p) { Text("本次打开期间可搜索，文字可能有误。") }
            if w.pages.indices.contains(p - 1), !w.pages[p - 1].indexable {
                Button("本机 OCR 识别此页") { w.readScan() }.disabled(w.recognizing)
            }
            Button("框选图表或公式") {
                w.area = true
                w.selection = nil
            }
            Button("附上此页图像提问") { w.attachImage() }.disabled(!w.aiReady)
        } label: {
            Text(w.recognizing ? "识别中…" : w.textStatus(p)).font(.caption).foregroundStyle(Color.pine)
        }.menuStyle(.borderlessButton).fixedSize()
    }
}

struct OriginalImage: View {
    @Environment(Workspace.self) var w
    let source: Source
    var body: some View {
        VStack(alignment: .leading) {
            Text("第 \(source.page) 页 · 原图").fontWeight(.semibold)
            if let pdf = w.pdf, let image = source.proof(in: pdf) {
                ZoomableImage(image: image, label: "原图").frame(height: 420)
            } else {
                Text("无法截取选区，请回原页核对。")
            }
        }.padding().frame(width: 530)
    }
}

extension Source {
    func proof(in pdf: PDFDocument) -> NSImage? {
        guard let bounds = pdf.page(at: page - 1)?.bounds(for: .cropBox) else { return nil }
        let region = rects.isEmpty ? Source(page: page, rects: [bounds], area: true) : self
        return region.snapshot(in: pdf).flatMap { NSImage(data: $0) }
    }
}
struct EvidenceWarning: View {
    let source: Source
    @LocalState private var show = false
    var body: some View {
        HStack {
            Text("识别可能有误 · 待核对").foregroundStyle(Color.amber)
            Button("第 \(source.page) 页原图") { show = true }.popover(isPresented: $show) {
                OriginalImage(source: source)
            }
        }.font(.caption)
    }
}

struct ProofPanel: View {
    @Environment(Workspace.self) var w
    var source: Source
    @LocalState private var image: NSImage?
    var body: some View {
        VStack {
            if let image { ZoomableImage(image: image, label: "原图") } else { Text("请回原页核对") }
        }.task(id: source.id) { image = w.pdf.flatMap { source.proof(in: $0) } }
    }
}
