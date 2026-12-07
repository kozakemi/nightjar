import SwiftUI

/// Mirrors Android's `PcView` + `PcGridAdapter` (`pc_grid_item.xml` / `pc_grid_card.xml`).
struct PcsView: View {
    @EnvironmentObject private var store: HostStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    var searchQuery: String
    var onAdd: () -> Void
    var onPair: (HostSummary) -> Void
    var onOpenApps: (HostSummary) -> Void
    var onResume: (GameSelection) -> Void

    @State private var actionFeedback: String?
    @State private var pendingPower: (host: HostSummary, action: PcPowerAction)?
    @State private var pendingUpdate: (host: HostSummary, version: String)?
    @State private var overrideScope: OverrideScope?
    @State private var renamingHost: HostSummary?
    @State private var renameDraft = ""
    @State private var showingHelp = false
    @State private var toolsHost: HostSummary?
    @State private var removingHost: HostSummary?

    private var filteredHosts: [HostSummary] {
        let base = searchQuery.isEmpty ? store.hosts : store.hosts.filter {
            store.displayName(for: $0).localizedCaseInsensitiveContains(searchQuery)
                || $0.entry.name.localizedCaseInsensitiveContains(searchQuery)
        }
        return base.sorted { lhs, rhs in
            let lg = store.rowState(for: lhs).group
            let rg = store.rowState(for: rhs).group
            if lg != rg { return lg < rg }
            return store.displayName(for: lhs).localizedCaseInsensitiveCompare(store.displayName(for: rhs)) == .orderedAscending
        }
    }

