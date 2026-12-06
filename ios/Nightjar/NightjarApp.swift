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
        case .home: return "house.fill"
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
            .preferredColorScheme(settings.themeMode.colorScheme)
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
    @State private var selectedHostFilter: String? = nil
    @State private var groupByCollection = false
    @State private var homeAmbientColor: Color? = nil
    @State private var controllerConnected = !GCController.controllers().isEmpty
    @State private var adding = false
    @State private var pairing: HostSummary?
    @State private var browsingHost: HostSummary?
    @State private var selectedGame: GameSelection?
    @State private var searching = false
    @State private var searchQuery = ""

    private var isWide: Bool { sizeClass == .regular }
    private var pairedHosts: [HostSummary] { store.hosts.filter { $0.paired } }

    var body: some View {
        ZStack {
            NightjarStageBackdrop(accentColor: tab == .home ? homeAmbientColor : nil)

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
                            selectedHostUuid: $selectedHostFilter,
                            groupByCollection: $groupByCollection,
                            ambientColor: $homeAmbientColor,
                            onOpenPCs: { tab = .pcs },
                            onSelectGame: { selectedGame = $0 }
                        )
                    case .pcs:
                        PcsView(
                            searchQuery: searchQuery,
                            onAdd: { adding = true },
                            onPair: { pairing = $0 },
                            onOpenApps: { browsingHost = $0 }
                        )
                    case .settings:
                        SettingsView()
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
        .id(settings.themeMode)
        .onAppear {
            if !didPickInitialTab {
                didPickInitialTab = true
                switch settings.startScreen {
                case .home:
                    tab = .home
                case .pcs:
                    tab = .pcs
                case .auto:
                    tab = pairedHosts.isEmpty ? .pcs : .home
                }
            }
            bindShellControllerNav()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            controllerConnected = !GCController.controllers().isEmpty
            bindShellControllerNav()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            controllerConnected = !GCController.controllers().isEmpty
        }
        .sheet(isPresented: $adding) {
            AddHostView { host in
                if !host.paired {
                    pairing = host
                }
            }
        }
        .sheet(item: $pairing) { PairView(host: $0) }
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
            .preferredColorScheme(settings.themeMode.colorScheme)
        }
        .fullScreenCover(item: $selectedGame) { selection in
            GameDetailView(selection: selection)
        }
    }

    @ViewBuilder
    private var topChrome: some View {
        if searching {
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
                if tab != .settings {
                    Button {
                        searching = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(NightjarTheme.label)
                            .frame(width: 48, height: 48)
                            .glassSurface(cornerRadius: 24)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)
        } else {
            // Phone top header: screen title + PC/View capsules on Home or Add PC capsule on PCs
            HStack(spacing: 8) {
                Text(tab.title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(NightjarTheme.label)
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
        let activeHost = pairedHosts.first(where: { $0.id == selectedHostFilter })
        return Menu {
            Button {
                selectedHostFilter = nil
            } label: {
                if selectedHostFilter == nil {
                    Label("All PCs", systemImage: "checkmark")
                } else {
                    Text("All PCs")
                }
            }
            Divider()
            ForEach(pairedHosts) { host in
                Button {
                    selectedHostFilter = host.id
                } label: {
                    if selectedHostFilter == host.id {
                        Label(host.entry.name, systemImage: "checkmark")
                    } else {
                        Text(host.entry.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                if let activeHost {
                    Circle()
                        .fill(activeHost.isOnline ? NightjarTheme.ok : NightjarTheme.offline)
                        .frame(width: 8, height: 8)
                    Text(activeHost.entry.name)
                        .lineLimit(1)
                } else {
                    Image(systemName: "desktopcomputer")
                        .font(.caption.weight(.semibold))
                    Text("All PCs")
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NightjarTheme.label)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .frame(maxWidth: 170)
            .glassSurface(cornerRadius: 22)
        }
    }

    private var homeViewModeMenu: some View {
        Menu {
            Section("Layout") {
                ForEach(HomeViewLayout.allCases) { layout in
                    Button {
                        settings.homeViewLayout = layout
                    } label: {
                        if settings.homeViewLayout == layout {
                            Label(layout.label, systemImage: "checkmark")
                        } else {
                            Label(layout.label, systemImage: layout.icon)
                        }
                    }
                }
            }
            Section("Card size") {
                ForEach(HomeCardSize.allCases) { sz in
                    Button {
                        settings.homeCardSize = sz
                    } label: {
                        if settings.homeCardSize == sz {
                            Label(sz.label, systemImage: "checkmark")
                        } else {
                            Text(sz.label)
                        }
                    }
                }
            }
            Section("Grouping") {
                Toggle("By collection", isOn: $groupByCollection)
            }
        } label: {
            Image(systemName: settings.homeViewLayout.icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(NightjarTheme.label)
                .frame(width: 44, height: 44)
                .glassSurface(cornerRadius: 22)
        }
        .accessibilityLabel(LocalizedStringKey("View options"))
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
                    let all = NightjarTab.allCases
                    if let idx = all.firstIndex(of: tab) {
                        tab = all[(idx - 1 + all.count) % all.count]
                    }
                }
            }
            gp.rightShoulder.pressedChangedHandler = { _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    guard selectedGame == nil, browsingHost == nil else { return }
                    let all = NightjarTab.allCases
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
            if tab != .settings {
                Button {
                    searching = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(NightjarTheme.label)
                        .frame(width: NightjarTheme.tabBarHeight, height: NightjarTheme.tabBarHeight)
                        .glassSurface(cornerRadius: NightjarTheme.tabBarHeight / 2)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func shellTabs(compact: Bool) -> some View {
        let height: CGFloat = compact ? 48 : NightjarTheme.tabBarHeight
        return HStack(spacing: 4) {
            ForEach(NightjarTab.allCases) { item in
                let selected = tab == item
                Button {
                    tab = item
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
                    .foregroundStyle(selected ? NightjarTheme.moonInk : NightjarTheme.labelSecondary)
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
