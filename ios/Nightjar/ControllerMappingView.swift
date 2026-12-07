import SwiftUI
import NightjarCore

struct ControllerMappingView: View {
    private struct Source: Identifiable, Decodable { let key: Int; let name: String; var target: Int; var id: Int { key } }
    private struct Target: Identifiable, Decodable { let key: Int; let name: String; var id: Int { key } }
    private struct Reply: Decodable { let raw: String; let sources: [Source]; let targets: [Target] }
    @State private var sources: [Source] = []
    @State private var targets: [Target] = []
    @State private var confirmingReset = false
    private let storageKey = "nightjar.controller.button_map.v1"
    var body: some View {
        List {
            Section {
                Text("Choose what each physical button sends to the PC. Changes apply to the next stream; on-screen controls keep their labels.")
            }
            Section("Button mapping") {
                ForEach($sources) { $source in
                    Picker(LocalizedStringKey(source.name), selection: $source.target) {
                        ForEach(targets) { target in Text(LocalizedStringKey(target.name)).tag(target.key) }
                    }.onChange(of: source.target) { _, _ in save() }
                }
            }
            Section { Button("Reset button mapping", role: .destructive) { confirmingReset = true } }
        }.scrollContentBackground(.hidden).background { NightjarStageBackdrop() }
            .navigationTitle("Button mapping").navigationBarTitleDisplayMode(.inline)
            .onAppear { load(UserDefaults.standard.string(forKey: storageKey) ?? "") }
            .alert("Reset button mapping?", isPresented: $confirmingReset) {
                Button("Reset to defaults", role: .destructive) { UserDefaults.standard.removeObject(forKey: storageKey); load("") }
                Button("Cancel", role: .cancel) {}
            }
    }
    private func load(_ raw: String) {
        guard let ptr = nightjar_ios_button_map(raw) else { return }
        defer { nightjar_ios_string_free(ptr) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(String(cString: ptr).utf8)) else { return }
        sources = reply.sources; targets = reply.targets
    }
    private func save() {
        let raw = sources.filter { $0.key != $0.target }.map { "\($0.key):\($0.target)" }.joined(separator: ",")
        UserDefaults.standard.set(raw, forKey: storageKey)
    }
}
