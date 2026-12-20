import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(
            red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let pine = Color(hex: 0x20695d)
    static let ink = Color(hex: 0x20332f)
    static let muted = Color(hex: 0x536762)
    static let faint = Color(hex: 0x88958f)
    static let line = Color(hex: 0xe4e9e6)
    static let fog = Color(hex: 0xf5f7f5)
    static let minty = Color(hex: 0xe6f2ed)
    static let amber = Color(hex: 0xa36c2c)
    static let paper = Color(hex: 0xfaf9f4)
}
struct ActionStyle: ButtonStyle {
    var primary = false
    var bordered = false
    var selected = false
    var large = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        HoverButton(
            configuration: configuration, primary: primary, bordered: bordered, selected: selected, large: large
        )
        .opacity(enabled ? 1 : 0.4)
    }
    struct HoverButton: View {
        var configuration: Configuration
        var primary: Bool, bordered: Bool, selected: Bool, large: Bool
        @LocalState private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: large ? 15 : 13, weight: primary || selected ? .semibold : .medium))
                .padding(.horizontal, large ? 24 : (primary || bordered ? 13 : 7))
                .frame(minHeight: large ? 46 : (primary || bordered ? 35 : 31))
                .background(
                    primary ? Color.pine : selected ? .minty : hover ? .fog : Color.clear,
                    in: RoundedRectangle(cornerRadius: large ? 13 : 8)
                )
                .overlay(RoundedRectangle(cornerRadius: large ? 13 : 8).stroke(bordered ? Color.line : .clear))
                .foregroundStyle(primary ? Color.white : selected || hover ? .pine : .muted)
                .contentShape(Rectangle())
                .brightness(configuration.isPressed ? -0.07 : (hover && primary ? 0.05 : 0))
                .onHover { hover = $0 }
        }
    }
}
extension View {
    func field() -> some View {
        self.textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 13).padding(.vertical, 12)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10)).overlay(
                RoundedRectangle(cornerRadius: 10).stroke(Color(hex: 0xd5deda)))
    }
    func recordRow() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 11)
            .contentShape(Rectangle()).overlay(alignment: .bottom) { Rule() }
    }
    func tile(_ color: Color = .fog, _ radius: CGFloat = 12) -> some View {
        self.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(
            color, in: RoundedRectangle(cornerRadius: radius))
    }
}
struct Tool: View {
    var icon: String, title: String, selected: Bool
    var action: () -> Void
    init(_ icon: String, _ title: String, _ selected: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.selected = selected
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 17, height: 17)
        }
        .buttonStyle(ActionStyle(selected: selected)).help(title).accessibilityLabel(title)
    }
}
struct Rule: View { var body: some View { Color.line.frame(height: 1) } }
struct Sep: View { var body: some View { Color.line.frame(width: 1, height: 18).padding(.horizontal, 6) } }
struct Brand: View {
    var size: CGFloat = 26
    var body: some View {
        HStack(spacing: size * 0.31) {
            if let url = Bundle.main.url(forResource: "SidenoteMark", withExtension: "png"),
                let mark = NSImage(contentsOf: url)
            {
                Image(nsImage: mark).resizable().frame(width: size * 1.38, height: size * 1.38)
                    .accessibilityHidden(true)
            }
            Text("Sidenote").font(.system(size: size, weight: .semibold, design: .rounded)).tracking(-0.45)
        }
    }
}
struct Hills: View {
    var body: some View {
        GeometryReader { geo in
            if let url = Bundle.main.url(forResource: "Hills", withExtension: "png"),
                let img = NSImage(contentsOf: url)
            {
                Image(nsImage: img).resizable().scaledToFill().frame(
                    width: geo.size.width, height: geo.size.height, alignment: .center
                ).clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.paper, .paper.opacity(0)], startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.21)))
            }
        }
    }
}
struct Guide: View {
    @Environment(Workspace.self) var w
    @LocalState var setup = false
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.paper
                VStack(spacing: 0) {
                    Spacer()
                    Hills().frame(height: g.size.height * (setup ? 0.31 : 0.46))
                }
                if setup {
                    ConnectionForm(initial: ModelConfig(), first: true) { setup = false }
                        .padding(36).frame(width: 510).background(
                            Color.white, in: RoundedRectangle(cornerRadius: 22)
                        )
                        .shadow(color: .ink.opacity(0.08), radius: 32, y: 12).transition(
                            .move(edge: .trailing).combined(with: .opacity))
                } else {
                    VStack(spacing: 0) {
                        Spacer()
                        Brand(size: 25)
                        Text("从一页，读懂一本书。").font(.custom("STSongti-SC-Black", size: min(46, g.size.height * 0.06)))
                            .tracking(1).padding(.top, 28)
                        Text("圈选原文，整理笔记，随时回来温故。").font(.system(size: 15))
                            .foregroundStyle(Color.muted).padding(.top, 14)
                        HStack(spacing: 14) {
                            Button("开始引导") { w.enter() }.buttonStyle(ActionStyle(primary: true, large: true))
                                .keyboardShortcut(.defaultAction)
                            Button("直接进入书架") { w.enter(guided: false) }
                                .buttonStyle(ActionStyle(bordered: true, large: true))
                        }.padding(.top, 32)
                        Spacer().frame(height: g.size.height * 0.46)
                    }.frame(maxWidth: .infinity)
                        .overlay(alignment: .topTrailing) {
                            Button {
                                setup = true
                            } label: {
                                Label("设置 AI（可选）", systemImage: "sparkles")
                            }
                            .padding(.trailing, 20).padding(.top, 14)
                        }.transition(.opacity)
                }
            }.animation(.easeInOut(duration: 0.32), value: setup)
        }
    }
}
struct ConnectionForm: View {
    @Environment(Workspace.self) var w
    @LocalState var input: ModelConfig
    var first: Bool
    var slot: ModelSlot?
    var cancel: () -> Void
    @LocalState var name = ""
    @LocalState var saving = false
    @LocalState var removing = false
    @LocalState var checking = false
    @LocalState var failure = ""
    init(initial: ModelConfig, first: Bool, slot: ModelSlot? = nil, cancel: @escaping () -> Void) {
        _input = State(initialValue: initial)
        _name = State(initialValue: slot?.name ?? "")
        self.slot = slot
        self.first = first
        self.cancel = cancel
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(first ? "连接 AI" : slot?.title ?? "添加模型")
                    .font(.system(size: 22, weight: .semibold)).lineLimit(1)
                Spacer()
                Button("返回", action: cancel).keyboardShortcut(.cancelAction).disabled(saving || checking)
            }
            VStack(alignment: .leading, spacing: 12) {
                if !first {
                    TextField("模型名称（例如 论文精读）", text: $name).field()
                        .accessibilityLabel("模型名称")
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("接口地址").fontWeight(.medium)
                    TextField("https://…/v1/chat/completions", text: $input.endpoint).field()
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("模型 ID").fontWeight(.medium)
                    TextField("填写服务商提供的模型 ID", text: $input.model).field()
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("API Key").fontWeight(.medium)
                    SecureField("粘贴服务商提供的密钥", text: $input.key).field()
                }
            }.disabled(checking || saving)
            Text("兼容 Chat Completions。密钥存于钥匙串，使用 AI 时相关材料会发送到选中的接口。")
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            if !failure.isEmpty {
                Text(failure).foregroundStyle(Color.amber).lineLimit(3)
            }
            HStack {
                if slot != nil {
                    Button("移除模型") { removing = true }.disabled(checking || saving)
                }
                Spacer()
                Button {
                    commit()
                } label: {
                    if checking {
                        Label("正在测试…", systemImage: "arrow.trianglehead.clockwise")
                    } else {
                        Text(
                            saving ? "正在保存…" : slot?.config == input.normalized ? "保存" : first ? "测试并进入" : "测试并保存")
                    }
                }.buttonStyle(ActionStyle(primary: true))
                    .disabled(
                        checking || saving || input.key.clean.isEmpty || input.endpoint.clean.isEmpty
                            || input.model.clean.isEmpty
                            || (slot == nil && w.modelSlots.slots.count >= ModelSlots.limit))
            }
        }
        .alert("移除这个模型？", isPresented: $removing) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { removeSlot() }
        } message: {
            Text("此槽位的连接信息会移除，已保存的对话和温故记录仍可查看。")
        }
        .onChange(of: input.endpoint) { old, new in
            if old.clean != new.clean && !input.key.isEmpty {
                input.key = ""
                failure = "接口已更改，请重新填写密钥。"
            }
        }
    }

    func commit() {
        guard !checking, !saving else { return }
        if w.loadingModels || w.modelLoadError != nil {
            failure = "现有模型尚未读取，请在 AI 设置中重试读取。"
            return
        }
        let model = input.normalized
        let updated = ModelSlot(id: slot?.id ?? UUID(), name: name.clean.short(32), config: model)
        var store = w.modelSlots
        if store.slots.contains(where: {
            $0.id != updated.id && $0.title.caseInsensitiveCompare(updated.title) == .orderedSame
        }) {
            failure = "已经有同名模型，请换个名称。"
            return
        }
        if let index = store.slots.firstIndex(where: { $0.id == updated.id }) {
            store.slots[index] = updated
        } else {
            store.slots.append(updated)
        }
        guard store.slots.count <= ModelSlots.limit else { return }
        let selection = w.selectedModelID ?? updated.id
        failure = ""
        if slot?.config == model {
            persist(store, selected: selection)
        } else {
            checking = true
            Task {
                defer { checking = false }
                do {
                    try await model.test()
                    persist(store, selected: selection)
                } catch { failure = error.localizedDescription }
            }
        }
    }

    func removeSlot() {
        var store = w.modelSlots
        store.slots.removeAll { $0.id == slot?.id }
        persist(store, selected: w.selectedModelID)
    }

    func persist(_ store: ModelSlots, selected: UUID?) {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await w.saveModels(store, selected: selected)
                if first { w.enter() } else { cancel() }
            } catch { failure = error.localizedDescription }
        }
    }
}

