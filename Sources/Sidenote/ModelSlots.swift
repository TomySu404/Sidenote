import Foundation
import Security
import SwiftUI

struct ModelSlot: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var config: ModelConfig
    var title: String { name.clean.isEmpty ? config.model : name.clean }
}

struct ModelSlots: Codable, Equatable {
    static let limit = 5
    var slots: [ModelSlot] = []

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        if let store = try? decoder.decode(Self.self, from: data) { return store }
        let legacy = try decoder.decode(ModelConfig.self, from: data)
        return Self(slots: [ModelSlot(name: legacy.model, config: legacy)])
    }

    static var keychain: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.shiye.verified-model",
            kSecAttrAccount as String: "configuration",
        ]
    }
    static func load() throws -> Self {
        if ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] != nil { return Self() }
        var query = keychain
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return Self() }
        guard status == errSecSuccess, let data = item as? Data else {
            throw StudyError("无法读取模型配置，请检查钥匙串授权后重试。")
        }
        return try decode(data)
    }

    func save() throws {
        guard slots.count <= Self.limit, Set(slots.map(\.id)).count == slots.count else {
            throw StudyError("最多可保存 5 个模型。")
        }
        if ProcessInfo.processInfo.environment["SHIYE_LIBRARY"] != nil { return }
        if slots.isEmpty {
            let status = SecItemDelete(Self.keychain as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw StudyError("无法移除模型，请检查钥匙串授权。")
            }
            return
        }
        var item = Self.keychain
        let data = try JSONEncoder().encode(self)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw StudyError("无法存入系统钥匙串，请允许访问后重试。") }
    }
}

struct ModelMenu: View {
    @Environment(Workspace.self) var w
    var compact = false

    var body: some View {
        if let selected = w.selectedModel {
            Menu {
                ForEach(w.modelSlots.slots) { slot in
                    Button {
                        w.selectModel(slot.id)
                    } label: {
                        if slot.id == selected.id {
                            Label(slot.title, systemImage: "checkmark")
                        } else {
                            Text(slot.title)
                        }
                    }
                }
                if w.sheet == nil {
                    Divider()
                    Button("管理模型…") { w.sheet = .settings }
                }
            } label: {
                Text(selected.title).lineLimit(1)
                    .accessibilityLabel("模型 · " + selected.title)
            }.menuStyle(.borderlessButton).frame(maxWidth: compact ? 100 : 128)
                .help("选择 AI 模型 · 当前使用 " + selected.title)
        }
    }
}
