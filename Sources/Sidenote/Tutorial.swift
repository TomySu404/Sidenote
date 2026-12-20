import PDFKit
import SwiftUI

enum TourStep: Int, CaseIterable {
    case book, passage, excerpt, save, review, practice, reveal, finish

    var title: String {
        switch self {
        case .book: "打开第一本书"
        case .passage: "选中一句原文"
        case .excerpt: "把这句话记下来"
        case .save: "给笔记留个出处"
        case .review: "试试温故"
        case .practice: "练习一道回想题"
        case .reveal: "先想一想，再核对"
        case .finish: "核对答案，按需回读"
        }
    }
    var detail: String {
        switch self {
        case .book: "点「继续阅读」打开示例书。练习不会影响你的学习记录。"
        case .passage: "阅读时拖动鼠标就能选中文字。现在点一下高亮的句子，试试摘录。"
        case .excerpt: "点「记笔记」摘录原文。连接 AI 后，也可以直接在这里提问。"
        case .save: "摘录会保留页码。点「保存笔记」，以后就能从笔记跳回原文。"
        case .review: "笔记可以按章节或主题查找。现在点「温故」，看看如何检验自己的理解。"
        case .practice: "从笔记中加入的题目默认明天到期。点「提前练习」，现在就试一道示例题。"
        case .reveal: "试着用自己的话解释远山为什么偏蓝。想好后，点「展开参考答案」。"
        case .finish: "答完可以按记忆程度自评，忘了就点页码回读。以后点问号，随时能重看引导。"
        }
    }
    var action: String {
        switch self {
        case .book: "继续阅读"
        case .passage: "选中示例原文"
        case .excerpt: "记笔记"
        case .save: "保存笔记"
        case .review: "温故"
        case .practice: "提前练习"
        case .reveal: "展开参考答案"
        case .finish: "完成引导"
        }
    }
}

// A separate, in-memory workspace lets us reuse the actual reader and its controls.
// Replaying never changes the open PDF, drafts, review schedule or model settings.
@Observable @MainActor final class Walkthrough {
    let demo = Workspace(isDemo: true)
    let document: PDFDocument
    let sample: Book
    let quote: Source
    private(set) var step = TourStep.book

    init?(url: URL?) {
        guard let url, let pdf = PDFDocument(url: url), pdf.pageCount >= 8 else { return nil }
        document = pdf
        sample = Book.example(pdf)
        guard let source = sample.discussions.first?.sources.first, !source.rects.isEmpty else { return nil }
        quote = source
        demo.books = [sample]
        demo.book = sample
        demo.active = sample.discussions.first?.id
        demo.position = sample.position
        demo.jump = Jump(position: sample.position, target: quote)
    }
    func move(_ delta: Int) {
        guard delta == 1 || delta == -1, let next = TourStep(rawValue: step.rawValue + delta) else { return }
        demo.book = sample
        demo.pdf = next == .book ? nil : document
        demo.panel = .chat
        demo.session = []
        demo.origin = nil
        demo.revealed = false
        demo.selection = nil
        demo.sheet = nil
        switch next {
        case .book, .passage: break
        case .excerpt:
            demo.selection = quote
        case .save:
            demo.makeNote(quote.text, [quote])
        case .review:
            demo.book.notes.insert(demo.noteDraft, at: 0)
            demo.show(.notes)
        case .practice:
            demo.show(.review)
        case .reveal, .finish:
            demo.beginReview(sample.cards)
            demo.revealed = next == .finish
        }
        step = next
    }
}

extension Workspace {
    func startTour() {
        guard tour == nil, sheet == nil, welcomed else { return }
        guard let session = Walkthrough(url: Bundle.main.url(forResource: "山野观察笔记", withExtension: "pdf")) else {
            notify("示例书暂时无法打开，仍可正常阅读。")
            return
        }
        tour = session
    }

    func endTour() {
        tour = nil
        if ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] == nil {
            UserDefaults.standard.set(true, forKey: "finishedWalkthrough")
        }
    }
}

private struct TourAnchors: PreferenceKey {
    static let defaultValue: [TourStep: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TourStep: Anchor<CGRect>], nextValue: () -> [TourStep: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
extension View {
    func spotlight(_ step: TourStep?) -> some View {
        anchorPreference(key: TourAnchors.self, value: .bounds) { anchor in
            if let step { return [step: anchor] }
            return [:]
        }
    }
}

struct TutorialScreen: View {
    let tour: Walkthrough
    var dismiss: () -> Void
    var body: some View {
        ZStack {
            Color.white
            if tour.step == .book {
                Shelf()
            } else {
                Reader()
                if tour.step == .save {
                    Color.ink.opacity(0.17)
                    NoteEditor().padding(28).background(.white, in: RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .ink.opacity(0.18), radius: 28, y: 10)
                }
            }
        }
        .environment(tour.demo)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .overlayPreferenceValue(TourAnchors.self) { targets in
            GeometryReader { proxy in
                let target = targets[tour.step].map { proxy[$0] }
                TourOverlay(
                    step: tour.step, bounds: proxy.size, target: target, previous: { tour.move(-1) },
                    next: {
                        if tour.step == .finish { dismiss() } else { tour.move(1) }
                    }, dismiss: dismiss)
            }
        }
    }
}

struct TourCutout: Shape {
    var rect: CGRect
    func path(in bounds: CGRect) -> Path {
        var path = Path()
        path.addRect(bounds)
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: 12, height: 12))
        return path
    }
}

