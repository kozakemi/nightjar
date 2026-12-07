import SwiftUI
import UniformTypeIdentifiers
import NightjarCore

struct HostFeatures: Decodable, Sendable {
    var dvr = false, party = false, doctor = false, curtain = false, hub = false, folders = false
    var suspend = false, sleep = false, restart = false, shutdown = false
    var hostUpdate = false, isRubylight = false
    var hostVersion: String? = nil

    enum CodingKeys: String, CodingKey {
        case dvr, party, doctor, curtain, hub, folders, suspend, sleep, restart, shutdown
        case hostUpdate = "host_update"
        case isRubylight = "is_rubylight"
        case hostVersion = "host_version"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dvr = try c.decodeIfPresent(Bool.self, forKey: .dvr) ?? false
        party = try c.decodeIfPresent(Bool.self, forKey: .party) ?? false
        doctor = try c.decodeIfPresent(Bool.self, forKey: .doctor) ?? false
        curtain = try c.decodeIfPresent(Bool.self, forKey: .curtain) ?? false
        hub = try c.decodeIfPresent(Bool.self, forKey: .hub) ?? false
        folders = try c.decodeIfPresent(Bool.self, forKey: .folders) ?? false
        suspend = try c.decodeIfPresent(Bool.self, forKey: .suspend) ?? false
        sleep = try c.decodeIfPresent(Bool.self, forKey: .sleep) ?? false
        restart = try c.decodeIfPresent(Bool.self, forKey: .restart) ?? false
        shutdown = try c.decodeIfPresent(Bool.self, forKey: .shutdown) ?? false
        hostUpdate = try c.decodeIfPresent(Bool.self, forKey: .hostUpdate) ?? false
        isRubylight = try c.decodeIfPresent(Bool.self, forKey: .isRubylight) ?? false
        hostVersion = try c.decodeIfPresent(String.self, forKey: .hostVersion)
    }
}

struct HostUpdateStatus: Decodable, Sendable, Hashable {
    let currentVersion: String
    let latestVersion: String?
    let phase: String
    let installSupported: Bool
    let error: String?

    enum CodingKeys: String, CodingKey {
        case phase, error
        case currentVersion = "current_version"
        case latestVersion = "latest_version"
        case installSupported = "install_supported"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        currentVersion = try c.decodeIfPresent(String.self, forKey: .currentVersion) ?? ""
        latestVersion = try c.decodeIfPresent(String.self, forKey: .latestVersion)
        phase = try c.decodeIfPresent(String.self, forKey: .phase) ?? "idle"
        installSupported = try c.decodeIfPresent(Bool.self, forKey: .installSupported) ?? false
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }

    var offeredVersion: String? {
        guard installSupported, let raw = latestVersion else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = clean.hasPrefix("v") || clean.hasPrefix("V") ? String(clean.dropFirst()) : clean
        guard !stripped.isEmpty, SemVer.isNewer(stripped, than: currentVersion) else { return nil }
        return stripped
    }
}

enum HostPageError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let value): value } }
}

/// Retained by the worker until the native transfer has stopped; cancellation is thread-safe.
final class HostRequestCancel: @unchecked Sendable {
    let id = UUID()
    let raw = nightjar_ios_host_cancel_new()
    func cancel() { nightjar_ios_host_cancel(raw) }
    var progress: Double { nightjar_ios_host_progress(raw) }
    deinit { nightjar_ios_host_cancel_free(raw) }
}

