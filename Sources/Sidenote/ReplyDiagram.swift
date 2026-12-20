import SwiftUI
import WebKit

enum ReplyBlock: Equatable {
    case prose(String)
    case diagram(String)
    case unavailable
}

enum ReplyDiagram {
    private static let fence = try! NSRegularExpression(
        pattern: #"(?ims)^[ \t]*\x60{3}mermaid[ \t]*\r?\n(.*?)(?:^[ \t]*\x60{3}[ \t]*(?=\r?$)|\z)"#)
    static func blocks(_ text: String) -> [ReplyBlock] {
        var result: [ReplyBlock] = []
        var start = text.startIndex
        var hasDiagram = false
        for match in fence.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let full = Range(match.range, in: text), let body = Range(match.range(at: 1), in: text) else {
                continue
            }
            let prose = String(text[start..<full.lowerBound]).clean
            if !prose.isEmpty { result.append(.prose(prose)) }
            let source = String(text[body]).clean
            if !hasDiagram, isSupported(source), body.upperBound < full.upperBound {
                result.append(.diagram(source))
                hasDiagram = true
            } else if !hasDiagram {
                result.append(.unavailable)
            }
            start = full.upperBound
        }
        let tail = String(text[start...]).clean
        if !tail.isEmpty { result.append(.prose(tail)) }
        return result
    }

    static func sources(_ text: String) -> [String] {
        blocks(text).compactMap { if case .diagram(let source) = $0 { source } else { nil } }
    }
    static func prose(_ text: String) -> String {
        blocks(text).compactMap { if case .prose(let value) = $0 { value } else { nil } }
            .joined(separator: "\n\n")
    }

    static func accessibleDescription(_ source: String) -> String {
        if source.hasPrefix("sequenceDiagram") {
            let steps = source.split(whereSeparator: \.isNewline).compactMap { line -> String? in
                guard line.contains("->"), let colon = line.firstIndex(of: ":") else { return nil }
                return String(line[line.index(after: colon)...]).clean
            }
            return "时序图 " + steps.joined(separator: "，")
        }
        let expression = try! NSRegularExpression(pattern: "\"([^\"]{1,120})\"")
        var seen = Set<String>()
        let labels = expression.matches(in: source, range: NSRange(source.startIndex..., in: source))
            .compactMap { Range($0.range(at: 1), in: source).map { String(source[$0]) } }
            .filter { seen.insert($0).inserted }
        return "流程图 " + labels.joined(separator: "，")
    }

    static func isSupported(_ source: String) -> Bool {
        guard source.utf8.count <= 3_200, source.components(separatedBy: .newlines).count <= 32,
            let first = source.split(whereSeparator: \.isNewline).first,
            ["flowchart TD", "flowchart TB", "flowchart LR", "sequenceDiagram"].contains(String(first).clean)
        else { return false }
        return source.range(
            of:
                #"(?im)^\s*(?:click|link|links|style|classDef|class|linkStyle)\b|%%|;|(?:https?|file|data|javascript):|<\s*[!/?a-z]"#,
            options: .regularExpression) == nil
    }
}

// Let AppKit draw the PDF at the actual display backing scale on every resize.
struct DiagramSurface: NSViewRepresentable {
    var image: NSImage
    var destination: CGRect? = nil
    final class Surface: NSView {
        var artwork: NSImage?
        var destination: CGRect?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            needsDisplay = true
        }
        override func draw(_ dirtyRect: NSRect) {
            artwork?.draw(
                in: destination ?? bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
                hints: nil)
        }
    }
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.artwork = image
        view.destination = destination
        view.needsDisplay = true
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Surface, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: image.size)
    }
    static func inlineSize(_ size: CGSize, width: CGFloat) -> CGSize {
        let scale = min(1.08, max(1, width) / size.width, 480 / size.height)
        return CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
    }
}

struct ZoomableImage: View {
    let image: NSImage
    let label: String
    @LocalState private var zoom: CGFloat = 1
    @LocalState private var offset = CGSize.zero
    @GestureState private var pinch: CGFloat = 1
    private var magnification: CGFloat { min(8, max(1, zoom * pinch)) }
    @GestureState private var drag = CGSize.zero
    static func bounded(_ offset: CGSize, image: CGSize, viewport: CGSize) -> CGSize {
        let x = max(0, (image.width - viewport.width) / 2)
        let y = max(0, (image.height - viewport.height) / 2)
        return CGSize(width: min(x, max(-x, offset.width)), height: min(y, max(-y, offset.height)))
    }
    var body: some View {
        VStack {
            GeometryReader { proxy in
                let box = proxy.size
                let scale = min(box.width / image.size.width, box.height / image.size.height) * magnification
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let shift = Self.bounded(
                    CGSize(width: offset.width + drag.width, height: offset.height + drag.height), image: size,
                    viewport: box)
                let target = CGRect(
                    x: (box.width - size.width) / 2 + shift.width,
                    y: (box.height - size.height) / 2 - shift.height, width: size.width, height: size.height)
                DiagramSurface(image: image, destination: target)
                    .accessibilityLabel(label)
                    .frame(width: box.width, height: box.height).contentShape(Rectangle())
                    .gesture(
                        DragGesture().updating($drag) { value, state, _ in state = value.translation }.onEnded {
                            value in
                            offset = Self.bounded(
                                CGSize(
                                    width: offset.width + value.translation.width,
                                    height: offset.height + value.translation.height), image: size, viewport: box)
                        }
                    )
                    .simultaneousGesture(
                        MagnifyGesture().updating($pinch) { value, state, _ in
                            state = value.magnification
                        }.onEnded { value in
                            zoom = min(8, max(1, zoom * value.magnification))
                            if zoom == 1 { offset = .zero }
                        }
                    )
                    .clipped().focusable()
                    .onMoveCommand { direction in
                        guard zoom > 1 else { return }
                        var next = shift
                        switch direction {
                        case .left: next.width += 48
                        case .right: next.width -= 48
                        case .up: next.height += 48
                        case .down: next.height -= 48
                        @unknown default: return
                        }
                        offset = Self.bounded(next, image: size, viewport: box)
                    }
            }.background(Color.fog).clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("缩小") {
                    zoom = max(1, zoom / 1.5)
                    if zoom == 1 { offset = .zero }
                }.disabled(zoom <= 1)
                Button("放大") { zoom = min(8, zoom * 1.5) }.disabled(zoom >= 8)
                Button("重置") {
                    zoom = 1
                    offset = .zero
                }
                Text(magnification > 1 ? "\(Int(magnification*100))% · 拖动平移" : "全图").font(.caption)
                    .foregroundStyle(Color.muted)
            }.buttonStyle(.bordered).controlSize(.small)
        }
    }
}