struct HintLayout {
    let target: CGRect
    let card: CGRect
    let side: Edge
    init(bounds: CGSize, rect: CGRect) {
        let size = CGSize(width: 304, height: 174)
        let gap: CGFloat = 23
        let margin: CGFloat = 18
        target = rect.insetBy(dx: -7, dy: -6)
        let x: CGFloat
        let y: CGFloat
        if target.minX >= size.width + gap + margin {
            x = target.minX - gap - size.width
            y = target.midY - size.height / 2
            side = .trailing
        } else if bounds.width - target.maxX >= size.width + gap + margin {
            x = target.maxX + gap
            y = target.midY - size.height / 2
            side = .leading
        } else if target.maxY + gap + size.height + margin <= bounds.height {
            x = target.midX - size.width / 2
            y = target.maxY + gap
            side = .top
        } else {
            x = target.midX - size.width / 2
            y = target.minY - gap - size.height
            side = .bottom
        }
        card = CGRect(
            x: max(margin, min(bounds.width - size.width - margin, x)),
            y: max(margin, min(bounds.height - size.height - margin, y)), width: size.width, height: size.height)
    }
    var pointer: CGPoint {
        switch side {
        case .leading, .trailing:
            return CGPoint(
                x: side == .leading ? card.minX : card.maxX,
                y: max(card.minY + 24, min(card.maxY - 24, target.midY)))
        case .top, .bottom:
            return CGPoint(
                x: max(card.minX + 24, min(card.maxX - 24, target.midX)), y: side == .top ? card.minY : card.maxY)
        }
    }
}

private struct TourOverlay: View {
    let step: TourStep
    let bounds: CGSize
    let target: CGRect?
    let previous: () -> Void
    let next: () -> Void
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @LocalState private var pulse = false

    var body: some View {
        let fallback = CGRect(x: bounds.width / 2 - 1, y: bounds.height / 2 - 1, width: 2, height: 2)
        let layout = HintLayout(bounds: bounds, rect: target ?? fallback)
        let r = layout.target
        ZStack(alignment: .topLeading) {
            TourCutout(rect: r).fill(Color(hex: 0x102920).opacity(0.56), style: FillStyle(eoFill: true))
                .contentShape(Rectangle()).onTapGesture {}
            if target != nil {
                Button(action: next) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 2))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12).inset(by: pulse ? -8 : -2)
                                .stroke(Color(hex: 0x8ff4cc).opacity(pulse ? 0 : 0.92), lineWidth: 3)
                        )
                        .shadow(color: Color(hex: 0x88eac6).opacity(0.7), radius: 7)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(step.action)
                    .frame(width: r.width, height: r.height)
                    .position(x: r.midX, y: r.midY)
            }
            Rectangle().fill(.white).frame(width: 16, height: 16).rotationEffect(.degrees(45)).position(
                layout.pointer)
            hint.frame(width: layout.card.width, height: layout.card.height)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 17))
                .position(x: layout.card.midX, y: layout.card.midY)
                .id(step).transition(.opacity)
        }.frame(width: bounds.width, height: bounds.height)
            .onAppear {
                if !reduceMotion {
                    withAnimation(.easeOut(duration: 1.55).repeatForever(autoreverses: false)) { pulse = true }
                }
            }
            .onExitCommand(perform: dismiss)
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Text("使用引导").fontWeight(.semibold).foregroundStyle(Color.pine)
                Text("\(step.rawValue+1) / \(TourStep.allCases.count)").monospacedDigit().foregroundStyle(
                    Color.muted)
                Spacer()
                if step != .finish {
                    Button("跳过", action: dismiss).keyboardShortcut(.cancelAction)
                } else {
                    Tool("xmark", "关闭引导", action: dismiss).keyboardShortcut(.cancelAction)
                }
            }.font(.system(size: 12))
            Text(step.title).font(.system(size: 19, weight: .semibold)).padding(.top, 6)
            Text(step.detail).font(.system(size: 14)).lineSpacing(4).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 7)
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                Spacer()
                if step != .book { Button("上一步", action: previous) }
                Button(step == .finish ? "完成引导" : "下一步", action: next).buttonStyle(ActionStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(.horizontal, 20).padding(.vertical, 16)
    }
}
