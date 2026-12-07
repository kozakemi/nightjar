import GameController
import SwiftUI
import UIKit
import NightjarCore

enum NightjarTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case pcs = "PCs"
    case settings = "Settings"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .home: return "Home"
        case .pcs: return "PCs"
        case .settings: return "Settings"
        }
    }

    var searchPrompt: LocalizedStringKey {
        switch self {
        case .home: return "Search games…"
        case .pcs: return "Search PCs…"
        case .settings: return "Search…"
        }
    }

    var icon: String {
        switch self {
        case .home: return "gamecontroller"
        case .pcs: return "desktopcomputer"
        case .settings: return "gearshape.fill"
        }
    }
}

extension HostSummary {
    var isOnline: Bool {
        state.caseInsensitiveCompare("Online") == .orderedSame
    }
}

@MainActor
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown

    static func setStreamOrientation(_ mode: StreamOrientationMode) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let target: UIInterfaceOrientationMask
        switch mode {
        case .auto:
            target = isPad ? .all : .landscape
        case .landscape:
            target = .landscape
        case .portrait:
            target = .portrait
        case .rotate:
            target = isPad ? .all : .allButUpsideDown
        }
        apply(target)
    }

    static func restoreDefault() {
        let target: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        apply(target)
    }

    private static func apply(_ target: UIInterfaceOrientationMask) {
        mask = target
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
        }
    }
}

final class NightjarAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

