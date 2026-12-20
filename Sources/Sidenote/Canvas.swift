import PDFKit
import SwiftUI

struct PaperView: NSViewRepresentable {
    @Environment(Workspace.self) var w
    func makeNSView(context: Context) -> BookScroll { BookScroll(w) }
    func updateNSView(_ scroll: BookScroll, context: Context) {
        scroll.update(w.scale, w.jump, w.book.marks, w.selection, w.area)
    }
}
final class BookScroll: NSScrollView {
    let paper: PaperCanvas
    var previous: CGFloat = 0
    var zoom: CGFloat = 1
    var last: UUID?
    var arranging = false
    private var pendingPosition: Position?
    init(_ w: Workspace) {
        paper = PaperCanvas(w)
        super.init(frame: .zero)
        hasVerticalScroller = true
        hasHorizontalScroller = true
        scrollerStyle = .overlay
        drawsBackground = false
        documentView = paper
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: contentView)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        if abs(previous - contentSize.width) > 1 && contentSize.width > 100 { arrange() }
    }
    func arrange() {
        guard !arranging, contentSize.width > 100 else { return }
        arranging = true
        previous = contentSize.width
        let pos = pendingPosition ?? paper.w.position
        paper.layoutPages(previous, zoom)
        if last != paper.w.jump.id || paper.w.isDemo {
            navigate(paper.w.jump)
        } else {
            navigate(Jump(position: pos))
        }
        arranging = false
    }
    func update(_ value: CGFloat, _ jump: Jump, _ marks: [Source], _ selection: Source?, _ area: Bool) {
        if paper.marks != marks || paper.selected != selection {
            paper.marks = marks
            paper.selected = selection
            paper.needsDisplay = true
        }
        if paper.boxMode != area {
            paper.boxMode = area
            window?.invalidateCursorRects(for: paper)
        }
        if value != zoom || paper.frames.isEmpty {
            zoom = value
            arrange()
        } else if last != jump.id {
            navigate(jump)
        }
    }
    func navigate(_ jump: Jump) {
        let i = jump.position.page - 1
        guard paper.frames.indices.contains(i) else { return }
        pendingPosition = nil
        let before = arranging
        arranging = true
        if jump.id == paper.w.jump.id {
            last = jump.id
            paper.focus = jump.target
        }
        let f = paper.frames[i]
        var y = f.minY - 22 + jump.position.fraction * f.height
        var x = (paper.frame.width - contentSize.width) / 2
        if let rect = jump.target?.rects.first {
            let hit = paper.display(rect, i)
            y = max(f.minY - 22, hit.midY - contentSize.height * (paper.w.isDemo ? 0.68 : 0.38))
            x = hit.midX - contentSize.width / 2
        }
        let point = NSPoint(
            x: max(0, min(x, paper.frame.width - contentSize.width)),
            y: max(0, min(y, paper.frame.height - contentSize.height)))
        contentView.scroll(to: point)
        reflectScrolledClipView(contentView)
        if paper.w.isDemo, let rect = jump.target?.rects.first {
            let local = paper.display(rect, i).offsetBy(dx: -contentView.bounds.minX, dy: -contentView.bounds.minY)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.paper.w.practiceRect = local
                self.paper.w.selectionPoint = CGPoint(x: local.midX, y: local.maxY + 29)
            }
        }
        paper.needsDisplay = true
        arranging = before
    }
    @objc func moved() {
        guard !arranging, !paper.frames.isEmpty else { return }
        let y = contentView.bounds.minY
        let i = paper.frames.lastIndex { $0.minY <= y + min(140, contentSize.height * 0.22) } ?? 0
        let f = paper.frames[i]
        let next = Position(page: i + 1, fraction: max(0, (y + 22 - f.minY) / f.height))
        let scheduled = pendingPosition != nil
        pendingPosition = next
        guard !scheduled else { return }
        let id = paper.w.jump.id
        DispatchQueue.main.async { [weak self] in
            guard let self, self.paper.w.jump.id == id, self.paper.w.pdf === self.paper.doc,
                let latest = self.pendingPosition
            else { return }
            self.pendingPosition = nil
            if self.paper.w.selection != nil { self.paper.w.selection = nil }
            self.paper.w.scrolled(latest)
        }
    }
    override func magnify(with event: NSEvent) {
        paper.w.scale = min(2.5, max(0.55, paper.w.scale * (1 + event.magnification)))
    }
}
final class PaperCanvas: NSView {
    let w: Workspace
    let doc: PDFDocument
    private let cache = NSCache<NSString, NSImage>()
    var frames: [CGRect] = []
    var sizes: [CGSize] = []
    var marks: [Source] = []
    var selected: Source?
    var focus: Source?
    var boxMode = false
    private var pressed: (Int, CGPoint)?
    private var pins: [(CGRect, Source)] = []
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    init(_ w: Workspace) {
        self.w = w
        doc = w.pdf!
        super.init(frame: .zero)
        cache.totalCostLimit = 96 * 1024 * 1024
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i) {
                let r = page.bounds(for: .cropBox).applying(page.transform(for: .cropBox))
                sizes.append(r.isFinite ? r.size : CGSize(width: 600, height: 800))
            } else {
                sizes.append(CGSize(width: 600, height: 800))
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: boxMode ? .crosshair : .iBeam) }
    func layoutPages(_ width: CGFloat, _ zoom: CGFloat) {
        let target = max(100, width - 84) * zoom
        let total = max(target + 84, width)
        var y: CGFloat = 22
        frames = sizes.map { size in
            let height = target * size.height / size.width
            defer { y += height + 22 }
            return CGRect(x: (total - target) / 2, y: y, width: target, height: height)
        }
        setFrameSize(CGSize(width: total, height: y))
        needsDisplay = true
    }
    func transform(_ i: Int) -> CGAffineTransform {
        let f = frames[i]
        let scale = f.width / sizes[i].width
        let t = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: f.minX, ty: f.maxY)
        return (doc.page(at: i)?.transform(for: .cropBox) ?? .identity).concatenating(t)
    }
    func display(_ rect: CGRect, _ i: Int) -> CGRect { rect.applying(transform(i)) }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        pins.removeAll()
        for (i, f) in frames.enumerated() where f.insetBy(dx: -42, dy: -10).intersects(visibleRect) {
            guard let page = doc.page(at: i) else { continue }
            if f.insetBy(dx: -8, dy: -8).intersects(dirtyRect) {
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -2), blur: 7,
                    color: NSColor.black.withAlphaComponent(0.10).cgColor)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fill(f)
                ctx.restoreGState()
                let pixels = min(
                    3400, max(1400, Int(ceil(f.width * (window?.backingScaleFactor ?? 2) / 400)) * 400))
                let key = "\(i)-\(pixels)" as NSString
                let bitmap: NSImage
                if let cached = cache.object(forKey: key) {
                    bitmap = cached
                } else {
                    let width = CGFloat(pixels)
                    let height = min(4800, width * f.height / f.width)
                    bitmap = page.thumbnail(of: NSSize(width: width, height: height), for: .cropBox)
                    cache.setObject(bitmap, forKey: key, cost: Int(width * height * 4))
                }
                bitmap.draw(
                    in: f, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.high.rawValue])
            }
            func shade(_ s: Source, _ color: NSColor) {
                ctx.saveGState()
                ctx.setBlendMode(.multiply)
                for rect in s.rects {
                    let r = display(rect, i).insetBy(dx: -1, dy: -1)
                    ctx.setFillColor(color.withAlphaComponent(s.area ? 0.15 : 0.48).cgColor)
                    ctx.fill(r)
                    if s.area {
                        ctx.setStrokeColor(color.cgColor)
                        ctx.setLineWidth(1.6)
                        ctx.stroke(r)
                    }
                }
                ctx.restoreGState()
            }
            for s in marks where s.page == i + 1 {
                shade(s, NSColor(Color(hex: 0xffdf80)))
                let center = s.rects.first.map { display($0, i).midY } ?? f.minY + 26
                var r = CGRect(x: f.maxX + 6, y: center - 12, width: 25, height: 25)
                while pins.contains(where: { $0.0.intersects(r) }) { r.origin.y += 26 }
                pins.append((r, s))
                NSColor(Color.pine).setFill()
                NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9).fill()
                if let img = NSImage(systemSymbolName: "bubble.left.fill", accessibilityDescription: "讨论") {
                    let tile = NSImage(size: img.size, flipped: false) { rect in
                        img.draw(in: rect)
                        NSColor.white.setFill()
                        rect.fill(using: .sourceIn)
                        return true
                    }
                    tile.draw(
                        in: r.insetBy(dx: 6, dy: 6), from: .zero, operation: .sourceOver, fraction: 1,
                        respectFlipped: true, hints: nil)
                }
            }
            if let s = focus, s.page == i + 1 { shade(s, NSColor(Color(hex: 0xffce60))) }
            if let s = selected, s.page == i + 1 { shade(s, NSColor(Color(hex: 0x65c4b0))) }
        }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        focus = nil
        w.selection = nil
        selected = nil
        pressed = nil
        needsDisplay = true
        if let s = pins.first(where: { $0.0.contains(p) })?.1 {
            w.focusedMark = s
            w.list = true
            w.show(.chat)
            return
        }
        guard let i = frames.firstIndex(where: { $0.contains(p) }), let page = doc.page(at: i) else { return }
        let q = p.applying(transform(i).inverted())
        pressed = (i, q)
        if event.clickCount >= 2 && !boxMode {
            let sel = event.clickCount == 2 ? page.selectionForWord(at: q) : page.selectionForLine(at: q)
            select(sel, page, i)
        }
    }
    func select(_ sel: PDFSelection?, _ page: PDFPage, _ i: Int) {
        guard let sel, let text = sel.string?.clean, !text.isEmpty else {
            selected = nil
            return
        }
        let rects = sel.selectionsByLine().map { $0.bounds(for: page) }.filter { $0.isFinite }
        selected = Source(page: i + 1, text: text, rects: rects)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let (i, a) = pressed, let page = doc.page(at: i) else { return }
        let b = convert(event.locationInWindow, from: nil).applying(transform(i).inverted())
        if boxMode {
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
                .intersection(page.bounds(for: .cropBox))
            if r.isFinite {
                selected = Source(
                    page: i + 1, text: page.selection(for: r)?.string?.clean ?? "", rects: [r], area: true)
            }
        } else {
            select(page.selection(from: a, to: b), page, i)
        }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let (i, p) = pressed else { return }
        if let selected, let rect = selected.rects.last {
            let r = display(rect, i)
            w.selectionPoint = CGPoint(x: r.midX - visibleRect.minX, y: r.maxY - visibleRect.minY + 29)
            w.selection = selected
            if boxMode { w.area = false }
        } else if let s = marks.first(where: { $0.page == i + 1 && $0.rects.contains { $0.contains(p) } }) {
            w.focusedMark = s
            w.list = true
            w.show(.chat)
        }
    }
    @objc func copy(_ sender: Any?) {
        if let selected {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(selected.text, forType: .string)
        }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            w.selection = nil
            w.area = false
        case 123: w.go(w.position.page - 1, remember: false)
        case 124: w.go(w.position.page + 1, remember: false)
        default: super.keyDown(with: event)
        }
    }
}

extension PDFPage {
    func renderPage(in ctx: CGContext) {
        guard let ref = pageRef else {
            draw(with: .cropBox, to: ctx)
            return
        }
        ctx.saveGState()
        ctx.concatenate(transform(for: .cropBox))
        ctx.drawPDFPage(ref)
        ctx.restoreGState()
    }
}