extension HostStore {
    func hostPage(uuid: String, request: [String: Any], cancel: HostRequestCancel? = nil) async throws -> [String: Any] {
        guard let rawHandle else { throw HostPageError.message(String(localized: "The engine did not start.")) }
        let handle = UInt(bitPattern: rawHandle)
        let input = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let data: Data? = await Task.detached {
            withExtendedLifetime(cancel) {
                guard let raw = nightjar_ios_host_ui(OpaquePointer(bitPattern: handle), uuid, input, cancel?.raw) else { return nil }
                defer { nightjar_ios_string_free(raw) }
                return Data(String(cString: raw).utf8)
            }
        }.value
        guard let data, let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostPageError.message(String(localized: "The PC returned an unreadable answer."))
        }
        guard reply["ok"] as? Bool == true else {
            throw HostPageError.message(reply["error"] as? String ?? String(localized: "The action failed."))
        }
        return reply["value"] as? [String: Any] ?? [:]
    }
    func features(uuid: String) async -> HostFeatures {
        guard let reply = try? await hostPage(uuid: uuid, request: ["op": "capabilities"]),
              let data = try? JSONSerialization.data(withJSONObject: reply),
              let features = try? JSONDecoder().decode(HostFeatures.self, from: data) else { return HostFeatures() }
        return features
    }

    func hostUpdateStatus(uuid: String) async -> HostUpdateStatus? {
        guard let reply = try? await hostPage(uuid: uuid, request: ["op": "host_update"]),
              let data = try? JSONSerialization.data(withJSONObject: reply) else { return nil }
        return try? JSONDecoder().decode(HostUpdateStatus.self, from: data)
    }

    func installHostUpdate(uuid: String) async throws -> HostUpdateStatus {
        let reply = try await hostPage(uuid: uuid, request: ["op": "host_update_install"])
        let data = try JSONSerialization.data(withJSONObject: reply)
        return try JSONDecoder().decode(HostUpdateStatus.self, from: data)
    }
}

enum HostPageKind: String, Identifiable, CaseIterable {
    case remote = "Remote access"
    case clips = "Instant Replay", party = "Party Audio", doctor = "Stream Doctor", hub = "Hub profiles", folders = "Shared folders"
    var id: String { rawValue }
    var operation: String {
        switch self { case .remote: "remote_check"; case .clips: "clips"; case .party: "party"; case .doctor: "doctor"; case .hub: "hub"; case .folders: "folders" }
    }
    func offered(by features: HostFeatures) -> Bool {
        switch self { case .remote: true; case .clips: features.dvr; case .party: features.party; case .doctor: features.doctor; case .hub: features.hub; case .folders: features.folders }
    }
}

struct HostToolsView: View {
    let host: HostSummary
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var features = HostFeatures()
    @State private var loading = true
    var body: some View {
        NavigationStack {
            List {
                Section { Text(store.displayName(for: host)).font(.headline) }
                Section {
                    NavigationLink("Latency benchmark") { LinkBenchmarkView(host: host) }
                    ForEach(HostPageKind.allCases.filter { $0.offered(by: features) }) { page in
                        NavigationLink(value: page) { Text(LocalizedStringKey(page.rawValue)) }
                    }
                    if loading { ProgressView("Checking PC capabilities…") }
                }
            }
            .scrollContentBackground(.hidden).background { NightjarStageBackdrop() }
            .navigationTitle("PC tools").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: HostPageKind.self) { HostPageView(host: host, kind: $0) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .task { features = await store.features(uuid: host.id); loading = false }
        }.tint(NightjarTheme.moonInk)
    }
}

struct LinkBenchmarkView: View {
    let host: HostSummary
    @EnvironmentObject private var store: HostStore
    @State private var result: LinkTestResult?
    @State private var busy = false
    var body: some View {
        List {
            Section {
                Text("Measures round-trip delay and available bandwidth to this PC. Run it while the connection is idle for a useful baseline.")
                Button { Task { busy = true; result = await store.linkTest(uuid: host.id); busy = false } } label: {
                    Label("Run test", systemImage: "speedometer")
                }.disabled(busy)
                if busy { ProgressView("Testing connection…") }
            }
            if let result {
                Section("Results") {
                    if result.ok {
                        LabeledContent("Latency", value: String(format: "%.1f ms", result.latencyMs))
                        if let bandwidth = result.bandwidthMbps { LabeledContent("Bandwidth", value: String(format: "%.1f Mbps", bandwidth)) }
                    } else { Text(result.error ?? String(localized: "The action failed.")).foregroundStyle(NightjarTheme.dangerText) }
                }
            }
        }.scrollContentBackground(.hidden).background { NightjarStageBackdrop() }
            .navigationTitle("Latency benchmark").navigationBarTitleDisplayMode(.inline)
    }
}

