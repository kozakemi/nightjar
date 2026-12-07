import SwiftUI
import UIKit
import NightjarCore

enum ControlCenterTab: String, CaseIterable, Identifiable {
    case quick
    case picture
    case audio
    case controls = "controls_pc"

    var id: String { rawValue }

    private struct TabLabel: Decodable {
        let key: String
        let title: String
    }

    private static let labels: [TabLabel] = {
        guard let json = nightjar_ios_control_center_tabs() else { return [] }
        defer { nightjar_ios_string_free(json) }
        let data = Data(String(cString: json).utf8)
        return (try? JSONDecoder().decode([TabLabel].self, from: data)) ?? []
    }()

    static var allCases: [ControlCenterTab] {
        labels.compactMap { ControlCenterTab(rawValue: $0.key) }
    }

    var title: LocalizedStringKey {
        LocalizedStringKey(Self.labels.first { $0.key == rawValue }?.title ?? rawValue)
    }
}

enum PerformanceOverlayMode: Int, CaseIterable, Identifiable {
    case off = 0
    case compact = 1
    case statistics = 2
    case debug = 3

    var id: Int { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .off: return "Off"
        case .compact: return "Compact"
        case .statistics: return "Statistics"
        case .debug: return "Debug"
        }
    }

    var next: PerformanceOverlayMode {
        PerformanceOverlayMode(rawValue: (rawValue + 1) % Self.allCases.count) ?? .off
    }
}

/// Obsidian Ruby 4-tab in-stream Control Center drawer (`Quick | Picture | Audio | Controls & PC`).
struct ControlCenterView: View {
    let selection: GameSelection
    @ObservedObject var controller: StreamController
    let effective: EffectiveStreamSettings
    @Binding var selectedTab: ControlCenterTab
    @Binding var showVirtualController: Bool
    @Binding var controllerOpacity: Double
    @Binding var overlayMode: PerformanceOverlayMode
    @Binding var liveScaleMode: StreamScaleMode
    @Binding var liveSharpness: StreamSharpness
    @Binding var liveTouchMode: TouchMode
    @Binding var streamZoom: CGFloat
    @Binding var isRecording: Bool
    @Binding var isSuspended: Bool
    var pipSupported: Bool
    var pipActive: Bool
    var onTogglePip: () -> Void
    var onOpenKeyboardBar: () -> Void
    var onOpenPcKeyboard: () -> Void
    var onEditControllerLayout: () -> Void
    var onSaveReplayClip: () -> Void
    var onToggleRecording: () -> Void
    var onToggleSuspend: () -> Void
    var onPowerAction: (PcPowerAction) -> Void
    var onDisconnect: () -> Void
    var onQuitGame: () -> Void
    var onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var store: HostStore
    @State private var features = HostFeatures()
    @State private var hostPage: HostPageKind?
    @State private var showingShortcuts = false
    @State private var confirmQuitGame = false
    @State private var pendingPower: PcPowerAction?

    var body: some View {
        ZStack {
            Color.black.opacity(0.50)
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            GeometryReader { geometry in
                let scale = effective.controlCenterScale.multiplier
                let panelWidth = max(1, min(540, (geometry.size.width - 28) / scale))
                let panelHeight = max(1, min(580, (geometry.size.height - 24) / scale))
                let dock = nightjar_ios_control_center_is_dock(
                    Float(geometry.size.width), Float(geometry.size.height),
                    UIDevice.current.userInterfaceIdiom == .pad
                )
                VStack(spacing: 0) {
                    headerBar
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 24).onEnded { drag in
                            let outward = dock ? drag.translation.width : drag.translation.height
                            let cross = dock ? drag.translation.height : drag.translation.width
                            if outward > 72 && outward > abs(cross) { onClose() }
                        })
                    tabBar
                        .padding(.top, 10)
                        .padding(.bottom, 8)

                    Divider().overlay(NightjarTheme.hairline)

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            switch selectedTab {
                            case .quick:
                                quickPage
                            case .picture:
                                picturePage
                            case .audio:
                                audioPage
                            case .controls:
                                controlsPage
                            }
                        }
                        .padding(16)
                    }
                    .frame(maxHeight: .infinity)

                    Divider().overlay(NightjarTheme.hairline)

