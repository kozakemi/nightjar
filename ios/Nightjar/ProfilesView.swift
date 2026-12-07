import SwiftUI

struct StreamProfile: Codable, Identifiable {
    let id: String
    var name: String
    var values: StreamOverride
}

struct ProfilesView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var editing: StreamProfile?
    @State private var showingName = false
    @State private var name = ""
    @State private var error: String?
    @State private var overrides: OverrideScope?
    @State private var deleting: StreamProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Profiles are applied before PC and game overrides. Choose Global settings to stop using a profile.")
                .font(.callout).foregroundStyle(NightjarTheme.labelSecondary)
            Button { settings.useProfile(nil) } label: {
                Label("Global settings", systemImage: settings.activeProfileID == nil ? "checkmark.circle.fill" : "circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(GlassControlButtonStyle())
            ForEach(settings.profiles) { profile in
                VStack(alignment: .leading, spacing: 10) {
                    Button { settings.useProfile(profile.id) } label: {
                        Label(profile.name, systemImage: settings.activeProfileID == profile.id ? "checkmark.circle.fill" : "circle")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack {
                        Button("Edit settings") { overrides = .profile(id: profile.id, name: profile.name) }
                        Spacer()
                        Button("Rename") { editing = profile; name = profile.name; showingName = true }
                        Button("Delete", role: .destructive) { deleting = profile }
                    }.font(.subheadline)
                }.padding(16).glassSurface(cornerRadius: NightjarTheme.radiusGroup)
            }
            Button {
                editing = nil; name = ""; showingName = true
            } label: { Label("Create profile", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(GlassControlButtonStyle())
            if let error { Text(error).foregroundStyle(NightjarTheme.dangerText) }
        }
        .foregroundStyle(NightjarTheme.label)
        .tint(NightjarTheme.moonInk)
        .alert("Profile name", isPresented: $showingName) {
            TextField("Name", text: $name)
            Button("Save") { error = settings.saveProfile(id: editing?.id, name: name) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $overrides) { StreamOverrideSheet(scope: $0) }
        .confirmationDialog("Delete profile?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting { settings.removeProfile(deleting.id) }
                deleting = nil
            }
        }
    }
}

extension SettingsStore {
    /// Import only values this client can represent; refuse incompatible profiles as a whole.
    func importHubProfile(_ profile: [String: Any]) -> String? {
        guard let name = profile["name"] as? String, let stream = profile["stream"] as? [String: Any] else { return String(localized: "The PC returned an unreadable answer.") }
        if let problem = profileNameProblem(name) { return problem }
        var values = StreamOverride()
        let incompatible = String(localized: "This profile contains settings that iOS cannot apply yet.")
        if let width = stream["width"] as? Int, let height = stream["height"] as? Int {
            guard let resolution = StreamResolution.allCases.first(where: { $0 != .native && $0.dimensions.width == width && $0.dimensions.height == height }) else { return incompatible }
            values.resolution = resolution
        }
        if let fps = stream["fps"] as? Int { guard let rate = StreamFrameRate(rawValue: fps) else { return incompatible }; values.frameRate = rate }
        if let kbps = stream["bitrate_kbps"] as? Double {
            let rate = kbps / 1000
            guard SettingsCatalogGen.bitrateMbps.range.contains(rate) else { return incompatible }; values.bitrateMbps = rate
        }
        if let codec = stream["codec"] as? String {
            let codecs: [String: StreamCodec] = ["auto": .auto, "h264": .h264, "hevc": .hevc, "av1": .av1]
            guard let value = codecs[codec], StreamCodec.availableCases.contains(value) else { return incompatible }; values.codec = value
        }
        values.hdrEnabled = stream["hdr"] as? Bool
        if let layout = stream["audio_layout"] as? String {
            guard let value = ["stereo": AudioLayout.stereo, "5.1": .surround51, "7.1": .surround71][layout] else { return incompatible }; values.audioLayout = value
        }
        if let scale = stream["video_scaling"] as? String { guard let value = StreamScaleMode(rawValue: scale) else { return incompatible }; values.scaleMode = value }
        if let orientation = stream["orientation"] as? String { guard let value = StreamOrientationMode(rawValue: orientation) else { return incompatible }; values.orientation = value }
        if let upscaling = stream["upscaling"] as? String, !["off", "bilinear"].contains(upscaling) { return incompatible }
        if stream["resolution_scale_pct"] != nil || stream["display_matcher"] != nil || profile["input_deck_id"] != nil { return incompatible }
        let previous = Set(profiles.map(\.id))
        if let problem = saveProfile(name: name) { return problem }
        if let created = profiles.first(where: { !previous.contains($0.id) }) { setProfileValues(values, id: created.id) }
        return nil
    }
}