@main
struct NightjarApp: App {
    @UIApplicationDelegateAdaptor(NightjarAppDelegate.self) private var appDelegate
    @StateObject private var store = HostStore()
    @StateObject private var settings = SettingsStore()
    @StateObject private var pinStore = PinLockStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                    .environmentObject(store)
                    .environmentObject(settings)
                    .environmentObject(pinStore)
                if pinStore.isLocked {
                    PinLockGateView(pinStore: pinStore)
                        .transition(.opacity)
                }
            }

            .background {
                AppAppearanceBridge(preference: settings.themeMode).frame(width: 0, height: 0)
            }
            .task { store.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    pinStore.lockIfEnabled()
                }
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab: NightjarTab = .home
    @State private var didPickInitialTab = false
    @AppStorage("nightjar.home.host") private var selectedHomeHostUuid = ""
    @State private var showingHomeViewOptions = false
    @State private var groupByCollection = false
    @State private var homeAmbientColor: Color? = nil
    @State private var homeArtwork: UIImage?
    @State private var controllerConnected = !GCController.controllers().isEmpty
    @State private var adding = false
    @State private var pairing: HostSummary?
    @State private var browsingHost: HostSummary?
    @State private var selectedGame: GameSelection?
    @State private var settingsDetailShown = false
    @State private var settingsSearchRequested = false
    @State private var settingsSearchRequestID = UUID()
    @State private var searching = false
    @State private var searchQuery = ""

    private var isWide: Bool { sizeClass == .regular }
    private var pairedHosts: [HostSummary] { store.hosts.filter { $0.paired } }
    private var selectedHomeHost: HostSummary? {
        pairedHosts.first { $0.id == selectedHomeHostUuid } ?? pairedHosts.first
    }
    private var homeAvailable: Bool {
        pairedHosts.contains { !(store.appsByHost[$0.id] ?? []).isEmpty }
    }
    private var visibleTabs: [NightjarTab] {
        (homeAvailable || tab == .home) ? NightjarTab.allCases : [.pcs, .settings]
    }

    var body: some View {
        ZStack {
            NightjarStageBackdrop(accentColor: tab == .home ? homeAmbientColor : nil,
                                  artwork: tab == .home ? homeArtwork : nil)

            VStack(spacing: 0) {
                topChrome
                if store.localNetworkDenied {
                    localNetworkBanner
                }

                Group {
                    switch tab {
                    case .home:
                        HomeView(
                            searchQuery: searchQuery,
                            selectedHostUuid: .constant(selectedHomeHost?.id),
                            groupByCollection: $groupByCollection,
                            ambientColor: $homeAmbientColor,
                            onOpenPCs: { tab = .pcs },
                            onSelectGame: { selectedGame = $0 },
                            onHeroArtwork: { homeArtwork = $0 }
                        )
                    case .pcs:
                        PcsView(
                            searchQuery: searchQuery,
                            onAdd: { adding = true },
                            onPair: { pairing = $0 },
                            onOpenApps: { browsingHost = $0 },
                            onResume: { selectedGame = $0 }
                        )
                    case .settings:
                        SettingsView(searchQuery: $searchQuery, searchRequested: $settingsSearchRequested,
                                     searchRequestID: settingsSearchRequestID,
                                     onDetailChange: { settingsDetailShown = $0 })
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if !isWide {
                VStack(spacing: 8) {
                    Spacer()
                    if controllerConnected {
                        controllerHintPill
                    }
                    floatingBottomBar
                }
            }
        }
        .onAppear {
            if !didPickInitialTab {
                didPickInitialTab = true
                switch settings.startScreen {
                case .home:
                    tab = .home
                case .pcs:
                    tab = .pcs
                case .auto:
                    tab = homeAvailable ? .home : .pcs
                }
            }
            bindShellControllerNav()
        }
        .onChange(of: pairedHosts.map(\.id), initial: true) { _, ids in
            // Startup may briefly have no hosts; retain the saved choice until hosts load.
            if let first = ids.first, !ids.contains(selectedHomeHostUuid) {
                selectedHomeHostUuid = first
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            controllerConnected = !GCController.controllers().isEmpty
            bindShellControllerNav()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            controllerConnected = !GCController.controllers().isEmpty
        }
        .sheet(isPresented: $showingHomeViewOptions) {
            HomeViewOptions(selectedHostUuid: selectedHomeHost?.id)
        }
        .sheet(isPresented: $adding) {
            AddHostView { host in
                if !host.paired {
                    pairing = host
                }
            }
        }
        .sheet(item: $pairing) { PairingMethodView(host: $0) }
        .sheet(item: $browsingHost) { host in
            NavigationStack {
                HostAppsView(host: host)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { browsingHost = nil }
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
            }

        }
        .fullScreenCover(item: $selectedGame) { selection in
            GameDetailView(selection: selection)
        }
    }

    @ViewBuilder
    private var topChrome: some View {
        if tab == .settings && settingsDetailShown && !isWide {
            EmptyView()
        } else if searching {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(NightjarTheme.labelSecondary)
                    TextField(tab.searchPrompt, text: $searchQuery)
                        .foregroundStyle(NightjarTheme.label)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .glassSurface(cornerRadius: 24)

                Button {
                    searching = false
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                        .frame(width: 48, height: 48)
                        .glassSurface(cornerRadius: 24)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 6)
        } else if isWide {
            // Mirrors Android wide/handheld top row: tabs + home PC/view controls + add + search
            HStack(spacing: 12) {
                shellTabs(compact: true)
                    .frame(maxWidth: 420)
                Spacer()
                if tab == .home && !pairedHosts.isEmpty {
                    homePcFilterMenu
                    homeViewModeMenu
                }
                if tab == .pcs {
                    Button {
                        adding = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(NightjarTheme.label)
                            .frame(width: 48, height: 48)
                            .glassSurface(cornerRadius: 24)
                    }
                }
                Button {
                    if tab == .settings {
                        settingsSearchRequested = true
                        settingsSearchRequestID = UUID()
                    }
                    else { searching = true }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                        .frame(width: 48, height: 48)
                        .glassSurface(cornerRadius: 24)
                }
                .accessibilityLabel(Text("Search"))
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)
        } else {
            // Home selects a specific PC; the aggregate All PCs choice is intentionally absent.
            HStack(spacing: 8) {
                if tab == .home && !pairedHosts.isEmpty {
                    homePcFilterMenu
                    Spacer()
                    homeViewModeMenu
                } else {
                    Text(tab.title)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(NightjarTheme.label)
                    Spacer()
                }
                if tab == .pcs {
                    Button {
                        adding = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(NightjarTheme.label)
                            .frame(width: 44, height: 44)
                            .glassSurface(cornerRadius: 22)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 4)
        }
    }

    private var homePcFilterMenu: some View {
        Menu {
            ForEach(pairedHosts) { host in
                Button {
                    selectedHomeHostUuid = host.id
                } label: {
                    if selectedHomeHost?.id == host.id {
                        Label(store.displayName(for: host), systemImage: "checkmark")
                    } else {
                        Text(store.displayName(for: host))
                    }
                }
            }
        } label: {
            if let host = selectedHomeHost {
                HStack(spacing: 7) {
                    Circle()
                        .fill(host.isOnline ? NightjarTheme.ok : NightjarTheme.offline)
                        .frame(width: 8, height: 8)
                    Text(store.displayName(for: host))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NightjarTheme.label)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .glassSurface(cornerRadius: 22)
            }
        }
    }

    private var homeViewModeMenu: some View {
        Button { showingHomeViewOptions = true } label: {
            Image(systemName: "square.grid.2x2")
                .font(.body.weight(.semibold))
                .foregroundStyle(NightjarTheme.label)
                .frame(width: 44, height: 44)
                .glassSurface(cornerRadius: 22)
        }
        .accessibilityLabel(LocalizedStringKey("View"))
    }

    private var controllerHintPill: some View {
        Text("Controller connected · LB/RB Tabs · B Back")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(NightjarTheme.labelSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .glassSurface(cornerRadius: 14)
    }

    private func bindShellControllerNav() {
        for controller in GCController.controllers() {
            guard let gp = controller.extendedGamepad else { continue }
            gp.leftShoulder.pressedChangedHandler = { _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    guard selectedGame == nil, browsingHost == nil else { return }
                    let all = visibleTabs
                    if let idx = all.firstIndex(of: tab) {
                        tab = all[(idx - 1 + all.count) % all.count]
                    }
                }
            }
            gp.rightShoulder.pressedChangedHandler = { _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    guard selectedGame == nil, browsingHost == nil else { return }
                    let all = visibleTabs
                    if let idx = all.firstIndex(of: tab) {
                        tab = all[(idx + 1) % all.count]
                    }
                }
            }
            gp.buttonB.pressedChangedHandler = { _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    if searching {
                        searching = false
                        searchQuery = ""
                    }
                }
            }
        }
    }

    private var floatingBottomBar: some View {
        HStack(spacing: 10) {
            shellTabs(compact: false)
            Button {
                if tab == .settings {
                        settingsSearchRequested = true
                        settingsSearchRequestID = UUID()
                    }
                else { searching = true }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(NightjarTheme.label)
                    .frame(width: NightjarTheme.tabBarHeight, height: NightjarTheme.tabBarHeight)
                    .glassSurface(cornerRadius: NightjarTheme.tabBarHeight / 2)
            }
            .accessibilityLabel(Text("Search"))
        }
        .padding(.horizontal, 16)
        // The parent already stops at the bottom safe area, clear of the home indicator.
    }

    private func shellTabs(compact: Bool) -> some View {
        let height: CGFloat = compact ? 48 : NightjarTheme.tabBarHeight
        return HStack(spacing: 4) {
            ForEach(visibleTabs) { item in
                let selected = tab == item
                Button {
                    tab = item
                    searching = false
                    settingsSearchRequested = false
                    searchQuery = ""
                } label: {
                    Group {
                        if compact {
                            HStack(spacing: 6) {
                                Image(systemName: item.icon)
                                    .font(.subheadline.weight(.semibold))
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                            }
                        } else {
                            VStack(spacing: 3) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 18, weight: .semibold))
                                Text(item.title)
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                    }
                    .foregroundStyle(selected ? NightjarTheme.moonInk : NightjarTheme.label)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .padding(5)
        .frame(height: height)
        .glassSurface(cornerRadius: height / 2)
    }

    private var localNetworkBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(NightjarTheme.dangerText)
            VStack(alignment: .leading, spacing: 2) {
                Text("Local Network access is off")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.label)
                Text("Allow access in Settings to find and stream from your PC.")
                    .font(.caption)
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
            Spacer()
            Button("Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(NightjarTheme.dangerText)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .fill(NightjarTheme.dangerSoftFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}