    private var columns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 320, maximum: 460), spacing: 12)]
        }
        return [GridItem(.flexible())]
    }

    var body: some View {
        Group {
            if store.hosts.isEmpty {
                firstRunEmptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(filteredHosts.enumerated()), id: \.element.id) { index, host in
                            let rowState = store.rowState(for: host)
                            let runningApp = store.runningApp(for: host)
                            let isLeading = index == 0 && (rowState == .running || rowState == .ready || rowState == .notPaired)
                            HostCard(
                                host: host,
                                displayName: store.displayName(for: host),
                                rowState: rowState,
                                runningApp: runningApp,
                                isLeading: isLeading,
                                isCompactWidth: sizeClass != .regular,
                                onTap: {
                                    switch rowState {
                                    case .running, .ready:
                                        onOpenApps(host)
                                    case .notPaired:
                                        onPair(host)
                                    case .offline:
                                        wakeHost(host)
                                    case .waking, .checking:
                                        break
                                    }
                                },
                                onResume: { resumeHost(host, cachedApp: runningApp) },
                                onPair: { onPair(host) },
                                onWake: { wakeHost(host) },
                                onUpdateHost: { version in pendingUpdate = (host, version) },
                                onSettings: {
                                    overrideScope = .host(uuid: host.entry.uuid, name: store.displayName(for: host))
                                },
                                onRename: {
                                    renameDraft = store.displayName(for: host)
                                    renamingHost = host
                                },
                                onLinkTest: { toolsHost = host },
                                onPower: { action in
                                    if action == .sleep {
                                        performPower(host, action: action)
                                    } else {
                                        pendingPower = (host, action)
                                    }
                                },
                                onRemove: { removingHost = host }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // Mirrors `pc_list_footer`
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(NightjarTheme.labelSecondary)
                                .scaleEffect(0.8)
                            Text("Searching for PCs on your local network…")
                                .font(.footnote)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                        Button {
                            showingHelp = true
                        } label: {
                            Text("Connection help")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        .padding(.leading, 26)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 108)
                }
            }
        }
        .confirmationDialog("Remove PC?", isPresented: Binding(get: { removingHost != nil }, set: { if !$0 { removingHost = nil } }), titleVisibility: .visible) {
            Button("Remove PC", role: .destructive) {
                if let removingHost { store.remove(uuid: removingHost.id) }
                removingHost = nil
            }
            Button("Cancel", role: .cancel) { removingHost = nil }
        }
        .sheet(item: $toolsHost) { HostToolsView(host: $0) }
        .sheet(item: $overrideScope) { scope in
            StreamOverrideSheet(scope: scope)
        }
        .sheet(isPresented: $showingHelp) {
            DiscoveryHelpSheet(onAddManual: {
                showingHelp = false
                onAdd()
            })
        }
        .alert("Rename PC", isPresented: Binding(
            get: { renamingHost != nil },
            set: { if !$0 { renamingHost = nil } }
        )) {
            TextField("PC name", text: $renameDraft)
            Button("Save") {
                if let host = renamingHost {
                    store.renameHost(uuid: host.entry.uuid, name: renameDraft)
                }
                renamingHost = nil
            }
            Button("Cancel", role: .cancel) { renamingHost = nil }
        } message: {
            Text("Enter a custom name for this PC, or leave blank to use its advertised name.")
        }
        .alert(Text("PC Status"), isPresented: Binding(
            get: { actionFeedback != nil },
            set: { if !$0 { actionFeedback = nil } }
        )) {
            Button("OK", role: .cancel) { actionFeedback = nil }
        } message: {
            Text(actionFeedback ?? "")
        }
        .alert(
            Text(pendingPower?.action == .restart ? LocalizedStringKey("Restart PC?") : LocalizedStringKey("Shut down PC?")),
            isPresented: Binding(
                get: { pendingPower != nil },
                set: { if !$0 { pendingPower = nil } }
            )
        ) {
            Button(pendingPower?.action == .restart ? LocalizedStringKey("Restart") : LocalizedStringKey("Shut down"), role: .destructive) {
                if let pending = pendingPower {
                    pendingPower = nil
                    performPower(pending.host, action: pending.action)
                }
            }
            Button("Cancel", role: .cancel) { pendingPower = nil }
        } message: {
            if let pending = pendingPower {
                let name = store.displayName(for: pending.host)
                Text(pending.action == .restart
                     ? "Restart \(name)?"
                     : "Shut down \(name)?")
            }
        }
        .alert(
            Text(pendingUpdate.map { LocalizedStringKey("Update the streaming app on \(store.displayName(for: $0.host)) to \($0.version)?") } ?? LocalizedStringKey("Update PC")),
            isPresented: Binding(
                get: { pendingUpdate != nil },
                set: { if !$0 { pendingUpdate = nil } }
            )
        ) {
            Button("Update") {
                if let pending = pendingUpdate {
                    pendingUpdate = nil
                    installHostUpdate(pending.host, targetVersion: pending.version)
                }
            }
            Button("Cancel", role: .cancel) { pendingUpdate = nil }
        } message: {
            Text("The streaming app restarts to install it, and a stream from this device ends.")
        }
    }

    private func resumeHost(_ host: HostSummary, cachedApp: GameApp?) {
        if let app = cachedApp {
            onResume(GameSelection(host: host, app: app))
            return
        }
        Task {
            await store.loadApps(for: host.id)
            if let app = store.runningApp(for: host) {
                onResume(GameSelection(host: host, app: app))
            } else {
                onOpenApps(host)
            }
        }
    }

    private func installHostUpdate(_ host: HostSummary, targetVersion: String) {
        Task {
            let name = store.displayName(for: host)
            do {
                let status = try await store.installHostUpdate(uuid: host.id)
                if let err = status.error, !err.isEmpty {
                    actionFeedback = err
                } else {
                    actionFeedback = String(localized: "The streaming app on \(name) is updating to \(targetVersion) and will come back on its own.")
                }
            } catch {
                actionFeedback = error.localizedDescription
            }
        }
    }

    private func wakeHost(_ host: HostSummary) {
        Task {
            let name = store.displayName(for: host)
            if let err = await store.wake(uuid: host.entry.uuid) {
                actionFeedback = err
            } else {
                actionFeedback = String(localized: "Sent Wake-on-LAN packet to \(name).")
            }
        }
    }

    private func runLinkTest(_ host: HostSummary) {
        Task {
            let res = await store.linkTest(uuid: host.entry.uuid)
            if res.ok {
                let lat = String(format: "%.1f ms", res.latencyMs)
                if let bw = res.bandwidthMbps {
                    let mbps = String(format: "%.1f Mbps", bw)
                    actionFeedback = String(localized: "Latency: \(lat) · Bandwidth: \(mbps)")
                } else {
                    actionFeedback = String(localized: "Latency: \(lat)")
                }
            } else {
                actionFeedback = res.error ?? String(localized: "Link test failed.")
            }
        }
    }

    private func performPower(_ host: HostSummary, action: PcPowerAction) {
        Task {
            let name = store.displayName(for: host)
            if let err = await store.power(uuid: host.entry.uuid, action: action) {
                actionFeedback = err
            } else {
                switch action {
                case .sleep:
                    actionFeedback = String(localized: "Sent sleep request to \(name).")
                case .restart:
                    actionFeedback = String(localized: "Sent restart request to \(name).")
                case .shutdown:
                    actionFeedback = String(localized: "Sent shut down request to \(name).")
                }
            }
        }
    }

    private var firstRunEmptyState: some View {
        VStack(spacing: 18) {
            ScanPulseView()
                .frame(width: 140, height: 140)
            Text("Searching for PCs…")
                .font(.headline)
                .foregroundStyle(NightjarTheme.label)
            Text("Make sure Sunshine or your host is running on the same network.")
                .font(.subheadline)
                .foregroundStyle(NightjarTheme.labelSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            Button(action: onAdd) {
                Label("Add PC manually", systemImage: "plus")
            }
            .buttonStyle(GlassControlButtonStyle())
            .padding(.top, 4)

            Button {
                showingHelp = true
            } label: {
                Text("Why isn't my PC showing up?")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(NightjarTheme.moonInk)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
        .padding(.bottom, 80)
    }
}

/// Mirrors Android's `pc_grid_item.xml` / `pc_grid_card.xml`: artwork, status dot + line, Rubylight version/update pill, primary action button, and three-dots menu.
struct HostCard: View {
    @EnvironmentObject private var store: HostStore
    @State private var features = HostFeatures()
    @State private var hostUpdateStatus: HostUpdateStatus?

    let host: HostSummary
    let displayName: String
    let rowState: HostRowState
    let runningApp: GameApp?
    let isLeading: Bool
    let isCompactWidth: Bool
    var onTap: () -> Void
    var onResume: () -> Void
    var onPair: () -> Void
    var onWake: () -> Void
    var onUpdateHost: (String) -> Void
    var onSettings: () -> Void
    var onRename: () -> Void
    var onLinkTest: () -> Void
    var onPower: (PcPowerAction) -> Void
    var onRemove: () -> Void

    private var statusText: String {
        switch rowState {
        case .running:
            if let app = runningApp {
                return app.name
            }
            return String(localized: "Playing a game")
        case .ready:
            return String(localized: "Online")
        case .notPaired:
            return String(localized: "Not paired")
        case .waking:
            return String(localized: "Waking…")
        case .offline:
            return String(localized: "Offline")
        case .checking:
            return String(localized: "Checking…")
        }
    }

    private var statusDotColor: Color? {
        switch rowState {
        case .running, .ready: return NightjarTheme.ok
        case .notPaired: return nil
        case .waking, .offline, .checking: return NightjarTheme.offline
        }
    }

    private var availableUpdate: (version: String, actionable: Bool)? {
        if host.isOnline, let offered = hostUpdateStatus?.offeredVersion {
            return (offered, true)
        }
        let current = features.hostVersion ?? host.cachedRubylightVersion
        if let current,
           let latest = store.latestRubylightVersion,
           SemVer.isNewer(latest, than: current) {
            return (latest, false)
        }
        return nil
    }

    private var actionTitle: LocalizedStringKey? {
        switch rowState {
        case .running: return "Resume"
        case .ready: return "Open"
        case .notPaired: return "Pair"
        case .offline: return "Wake up"
        case .waking, .checking: return nil
        }
    }

    private var actionIcon: String? {
        switch rowState {
        case .running: return "play.fill"
        case .offline: return "power"
        default: return nil
        }
    }

    private func triggerMainAction() {
        switch rowState {
        case .running: onResume()
        case .ready: onTap()
        case .notPaired: onPair()
        case .offline: onWake()
        case .waking, .checking: break
        }
    }

    var body: some View {
        Group {
            if isCompactWidth {
                phoneLayout
            } else {
                cardLayout
            }
        }
        .background(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .fill(NightjarTheme.surfaceHigh)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
        )
        .task(id: "\(host.state)-\(host.paired)") {
            if host.cachedRubylightVersion != nil {
                store.checkLatestRubylightVersionIfNeeded()
            }
            guard host.paired && host.isOnline else {
                features = HostFeatures()
                hostUpdateStatus = nil
                return
            }
            if store.appsByHost[host.id] == nil {
                await store.loadApps(for: host.id)
            }
            let f = await store.features(uuid: host.id)
            features = f
            if f.isRubylight {
                store.checkLatestRubylightVersionIfNeeded()
            }
            if f.hostUpdate {
                hostUpdateStatus = await store.hostUpdateStatus(uuid: host.id)
            } else {
                hostUpdateStatus = nil
            }
        }
        .task(id: "\(host.id)-\(runningApp?.id ?? 0)") {
            if let app = runningApp {
                store.loadCoverIfNeeded(hostUuid: host.id, appId: app.id)
            }
        }
    }

    private var phoneLayout: some View {
        let isRunning = rowState == .running
        return HStack(alignment: isRunning ? .top : .center, spacing: 12) {
            leadingArtwork(isRunning: isRunning)

            VStack(alignment: .leading, spacing: 4) {
                Text(displayName)
                    .font(.system(size: isRunning ? 19 : 17, weight: .semibold))
                    .foregroundStyle(NightjarTheme.label)
                    .lineLimit(2)

                statusRow

                versionAndUpdateBadge(centered: false)

                if isRunning {
                    actionsCluster(expandPrimary: true)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isRunning {
                actionsCluster(expandPrimary: false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isRunning ? 14 : 11)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }

    private var cardLayout: some View {
        let isRunning = rowState == .running
        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 6) {
                leadingArtwork(isRunning: isRunning)
                    .padding(.top, 4)

                Text(displayName)
                    .font(.headline)
                    .foregroundStyle(NightjarTheme.label)
                    .lineLimit(1)

                statusRow

                versionAndUpdateBadge(centered: true)

                if let title = actionTitle {
                    actionButton(title: title, icon: actionIcon, expand: false)
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 16)

            moreMenuButton(filled: false)
                .padding(8)
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }

    @ViewBuilder
    private func leadingArtwork(isRunning: Bool) -> some View {
        if isRunning {
            let appTitle = runningApp?.name ?? String(localized: "Playing a game")
            let isDesktop = appTitle.caseInsensitiveCompare("Desktop") == .orderedSame
            ZStack {
                if let app = runningApp, let img = store.cover(hostUuid: host.id, appId: app.id) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else if isDesktop {
                    LinearGradient(
                        colors: [Color(white: 0.36), Color(white: 0.14)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    VStack(spacing: 8) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(.white)
                        Text("DESKTOP")
                            .font(.caption.weight(.bold))
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.92))
                    }
                } else {
                    NoArtTile(title: appTitle)
                }
            }
            .frame(width: isCompactWidth ? 88 : 92, height: isCompactWidth ? 132 : 138)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
        } else {
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(NightjarTheme.surfaceHighest)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
                    if rowState == .checking {
                        ProgressView()
                            .scaleEffect(0.75)
                    } else if rowState == .offline || rowState == .waking {
                        Image(systemName: "power")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    } else if rowState == .notPaired {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(NightjarTheme.label)
                    }
                }
                .frame(width: isCompactWidth ? 76 : 96, height: isCompactWidth ? 48 : 58)
                Rectangle()
                    .fill(NightjarTheme.hairline)
                    .frame(width: 8, height: 4)
                Capsule()
                    .fill(NightjarTheme.hairline)
                    .frame(width: 28, height: 3)
            }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 6) {
            if let dot = statusDotColor {
                Circle()
                    .fill(dot)
                    .frame(width: 7, height: 7)
            }
            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(NightjarTheme.labelSecondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func versionAndUpdateBadge(centered: Bool) -> some View {
        if let update = availableUpdate {
            if update.actionable {
                Button {
                    onUpdateHost(update.version)
                } label: {
                    Label("Update to \(update.version)", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NightjarTheme.moonInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(NightjarTheme.rubySoft))
                        .overlay(Capsule().strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else {
                Text("Rubylight \(update.version) update available")
                    .font(.caption)
                    .foregroundStyle(NightjarTheme.moonInk)
                    .lineLimit(1)
                    .multilineTextAlignment(centered ? .center : .leading)
            }
        }
    }

    private func actionsCluster(expandPrimary: Bool) -> some View {
        HStack(spacing: 6) {
            if let title = actionTitle {
                actionButton(title: title, icon: actionIcon, expand: expandPrimary)
            }
            moreMenuButton(filled: rowState == .running)
        }
    }

    private func actionButton(title: LocalizedStringKey, icon: String?, expand: Bool) -> some View {
        Button(action: triggerMainAction) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isLeading ? .white : NightjarTheme.label)
            .padding(.horizontal, 14)
            .frame(maxWidth: expand ? .infinity : nil)
            .frame(height: expand ? 44 : 40)
            .fixedSize(horizontal: !expand, vertical: false)
            .background(
                Capsule()
                    .fill(isLeading ? NightjarTheme.moon : NightjarTheme.surfaceHighest)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isLeading ? NightjarTheme.moonInk : NightjarTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func moreMenuButton(filled: Bool) -> some View {
        Menu {
            if let update = availableUpdate, update.actionable {
                Button("Update PC", systemImage: "arrow.down.circle") {
                    onUpdateHost(update.version)
                }
            }
            if !host.paired {
                Button("Pair", systemImage: "lock.open", action: onPair)
            }
            Button("Stream Settings", systemImage: "slider.horizontal.3", action: onSettings)
            Button("Rename PC", systemImage: "pencil", action: onRename)
            if !host.isOnline {
                Button("Wake PC", systemImage: "bolt.fill", action: onWake)
            } else if host.paired {
                Button("PC tools", systemImage: "wrench.and.screwdriver", action: onLinkTest)
                if features.sleep || features.restart || features.shutdown {
                    Menu("Power", systemImage: "power") {
                        if features.sleep { Button("Sleep PC", systemImage: "moon.zzz.fill") { onPower(.sleep) } }
                        if features.restart { Button("Restart PC", systemImage: "arrow.clockwise") { onPower(.restart) } }
                        if features.shutdown { Button("Shut down PC", systemImage: "power", role: .destructive) { onPower(.shutdown) } }
                    }
                }
            }
            Button("Remove PC", systemImage: "trash", role: .destructive, action: onRemove)
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(filled ? NightjarTheme.label : NightjarTheme.labelSecondary)
                .frame(width: filled ? 44 : 40, height: filled ? 44 : 40)
                .background(
                    Circle()
                        .fill(filled ? NightjarTheme.surfaceHighest : Color.clear)
                )
                .overlay(
                    Circle()
                        .strokeBorder(filled ? NightjarTheme.hairline : Color.clear, lineWidth: 1)
                )
        }
    }
}

/// Mirrors Android's `discovery_help` dialog.
private struct DiscoveryHelpSheet: View {
    var onAddManual: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        helpCard(
                            icon: "wifi",
                            title: "Same local network & Local Network permission",
                            body: "Make sure your iPhone/iPad is on the same Wi-Fi network as your PC and Local Network access is enabled in iOS Settings."
                        )
                        helpCard(
                            icon: "firewall",
                            title: "Sunshine / Rubylight host running",
                            body: "Ensure your host is running and TCP/UDP ports 47984–48010 are allowed through Windows Firewall."
                        )
                        helpCard(
                            icon: "qrcode",
                            title: "Connect by IP or QR code",
                            body: "If mDNS discovery is blocked on your router or VPN, tap Add PC manually to enter your PC's IP address or scan the pairing QR code."
                        )

                        Button(action: onAddManual) {
                            Label("Add PC manually", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(RubyPlayButtonStyle())
                        .padding(.top, 6)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Connection help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }
    }

    private func helpCard(icon: String, title: LocalizedStringKey, body: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(NightjarTheme.moonInk)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.label)
                Text(body)
                    .font(.caption)
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
        }
        .padding(14)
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
}

/// Mirrors `ScanPulseView` in `activity_pc_view.xml`.
struct ScanPulseView: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .stroke(NightjarTheme.moon.opacity(pulse ? 0.0 : 0.45), lineWidth: 1.5)
                    .scaleEffect(pulse ? 1.0 : 0.35)
                    .animation(
                        .easeOut(duration: 2.2)
                            .repeatForever(autoreverses: false)
                            .delay(Double(idx) * 0.7),
                        value: pulse
                    )
            }
            Circle()
                .fill(NightjarTheme.rubySoft)
                .frame(width: 64, height: 64)
                .overlay(Circle().strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1))
            Image(systemName: "desktopcomputer")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(NightjarTheme.moonInk)
        }
        .onAppear { pulse = true }
    }
}
