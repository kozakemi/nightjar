import SwiftUI

/// Mirrors Android's `ConsoleHomeActivity`: SetupCard, Hero carousel with ambient color, shelves, and Grid/Rows/List library.
struct HomeView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.horizontalSizeClass) private var sizeClass

    var searchQuery: String
    @Binding var selectedHostUuid: String?
    @Binding var groupByCollection: Bool
    @Binding var ambientColor: Color?
    var onOpenPCs: () -> Void
    var onSelectGame: (GameSelection) -> Void

    @State private var activeHeroId: String?
    @State private var multiHostPrompt: LibraryEntry?

    private struct LibraryEntry: Identifiable {
        let primary: GameSelection
        let hostCount: Int
        let copies: [GameSelection]
        var id: String { primary.id }
    }

    private var pairedHosts: [HostSummary] {
        store.hosts.filter { $0.paired }
    }

    private var scopedHosts: [HostSummary] {
        if let selectedHostUuid,
           let match = pairedHosts.first(where: { $0.id == selectedHostUuid }) {
            return [match]
        }
        return pairedHosts
    }

    private var allGames: [GameSelection] {
        let items = scopedHosts.flatMap { host in
            (store.appsByHost[host.id] ?? []).map { GameSelection(host: host, app: $0) }
        }
        guard !searchQuery.isEmpty else { return items }
        return items.filter {
            $0.app.name.localizedCaseInsensitiveContains(searchQuery)
                || $0.host.entry.name.localizedCaseInsensitiveContains(searchQuery)
        }
    }

    private var heroGames: [GameSelection] {
        let sorted = allGames.sorted { a, b in
            if a.app.running != b.app.running { return a.app.running }
            let ta = store.lastPlayed(hostUuid: a.host.id, appId: a.app.id) ?? 0
            let tb = store.lastPlayed(hostUuid: b.host.id, appId: b.app.id) ?? 0
            if ta != tb { return ta > tb }
            return a.app.name.localizedCaseInsensitiveCompare(b.app.name) == .orderedAscending
        }
        return Array(sorted.prefix(6))
    }

    private var activeHero: GameSelection? {
        if let activeHeroId, let match = heroGames.first(where: { $0.id == activeHeroId }) {
            return match
        }
        return heroGames.first
    }

    private var recentGames: [GameSelection] {
        allGames
            .compactMap { item -> (GameSelection, TimeInterval)? in
                guard let ts = store.lastPlayed(hostUuid: item.host.id, appId: item.app.id) else { return nil }
                return (item, ts)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    private var continueGames: [GameSelection] {
        let running = allGames.filter { $0.app.running }
        let runningIds = Set(running.map(\.id))
        let recents = recentGames.filter { !runningIds.contains($0.id) }
        return running + Array(recents.prefix(6))
    }

    private var favoriteGames: [GameSelection] {
        allGames.filter { store.isFavorite(hostUuid: $0.host.id, appId: $0.app.id) }
    }

    private var libraryEntries: [LibraryEntry] {
        if selectedHostUuid != nil {
            return allGames.map { LibraryEntry(primary: $0, hostCount: 1, copies: [$0]) }
        }
        var order: [String] = []
        var grouped: [String: [GameSelection]] = [:]
        for item in allGames {
            let key = item.app.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if grouped[key] == nil {
                order.append(key)
            }
            grouped[key, default: []].append(item)
        }
        return order.compactMap { key in
            guard let copies = grouped[key], let first = copies.first else { return nil }
            let best = copies.first(where: { $0.app.running })
                ?? copies.first(where: { $0.host.isOnline })
                ?? first
            return LibraryEntry(primary: best, hostCount: copies.count, copies: copies)
        }
    }

    private var hasCollections: Bool {
        allGames.contains { !$0.app.collections.isEmpty }
    }

    private var collectionSections: [(name: String, items: [LibraryEntry])] {
        var byName: [String: [LibraryEntry]] = [:]
        var ungrouped: [LibraryEntry] = []
        for entry in libraryEntries {
            if entry.primary.app.collections.isEmpty {
                ungrouped.append(entry)
            } else {
                for col in entry.primary.app.collections {
                    byName[col, default: []].append(entry)
                }
            }
        }
        var sections = byName.keys.sorted().map { (name: $0, items: byName[$0] ?? []) }
        if !ungrouped.isEmpty {
            sections.append((name: String(localized: "Other"), items: ungrouped))
        }
        return sections
    }

    private var gridColumns: [GridItem] {
        let regular = sizeClass == .regular
        let count: Int
        switch settings.homeCardSize {
        case .small: count = regular ? 6 : 4
        case .medium: count = regular ? 5 : 3
        case .large: count = regular ? 4 : 2
        }
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    private var shelfCardWidth: CGFloat {
        switch settings.homeCardSize {
        case .small: return 96
        case .medium: return 114
        case .large: return 136
        }
    }

    var body: some View {
        ScrollView {
            if pairedHosts.isEmpty {
                emptyState(
                    title: "No games here yet",
                    subtitle: "Add and pair a PC to bring your library and recent games to Home.",
                    showButton: true
                )
                .frame(maxWidth: .infinity, minHeight: 440)
            } else if allGames.isEmpty {
                if !store.loadingAppsHosts.isEmpty {
                    ProgressView("Loading games…")
                        .tint(NightjarTheme.moonInk)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                        .frame(maxWidth: .infinity, minHeight: 360)
                } else {
                    emptyState(
                        title: searchQuery.isEmpty ? "No games found" : "No matches",
                        subtitle: searchQuery.isEmpty
                            ? "Make sure your paired PC is online and has apps configured in Sunshine."
                            : "Try a different search or pull down to refresh.",
                        showButton: false
                    )
                    .frame(maxWidth: .infinity, minHeight: 360)
                }
            } else {
                VStack(alignment: .leading, spacing: 22) {
                    if !settings.homeSetupCardDismissed && searchQuery.isEmpty {
                        setupSummaryCard
                            .padding(.horizontal, 16)
                    }

                    if !heroGames.isEmpty && searchQuery.isEmpty {
                        heroCarouselSection
                    }

                    if !continueGames.isEmpty && searchQuery.isEmpty {
                        shelfSection(
                            title: "Continue playing",
                            icon: "play.circle.fill",
                            items: continueGames
                        )
                    }

                    if !favoriteGames.isEmpty && searchQuery.isEmpty {
                        shelfSection(
                            title: "Favorites",
                            icon: "star.fill",
                            items: favoriteGames
                        )
                    }

                    if !recentGames.isEmpty && searchQuery.isEmpty {
                        shelfSection(
                            title: "Recently played",
                            icon: "clock.fill",
                            items: recentGames
                        )
                    }

                    allGamesSection
                        .padding(.horizontal, 16)
                }
                .padding(.top, 10)
                .padding(.bottom, 114)
            }
        }
        .refreshable {
            await store.loadAllApps()
        }
        .onAppear { syncAmbientColor() }
        .onChange(of: activeHeroId) { _, _ in syncAmbientColor() }
        .onChange(of: store.coverAccents) { _, _ in syncAmbientColor() }
        .onChange(of: selectedHostUuid) { _, _ in
            activeHeroId = heroGames.first?.id
            syncAmbientColor()
        }
        .confirmationDialog(
            multiHostPrompt?.primary.app.name ?? "",
            isPresented: Binding(
                get: { multiHostPrompt != nil },
                set: { if !$0 { multiHostPrompt = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let entry = multiHostPrompt {
                ForEach(entry.copies) { copy in
                    Button("\(copy.host.entry.name) (\(copy.host.isOnline ? String(localized: "Online") : String(localized: "Offline")))") {
                        multiHostPrompt = nil
                        onSelectGame(copy)
                    }
                }
                Button("Cancel", role: .cancel) { multiHostPrompt = nil }
            }
        } message: {
            Text("Choose which PC to open this game on.")
        }
    }

    // MARK: - Setup Card (`view_home_setup_card.xml`)

    private var setupSummaryCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Automatic stream setup")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.label)
                Text("\(settings.resolution.rawValue) · \(settings.frameRate.rawValue) FPS · \(Int(settings.bitrateMbps.rounded())) Mbps")
                    .font(.caption)
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
            Spacer()
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    settings.homeSetupCardDismissed = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(NightjarTheme.surfaceHighest))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(LocalizedStringKey("Dismiss"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassSurface(cornerRadius: NightjarTheme.radiusControl)
    }

    // MARK: - Hero Carousel (`console_hero_phone.xml`)

    private var heroCarouselSection: some View {
        let hero = activeHero ?? heroGames[0]
        let cardWidth: CGFloat = sizeClass == .regular ? 180 : 156
        let cardHeight: CGFloat = cardWidth * 1.5
        let ts = store.lastPlayed(hostUuid: hero.host.id, appId: hero.app.id)

        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(hero.app.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(NightjarTheme.label)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if hero.app.running {
                        Circle()
                            .fill(NightjarTheme.ok)
                            .frame(width: 7, height: 7)
                        Text("Running on \(hero.host.entry.name)")
                            .foregroundStyle(NightjarTheme.ok)
                    } else if let ts {
                        Text("\(store.relativePlayedText(for: ts)) · \(hero.host.entry.name)")
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    } else {
                        Text(hero.host.entry.name)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(heroGames) { item in
                        let isFocused = item.id == hero.id
                        Button {
                            onSelectGame(item)
                        } label: {
                            heroPoster(item: item, width: cardWidth, height: cardHeight, focused: isFocused)
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                        .onAppear {
                            store.loadCoverIfNeeded(hostUuid: item.host.id, appId: item.app.id)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $activeHeroId)

            Button {
                onSelectGame(hero)
            } label: {
                Label(hero.app.running ? LocalizedStringKey("Resume") : LocalizedStringKey("Play"), systemImage: "play.fill")
                    .frame(minWidth: 190)
            }
            .buttonStyle(RubyPlayButtonStyle())
        }
    }

    private func heroPoster(item: GameSelection, width: CGFloat, height: CGFloat, focused: Bool) -> some View {
        let cover = store.cover(hostUuid: item.host.id, appId: item.app.id)
        return ZStack(alignment: .bottomLeading) {
            NightjarTheme.surfaceHigh
            Color.clear
                .overlay {
                    if let cover {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        NoArtTile(title: item.app.name)
                    }
                }
                .clipped()

            HStack {
                if item.app.hdrSupported {
                    Text("HDR")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.65)))
                }
                Spacer()
                if item.app.running {
                    Circle()
                        .fill(NightjarTheme.ok)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(NightjarTheme.canvas, lineWidth: 2))
                }
            }
            .padding(8)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                .strokeBorder(focused ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: focused ? 2 : 1)
        )
        .scaleEffect(focused ? 1.0 : 0.94)
        .animation(.easeOut(duration: 0.16), value: focused)
    }

    // MARK: - Horizontal Shelves

    private func shelfSection(title: LocalizedStringKey, icon: String, items: [GameSelection]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.headline)
                    .foregroundStyle(NightjarTheme.label)
                Spacer()
                Text("\(items.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        GameCoverCard(host: item.host, app: item.app) {
                            onSelectGame(item)
                        }
                        .frame(width: shelfCardWidth)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - All Games (Grid / Rows / List + Collections + Multi-Host)

    private var allGamesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(searchQuery.isEmpty ? LocalizedStringKey("All Games") : LocalizedStringKey("Results"))
                    .font(.headline)
                    .foregroundStyle(NightjarTheme.label)
                Spacer()
                if searchQuery.isEmpty && hasCollections {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            groupByCollection.toggle()
                        }
                    } label: {
                        Label(
                            groupByCollection ? LocalizedStringKey("By collection") : LocalizedStringKey("All"),
                            systemImage: groupByCollection ? "square.grid.2x2" : "folder"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NightjarTheme.moonInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(NightjarTheme.rubySoft))
                        .overlay(Capsule().strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Text("\(libraryEntries.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }

            if groupByCollection && searchQuery.isEmpty && hasCollections {
                ForEach(collectionSections, id: \.name) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(section.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.labelSecondary)
                            Spacer()
                            Text("\(section.items.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                        libraryEntriesView(section.items)
                    }
                }
            } else {
                libraryEntriesView(libraryEntries)
            }
        }
    }

    @ViewBuilder
    private func libraryEntriesView(_ entries: [LibraryEntry]) -> some View {
        switch settings.homeViewLayout {
        case .grid:
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(entries) { entry in
                    ZStack(alignment: .topTrailing) {
                        GameCoverCard(host: entry.primary.host, app: entry.primary.app) {
                            openEntry(entry)
                        }
                        if entry.hostCount > 1 {
                            Text("\(entry.hostCount) PCs")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(NightjarTheme.moon))
                                .padding(6)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        case .rows:
            LazyVStack(spacing: 10) {
                ForEach(entries) { entry in
                    rowCard(for: entry, compact: false)
                }
            }
        case .list:
            LazyVStack(spacing: 8) {
                ForEach(entries) { entry in
                    rowCard(for: entry, compact: true)
                }
            }
        }
    }

    private func rowCard(for entry: LibraryEntry, compact: Bool) -> some View {
        let item = entry.primary
        let cover = store.cover(hostUuid: item.host.id, appId: item.app.id)
        let w: CGFloat = compact ? 44 : 64
        let h: CGFloat = w * 1.5
        return Button {
            openEntry(entry)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    NightjarTheme.surfaceHighest
                    if let cover {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        NoArtTile(title: item.app.name)
                    }
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.app.name)
                        .font(compact ? .subheadline.weight(.semibold) : .headline)
                        .foregroundStyle(NightjarTheme.label)
                        .lineLimit(1)
                    Text(entry.hostCount > 1 ? String(localized: "\(entry.hostCount) PCs") : item.host.entry.name)
                        .font(.caption)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }

                Spacer()

                if item.app.running {
                    Circle()
                        .fill(NightjarTheme.ok)
                        .frame(width: 9, height: 9)
                }
                if item.app.hdrSupported {
                    Text("HDR")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(NightjarTheme.labelSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(NightjarTheme.surfaceHighest))
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
            .padding(10)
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
        .onAppear {
            store.loadCoverIfNeeded(hostUuid: item.host.id, appId: item.app.id)
        }
    }

    private func openEntry(_ entry: LibraryEntry) {
        if entry.hostCount > 1 {
            multiHostPrompt = entry
        } else {
            onSelectGame(entry.primary)
        }
    }

    private func syncAmbientColor() {
        guard let hero = activeHero else {
            ambientColor = nil
            return
        }
        ambientColor = store.coverAccent(hostUuid: hero.host.id, appId: hero.app.id)
    }

    private func emptyState(title: LocalizedStringKey, subtitle: LocalizedStringKey, showButton: Bool) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 44))
                .foregroundStyle(NightjarTheme.moonInk)
                .padding(.bottom, 4)
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(NightjarTheme.label)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(NightjarTheme.labelSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if showButton {
                Button(action: onOpenPCs) {
                    Label("Open PCs", systemImage: "desktopcomputer")
                }
                .buttonStyle(RubyPlayButtonStyle())
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 24)
    }
}
