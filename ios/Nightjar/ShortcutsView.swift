import SwiftUI
import NightjarCore

struct ShortcutEntry: Identifiable, Decodable {
    let id: String
    let name: String
    let chord: String
    let codes: [UInt16]
    var title: String {
        let builtins = ["task_manager": "Task Manager", "switch_window": "Switch window", "close_window": "Close window", "start_menu": "Start menu", "show_desktop": "Show desktop", "game_bar": "Game Bar", "record_that": "Record that"]
        return builtins[id].map { NSLocalizedString($0, comment: "") } ?? name
    }
}

@MainActor
final class ShortcutsStore: ObservableObject {
    static let shared = ShortcutsStore()
    @Published private(set) var saved: [ShortcutEntry] = []
    @Published private(set) var builtins: [ShortcutEntry] = []
    @Published private(set) var error: String?
    private(set) var holdMilliseconds: UInt64 = 0
    private var file = "{\"version\":1,\"data\":[]}"
    private let key = "nightjar.keyboard.shortcuts.v1"
    private init() {
        file = UserDefaults.standard.string(forKey: key) ?? file
        update(op: "read")
    }
    @discardableResult
    func update(op: String, id: String? = nil, name: String? = nil, chord: String? = nil) -> Bool {
        var request = ["op": op, "file": file]
        request["id"] = id; request["name"] = name; request["chord"] = chord
        guard let input = try? JSONSerialization.data(withJSONObject: request),
              let raw = nightjar_ios_shortcuts(String(decoding: input, as: UTF8.self)) else { return false }
        defer { nightjar_ios_string_free(raw) }
        let data = Data(String(cString: raw).utf8)
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let ok = reply["ok"] as? [String: Any] else {
            error = String(localized: "Use a name and a chord of supported keys, such as CTRL + SHIFT + ESC. Each key may appear only once.")
            return false
        }
        func entries(_ key: String) -> [ShortcutEntry] {
            guard let data = try? JSONSerialization.data(withJSONObject: ok[key] ?? []) else { return [] }
            return (try? JSONDecoder().decode([ShortcutEntry].self, from: data)) ?? []
        }
        saved = entries("entries"); builtins = entries("builtins"); error = nil
        holdMilliseconds = (ok["hold_ms"] as? NSNumber)?.uint64Value ?? 0
        if let next = ok["file"] as? String { file = next; if op != "read" { UserDefaults.standard.set(next, forKey: key) } }
        return true
    }
}

struct ShortcutsView: View {
    var onSend: (([UInt16]) -> Void)? = nil
    @ObservedObject private var shortcuts = ShortcutsStore.shared
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ShortcutEntry?
    @State private var naming = false
    @State private var name = ""
    @State private var chord = ""
    var body: some View {
        NavigationStack {
            List {
                if let error = shortcuts.error { Text(error).foregroundStyle(NightjarTheme.dangerText) }
                Section("My shortcuts") {
                    ForEach(shortcuts.saved) { entry in
                        HStack {
                            shortcut(entry)
                            Button { edit(entry) } label: { Label("Edit", systemImage: "pencil") }.labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }.onDelete { offsets in
                        let ids = offsets.map { shortcuts.saved[$0].id }
                        for id in ids { shortcuts.update(op: "delete", id: id) }
                    }
                    Button { edit(nil) } label: { Label("Add shortcut", systemImage: "plus") }
                }
                Section("Built-in shortcuts") { ForEach(shortcuts.builtins) { shortcut($0) } }
            }
            .scrollContentBackground(.hidden).background { NightjarStageBackdrop() }
            .navigationTitle("Keyboard shortcuts").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .alert("Keyboard shortcut", isPresented: $naming) {
                TextField("Name", text: $name)
                TextField("CTRL + SHIFT + ESC", text: $chord).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Save") { _ = shortcuts.update(op: "save", id: editing?.id, name: name, chord: chord) }
                Button("Cancel", role: .cancel) {}
            }
        }.tint(NightjarTheme.moonInk)
    }
    @ViewBuilder private func shortcut(_ entry: ShortcutEntry) -> some View {
        if let onSend {
            Button { onSend(entry.codes) } label: { entryLabel(entry) }.buttonStyle(.borderless)
        } else { entryLabel(entry) }
    }
    private func entryLabel(_ entry: ShortcutEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.title).foregroundStyle(NightjarTheme.label)
            Text(entry.chord).font(.caption.monospaced()).foregroundStyle(NightjarTheme.labelSecondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func edit(_ entry: ShortcutEntry?) { editing = entry; name = entry?.name ?? ""; chord = entry?.chord ?? ""; naming = true }
}

extension StreamController {
    func sendShortcut(_ codes: [UInt16]) {
        var modifiers: UInt8 = 0
        for code in codes {
            switch code { case 0xA0, 0xA1: modifiers |= 1; case 0xA2, 0xA3: modifiers |= 2; case 0xA4, 0xA5: modifiers |= 4; case 0x5B, 0x5C: modifiers |= 8; default: break }
        }
        let hold = Int64(clamping: ShortcutsStore.shared.holdMilliseconds)
        for code in codes { sendKey(vk: code, down: true, modifiers: modifiers) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(hold))
            for code in codes.reversed() { sendKey(vk: code, down: false, modifiers: 0) }
        }
    }
}