struct HostPageView: View {
    let host: HostSummary
    let kind: HostPageKind
    var controller: StreamController? = nil
    @State private var diagnosis: [String: Any]?
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var data: [String: Any] = [:]
    @State private var status: [String: Any] = [:]
    @State private var busy = false
    @State private var error: String?
    @State private var folder: [String: Any]?
    @State private var path = ""
    @State private var importing = false
    @State private var downloaded: URL?
    @State private var transferCancel: HostRequestCancel?
    @State private var transferProgress = -1.0
    @State private var uploadedName: String?
    @State private var profileImported = false
    @State private var showingProfiles = false
    private var rows: [[String: Any]] {
        data[kind == .folders ? (folder == nil ? "folders" : "entries") : kind == .clips ? "clips" : kind == .hub ? "profiles" : "slots"] as? [[String: Any]] ?? []
    }
    var body: some View {
        List {
            if let error { Section { Text(error).foregroundStyle(NightjarTheme.dangerText); Button("Try Again") { Task { await refresh() } } } }
            if let transferCancel {
                Section {
                    if transferProgress >= 0 { ProgressView(value: transferProgress) } else { ProgressView("Transferring…") }
                    Button("Cancel transfer", role: .cancel) { transferCancel.cancel() }
                }
            } else if busy { ProgressView("Loading…") }
            switch kind { case .remote: remote; case .clips: clips; case .party: party; case .doctor: doctor; case .hub: hub; case .folders: folders }
        }.scrollContentBackground(.hidden).background { NightjarStageBackdrop() }
            .navigationTitle(Text(LocalizedStringKey(kind.rawValue))).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { Task { await refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }.disabled(busy) }
            .task {
                await refresh()
                if kind == .doctor {
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(2)) } catch { break }
                        await refresh()
                    }
                }
            }.refreshable { await refresh() }
            .sheet(isPresented: $showingProfiles) {
                NavigationStack {
                    ScrollView { ProfilesView().padding(16) }.background { NightjarStageBackdrop() }
                        .navigationTitle("Profiles").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showingProfiles = false } } }
                }
            }
            .onDisappear { transferCancel?.cancel() }
            .task(id: transferCancel?.id) {
                guard let token = transferCancel else { return }
                while !Task.isCancelled {
                    transferProgress = token.progress
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { break }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                switch result { case .success(let url): Task { await upload(url) }; case .failure(let failure): error = failure.localizedDescription }
            }
    }
    private var remote: some View {
        Section("Remote access") {
            Text("Run this check from the network you plan to play on. The check verifies the paired PC and measures delay, jitter and loss.")
            let outcome = data["outcome"] as? String ?? ""
            if !outcome.isEmpty {
                let titles = ["verified": "Paired PC verified", "wrong_host": "This address reaches another PC", "pair_revoked": "Pair this PC again", "permission_denied": "Streaming permission is required", "unreachable": "The PC could not be reached"]
                Text(LocalizedStringKey(titles[outcome] ?? "The PC could not be reached")).font(.headline)
                ForEach(["latency_ms", "jitter_ms", "loss_percent"], id: \.self) { key in
                    if let value = data[key] as? Double {
                        LabeledContent(key == "latency_ms" ? LocalizedStringKey("Latency") : key == "jitter_ms" ? LocalizedStringKey("Jitter") : LocalizedStringKey("Loss"), value: String(format: key == "loss_percent" ? "%.1f %%" : "%.1f ms", value))
                    }
                }
            }
            Text("If it fails, check the PC address and the host’s remote-access configuration, then try again.")
                .font(.caption).foregroundStyle(NightjarTheme.labelSecondary)
        }
    }
    @ViewBuilder private var clips: some View {
        Section("Instant Replay") {
            LabeledContent("Status", value: stateTitle(status["state"] as? String ?? "off"))
            LabeledContent("Replay buffer", value: "\(status["ring_buffered_secs"] as? Int ?? 0) s")
            if ["armed", "recording"].contains(status["state"] as? String ?? "") {
                Button("Save Clip") { Task { await dvrAction(record: nil) } }.disabled(busy)
                Button(status["recording"] as? Bool == true ? "Stop Rec" : "Record") { Task { await dvrAction(record: !(status["recording"] as? Bool ?? false)) } }.disabled(busy)
            }
        }
        Section("Clips") {
            if rows.isEmpty && !busy { Text("No clips saved yet.").foregroundStyle(NightjarTheme.labelSecondary) }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, clip in
                VStack(alignment: .leading, spacing: 5) {
                    Text(clip["app_title"] as? String ?? "").font(.headline)
                    Text("\(clip["width"] as? Int ?? 0) × \(clip["height"] as? Int ?? 0) · \((clip["duration_ms"] as? Int ?? 0) / 1000) s").font(.caption)
                    if let bytes = clip["size_bytes"] as? Int { Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)).font(.caption) }
                }
            }
            if let cursor = data["next_cursor"] as? String { Button("Load more") { Task { await moreClips(cursor) } }.disabled(busy) }
        }
    }
    @ViewBuilder private var party: some View {
        if data["active"] as? Bool == true {
            Section("My mix") {
                mixSlider("Game volume", key: "game_volume_pct")
                mixSlider("Voice volume", key: "voice_volume_pct")
                Toggle("Mute", isOn: Binding(get: { (data["own_mix"] as? [String: Any])?["muted"] as? Bool ?? false }, set: { value in Task { await writeParty(["own_mix": ["muted": value]]) } })).disabled(busy)
                Picker("Voice ducking", selection: Binding(get: { (data["own_mix"] as? [String: Any])?["ducking"] as? String ?? "off" }, set: { value in Task { await writeParty(["own_mix": ["ducking": value]]) } })) {
                    Text("Off").tag("off"); Text("Subtle").tag("subtle"); Text("Clear").tag("clear")
                }.disabled(busy)
            }
            Section("Players") {
                ForEach(Array(rows.filter { $0["is_self"] as? Bool != true }.enumerated()), id: \.offset) { _, slot in
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(slot["device_name"] as? String ?? "", isOn: Binding(get: { !(slot["muted_for_me"] as? Bool ?? false) }, set: { value in
                            Task { await writeParty(["slot_updates": [["slot_id": slot["slot_id"] as? Int ?? 0, "muted_for_me": !value]]]) }
                        })).disabled(busy)
                        slotSlider("Volume", slot: slot, key: "volume_pct", range: 0...200)
                        slotSlider("Pan", slot: slot, key: "pan", range: -100...100)
                    }
                }
            }
            if let output = data["host_output"] as? [String: Any], output["configurable"] as? Bool == true {
                Section("PC speakers") {
                    Picker("PC speakers", selection: Binding(get: { output["mode"] as? String ?? "remote_only" }, set: { value in Task { await writeParty(["host_output_mode": value]) } })) {
                        Text("Remote only").tag("remote_only"); Text("Mirror on PC").tag("couch_mirror")
                    }.disabled(busy)
                }
            }
        } else if !busy {
            Section("Party Audio") { Text("No active party") }
        }
    }
    private func slotSlider(_ title: LocalizedStringKey, slot: [String: Any], key: String, range: ClosedRange<Double>) -> some View {
        let id = slot["slot_id"] as? Int ?? 0
        func current() -> Int { rows.first { $0["slot_id"] as? Int == id }?[key] as? Int ?? (key == "pan" ? 0 : 100) }
        return VStack(alignment: .leading) {
            LabeledContent(title, value: "\(current())%")
            Slider(value: Binding(get: { Double(current()) }, set: { value in
                var slots = data["slots"] as? [[String: Any]] ?? []
                if let index = slots.firstIndex(where: { $0["slot_id"] as? Int == id }) { slots[index][key] = Int(value); data["slots"] = slots }
            }), in: range, step: 5, onEditingChanged: { editing in
                if !editing { Task { await writeParty(["slot_updates": [["slot_id": id, key: current()]]]) } }
            }).disabled(busy)
        }
    }
    private func mixSlider(_ title: LocalizedStringKey, key: String) -> some View {
        VStack(alignment: .leading) {
            LabeledContent(title, value: "\((data["own_mix"] as? [String: Any])?[key] as? Int ?? 100)%")
            Slider(value: Binding(get: { Double((data["own_mix"] as? [String: Any])?[key] as? Int ?? 100) }, set: { value in
                var mix = data["own_mix"] as? [String: Any] ?? [:]; mix[key] = Int(value); data["own_mix"] = mix
            }), in: 0...200, step: 5, onEditingChanged: { editing in
                if !editing { Task { await writeParty(["own_mix": [key: (data["own_mix"] as? [String: Any])?[key] as? Int ?? 100]]) } }
            }).disabled(busy)
        }
    }
    @ViewBuilder private var doctor: some View {
        if let cause = diagnosis?["cause"] as? String {
            Section("Finding") {
                let titles = ["gathering": "Collecting measurements", "healthy": "No repeated problem detected", "receive_buffer_short": "Receive buffer is too small", "host_overload": "The PC is falling behind", "decode_pressure": "The decoder is under pressure", "network_jitter": "The connection is uneven", "display_pacing": "The display is presenting late"]
                Text(LocalizedStringKey(titles[cause] ?? "Collecting measurements")).font(.headline)
                Text("Based on available client and PC measurements.").font(.caption).foregroundStyle(NightjarTheme.labelSecondary)
            }
        }
        Section("Stream Doctor") {
            Text("Host measurements").font(.headline)
            if data["session_active"] as? Bool != true { Text("No active stream") }
            if let encoder = data["encoder"] as? [String: Any] {
                LabeledContent("Video Codec", value: encoder["codec"] as? String ?? "")
                LabeledContent("Bitrate", value: "\((encoder["live_bitrate_kbps"] as? Int ?? 0) / 1000) Mbps")
            }
            if let stages = data["host_stages"] as? [String: Any] {
                LabeledContent("Late frames", value: "\(stages["late_pictures"] as? Int ?? 0) / \(stages["pictures"] as? Int ?? 0)")
                LabeledContent("Stage", value: stateTitle(stages["dominant_stage"] as? String ?? "none"))
            }
        }
        Section("Try for this stream") {
            ForEach(Array((data["eligible_remedies"] as? [[String: Any]] ?? []).enumerated()), id: \.offset) { _, remedy in
                if remedy["configurable"] as? Bool == true, let id = remedy["id"] as? String, id == "bitrate_stepdown" {
                    Button("Lower bitrate") { Task { await applyRemedy(id, trial: nil) } }.disabled(busy)
                }
            }
            ForEach(Array((data["active_trials"] as? [[String: Any]] ?? []).enumerated()), id: \.offset) { _, trial in
                if trial["can_undo"] as? Bool == true, trial["remedy"] as? String == "bitrate_stepdown", let id = trial["trial_id"] as? String {
                    Button("Undo") { Task { await applyRemedy(trial["remedy"] as? String ?? "bitrate_stepdown", trial: id) } }.disabled(busy)
                }
            }
        }
    }
    @ViewBuilder private var hub: some View {
        Section("Hub profiles") {
            Text("Import a PC profile to this device, then select it in Profiles.").foregroundStyle(NightjarTheme.labelSecondary)
            if profileImported {
                Text("Profile imported. Select it in Profiles.").foregroundStyle(NightjarTheme.ok)
                Button("Profiles") { showingProfiles = true }
            }
            if rows.isEmpty && !busy { Text("No profiles") }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, profile in
                Button(profile["name"] as? String ?? "") {
                    error = settings.importHubProfile(profile); profileImported = error == nil
                }
            }
        }
    }
    @ViewBuilder private var folders: some View {
        if let folder {
            Section(folder["name"] as? String ?? "") {
                if !path.isEmpty { Button("Back") { path = (path as NSString).deletingLastPathComponent; Task { await refresh() } } }
                if folder["writable"] as? Bool == true { Button("Upload file") { importing = true }.disabled(busy) }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, entry in
                    Button {
                        let name = entry["name"] as? String ?? ""
                        let next = path.isEmpty ? name : path + "/" + name
                        if entry["directory"] as? Bool == true { path = next; Task { await refresh() } }
                        else if entry["file"] as? Bool == true { Task { await download(next, size: entry["size"] as? UInt64 ?? 0) } }
                    } label: { Label(entry["name"] as? String ?? "", systemImage: entry["directory"] as? Bool == true ? "folder" : "doc") }.disabled(busy)
                }
                Button("All folders") { self.folder = nil; path = ""; Task { await refresh() } }.disabled(busy)
            }
        } else {
            Section("Shared folders") {
                if rows.isEmpty && !busy { Text("No shared folders") }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, folder in
                    Button(folder["name"] as? String ?? "") { self.folder = folder; path = ""; Task { await refresh() } }.disabled(busy)
                }
            }
        }
        if let uploadedName { Section { LabeledContent("Uploaded", value: uploadedName) } }
        if let downloaded { Section { ShareLink(item: downloaded) { Label("Share downloaded file", systemImage: "square.and.arrow.up") } } }
    }
    private func stateTitle(_ state: String) -> String { NSLocalizedString(state.replacingOccurrences(of: "_", with: " ").capitalized, comment: "") }
    private func refresh() async {
        guard !busy else { return }; busy = true; error = nil; defer { busy = false }
        do {
            if kind == .folders, let folder { data = try await store.hostPage(uuid: host.id, request: ["op": "entries", "id": folder["id"] as? String ?? "", "path": path]) }
            else { data = try await store.hostPage(uuid: host.id, request: ["op": kind.operation]) }
            if kind == .doctor { diagnosis = controller?.diagnose(host: data) }
            if kind == .clips { status = try await store.hostPage(uuid: host.id, request: ["op": "dvr"]) }
        } catch { self.error = error.localizedDescription }
    }
    private func dvrAction(record: Bool?) async {
        guard !busy else { return }
        busy = true
        if let record { error = await store.setDvrRecording(uuid: host.id, start: record) }
        else { error = await store.saveDvrClip(uuid: host.id) }
        busy = false
        if error == nil { await refresh() }
    }
    private func moreClips(_ cursor: String) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            let next = try await store.hostPage(uuid: host.id, request: ["op": "clips", "cursor": cursor])
            data["clips"] = rows + (next["clips"] as? [[String: Any]] ?? []); data["next_cursor"] = next["next_cursor"]
        } catch { self.error = error.localizedDescription }
    }
    private func writeParty(_ write: [String: Any]) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { data = try await store.hostPage(uuid: host.id, request: ["op": "party_write", "write": write]); error = nil }
        catch {
            self.error = error.localizedDescription
            if let restored = try? await store.hostPage(uuid: host.id, request: ["op": "party"]) { data = restored }
        }
    }
    private func applyRemedy(_ remedy: String, trial: String?) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { data = try await store.hostPage(uuid: host.id, request: ["op": "doctor_apply", "action": trial == nil ? "apply" : "undo", "remedy": remedy, "trial_id": trial as Any? ?? NSNull()]); error = nil }
        catch { self.error = error.localizedDescription }
    }
    private func download(_ path: String, size: UInt64) async {
        guard !busy else { return }
        let token = HostRequestCancel(); transferCancel = token; transferProgress = -1
        busy = true; error = nil; defer { busy = false; transferCancel = nil }
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("NightjarDownloads", isDirectory: true)
            let reply = try await store.hostPage(uuid: host.id, request: ["op": "download", "id": folder?["id"] as? String ?? "", "path": path, "size": size, "directory": dir.path], cancel: token)
            if let file = reply["path"] as? String { downloaded = URL(fileURLWithPath: file) }
        } catch { self.error = error.localizedDescription }
    }
    private func upload(_ url: URL) async {
        guard !busy else { return }
        guard url.startAccessingSecurityScopedResource() else { error = String(localized: "The file could not be opened."); return }
        defer { url.stopAccessingSecurityScopedResource() }
        let token = HostRequestCancel(); transferCancel = token; transferProgress = -1
        busy = true; error = nil
        defer { transferCancel = nil }
        do {
            let remote = path.isEmpty ? url.lastPathComponent : path + "/" + url.lastPathComponent
            let reply = try await store.hostPage(uuid: host.id, request: ["op": "upload", "id": folder?["id"] as? String ?? "", "path": remote, "file": url.path], cancel: token)
            uploadedName = reply["name"] as? String
        } catch { self.error = error.localizedDescription }
        busy = false
        if error == nil { await refresh() }
    }
}