struct ModelSettings: View {
    @Environment(Workspace.self) var w
    @LocalState private var editing: ModelSlot?
    @LocalState private var adding = false

    var body: some View {
        if let item = editing {
            ConnectionForm(initial: item.config, first: false, slot: item) { editing = nil }
                .id(item.id)
        } else if adding {
            ConnectionForm(initial: ModelConfig(), first: false) { adding = false }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("模型").font(.system(size: 22, weight: .semibold))
                    Spacer()
                    Button("完成") { w.sheet = nil }.keyboardShortcut(.cancelAction)
                }
                if w.loadingModels {
                    ProgressView("正在读取钥匙串…").controlSize(.small)
                } else if let error = w.modelLoadError {
                    Text(error).foregroundStyle(Color.muted)
                    Button("重试") { w.loadModels() }
                } else {
                    ForEach(w.modelSlots.slots) { model in
                        Button {
                            editing = model
                        } label: {
                            HStack {
                                Text(model.title).lineLimit(1)
                                Spacer()
                                if model.id == w.selectedModelID {
                                    Text("当前使用").font(.caption).foregroundStyle(Color.pine)
                                }
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted)
                            }.recordRow()
                        }.buttonStyle(.plain)
                    }
                    if w.modelSlots.slots.count < ModelSlots.limit {
                        Button {
                            adding = true
                        } label: {
                            Label("添加模型", systemImage: "plus")
                        }.buttonStyle(ActionStyle(primary: w.modelSlots.slots.isEmpty))
                    }
                }
            }
        }
    }
}

// The command-line SDK ships the State wrapper without the optional SwiftUI macro plugin.
typealias LocalState<Value> = SwiftUI.State<Value>