struct AnswerDiagram: View {
    var source: String
    @LocalState private var image: NSImage?
    @LocalState private var failed = false
    @LocalState private var expanded = false
    @LocalState private var available: CGFloat = 320
    var body: some View {
        let description = ReplyDiagram.accessibleDescription(source)
        VStack(spacing: 6) {
            if let image {
                let size = DiagramSurface.inlineSize(image.size, width: available - 24)
                Button {
                    expanded = true
                } label: {
                    GeometryReader { container in
                        let fitted = DiagramSurface.inlineSize(image.size, width: container.size.width)
                        DiagramSurface(image: image).frame(width: fitted.width, height: fitted.height)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }.frame(height: size.height)
                        .padding(12).frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("放大查看 · " + description)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        available = $0
                    }
                    .sheet(isPresented: $expanded) {
                        VStack {
                            ZoomableImage(image: image, label: description)
                            Button("完成") { expanded = false }.keyboardShortcut(.cancelAction)
                        }.padding().frame(width: 800, height: 560)
                    }
                HStack {
                    DisclosureGroup("文字说明") { Text(description).textSelection(.enabled) }
                    Spacer()
                    Button("放大查看") { expanded = true }.fixedSize()
                }.font(.caption)
            } else if failed {
                Text("图解未能绘制，请参照正文。").foregroundStyle(Color.muted)
                Text(description).textSelection(.enabled)
            } else {
                ProgressView("正在绘制图解…").controlSize(.small).frame(maxWidth: .infinity, minHeight: 245)
            }
        }.task(id: source) {
            let diagram = await DiagramRenderer.image(for: source)
            guard !Task.isCancelled else { return }
            image = diagram
            failed = diagram == nil
        }
    }
}

/// Every render gets an isolated, nonpersistent WebView. Only the bundled
/// document may navigate, and its CSP denies remote subresources.
@MainActor final class DiagramRenderer: NSObject, WKNavigationDelegate {
    private let expected: URL
    private var loaded: CheckedContinuation<Void, Error>?
    private static let cache = NSCache<NSString, NSImage>()

    private init(expected: URL) { self.expected = expected }

    static func image(for source: String, document: URL? = nil) async -> NSImage? {
        guard ReplyDiagram.isSupported(source) else { return nil }
        if let cached = cache.object(forKey: source as NSString) { return cached }
        guard
            let file = document
                ?? Bundle.main.url(forResource: "diagram", withExtension: "html", subdirectory: "Diagrams")
        else { return nil }
        let renderer = DiagramRenderer(expected: file)
        let options = WKWebViewConfiguration()
        options.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 700, height: 480), configuration: options)
        view.navigationDelegate = renderer
        do {
            try await withCheckedThrowingContinuation { continuation in
                renderer.loaded = continuation
                view.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
            }
            try Task.checkCancellation()
            let value = try await view.callAsyncJavaScript(
                "return await renderDiagram(source);", arguments: ["source": source], in: nil, contentWorld: .page)
            guard let dimensions = value as? [String: NSNumber],
                let width = dimensions["width"]?.doubleValue, let height = dimensions["height"]?.doubleValue,
                width > 0, height > 0, width <= 2500, height <= 2500
            else { return nil }
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            view.frame = bounds
            let pdf = WKPDFConfiguration()
            pdf.rect = bounds
            pdf.allowTransparentBackground = true
            let data = try await view.pdf(configuration: pdf)
            guard let rep = NSPDFImageRep(data: data) else { return nil }
            let image = NSImage(size: rep.size)
            image.addRepresentation(rep)
            image.cacheMode = .never
            cache.totalCostLimit = 32 * 1024 * 1024
            cache.setObject(image, forKey: source as NSString, cost: data.count)
            return image
        } catch { return nil }
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let allowed = action.request.url?.standardizedFileURL == expected.standardizedFileURL
        decisionHandler(allowed ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish()
    }
    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        finish(error)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(StudyError("图解渲染已中断。"))
    }
    private func finish(_ error: Error? = nil) {
        let continuation = loaded
        loaded = nil
        if let error { continuation?.resume(throwing: error) } else { continuation?.resume() }
    }
}
