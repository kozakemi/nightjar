import SwiftUI

/// Mirrors Android's `PcView` (`activity_pc_view.xml` + `console_card_host.xml`).
struct PcsView: View {
    @EnvironmentObject private var store: HostStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    var searchQuery: String
    var onAdd: () -> Void
    var onPair: (HostSummary) -> Void
    var onOpenApps: (HostSummary) -> Void

    @State private var actionFeedback: String?
    @State private var pendingPower: (host: HostSummary, action: PcPowerAction)?
    @State private var overrideScope: OverrideScope?
    @State private var renamingHost: HostSummary?
    @State private var renameDraft = ""
    @State private var showingHelp = false

    private var filteredHosts: [HostSummary] {
        guard !searchQuery.isEmpty else { return store.hosts }
        return store.hosts.filter {
            store.displayName(for: $0).localizedCaseInsensitiveContains(searchQuery)
                || $0.entry.name.localizedCaseInsensitiveContains(searchQuery)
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
                        ForEach(filteredHosts) { host in
                            let appCount = (store.appsByHost[host.id] ?? []).count
                            HostCard(
                                host: host,
                                displayName: store.displayName(for: host),
                                appCount: appCount,
                                onTap: {
                                    if !host.paired {
                                        onPair(host)
                                    } else if host.isOnline {
                                        onOpenApps(host)
                                    } else {
                                        wakeHost(host)
                                    }
                                },
                                onPair: { onPair(host) },
                                onWake: { wakeHost(host) },
                                onSettings: {
                                    overrideScope = .host(uuid: host.entry.uuid, name: store.displayName(for: host))
                                },
                                onRename: {
                                    renameDraft = store.displayName(for: host)
                                    renamingHost = host
                                },
                                onLinkTest: { runLinkTest(host) },
                                onPower: { action in
                                    if action == .sleep {
                                        performPower(host, action: action)
                                    } else {
                                        pendingPower = (host, action)
                                    }
                                },
                                onRemove: { store.remove(uuid: host.entry.uuid) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // Mirrors `pc_list_footer`
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(NightjarTheme.moonInk)
                                .scaleEffect(0.8)
                            Text("Searching for PCs on your local network…")
                                .font(.footnote)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                        HStack(spacing: 16) {
                            Button(action: onAdd) {
                                Label("Add PC manually", systemImage: "plus.circle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(NightjarTheme.moonInk)
                            }
                            Button {
                                showingHelp = true
                            } label: {
                                Label("Connection help", systemImage: "questionmark.circle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(NightjarTheme.labelSecondary)
                            }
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

/// Mirrors `console_card_host.xml`: 72x96 thumbnail, title/subtitle/badge, and more menu.
struct HostCard: View {
    let host: HostSummary
    let displayName: String
    let appCount: Int
    var onTap: () -> Void
    var onPair: () -> Void
    var onWake: () -> Void
    var onSettings: () -> Void
    var onRename: () -> Void
    var onLinkTest: () -> Void
    var onPower: (PcPowerAction) -> Void
    var onRemove: () -> Void

    private var subtitleText: String {
        if host.isOnline {
            return appCount > 0
                ? String(localized: "Online · \(appCount) games")
                : String(localized: "Online")
        }
        return appCount > 0
            ? String(localized: "Offline · \(appCount) saved games")
            : String(localized: "Offline")
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                ZStack {
                    NightjarTheme.surfaceHighest
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(host.isOnline ? NightjarTheme.label : NightjarTheme.offline)
                    Circle()
                        .fill(host.isOnline ? NightjarTheme.ok : NightjarTheme.offline)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(NightjarTheme.surfaceHighest, lineWidth: 2))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(8)
                }
                .frame(width: 72, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(6)

                VStack(alignment: .leading, spacing: 4) {
                    Text(displayName)
                        .font(.headline)
                        .foregroundStyle(NightjarTheme.label)
                        .lineLimit(2)

                    Text(subtitleText)
                        .font(.subheadline)
                        .foregroundStyle(host.isOnline ? NightjarTheme.ok : NightjarTheme.labelSecondary)
                        .lineLimit(1)

                    Text(host.paired
                         ? (host.isOnline ? LocalizedStringKey("Tap to open games") : LocalizedStringKey("Tap to wake PC"))
                         : LocalizedStringKey("Tap to pair"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(host.paired ? NightjarTheme.moonInk : NightjarTheme.label)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(host.paired ? NightjarTheme.rubySoft : NightjarTheme.surfaceHighest)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(host.paired ? NightjarTheme.rubyHairline : NightjarTheme.hairline, lineWidth: 1)
                        )
                        .padding(.top, 2)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    if !host.paired {
                        Button("Pair", systemImage: "lock.open", action: onPair)
                    }
                    Button("Stream Settings", systemImage: "slider.horizontal.3", action: onSettings)
                    Button("Rename PC", systemImage: "pencil", action: onRename)
                    if !host.isOnline {
                        Button("Wake PC", systemImage: "bolt.fill", action: onWake)
                    } else if host.paired {
                        Button("Link Test", systemImage: "speedometer", action: onLinkTest)
                        Menu("Power", systemImage: "power") {
                            Button("Sleep PC", systemImage: "moon.zzz.fill") { onPower(.sleep) }
                            Button("Restart PC", systemImage: "arrow.clockwise") { onPower(.restart) }
                            Button("Shut down PC", systemImage: "power", role: .destructive) { onPower(.shutdown) }
                        }
                    }
                    Button("Remove PC", systemImage: "trash", role: .destructive, action: onRemove)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NightjarTheme.labelSecondary)
                        .frame(width: 44, height: 44)
                }
                .padding(.trailing, 4)
            }
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .fill(NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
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
