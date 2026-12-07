import AVFoundation
import GameController
import SwiftUI

/// Mirrors Android's `console_card_cover.xml`: 2:3 cover, status dot, and 1-line title.
struct GameCoverCard: View {
    @EnvironmentObject private var store: HostStore
    let host: HostSummary
    let app: GameApp
    var onSelect: () -> Void

    private var cover: UIImage? {
        store.cover(hostUuid: host.id, appId: app.id)
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    NightjarTheme.surfaceHigh
                    Color.clear
                        .overlay {
                            if let cover {
                                Image(uiImage: cover)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                NoArtTile(title: app.name)
                            }
                        }
                        .clipped()

                    // Bottom-right status disc (`console_marks`)
                    if app.running {
                        Circle()
                            .fill(NightjarTheme.ok)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(NightjarTheme.canvas, lineWidth: 2))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .padding(8)
                    }

                    // Bottom-left HDR badge when supported
                    if app.hdrSupported {
                        Text("HDR")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .padding(7)
                    }
                }
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.16), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )

                Text(app.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 2)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            let fav = store.isFavorite(hostUuid: host.id, appId: app.id)
            Button(fav ? LocalizedStringKey("Remove from favorites") : LocalizedStringKey("Add to favorites"),
                   systemImage: fav ? "star.slash" : "star.fill") {
                store.toggleFavorite(hostUuid: host.id, appId: app.id)
            }
        }
        .onAppear {
            store.loadCoverIfNeeded(hostUuid: host.id, appId: app.id)
        }
    }
}

/// Fallback tile when a game has no box art (`NoArtTile`).
struct NoArtTile: View {
    let title: String

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [NightjarTheme.surfaceHighest, NightjarTheme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 8) {
                Image(systemName: "gamecontroller")
                    .font(.title2)
                    .foregroundStyle(NightjarTheme.moonInk.opacity(0.8))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
            }
        }
    }
}

