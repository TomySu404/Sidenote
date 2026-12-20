import SwiftUI

enum RecordRemoval: Equatable {
    case discussion(UUID, String)
    case note(UUID, String)
    case card(UUID, String)

    var title: String {
        switch self {
        case .discussion: "删除讨论？"
        case .note: "删除笔记？"
        case .card: "删除温故题？"
        }
    }
    var detail: String {
        switch self {
        case .discussion(_, let name):
            "「\(name)」的问答会删除。已经保存的笔记、温故题和其中的原文出处会保留。"
        case .note(_, let name):
            "「\(name)」会删除。已保存的相关讨论、温故题和其中的原文出处会保留。"
        case .card(_, let name):
            "「\(name)」及这道题的自评记录会删除，并从温故队列移除。"
        }
    }
}

extension View {
    func confirmRemoval(_ item: Binding<RecordRemoval?>, workspace: Workspace) -> some View {
        alert(
            item.wrappedValue?.title ?? "删除记录？",
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            presenting: item.wrappedValue
        ) { target in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { workspace.remove(target) }
        } message: { target in
            Text(target.detail)
        }
    }
}

struct RecordMenu: View {
    let title: String
    var actionTitle = "删除…"
    let remove: () -> Void

    var body: some View {
        Menu {
            Button(actionTitle, role: .destructive, action: remove)
        } label: {
            Image(systemName: "ellipsis").frame(width: 24, height: 26)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(title)
    }
}

extension Workspace {
    func remove(_ target: RecordRemoval) {
        guard pdf != nil, !isDemo else { return }
        switch target {
        case .discussion(let id, _):
            guard book.discussions.contains(where: { $0.id == id }) else { return }
            replies[id]?.cancel()
            book.discussions.removeAll { $0.id == id }
            for i in book.notes.indices { book.notes[i].discussions.removeAll { $0 == id } }
            for i in book.cards.indices where book.cards[i].discussion == id { book.cards[i].discussion = nil }
            for i in book.discussions.indices { book.discussions[i].sources.removeAll { $0.thread == id } }
            if active == id {
                active = nil
                question = ""
                draft = []
                focusedMark = nil
            } else {
                draft.removeAll { $0.thread == id }
            }
        case .note(let id, _):
            guard book.notes.contains(where: { $0.id == id }) else { return }
            book.notes.removeAll { $0.id == id }
            for i in book.cards.indices where book.cards[i].note == id { book.cards[i].note = nil }
            for i in book.discussions.indices { book.discussions[i].sources.removeAll { $0.note == id } }
            draft.removeAll { $0.note == id }
            if sheet == .note && noteDraft.id == id { sheet = nil }
        case .card(let id, _):
            guard book.cards.contains(where: { $0.id == id }) else { return }
            let wasCurrent = session.first == id
            book.cards.removeAll { $0.id == id }
            for i in book.cards.indices where book.cards[i].variantOf == id { book.cards[i].variantOf = nil }
            book.pendingReview?.removeAll { $0 == id }
            if book.pendingReview?.isEmpty == true { book.pendingReview = nil }
            session.removeAll { $0 == id }
            if wasCurrent { revealed = false }
            if reread?.id == id { reread = nil }
            if origin != nil && session.isEmpty && reread == nil { finishReview() }
            if sheet == .card && cardDraft.id == id { sheet = nil }
        }
        if book.due.isEmpty && book.unfinished.isEmpty { reminder = false }
        refreshPlan()
        save()
        notify("已删除")
    }
}
