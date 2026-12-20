import SwiftUI

struct Review: View {
    @Environment(Workspace.self) var w
    @LocalState var creating = false
    @LocalState var removal: RecordRemoval?
    @LocalState var creationError: String?
    @LocalState var creation: Task<Void, Never>?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let card = w.reread {
                    Text("回到原文，再读一遍").font(.title3.bold())
                    Text("已安排明天再次回想。").foregroundStyle(Color.muted)
                    Text(card.question.readingDraft).tile()
                    references(card)
                    Button(w.session.isEmpty ? "完成并返回阅读" : "继续下一题") {
                        w.reread = nil
                        if w.session.isEmpty { w.completeRound() }
                    }.buttonStyle(ActionStyle(primary: true))
                } else if let card = w.current {
                    HStack {
                        Text("剩余 \(w.session.count) 题").foregroundStyle(Color.muted)
                        Spacer()
                        Button("稍后继续") { w.finishReview() }
                    }
                    Text(w.planner.reason(card)).font(.caption).foregroundStyle(Color.pine)
                    Text(card.question.readingDraft).font(.system(size: 20, weight: .semibold)).lineSpacing(6)
                        .padding(
                            .vertical, 15)
                    if w.revealed {
                        if let source = card.checkSource { EvidenceWarning(source: source) }
                        Text("参考答案").foregroundStyle(Color.pine).fontWeight(.semibold)
                        Text(AttributedString(card.answer.formattedReading)).font(.system(size: 15)).lineSpacing(5)
                            .textSelection(.enabled).spotlight(
                                .finish)
                        references(card)
                        Rule()
                        Text("这次回想得怎么样？").foregroundStyle(Color.muted)
                        ForEach(["想起来了", "有点模糊", "需要重读"], id: \.self) { value in
                            Button {
                                w.rate(value)
                            } label: {
                                HStack {
                                    Text(value)
                                    Spacer()
                                    let days = w.planner.interval(for: card, grade: value)
                                    Text(days == 1 ? "明天" : "\(days) 天后").font(.caption)
                                }
                            }.buttonStyle(ActionStyle(primary: value == "想起来了", bordered: value != "想起来了"))
                        }
                    } else {
                        Text("先试着用自己的话回答，再展开核对。").foregroundStyle(Color.muted)
                        Button("展开参考答案") { w.revealed = true }.buttonStyle(ActionStyle(primary: true)).spotlight(
                            .reveal)
                    }
                } else if let count = w.roundSummary {
                    Label("本轮完成 · \(count) 题", systemImage: "checkmark.circle.fill")
                        .font(.title3.weight(.semibold)).foregroundStyle(Color.pine)
                    if let next = w.book.cards.map(\.due).min(), w.book.due.isEmpty {
                        Text("下次温故 · \(next.formatted(.dateTime.month().day()))").foregroundStyle(Color.muted)
                    } else if !w.book.due.isEmpty {
                        Text("还有 \(w.book.due.count) 道到期题").foregroundStyle(Color.muted)
                    }
                    Button("返回温故") { w.roundSummary = nil }.buttonStyle(ActionStyle(primary: true))
                } else {
                    overview
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(w.current?.id)
        .onDisappear { creation?.cancel() }
        .confirmRemoval($removal, workspace: w)
    }
    func references(_ c: Card) -> some View {
        VStack(alignment: .leading) {
            SourceLinks(sources: c.sources)
            HStack {
                if let id = c.note, let n = w.book.notes.first(where: { $0.id == id }) {
                    Button("查看笔记") {
                        w.noteDraft = n
                        w.sheet = .note
                    }
                }
                if let id = c.discussion { Button("打开讨论") { w.openThread(id) } }
            }
        }
    }
    var overview: some View {
        let due = w.book.due
        let paused = w.book.unfinished
        let queue = paused.isEmpty ? w.planner.round(due.isEmpty ? w.book.cards : due) : paused
        let page = w.position.page
        let text = w.pages.indices.contains(page - 1) ? w.pages[page - 1] : ""
        let candidate = w.planner.candidate(in: w.book, page: page, pageText: text, ocrPages: w.ocrPages)
        let pending = w.book.discussions.filter(\.unresolved)
        return VStack(alignment: .leading, spacing: 17) {
            VStack(alignment: .leading, spacing: 11) {
                Text(
                    !paused.isEmpty
                        ? "上次还剩 \(paused.count) 题" : due.isEmpty ? "今天没有到期题目" : "今天有 \(due.count) 道题待温故"
                ).font(
                    .system(size: 17, weight: .semibold))
                HStack {
                    if !w.book.cards.isEmpty {
                        Button(!paused.isEmpty ? "继续温故" : due.isEmpty ? "提前练习" : "开始温故 · \(queue.count) 题") {
                            w.beginReview(queue)
                        }
                        .buttonStyle(ActionStyle(primary: true)).spotlight(.practice)
                    }
                    Button {
                        w.cardDraft = Card(question: "", answer: "", sources: [Source(page: w.position.page)])
                        w.sheet = .card
                    } label: {
                        Label("手动建题", systemImage: "plus")
                    }
                }
            }.padding(.vertical, 4)
            Rule()
            if let candidate {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Button(creating ? "正在出题…" : "智能出题") { create(candidate) }
                            .buttonStyle(ActionStyle(bordered: true))
                            .disabled(!w.aiReady || creating)
                        Spacer(minLength: 2)
                        ModelMenu().disabled(creating)
                    }
                    Text(candidate.reason).font(.caption).foregroundStyle(Color.muted)
                    if let creationError { Text(creationError).font(.caption).foregroundStyle(Color.amber) }
                }
            }
            if !pending.isEmpty {
                Text("待理解 · \(pending.count)").fontWeight(.semibold)
                ForEach(pending) { d in
                    Button {
                        w.openThread(d.id)
                    } label: {
                        Label(d.title, systemImage: "flag")
                    }
                }
            }
            Text("全部题目 · \(w.book.cards.count)").fontWeight(.semibold)
            ForEach(w.book.cards.sorted { $0.due < $1.due }) { c in
                HStack {
                    Button {
                        w.cardDraft = c
                        w.sheet = .card
                    } label: {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(c.question.readingDraft).font(.system(size: 14, weight: .medium)).lineSpacing(4)
                            HStack {
                                Text("第 \(c.sources.first?.page ?? 1) 页")
                                Text(c.history.last?.value ?? "尚未温故")
                                Spacer()
                                Text(c.due <= Date() ? "已到期" : c.due.formatted(.dateTime.month().day()))
                                    .foregroundStyle(Color.pine)
                            }.font(.system(size: 12)).foregroundStyle(Color.muted)
                        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    RecordMenu(title: "管理温故题", actionTitle: "删除温故题…") {
                        removal = .card(c.id, c.question)
                    }
                }.recordRow()
            }
        }
    }
    func create(_ candidate: ReviewHarness.Candidate) {
        guard !creating, let config = w.config else { return }
        let bookID = w.book.id
        let cards = w.book.cards
        let name = w.selectedModel?.title ?? config.model
        creating = true
        creationError = nil
        creation = Task {
            defer { creating = false }
            do {
                var card = try await ReviewHarness.generate(from: candidate.card, with: config, avoiding: cards)
                guard w.book.id == bookID, w.pdf != nil else { return }
                guard w.sheet == nil else {
                    creationError = "请关闭编辑窗口后重试"
                    return
                }
                card.generatedBy = name
                w.receiveGenerated(card)
            } catch {
                if !Task.isCancelled { creationError = error.localizedDescription }
            }
        }
    }
}
struct CardEditor: View {
    @Environment(Workspace.self) var w
    @LocalState var running = false
    @LocalState var error = ""
    @LocalState var removal: RecordRemoval?
    @LocalState var generation: Task<Void, Never>?
    var existing: Bool { w.book.cards.contains { $0.id == w.cardDraft.id } }
    var body: some View {
        @Bindable var w = w
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(existing ? "编辑温故题" : "加入温故").font(.title2.bold())
                Spacer()
                ModelMenu().disabled(running)
                Button("取消") { w.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            SourceLinks(sources: w.cardDraft.sources)
            if !w.cardDraft.history.isEmpty {
                DisclosureGroup("温故记录 · \(w.cardDraft.history.count) 次") {
                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(Array(w.cardDraft.history.reversed().enumerated()), id: \.offset) { _, item in
                                HStack {
                                    Text(item.at.formatted(.dateTime.year().month().day()))
                                    Text(item.value)
                                    Spacer()
                                    if let days = item.interval { Text("间隔 \(days) 天") }
                                }
                            }
                        }
                    }.frame(maxHeight: 88)
                }.font(.caption).foregroundStyle(Color.muted)
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("回想题").fontWeight(.semibold)
                        Spacer()
                        if !existing {
                            Button(running ? "正在出题…" : w.cardDraft.checkSource == nil ? "AI 出题并加入" : "AI 出题") {
                                generate()
                            }
                            .disabled(!w.aiReady || running || w.cardDraft.answer.clean.isEmpty)
                        }
                    }
                    TextField("要回想什么？", text: $w.cardDraft.question, axis: .vertical).lineLimit(2...4).field()
                        .disabled(
                            running)
                    Text(w.cardDraft.checkSource == nil ? "参考答案" : "参考答案 · 请核对").fontWeight(.semibold)
                    TextEditor(text: $w.cardDraft.answer).font(.system(size: 15)).lineSpacing(5)
                        .scrollContentBackground(
                            .hidden
                        ).padding(10)
                        .frame(height: 156).background(Color.fog, in: RoundedRectangle(cornerRadius: 10)).disabled(
                            running)
                }.frame(width: 430)
                if let source = w.cardDraft.checkSource {
                    VStack(alignment: .leading) {
                        Text("第 \(source.page) 页 · 请对照原图校订答案").foregroundStyle(Color.amber)
                        ProofPanel(source: source)
                    }.frame(width: 360, height: 310)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.amber).lineLimit(2) }
            HStack {
                if existing {
                    Button("删除题目…") { removal = .card(w.cardDraft.id, w.cardDraft.question) }
                } else {
                    Text("首次温故安排在明天").foregroundStyle(Color.muted)
                }
                Spacer()
                Button(existing ? "保存修改" : "确认加入") {
                    let c = w.cardDraft
                    w.book.cards.removeAll { $0.id == c.id }
                    w.book.cards.append(c)
                    w.save()
                    w.sheet = nil
                    w.notify("温故题已保存")
                }.buttonStyle(ActionStyle(primary: true)).disabled(
                    running || w.cardDraft.question.clean.isEmpty
                        || w.cardDraft.answer.clean.isEmpty)
            }
        }.frame(width: w.cardDraft.checkSource == nil ? 430 : 810)
            .onDisappear { generation?.cancel() }
            .confirmRemoval($removal, workspace: w)
    }
    func generate() {
        guard let config = w.config else { return }
        let draft = w.cardDraft
        let modelName = w.selectedModel?.title ?? config.model
        running = true
        error = ""
        generation = Task {
            defer { running = false }
            do {
                var card = try await ReviewHarness.generate(from: draft, with: config, avoiding: w.book.cards)
                if w.cardDraft.id == draft.id, w.sheet == .card {
                    card.generatedBy = modelName
                    w.receiveGenerated(card)
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

extension Card {
    var checkSource: Source? { sources.first(where: { $0.uncertain }) }
}
extension Workspace {
    func receiveGenerated(_ card: Card) {
        if card.checkSource != nil {
            cardDraft = card
            sheet = .card
            return
        }
        book.cards.append(card)
        save()
        sheet = nil
        notify("已加入温故 · 明天首次回想")
    }
}