                    footerBar
                }
                .frame(width: panelWidth, height: panelHeight)
                .background(
                    RoundedRectangle(cornerRadius: NightjarTheme.radiusPanel, style: .continuous)
                        .fill(NightjarTheme.surface.opacity(0.98))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NightjarTheme.radiusPanel, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [NightjarTheme.rimTop, NightjarTheme.rimBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: NightjarTheme.radiusPanel, style: .continuous))
                .scaleEffect(scale)
                .frame(width: panelWidth * scale, height: panelHeight * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dock ? .trailing : .bottom)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .accessibilityAction(.escape) { onClose() }
        .task { features = await store.features(uuid: selection.host.id) }
        .sheet(item: $hostPage) { page in
            NavigationStack {
                HostPageView(host: selection.host, kind: page, controller: controller)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { hostPage = nil } } }
            }
        }
        .sheet(isPresented: $showingShortcuts) { ShortcutsView(onSend: { controller.sendShortcut($0) }) }
        .alert("Quit game?", isPresented: $confirmQuitGame) {
            Button("Quit game", role: .destructive) { onQuitGame() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Close \(selection.app.name) on \(selection.host.entry.name) and end the stream?")
        }
        .alert(
            Text(pendingPower == .restart ? LocalizedStringKey("Restart PC?") : LocalizedStringKey("Shut down PC?")),
            isPresented: Binding(
                get: { pendingPower != nil },
                set: { if !$0 { pendingPower = nil } }
            )
        ) {
            Button(pendingPower == .restart ? LocalizedStringKey("Restart") : LocalizedStringKey("Shut down"), role: .destructive) {
                if let action = pendingPower {
                    pendingPower = nil
                    onPowerAction(action)
                }
            }
            Button("Cancel", role: .cancel) { pendingPower = nil }
        } message: {
            if let action = pendingPower {
                Text(action == .restart
                     ? "Restart \(selection.host.entry.name)?"
                     : "Shut down \(selection.host.entry.name)?")
            }
        }
    }

    // MARK: - Header & Tabs

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selection.app.name)
                    .font(.headline)
                    .foregroundStyle(NightjarTheme.label)
                    .lineLimit(1)
                Text(selection.host.entry.name)
                    .font(.caption)
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .lineLimit(1)
            }

            Spacer()

            telemetryPill

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(NightjarTheme.surfaceHigh))
                    .overlay(Circle().strokeBorder(NightjarTheme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(LocalizedStringKey("Close"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    private var telemetryPill: some View {
        let dims = effective.resolution.dimensions
        let fps = controller.stats.map { "\($0.fps) FPS" } ?? "-- FPS"
        let rtt = controller.stats?.rttMs.map { "\($0) ms" } ?? "-- ms"
        return HStack(spacing: 6) {
            Circle()
                .fill(healthColor)
                .frame(width: 7, height: 7)
            Text("\(dims.height)p · \(fps) · \(rtt)")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(NightjarTheme.label)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(NightjarTheme.surfaceHigh))
        .overlay(Capsule().strokeBorder(NightjarTheme.hairline, lineWidth: 1))
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(ControlCenterTab.allCases) { tab in
                let selected = selectedTab == tab
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(selected ? NightjarTheme.moonInk : NightjarTheme.labelSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(
                            Capsule()
                                .fill(selected ? NightjarTheme.rubySoft : Color.clear)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(selected ? NightjarTheme.rubyHairline : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(NightjarTheme.surfaceLow))
        .overlay(Capsule().strokeBorder(NightjarTheme.hairline, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    // MARK: - Quick Tab

    private var quickPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    tileButton(
                        title: "Controller",
                        subtitle: showVirtualController ? LocalizedStringKey("On") : LocalizedStringKey("Off"),
                        icon: "gamecontroller.fill",
                        active: showVirtualController
                    ) {
                        showVirtualController.toggle()
                    }

                    tileButton(
                        title: "Overlay",
                        subtitle: overlayMode.label,
                        icon: "gauge.with.dots.needle.67percent",
                        active: overlayMode != .off
                    ) {
                        overlayMode = overlayMode.next
                    }
                }

                HStack(spacing: 10) {
                    tileButton(
                        title: "Keyboard",
                        subtitle: LocalizedStringKey("Text & shortcuts"),
                        icon: "keyboard",
                        active: false
                    ) {
                        onOpenKeyboardBar()
                    }

                    tileButton(
                        title: "PC Keyboard",
                        subtitle: LocalizedStringKey("Full layout"),
                        icon: "keyboard.badge.ellipsis",
                        active: false
                    ) {
                        onOpenPcKeyboard()
                    }
                }
            }

            Button { showingShortcuts = true } label: {
                Label("Keyboard shortcuts", systemImage: "command").frame(maxWidth: .infinity)
            }.buttonStyle(GlassControlButtonStyle())
            if features.dvr {
                Button { hostPage = .clips } label: { Label("Instant Replay", systemImage: "film.stack").frame(maxWidth: .infinity) }
                    .buttonStyle(GlassControlButtonStyle())
            }
            sectionLabel("Stream Health")
            streamHealthCard
            if features.doctor {
                Button("Stream Doctor") { hostPage = .doctor }.buttonStyle(GlassControlButtonStyle())
            }
        }
    }

    private var streamHealthCard: some View {
        let diag = diagnosis
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(diag.color)
                    .frame(width: 8, height: 8)
                Text(diag.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.label)
                Spacer()
                if let s = controller.stats {
                    Text("\(s.frameDrops) drop · \(s.packetsRecovered) FEC")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
            Text(diag.detail)
                .font(.caption)
                .foregroundStyle(NightjarTheme.labelSecondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .fill(NightjarTheme.surfaceHigh)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
        )
    }

    // MARK: - Picture Tab

    private var picturePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            pillGroup(
                title: "Scaling mode",
                items: StreamScaleMode.allCases,
                selected: liveScaleMode,
                label: { $0.label },
                onSelect: { mode in
                    liveScaleMode = mode
                    controller.updatePresentationOptions(scaleMode: mode, sharpness: liveSharpness)
                }
            )

            pillGroup(
                title: "Image sharpening",
                items: StreamSharpness.allCases,
                selected: liveSharpness,
                label: { $0.label },
                onSelect: { level in
                    liveSharpness = level
                    controller.updatePresentationOptions(scaleMode: liveScaleMode, sharpness: level)
                }
            )

            pillGroup(
                title: "Performance overlay",
                items: PerformanceOverlayMode.allCases,
                selected: overlayMode,
                label: { $0.label },
                onSelect: { mode in
                    overlayMode = mode
                }
            )

            HStack(spacing: 10) {
                if pipSupported {
                    actionRowButton(
                        title: pipActive ? "Exit PiP" : "Picture in Picture",
                        icon: "pip.enter",
                        active: pipActive,
                        action: onTogglePip
                    )
                }

                if abs(streamZoom - 1.0) > 0.01 {
                    actionRowButton(
                        title: LocalizedStringKey("Reset Zoom (\(String(format: "%.1fx", streamZoom)))"),
                        icon: "arrow.down.right.and.arrow.up.left",
                        active: true
                    ) {
                        streamZoom = 1.0
                    }
                }
            }
        }
    }

    // MARK: - Audio Tab

    private var audioPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                tileButton(
                    title: "Stream Audio",
                    subtitle: controller.isMuted ? LocalizedStringKey("Muted") : LocalizedStringKey("Playing"),
                    icon: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    active: !controller.isMuted
                ) {
                    controller.toggleMute()
                }

                tileButton(
                    title: "Microphone",
                    subtitle: controller.isMicActive ? LocalizedStringKey("Live") : LocalizedStringKey("Muted"),
                    icon: controller.isMicActive ? "mic.fill" : "mic.slash.fill",
                    active: controller.isMicActive
                ) {
                    controller.toggleMic()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Channels")
                        .font(.subheadline)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                    Spacer()
                    Text(effective.audioLayout.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                }
                Divider().overlay(NightjarTheme.hairline)
                HStack {
                    Text("Play audio on PC")
                        .font(.subheadline)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                    Spacer()
                    Text(effective.playAudioOnPC ? LocalizedStringKey("On") : LocalizedStringKey("Off"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .fill(NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
            if features.party {
                Button("Party Audio") { hostPage = .party }.buttonStyle(GlassControlButtonStyle())
            }

        }
    }

    // MARK: - Controls & PC Tab

    private var controlsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            pillGroup(
                title: "Touch mode (this session)",
                items: TouchMode.allCases,
                selected: liveTouchMode,
                label: { $0.label },
                onSelect: { mode in
                    liveTouchMode = mode
                }
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("On-screen controller")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                    Spacer()
                    Toggle("", isOn: $showVirtualController)
                        .labelsHidden()
                        .tint(NightjarTheme.moon)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Opacity")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                        Spacer()
                        Text("\(Int((controllerOpacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(NightjarTheme.moonInk)
                    }
                    Slider(value: $controllerOpacity, in: 0.25...1.0, step: 0.05)
                        .tint(NightjarTheme.moon)
                }

                Button(action: onEditControllerLayout) {
                    Label("Edit controller layout", systemImage: "slider.horizontal.below.rectangle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.moonInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(NightjarTheme.rubySoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .fill(NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )

            if features.hub { Button("Hub profiles") { hostPage = .hub }.buttonStyle(GlassControlButtonStyle()) }
            if features.folders { Button("Shared folders") { hostPage = .folders }.buttonStyle(GlassControlButtonStyle()) }
            sectionLabel("PC & Session")
            HStack(spacing: 10) {
                if features.suspend {
                actionRowButton(
                    title: isSuspended ? "Resume Game" : "Suspend Game",
                    icon: isSuspended ? "play.circle" : "pause.circle",
                    active: isSuspended,
                    action: onToggleSuspend
                )
                }

                if features.sleep || features.restart || features.shutdown {
                Menu {
                    if features.sleep { Button("Sleep PC", systemImage: "moon.zzz.fill") { onPowerAction(.sleep) } }
                    if features.restart { Button("Restart PC", systemImage: "arrow.clockwise") { pendingPower = .restart } }
                    if features.shutdown { Button("Shut down PC", systemImage: "power", role: .destructive) { pendingPower = .shutdown } }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "power")
                        Text("PC Power")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.label)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                            .fill(NightjarTheme.surfaceHigh)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                            .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
                    )
                }
                }
            }
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(action: onDisconnect) {
                Label("Disconnect", systemImage: "xmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GlassControlButtonStyle())

            Button {
                confirmQuitGame = true
            } label: {
                Label("Quit game", systemImage: "power")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.dangerText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(NightjarTheme.dangerSoftFill))
                    .overlay(Capsule().strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Helpers

    private var healthColor: Color {
        guard let s = controller.stats else { return NightjarTheme.labelSecondary }
        if s.frameDrops > 5 || (s.rttMs ?? 0) > 80 { return NightjarTheme.dangerText }
        if s.frameDrops > 0 || (s.rttMs ?? 0) > 40 || (s.rttVarMs ?? 0) > 15 { return NightjarTheme.warn }
        return NightjarTheme.ok
    }

    private var diagnosis: (title: LocalizedStringKey, detail: LocalizedStringKey, color: Color) {
        guard let s = controller.stats else {
            return ("Measuring…", "Collecting network and decoder telemetry.", NightjarTheme.labelSecondary)
        }
        if s.frameDrops > 5 {
            return (
                "Frames dropping",
                "High frame loss detected. Try lowering bitrate or switching to 60 FPS.",
                NightjarTheme.dangerText
            )
        }
        if let rtt = s.rttMs, rtt > 60 {
            return (
                "High network latency",
                "Round-trip latency is \(rtt) ms. Move closer to your router or use 5 GHz Wi-Fi.",
                NightjarTheme.warn
            )
        }
        if let jitter = s.rttVarMs, jitter > 15 {
            return (
                "Network jitter",
                "Latency varies by ±\(jitter) ms. Background downloads or interference may affect pacing.",
                NightjarTheme.warn
            )
        }
        return (
            "Stream is healthy",
            "Steady \(s.fps) FPS with low latency and minimal packet loss.",
            NightjarTheme.ok
        )
    }

    private func sectionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(NightjarTheme.labelSecondary)
            .padding(.horizontal, 2)
    }

    private func tileButton(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        icon: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(active ? NightjarTheme.moonInk : NightjarTheme.label)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(active ? NightjarTheme.rubySoft : NightjarTheme.surfaceHighest)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(active ? NightjarTheme.moonInk : NightjarTheme.labelSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .fill(active ? NightjarTheme.rubySoft.opacity(0.65) : NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .strokeBorder(active ? NightjarTheme.rubyHairline : NightjarTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func actionRowButton(
        title: LocalizedStringKey,
        icon: String,
        active: Bool,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
                    .lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint ?? (active ? NightjarTheme.moonInk : NightjarTheme.label))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .fill(active ? NightjarTheme.rubySoft : NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .strokeBorder(active ? NightjarTheme.rubyHairline : NightjarTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func pillGroup<T: Identifiable & Equatable>(
        title: LocalizedStringKey,
        items: [T],
        selected: T,
        label: @escaping (T) -> LocalizedStringKey,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel(title)
            HStack(spacing: 6) {
                ForEach(items) { item in
                    let isSelected = item == selected
                    Button {
                        onSelect(item)
                    } label: {
                        Text(label(item))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? NightjarTheme.moonInk : NightjarTheme.labelSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? NightjarTheme.rubySoft : NightjarTheme.surfaceHigh)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(isSelected ? NightjarTheme.rubyHairline : NightjarTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Performance telemetry always sits on a dark video scrim, independent of the launcher theme.
private enum StreamHudInk {
    static let primary = Color(hex: 0xF5F7FA)
    static let secondary = Color(hex: 0xC7CDD9)
    static let accent = Color(hex: 0xFF7596)
    static let rim = Color.white.opacity(0.22)
}

/// Three-tier performance HUD (`Compact`, `Statistics`, `Debug`) matching Android's `PerformanceOverlay`.
struct StreamPerformanceHud: View {
    let mode: PerformanceOverlayMode
    let effective: EffectiveStreamSettings
    let stats: StreamStatsSnapshot?
    let onCopyDebug: (String) -> Void

    var body: some View {
        switch mode {
        case .off:
            EmptyView()
        case .compact:
            compactView
        case .statistics:
            statisticsView
        case .debug:
            debugView
        }
    }

    private var compactView: some View {
        let dims = effective.resolution.dimensions
        let fpsText = stats.map { "\($0.fps) FPS" } ?? "-- FPS"
        let rttText = stats?.rttMs.map { "\($0) ms" } ?? "-- ms"
        let dropsText = stats.map { "\($0.frameDrops) drop" } ?? "0 drop"
        return Text("\(dims.height)p · \(fpsText) · \(rttText) · \(dropsText)")
            .font(.caption2.monospacedDigit().weight(.semibold))
            .foregroundStyle(StreamHudInk.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.72)))
            .overlay(Capsule().strokeBorder(StreamHudInk.rim, lineWidth: 0.75))
    }

    private var statisticsView: some View {
        let dims = effective.resolution.dimensions
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                statPair("Video", "\(dims.width)×\(dims.height) @ \(stats?.fps ?? 0) FPS")
                statPair("RTT", stats?.rttMs.map { "\($0) ms" } ?? "--")
            }
            HStack(spacing: 10) {
                statPair("Jitter", stats?.rttVarMs.map { "±\($0) ms" } ?? "--")
                statPair("Drops", "\(stats?.frameDrops ?? 0)")
            }
            HStack(spacing: 10) {
                statPair("FEC", "\(stats?.packetsRecovered ?? 0)")
                statPair("Queues", "V:\(stats?.decodeQueueLen ?? 0) A:\(stats?.audioQueueLen ?? 0)")
            }
        }
        .font(.caption2.monospacedDigit())
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.76)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(StreamHudInk.rim, lineWidth: 0.75))
    }

    private var debugView: some View {
        let text = debugString
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("DEBUG TELEMETRY")
                    .font(.caption2.monospaced().weight(.bold))
                    .foregroundStyle(StreamHudInk.accent)
                Spacer()
                Button {
                    onCopyDebug(text)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption2)
                        .foregroundStyle(StreamHudInk.primary)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
            Text(text)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(StreamHudInk.primary)
        }
        .padding(10)
        .frame(maxWidth: 260, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(StreamHudInk.rim, lineWidth: 0.75))
    }

    private var debugString: String {
        let dims = effective.resolution.dimensions
        let fps = stats?.fps ?? 0
        let rtt = stats?.rttMs.map { "\($0) ms" } ?? "--"
        let rttVar = stats?.rttVarMs.map { "\($0) ms" } ?? "--"
        return """
        Stream: \(dims.width)x\(dims.height) @ \(effective.frameRate.rawValue) Hz (\(Int(effective.bitrateMbps)) Mbps)
        HDR: \(effective.hdrEnabled ? "On" : "Off") · YUV444: \(effective.yuv444 ? "On" : "Off")
        FPS: \(fps) · Completed: \(stats?.framesCompleted ?? 0) · Drops: \(stats?.frameDrops ?? 0)
        RTT: \(rtt) (var \(rttVar))
        Packets: \(stats?.packetsReceived ?? 0) · FEC rec: \(stats?.packetsRecovered ?? 0)
        Queue: dec=\(stats?.decodeQueueLen ?? 0) aud=\(stats?.audioQueueLen ?? 0)
        """
    }

    private func statPair(_ k: String, _ v: String) -> some View {
        HStack(spacing: 4) {
            Text(k)
                .foregroundStyle(StreamHudInk.secondary)
            Text(v)
                .fontWeight(.semibold)
                .foregroundStyle(StreamHudInk.primary)
        }
    }
}