/// Per-PC app library (`AppViewActivity` / `app_grid_view.xml`).
struct HostAppsView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    let host: HostSummary
    @State private var selectedGame: GameSelection?

    private var apps: [GameApp] {
        store.appsByHost[host.id] ?? []
    }

    private var columns: [GridItem] {
        let count = sizeClass == .regular ? 5 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        ZStack {
            NightjarStageBackdrop()

            ScrollView {
                if store.loadingAppsHosts.contains(host.id) && apps.isEmpty {
                    ProgressView("Loading games…")
                        .tint(NightjarTheme.moonInk)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else if let error = store.appsErrorByHost[host.id], apps.isEmpty {
                    VStack(spacing: 14) {
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(NightjarTheme.dangerText)
                            .multilineTextAlignment(.center)
                        Button("Retry") {
                            Task { await store.loadApps(for: host.id) }
                        }
                        .buttonStyle(GlassControlButtonStyle())
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(apps) { app in
                            GameCoverCard(host: host, app: app) {
                                selectedGame = GameSelection(host: host, app: app)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .refreshable {
                await store.loadApps(for: host.id)
            }
        }
        .navigationTitle(store.displayName(for: host))
        .navigationBarTitleDisplayMode(.inline)

        .task {
            await store.loadApps(for: host.id)
        }
        .fullScreenCover(item: $selectedGame) { selection in
            GameDetailView(selection: selection)
        }
    }
}

/// Mirrors Android's `GameDetailActivity` (`activity_game_detail.xml` & `layout-land/activity_game_detail.xml`).
struct GameDetailView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let selection: GameSelection

    @State private var quitting = false
    @State private var streaming = false
    @State private var editingOverrides = false
    @State private var confirmSwitchFrom: GameApp?
    @State private var error: String?

    private var isLandscape: Bool { verticalSizeClass == .compact }

    private var effective: EffectiveStreamSettings {
        settings.effective(hostUuid: selection.host.id, appId: currentApp.id)
    }

    private var hasGameOverride: Bool {
        !settings.gameOverride(hostUuid: selection.host.id, appId: currentApp.id).isEmpty
    }

    private var currentApp: GameApp {
        store.appsByHost[selection.host.id]?.first(where: { $0.id == selection.app.id }) ?? selection.app
    }

    private var otherRunningApp: GameApp? {
        store.appsByHost[selection.host.id]?.first(where: { $0.running && $0.id != currentApp.id })
    }

    private var cover: UIImage? {
        store.cover(hostUuid: selection.host.id, appId: currentApp.id)
    }

    var body: some View {
        ZStack {
            // Full-bleed ambient backdrop (`detail_backdrop`), constrained so wide/tall art never expands the view.
            NightjarStageBackdrop(accentColor: store.coverAccent(hostUuid: selection.host.id, appId: currentApp.id))
            if let cover {
                Color.clear
                    .overlay {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 42)
                            .opacity(0.32)
                    }
                    .clipped()
                    .overlay(Color.black.opacity(0.45))
                    .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                // Top Back glass capsule (`detail_back`)
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NightjarTheme.label)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .glassSurface(cornerRadius: 22)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

                if isLandscape {
                    landscapeBody
                } else {
                    portraitBody
                }
            }
        }

        .onAppear {
            store.loadCoverIfNeeded(hostUuid: selection.host.id, appId: currentApp.id)
        }
        .fullScreenCover(isPresented: $streaming) {
            StreamView(selection: selection)
        }
        .sheet(isPresented: $editingOverrides) {
            StreamOverrideSheet(
                scope: .game(hostUuid: selection.host.id, appId: currentApp.id, name: currentApp.name)
            )
        }
        .alert(
            Text("A game is already running"),
            isPresented: Binding(
                get: { confirmSwitchFrom != nil },
                set: { if !$0 { confirmSwitchFrom = nil } }
            ),
            presenting: confirmSwitchFrom
        ) { _ in
            Button("Switch Game", role: .destructive) {
                confirmSwitchFrom = nil
                streaming = true
            }
            Button("Cancel", role: .cancel) {
                confirmSwitchFrom = nil
            }
        } message: { running in
            Text("Stop \(running.name) and start \(currentApp.name)?")
        }
    }

    private var portraitBody: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    posterView(width: 156, height: 234)
                        .padding(.top, 8)
                        .padding(.bottom, 18)

                    // Bottom sheet panel (`detail_sheet`), stretching to fill the bottom of the screen.
                    VStack(alignment: .leading, spacing: 14) {
                        chipsRow

                        Text(currentApp.name)
                            .font(.title.weight(.bold))
                            .foregroundStyle(NightjarTheme.label)
                            .lineLimit(3)

                        hostLabel

                        playButton
                            .padding(.top, 6)

                        HStack(spacing: 10) {
                            favoriteButton
                            if currentApp.running {
                                quitButton
                            }
                        }

                        streamProfileRow

                        errorBanner
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(alignment: .top) {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 32,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 32,
                            style: .continuous
                        )
                        .fill(NightjarTheme.surface.opacity(0.96))
                        .overlay(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 32,
                                bottomLeadingRadius: 0,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: 32,
                                style: .continuous
                            )
                            .strokeBorder(NightjarTheme.rimTop, lineWidth: 1)
                        )
                        .ignoresSafeArea(edges: .bottom)
                    }
                }
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
    }

    private var landscapeBody: some View {
        ScrollView(showsIndicators: false) {
            HStack(alignment: .top, spacing: 24) {
                posterView(width: 168, height: 252)

                VStack(alignment: .leading, spacing: 14) {
                    chipsRow

                    Text(currentApp.name)
                        .font(.title.weight(.bold))
                        .foregroundStyle(NightjarTheme.label)
                        .lineLimit(2)

                    hostLabel

                    HStack(spacing: 12) {
                        playButton
                            .frame(minWidth: 160)
                        favoriteButton
                        if currentApp.running {
                            quitButton
                        }
                    }
                    .padding(.top, 6)

                    streamProfileRow

                    errorBanner
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    private func posterView(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            NightjarTheme.surfaceHigh
            Color.clear
                .overlay {
                    if let cover {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        NoArtTile(title: currentApp.name)
                    }
                }
                .clipped()
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .strokeBorder(NightjarTheme.rimTop, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
    }

    @ViewBuilder
    private var chipsRow: some View {
        if currentApp.running || currentApp.hdrSupported {
            HStack(spacing: 8) {
                if currentApp.running {
                    detailChip("Running", dotColor: NightjarTheme.ok)
                }
                if currentApp.hdrSupported {
                    detailChip("HDR", dotColor: nil)
                }
            }
        }
    }

    private var hostLabel: some View {
        Label(store.displayName(for: selection.host), systemImage: "desktopcomputer")
            .font(.subheadline)
            .foregroundStyle(NightjarTheme.labelSecondary)
            .lineLimit(1)
    }

    private var profileLayersLabel: LocalizedStringKey {
        let hasHost = !settings.hostOverride(for: selection.host.id).isEmpty
        if hasGameOverride {
            return "Using custom game settings"
        }
        if hasHost {
            return "Using \(store.displayName(for: selection.host)) settings"
        }
        if let profile = settings.activeProfile { return "Using profile \(profile.name)" }
        return "Using global defaults"
    }

    private var controllerSummaryLabel: String {
        if let pad = GCController.controllers().first {
            return pad.vendorName ?? String(localized: "External controller")
        }
        return effective.onScreenController
            ? String(localized: "On-screen controller")
            : String(localized: "Touch & gestures")
    }

    private var streamProfileRow: some View {
        VStack(spacing: 0) {
            Button {
                editingOverrides = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Stream Settings")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                        Text(effective.summaryText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NightjarTheme.label)
                        Text(profileLayersLabel)
                            .font(.caption2)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }
                    Spacer()
                    if hasGameOverride {
                        Text("Custom")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(NightjarTheme.moonInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(NightjarTheme.rubySoft))
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
                .overlay(NightjarTheme.hairline)
                .padding(.horizontal, 14)

            Toggle(isOn: Binding(
                get: { effective.quitOnLeave },
                set: { newValue in
                    var ov = settings.gameOverride(hostUuid: selection.host.id, appId: currentApp.id)
                    ov.quitOnLeave = newValue
                    settings.setGameOverride(ov, hostUuid: selection.host.id, appId: currentApp.id)
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quit game when you leave")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(NightjarTheme.label)
                    Text("Automatically close this game when disconnecting.")
                        .font(.caption2)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
            .tint(NightjarTheme.moon)
            .padding(14)

            Divider()
                .overlay(NightjarTheme.hairline)
                .padding(.horizontal, 14)

            Button {
                editingOverrides = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Controller")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                        Text(controllerSummaryLabel)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(NightjarTheme.label)
                    }
                    Spacer()
                    Image(systemName: "gamecontroller.fill")
                        .font(.subheadline)
                        .foregroundStyle(NightjarTheme.moonInk)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup, style: .continuous)
                .fill(NightjarTheme.surfaceHigh)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup, style: .continuous)
                .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
        )
    }

    private var playButton: some View {
        Button {
            if let running = otherRunningApp {
                confirmSwitchFrom = running
            } else {
                streaming = true
            }
        } label: {
            Label(currentApp.running ? LocalizedStringKey("Resume") : LocalizedStringKey("Play"), systemImage: "play.fill")
                .frame(maxWidth: isLandscape ? nil : .infinity)
        }
        .buttonStyle(RubyPlayButtonStyle())
    }

    private var favoriteButton: some View {
        let fav = store.isFavorite(hostUuid: selection.host.id, appId: currentApp.id)
        return Button {
            store.toggleFavorite(hostUuid: selection.host.id, appId: currentApp.id)
        } label: {
            Label(
                fav ? LocalizedStringKey("Favorited") : LocalizedStringKey("Favorite"),
                systemImage: fav ? "star.fill" : "star"
            )
            .frame(maxWidth: isLandscape ? nil : .infinity)
        }
        .buttonStyle(GlassControlButtonStyle())
    }

    private var quitButton: some View {
        Button {
            quitting = true
            error = nil
            Task {
                error = await store.quitRunningApp(hostUuid: selection.host.id)
                quitting = false
            }
        } label: {
            HStack {
                if quitting { ProgressView().tint(NightjarTheme.label) }
                Label("Quit game", systemImage: "xmark.circle")
            }
            .frame(maxWidth: isLandscape ? nil : .infinity)
        }
        .buttonStyle(GlassControlButtonStyle())
        .disabled(quitting)
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let error {
            Text(error)
                .font(.footnote)
                .foregroundStyle(NightjarTheme.dangerText)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NightjarTheme.dangerSoftFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1)
                )
        }
    }

    private func detailChip(_ title: LocalizedStringKey, dotColor: Color?) -> some View {
        HStack(spacing: 6) {
            if let dotColor {
                Circle().fill(dotColor).frame(width: 7, height: 7)
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(NightjarTheme.label)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(NightjarTheme.surfaceHigh))
        .overlay(Capsule().strokeBorder(NightjarTheme.hairline, lineWidth: 1))
    }
}

/// Full-screen VideoToolbox + Metal streaming view with connecting curtain and disconnect pill.
struct StreamView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    let selection: GameSelection

    @StateObject private var controller = StreamController()
    @StateObject private var pip = StreamPipController()
    @State private var externalDisplay = ExternalDisplayManager()
    @State private var showControls = false
    @State private var controlCenterTab: ControlCenterTab = .quick
    @State private var showKeyboard = false
    @State private var showPcKeyboard = false
    @State private var showVirtualController = false
    @State private var controllerOpacity = 0.8
    @State private var editingControllerLayout = false
    @State private var overlayMode: PerformanceOverlayMode = .off
    @State private var liveScaleMode: StreamScaleMode = .fit
    @State private var liveSharpness: StreamSharpness = .low
    @State private var liveTouchMode: TouchMode = .trackpad
    @State private var streamZoom: CGFloat = 1.0
    @State private var userDisconnected = false
    @State private var reconnectAttempt = 0
    @State private var reconnecting = false
    @State private var isRecording = false
    @State private var isSuspended = false
    @State private var actionNotice: String?

    private var effective: EffectiveStreamSettings {
        settings.effective(hostUuid: selection.host.id, appId: selection.app.id)
    }

    private var anyKeyboardVisible: Bool {
        showKeyboard || showPcKeyboard
    }

    private let edgeSwipeWidth: CGFloat = 36
    private let edgeSwipeThreshold: CGFloat = 28

    var body: some View {
        ZStack {
            NightjarTheme.canvas.ignoresSafeArea()

            MetalVideoView(renderer: controller.renderer)
                .scaleEffect(streamZoom)
                .ignoresSafeArea()

            if controller.isReceivingVideo && controller.errorMessage == nil {
                StreamCursorOverlay(
                    cursor: controller.cursor,
                    scaleMode: liveScaleMode,
                    zoom: streamZoom
                )
            }

            PipLayerHostView(layer: pip.displayLayer)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)

            if controller.isReceivingVideo && controller.errorMessage == nil && !showControls && !anyKeyboardVisible && !editingControllerLayout {
                StreamTouchpadView(
                    touchMode: liveTouchMode,
                    videoSize: controller.videoSize,
                    scaleMode: liveScaleMode,
                    zoom: streamZoom,
                    sensitivity: effective.trackpadSensitivity,
                    invertScroll: effective.invertScroll,
                    onMove: { dx, dy in controller.sendMouseMove(dx: dx, dy: dy) },
                    onPosition: { x, y, w, h in controller.sendMousePosition(x: x, y: y, width: w, height: h) },
                    onButton: { btn, down in controller.sendMouseButton(btn, down: down) },
                    onScroll: { amount in controller.sendHighResScroll(amount) },
                    onTouch: { ev, pid, x, y, p, maj, min, rot in
                        controller.sendTouch(event: ev, pointerId: pid, x: x, y: y, pressure: p, major: maj, minor: min, rotation: rot)
                    },
                    onThreeFingerTap: {
                        showControls = true
                    }
                )
                .ignoresSafeArea()
            }

            if (showVirtualController || editingControllerLayout) && controller.isReceivingVideo && controller.errorMessage == nil && !anyKeyboardVisible {
                VirtualControllerOverlay(
                    opacity: controllerOpacity,
                    vibrateOnPress: effective.vibrateOnScreenControls,
                    isEditing: editingControllerLayout,
                    onDoneEditing: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            editingControllerLayout = false
                        }
                    }
                ) { state in
                    controller.sendController(state)
                }
            }

            // Left and right screen-edge swipe zones to reveal Control Center.
            if controller.isReceivingVideo && controller.errorMessage == nil && !showControls && !anyKeyboardVisible && !editingControllerLayout {
                HStack(spacing: 0) {
                    edgeSwipeZone(fromLeft: true)
                    Spacer()
                    edgeSwipeZone(fromLeft: false)
                }
                .ignoresSafeArea()
            }

            // Launch Curtain: cover art, ambient backdrop, orbital ring, stage text, and Cancel.
            if (!controller.isReceivingVideo || controller.curtain?.down == true) && (controller.errorMessage == nil || reconnecting) {
                launchCurtain
            }

            if let error = controller.errorMessage, !reconnecting {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(NightjarTheme.dangerText)
                    Text("Stream ended")
                        .font(.headline)
                        .foregroundStyle(NightjarTheme.label)
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(NightjarTheme.dangerText)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("Close") {
                            userDisconnected = true
                            controller.stop()
                            dismiss()
                        }
                        .buttonStyle(GlassControlButtonStyle())

                        Button("Reconnect") {
                            reconnectAttempt = 0
                            reconnecting = true
                            controller.reconnect(
                                hostsHandle: store.rawHandle,
                                hostUuid: selection.host.id,
                                appId: selection.app.id,
                                settings: effective
                            )
                            reconnecting = false
                        }
                        .buttonStyle(RubyPlayButtonStyle())
                    }
                }
                .padding(24)
                .frame(maxWidth: 340)
                .glassSurface(cornerRadius: NightjarTheme.radiusPanel)
            }

            if showControls && controller.errorMessage == nil {
                ControlCenterView(
                    selection: selection,
                    controller: controller,
                    effective: effective,
                    selectedTab: $controlCenterTab,
                    showVirtualController: $showVirtualController,
                    controllerOpacity: $controllerOpacity,
                    overlayMode: $overlayMode,
                    liveScaleMode: $liveScaleMode,
                    liveSharpness: $liveSharpness,
                    liveTouchMode: $liveTouchMode,
                    streamZoom: $streamZoom,
                    isRecording: $isRecording,
                    isSuspended: $isSuspended,
                    pipSupported: pip.isSupported,
                    pipActive: pip.isActive,
                    onTogglePip: { pip.toggle() },
                    onOpenKeyboardBar: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls = false
                            showPcKeyboard = false
                            showKeyboard = true
                        }
                    },
                    onOpenPcKeyboard: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls = false
                            showKeyboard = false
                            showPcKeyboard = true
                        }
                    },
                    onEditControllerLayout: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls = false
                            showVirtualController = true
                            editingControllerLayout = true
                        }
                    },
                    onSaveReplayClip: {
                        Task {
                            if let err = await store.saveDvrClip(uuid: selection.host.id) {
                                showNotice(err)
                            } else {
                                showNotice(String(localized: "Saved replay clip."))
                            }
                        }
                    },
                    onToggleRecording: {
                        let next = !isRecording
                        Task {
                            if let err = await store.setDvrRecording(uuid: selection.host.id, start: next) {
                                showNotice(err)
                            } else {
                                isRecording = next
                                showNotice(next ? String(localized: "Recording started.") : String(localized: "Recording saved."))
                            }
                        }
                    },
                    onToggleSuspend: {
                        let next = !isSuspended
                        Task {
                            if let err = await store.setGameSuspended(uuid: selection.host.id, suspend: next) {
                                showNotice(err)
                            } else {
                                isSuspended = next
                                showNotice(next ? String(localized: "Game suspended.") : String(localized: "Game resumed."))
                            }
                        }
                    },
                    onPowerAction: { action in
                        Task {
                            if let err = await store.power(uuid: selection.host.id, action: action) {
                                showNotice(err)
                            } else {
                                showNotice(String(localized: "Sent power request to \(selection.host.entry.name)."))
                            }
                        }
                    },
                    onDisconnect: { disconnectStream() },
                    onQuitGame: {
                        userDisconnected = true
                        controller.stop()
                        let hostUuid = selection.host.id
                        Task { @MainActor in
                            _ = await store.quitRunningApp(hostUuid: hostUuid)
                        }
                        dismiss()
                    },
                    onClose: {
                        showControls = false
                    }
                )
            }

            if overlayMode != .off && controller.isReceivingVideo && controller.errorMessage == nil {
                StreamPerformanceHud(
                    mode: overlayMode,
                    effective: effective,
                    stats: controller.stats
                ) { debugText in
                    UIPasteboard.general.string = debugText
                    showNotice(String(localized: "Copied telemetry to clipboard."))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: effective.overlayPosition.alignment)
                .allowsHitTesting(overlayMode == .debug)
            }

            if let actionNotice {
                VStack {
                    Text(actionNotice)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassSurface(cornerRadius: 18)
                        .padding(.top, 16)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if showKeyboard && controller.errorMessage == nil {
                VStack {
                    Spacer()
                    StreamKeyboardBar(
                        onSendText: { controller.sendText($0) },
                        onKey: { vk, down, mods in controller.sendKey(vk: vk, down: down, modifiers: mods) },
                        onTapKey: { vk, mods in controller.tapKey(vk: vk, modifiers: mods) },
                        onClose: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showKeyboard = false
                            }
                        }
                    )
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showPcKeyboard && controller.errorMessage == nil {
                VStack {
                    Spacer()
                    PcKeyboardView(
                        onKey: { vk, down, mods in controller.sendKey(vk: vk, down: down, modifiers: mods) },
                        onTapKey: { vk, mods in controller.tapKey(vk: vk, modifiers: mods) },
                        onClose: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showPcKeyboard = false
                            }
                        },
                        keyScale: CGFloat(effective.pcKeyboardSizePercent / 50.0)
                    )
                    .opacity(effective.pcKeyboardOpacityPercent / 100.0)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .statusBarHidden(controller.isReceivingVideo)
        .persistentSystemOverlays(controller.isReceivingVideo ? .hidden : .automatic)
        .onAppear {
            controller.onQuitCombo = { disconnectStream() }
            OrientationLock.setStreamOrientation(effective.orientation)
            store.recordPlayed(hostUuid: selection.host.id, appId: selection.app.id)
            showVirtualController = effective.onScreenController && !(effective.autoHideOnScreenControls && !GCController.controllers().isEmpty)
            controllerOpacity = effective.onScreenControllerOpacity
            overlayMode = effective.showPerformanceOverlay ? .compact : .off
            liveScaleMode = effective.scaleMode
            liveSharpness = effective.sharpness
            liveTouchMode = effective.touchMode
            let pipRef = pip
            controller.renderer.onPixelBuffer = { pb in
                pipRef.enqueue(pixelBuffer: pb)
            }
            externalDisplay.start(renderer: controller.renderer, enabled: effective.useExternalDisplay)
            controller.start(
                hostsHandle: store.rawHandle,
                hostUuid: selection.host.id,
                appId: selection.app.id,
                settings: effective
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            if effective.autoHideOnScreenControls && !editingControllerLayout {
                showVirtualController = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            if effective.autoHideOnScreenControls && effective.onScreenController && GCController.controllers().isEmpty {
                showVirtualController = true
            }
        }
        .onDisappear {
            OrientationLock.restoreDefault()
            externalDisplay.stop()
            controller.renderer.onPixelBuffer = nil
            controller.stop()
        }
        .onChange(of: controller.isReceivingVideo) { _, receiving in
            if receiving {
                reconnectAttempt = 0
                reconnecting = false
                withAnimation(.easeInOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
        .onChange(of: controller.ended) { _, ended in
            guard ended else { return }
            if controller.errorMessage == nil {
                controller.stop()
                dismiss()
                return
            }
            if !userDisconnected && effective.autoRecoverStream && reconnectAttempt < 3 {
                reconnectAttempt += 1
                reconnecting = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !userDisconnected else { return }
                    controller.reconnect(
                        hostsHandle: store.rawHandle,
                        hostUuid: selection.host.id,
                        appId: selection.app.id,
                        settings: effective
                    )
                    reconnecting = false
                }
            }
        }
    }

    private func disconnectStream() {
        userDisconnected = true
        controller.stop()
        if effective.quitOnLeave {
            let hostUuid = selection.host.id
            Task { @MainActor in
                _ = await store.quitRunningApp(hostUuid: hostUuid)
            }
        }
        dismiss()
    }

    private func showNotice(_ text: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            actionNotice = text
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if actionNotice == text {
                withAnimation(.easeInOut(duration: 0.2)) {
                    actionNotice = nil
                }
            }
        }
    }

    private var launchCurtain: some View {
        let cover = store.cover(hostUuid: selection.host.id, appId: selection.app.id)
        return ZStack {
            NightjarStageBackdrop()
            if let cover {
                Color.clear
                    .overlay {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 44)
                            .opacity(0.35)
                    }
                    .clipped()
                    .overlay(Color.black.opacity(0.5))
                    .ignoresSafeArea()
            }

            VStack(spacing: 18) {
                Spacer()

                ZStack {
                    Color.clear
                        .overlay {
                            if let cover {
                                Image(uiImage: cover)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                NoArtTile(title: selection.app.name)
                            }
                        }
                        .clipped()
                }
                .frame(width: 132, height: 198)
                .clipShape(RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                        .strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1.5)
                )
                .shadow(color: NightjarTheme.moon.opacity(0.28), radius: 22, y: 6)

                VStack(spacing: 6) {
                    Text(selection.app.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(NightjarTheme.label)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(NightjarTheme.moonInk)
                            .scaleEffect(0.85)
                        Text(reconnecting ? LocalizedStringKey("Reconnecting…") : LocalizedStringKey(controller.curtain?.stage ?? controller.stageText))
                            .font(.subheadline)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }
                }
                .padding(.horizontal, 24)

                Spacer()

                if let attention = controller.curtain?.attention {
                    VStack(spacing: 6) {
                        Text(NSLocalizedString(attention.text, comment: "").replacingOccurrences(of: "{}", with: attention.launcher)).font(.headline)
                        if !attention.title.isEmpty { Text(attention.title).font(.callout) }
                    }
                    .foregroundStyle(NightjarTheme.label)
                    .padding(16).glassSurface(cornerRadius: NightjarTheme.radiusGroup)
                }
                if controller.curtain?.dismissible == true {
                    Button("Show PC screen") {
                        let notify = controller.updateCurtain(action: 2)
                        if notify { Task { _ = try? await store.hostPage(uuid: selection.host.id, request: ["op": "curtain_dismiss"]) } }
                    }.buttonStyle(RubyPlayButtonStyle())
                }
                Button("Cancel") {
                    userDisconnected = true
                    controller.stop()
                    dismiss()
                }
                .buttonStyle(GlassControlButtonStyle())
                .padding(.bottom, 28)
            }
        }
    }

    private func edgeSwipeZone(fromLeft: Bool) -> some View {
        Color.clear
            .frame(width: 44)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 16, coordinateSpace: .local)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > abs(dy) else { return }
                        let valid = fromLeft ? (dx >= edgeSwipeThreshold) : (dx <= -edgeSwipeThreshold)
                        if valid {
                            showControls = true
                        }
                    }
            )
    }
}

private struct PipLayerHostView: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        layer.frame = uiView.bounds
    }
}

private struct StreamCursorOverlay: View {
    @ObservedObject var cursor: StreamCursorModel
    var scaleMode: StreamScaleMode
    var zoom: CGFloat

    var body: some View {
        if cursor.visible {
            GeometryReader { geo in
                let rect = streamVideoRect(
                    in: geo.size,
                    videoSize: cursor.videoSize,
                    scaleMode: scaleMode,
                    zoom: zoom
                )
                let px = rect.minX + cursor.position.x * rect.width
                let py = rect.minY + cursor.position.y * rect.height
                Group {
                    if let img = cursor.image {
                        Image(uiImage: img)
                            .resizable()
                            .frame(width: img.size.width, height: img.size.height)
                            .offset(
                                x: px - cursor.hotspot.x,
                                y: py - cursor.hotspot.y
                            )
                    } else {
                        Image(systemName: "cursorarrow")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.8), radius: 2)
                            .position(x: px, y: py)
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}
