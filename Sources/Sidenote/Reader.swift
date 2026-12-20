import SwiftUI

struct Reader: View {
    @Environment(Workspace.self) var w
    @LocalState var page = ""
    @AppStorage("outlineWidth") private var outlineWidth = 200.0
    @AppStorage("discussionWidth") private var discussionWidth = 380.0
    @FocusState var editing: Bool
    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Tool("chevron.left", "返回书架  ⌘L") { w.home() }
                    Text(w.book.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        .truncationMode(.middle).frame(
                            maxWidth: max(130, g.size.width / 2 - 294), alignment: .leading)
                    Spacer()
                    Tool("questionmark.circle", "使用引导") { w.startTour() }
                    Tool("gearshape", "AI 连接设置") { w.sheet = .settings }
                    Tool(
                        w.focusedReading
                            ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        w.focusedReading ? "恢复分栏  ⇧⌘F" : "专注阅读  ⇧⌘F", w.focusedReading
                    ) { w.toggleReading() }
                    Tool("sidebar.right", "学习侧栏", w.right) {
                        w.focusedReading = false
                        w.right.toggle()
                    }
                }.padding(.leading, 82).padding(.trailing, 16).frame(height: 52)
                    .overlay {
                        HStack(spacing: 3) {
                            Tool("sidebar.left", "目录与缩略图", w.left) {
                                w.focusedReading = false
                                w.left.toggle()
                            }
                            Tool("chevron.up", "上一页") { w.go(w.position.page - 1, remember: false) }
                                .disabled(w.position.page <= 1)
                            TextField("", text: $page).textFieldStyle(.plain).multilineTextAlignment(.center)
                                .focused($editing).frame(width: 38, height: 24)
                                .background(Color.fog, in: RoundedRectangle(cornerRadius: 5))
                                .onSubmit {
                                    w.go(Int(page) ?? w.position.page)
                                    page = String(w.position.page)
                                    editing = false
                                }.accessibilityLabel("跳转页码")
                            Text("/  \(w.book.pages)").monospacedDigit().foregroundStyle(Color.muted)
                            Tool("chevron.down", "下一页") { w.go(w.position.page + 1, remember: false) }
                                .disabled(w.position.page >= w.book.pages)
                            Sep()
                            Tool("minus", "缩小") { w.scale = max(0.55, w.scale - 0.1) }
                            Button("\(Int((w.scale*100).rounded()))%") { w.scale = 1 }
                                .monospacedDigit().help("适合宽度")
                            Tool("plus", "放大") { w.scale = min(2.5, w.scale + 0.1) }
                            Tool("viewfinder", "框选公式或图表", w.area) {
                                w.area.toggle()
                                w.selection = nil
                            }.padding(.leading, 6)
                        }
                    }
                Rule()
                let available = g.size.width - 386
                let rightLimit = available - (w.left ? 180 : 0)
                let rightWidth = w.right ? min(discussionWidth, rightLimit) : 0
                let leftLimit = available - rightWidth
                let leftWidth = w.left ? min(outlineWidth, leftLimit) : 0
                HStack(spacing: 0) {
                    if w.left {
                        Outline().frame(width: leftWidth)
                        ResizeBar(width: $outlineWidth, range: 180...max(180, leftLimit), direction: 1)
                            .zIndex(1)
                    }
                    GeometryReader { geo in
                        PaperView().background(Color(hex: 0xf3f4f2))
                            .overlay(alignment: .bottomTrailing) {
                                PageStatus().padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(.regularMaterial, in: Capsule()).padding(10)
                            }
                            .overlay(alignment: .top) { banners.padding(.top, 14) }
                        if let rect = w.practiceRect, w.isDemo {
                            Color.clear.frame(width: rect.width, height: rect.height)
                                .spotlight(.passage).position(x: rect.midX, y: rect.midY)
                        }
                        if let source = w.selection {
                            HStack(spacing: 2) {
                                Button {
                                    w.start(source)
                                } label: {
                                    Label("提问", systemImage: "sparkles")
                                }.disabled(!w.aiReady).help(w.aiReady ? "向 AI 提问" : "在右上角设置 AI 后启用")
                                Button {
                                    w.makeNote(source.text, [source])
                                } label: {
                                    Label("记笔记", systemImage: "square.and.pencil")
                                }.spotlight(.excerpt)
                                if !w.book.discussions.isEmpty {
                                    Button {
                                        w.linkDraft = source
                                        w.sheet = .link
                                    } label: {
                                        Label("加入讨论", systemImage: "plus.bubble")
                                    }
                                }
                                Tool("xmark", "取消") { w.selection = nil }
                            }.padding(5).background(.white, in: RoundedRectangle(cornerRadius: 12)).shadow(
                                color: .ink.opacity(0.18), radius: 12, y: 4
                            )
                            .position(
                                x: max(160, min(w.selectionPoint.x, geo.size.width - 160)),
                                y: max(28, min(w.selectionPoint.y, geo.size.height - 28)))
                        }
                    }
                    if w.right {
                        ResizeBar(
                            width: $discussionWidth, range: 340...max(340, available - leftWidth), direction: -1
                        )
                        .zIndex(1)
                        Sidebar().frame(width: rightWidth)
                    }
                }
            }
        }.onAppear { page = String(w.position.page) }
            .onChange(of: w.position.page) { _, p in page = String(p) }
            .onChange(of: w.searchFocus) { editing = false }
            .onChange(of: editing) { _, active in if !active { page = String(w.position.page) } }
    }
    @ViewBuilder var banners: some View {
        if w.reminder {
            HStack {
                Text(w.book.unfinished.isEmpty ? "\(w.book.due.count) 道题待温故" : "上次还剩 \(w.book.unfinished.count) 题")
                    .padding(.leading, 9)
                Button(w.book.unfinished.isEmpty ? "开始温故" : "继续温故") {
                    w.beginReview(w.book.unfinished.isEmpty ? w.book.due : w.book.unfinished)
                }.buttonStyle(ActionStyle(primary: true))
                Button("继续阅读") { w.reminder = false }
            }.padding(6).background(.white, in: RoundedRectangle(cornerRadius: 12)).shadow(
                color: .ink.opacity(0.14), radius: 10, y: 3)
        } else if w.area {
            Button("拖动框选图表或公式  ·  取消") { w.area = false }.buttonStyle(ActionStyle(primary: true))
        } else if let back = w.back {
            Button {
                w.restore(back)
            } label: {
                Label("返回第 \(back.page) 页", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(ActionStyle(primary: true)).shadow(color: .ink.opacity(0.12), radius: 8)
        }
    }
}
private struct ResizeBar: View {
    @Binding var width: Double
    let range: ClosedRange<CGFloat>
    let direction: CGFloat
    @LocalState private var start: CGFloat?
    @LocalState private var hovering = false

    var body: some View {
        Rectangle().fill(hovering || start != nil ? Color.pine.opacity(0.5) : Color.line)
            .frame(width: 1)
            .overlay {
                Capsule().fill(hovering ? Color.pine : Color.faint.opacity(0.6)).frame(width: 4, height: 35)
            }
            .padding(.horizontal, 7)
            .help("拖动调整宽度")
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let initial = start ?? min(range.upperBound, width)
                        start = initial
                        width = min(
                            range.upperBound, max(range.lowerBound, initial + drag.translation.width * direction))
                    }
                    .onEnded { _ in start = nil }
            )
            .accessibilityLabel(direction == 1 ? "调整目录宽度" : "调整学习侧栏宽度")
    }
}
struct Outline: View {
    @Environment(Workspace.self) var w
    @LocalState var thumbs = false
    @LocalState var folded = Set<UUID>()
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("目录") { thumbs = false }.buttonStyle(ActionStyle(selected: !thumbs)).disabled(
                    w.book.chapters.isEmpty)
                Button("缩略图") { thumbs = true }.buttonStyle(ActionStyle(selected: thumbs))
                Spacer()
                Tool("xmark", "收起") { w.left = false }
            }.padding(14)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if thumbs || w.book.chapters.isEmpty {
                            ForEach(1...max(1, w.book.pages), id: \.self) { p in
                                Button {
                                    w.go(p)
                                } label: {
                                    VStack {
                                        Thumbnail(url: w.library.file(w.book.id), number: p)
                                            .frame(width: 104, height: 142).padding(4)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 5).stroke(
                                                    p == w.position.page ? Color.pine : .line, lineWidth: 2))
                                        Text("\(p)").foregroundStyle(Color.muted)
                                    }.padding(.vertical, 6)
                                }.buttonStyle(.plain).id(p)
                            }
                        } else {
                            ForEach(Array(w.book.chapters.enumerated()), id: \.element.id) { i, c in
                                if c.depth == 0
                                    || !folded.contains(
                                        w.book.chapters[...i].last(where: { $0.depth == 0 })?.id ?? c.id)
                                {
                                    chapter(c, i)
                                }
                            }
                        }
                    }.padding(.horizontal, 12)
                }.onAppear { proxy.scrollTo(w.position.page, anchor: .center) }
                    .onChange(of: thumbs) { _, _ in proxy.scrollTo(w.position.page, anchor: .center) }
            }
            Spacer(minLength: 8)
            VStack(spacing: 9) {
                HStack {
                    Text("阅读进度")
                    Spacer()
                    Text("\(Int(Double(w.position.page)/Double(max(1,w.book.pages))*100))%")
                }.foregroundStyle(Color.muted).font(.system(size: 12))
                ProgressView(value: Double(w.position.page), total: Double(max(1, w.book.pages))).controlSize(
                    .small)
            }.padding(20)
        }.background(Color(hex: 0xfafbf9))
    }
    func chapter(_ c: Chapter, _ i: Int) -> some View {
        let group = i + 1 < w.book.chapters.count && w.book.chapters[i + 1].depth > c.depth
        let selected = w.book.chapters.last(where: { $0.page <= w.position.page })?.id == c.id
        return HStack(spacing: 2) {
            if group && c.depth == 0 {
                Button {
                    if folded.contains(c.id) { folded.remove(c.id) } else { folded.insert(c.id) }
                } label: {
                    Image(systemName: folded.contains(c.id) ? "chevron.right" : "chevron.down").font(
                        .system(size: 10, weight: .bold)
                    ).frame(width: 20)
                }.buttonStyle(.plain)
            }
            Button {
                w.go(c.page)
            } label: {
                HStack {
                    Text(c.title).lineLimit(2).fontWeight(group || selected ? .semibold : .regular)
                    Spacer()
                    Text("\(c.page)").font(.system(size: 11)).foregroundStyle(Color.faint)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.foregroundStyle(selected ? Color.pine : (group ? .ink : .muted))
            .padding(.leading, c.depth > 0 ? 28 : 6).padding(.trailing, 11).padding(.vertical, 9)
            .background(selected ? Color.minty : .clear, in: RoundedRectangle(cornerRadius: 8)).padding(
                .top, group ? 7 : 0)
    }
}
struct Sidebar: View {
    @Environment(Workspace.self) var w
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Panel.allCases, id: \.self) { p in
                    Button {
                        w.show(p)
                    } label: {
                        HStack(spacing: 6) {
                            Text(p.rawValue)
                            if p == .review && !w.book.due.isEmpty {
                                Circle().fill(Color.amber).frame(width: 6, height: 6)
                            }
                        }.font(.system(size: 14, weight: w.panel == p ? .semibold : .regular))
                            .foregroundStyle(w.panel == p ? Color.pine : .muted)
                            .frame(maxWidth: .infinity).frame(height: 46).contentShape(Rectangle())
                            .overlay(alignment: .bottom) {
                                if p == w.panel { Color.pine.frame(width: 30, height: 2) }
                            }
                    }.buttonStyle(.plain).spotlight(p == .review ? .review : nil)
                }
            }.padding(.horizontal, 10)
            Rule()
            if w.origin != nil && w.panel != .review {
                Button("返回温故  →") { w.show(.review) }.buttonStyle(ActionStyle(selected: true)).padding(.top, 8)
            }
            switch w.panel {
            case .chat: Chat()
            case .notes: Notes()
            case .review: Review()
            case .search: Search()
            }
        }.frame(maxHeight: .infinity, alignment: .top)
    }
}
