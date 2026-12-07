import SwiftUI
import NightjarCore

/// Mirrors Android's `ConsoleHomeActivity`: SetupCard, Hero carousel with ambient color, shelves, and Grid/Rows/List library.
struct HomeView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.horizontalSizeClass) private var sizeClass

    var libraryOnly = false
    var favoritesOnly = false
    var searchQuery: String
    @Binding var selectedHostUuid: String?
    @Binding var groupByCollection: Bool
    @Binding var ambientColor: Color?
    var onOpenPCs: () -> Void
    var onSelectGame: (GameSelection) -> Void
    var onHeroArtwork: (UIImage?) -> Void = { _ in }

    @State private var showingLibrary = false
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
        let available = scopedHosts.flatMap { host in
            (store.appsByHost[host.id] ?? []).map { GameSelection(host: host, app: $0) }
        }
        let items = favoritesOnly ? available.filter { store.isFavorite(hostUuid: $0.host.id, appId: $0.app.id) } : available
        guard !searchQuery.isEmpty else { return items.sorted { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending } }
        return items.filter {
            $0.app.name.localizedCaseInsensitiveContains(searchQuery)
                || $0.host.entry.name.localizedCaseInsensitiveContains(searchQuery)
        }
    }

    private var heroSource: UInt8 {
        nightjar_ios_home_hero_source(UInt32(continueGames.count), UInt32(favoriteGames.count))
    }

    private var heroGames: [GameSelection] {
        switch heroSource {
        case 1: return continueGames
        case 2: return favoriteGames
        default: return Array(allGames.prefix(5))
        }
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
                guard let ts = playedTimestamp(item), ts > 0 else { return nil }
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

    private func playedTimestamp(_ item: GameSelection) -> TimeInterval? {
        let local = store.lastPlayed(hostUuid: item.host.id, appId: item.app.id) ?? 0
        let host = TimeInterval(item.app.metadata?.last_played ?? 0)
        return max(local, host) > 0 ? max(local, host) : nil
    }

    private var presentation: HomePresentation {
        HomePresentation.project(libraryEntries.map(\.primary), store: store, settings: settings,
                                 group: groupByCollection ? .collection : nil)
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
        case .small: return 108
        case .medium: return 144
        case .large: return 187
        }
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                if pairedHosts.isEmpty {
                    emptyState(
                        title: "No PCs yet",
                        subtitle: "Pair Nightjar with a PC to see its games here.",
                        showButton: true
                    )
                    .frame(maxWidth: .infinity, minHeight: 440)
                } else if allGames.isEmpty {
                    if libraryOnly && favoritesOnly && store.loadingAppsHosts.isEmpty {
                        emptyState(title: "No favorites", subtitle: "Mark a game as a favorite to find it here.", showButton: false)
                            .frame(maxWidth: .infinity, minHeight: 360)
                    } else if !store.loadingAppsHosts.isEmpty {
                        ProgressView("Loading games…")
                            .tint(NightjarTheme.moonInk)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                            .frame(maxWidth: .infinity, minHeight: 360)
                    } else {
                        emptyState(
                            title: searchQuery.isEmpty ? "No games found" : "No matches",
                            subtitle: searchQuery.isEmpty
                                ? "Make sure your paired PC is online and has games in its library."
                                : "Try a different search or pull down to refresh.",
                            showButton: searchQuery.isEmpty
                        )
                        .frame(maxWidth: .infinity, minHeight: 360)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 22) {
                        if !libraryOnly && !settings.homeSetupCardDismissed && searchQuery.isEmpty {
                            setupSummaryCard
                                .padding(.horizontal, 16)
                        }

                        if !libraryOnly && settings.consoleHomeEnabled && !heroGames.isEmpty && searchQuery.isEmpty {
                            heroCarouselSection(viewport: viewport.size)
                        }

                        if !libraryOnly && settings.consoleHomeEnabled && heroSource != 2 && !favoriteGames.isEmpty && searchQuery.isEmpty {
                            shelfSection(
                                title: "Favorites",
                                items: favoriteGames
                            )
                        }

                        if !libraryOnly && settings.consoleHomeEnabled && !recentGames.isEmpty && searchQuery.isEmpty {
                            shelfSection(
                                title: "Recently played",
                                items: recentGames
                            )
                        }

                        allGamesSection
                            .padding(.horizontal, 16)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 114)
                }
            }
            .refreshable {
                await store.loadAllApps()
            }
        }
        .sheet(isPresented: $showingLibrary) {
            LibraryView(initialHostUuid: selectedHostUuid, onSelectGame: onSelectGame)
        }
        .onAppear { syncAmbientColor() }
        .onChange(of: activeHeroId) { _, _ in syncAmbientColor() }
        .onChange(of: heroGames.map(\.id)) { _, ids in
            if activeHeroId == nil || !ids.contains(activeHeroId ?? "") {
                activeHeroId = ids.first
            }
            syncAmbientColor()
        }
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
                    Button("\(store.displayName(for: copy.host)) (\(copy.host.isOnline ? String(localized: "Online") : String(localized: "Offline")))") {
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
        let host = scopedHosts.first
        let config = settings.effective(hostUuid: host?.id ?? "", appId: -1)
        let dimensions = config.resolution.dimensions
        let bitrate = config.automaticBitrate
            ? Int(nightjar_ios_default_bitrate(UInt32(dimensions.width), UInt32(dimensions.height), UInt32(config.frameRate.rawValue))) / 1000
            : Int(config.bitrateMbps.rounded())
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                if let host {
                    Text("Ready for this device and \(store.displayName(for: host))")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NightjarTheme.label)
                }
                Text(verbatim: "\(dimensions.width) × \(dimensions.height), \(config.frameRate.rawValue) FPS, \(bitrate) Mbps · \(config.hdrEnabled ? "HDR" : "SDR") · \(setupCodecName(config.codec))")
                    .font(.system(size: 13))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    settings.homeSetupCardDismissed = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16))
                    .foregroundStyle(NightjarTheme.label)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(LocalizedStringKey("Dismiss"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
        .background(NightjarTheme.glassFill, in: RoundedRectangle(cornerRadius: 18))
    }

    private func setupCodecName(_ codec: StreamCodec) -> String {
        switch codec {
        case .auto: return String(localized: "Codec chosen when streaming starts")
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        case .av1: return "AV1"
        }
    }

    // MARK: - Hero Carousel (`console_hero_phone.xml`)

    private func heroCarouselSection(viewport: CGSize) -> some View {
        let hero = activeHero ?? heroGames[0]
        let cardWidth: CGFloat = min(viewport.width * 216 / 412, max(228, viewport.height - 280) / 1.5)
        let sideInset = max(0, (viewport.width - cardWidth) / 2)
        let cardHeight: CGFloat = cardWidth * 1.5
        let ts = playedTimestamp(hero)

        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(hero.app.name)
                    .font(NightjarTheme.font(size: 34, weight: .semibold))
                    .foregroundStyle(NightjarTheme.label)
                    .lineLimit(1)
                Group {
                    if let ts {
                        Text(store.relativePlayedText(for: ts))
                    } else {
                        Text("On \(store.displayName(for: hero.host))")
                    }
                }
                .foregroundStyle(NightjarTheme.labelSecondary)
                .font(.subheadline)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: -cardWidth * (1 - 258.0 / 290.0)) {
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
                .padding(.vertical, 4)
            }
            .contentMargins(.horizontal, sideInset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $activeHeroId, anchor: .center)

            Button {
                onSelectGame(hero)
            } label: {
                Label(hero.app.running ? LocalizedStringKey("Resume") : LocalizedStringKey("Play"), systemImage: "play.fill")
                    .frame(width: 170, height: 28)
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

            if item.app.running {
                Circle()
                    .fill(NightjarTheme.ok)
                    .frame(width: 9, height: 9)
                    .padding(6)
                    .background(Circle().fill(Color.black.opacity(0.65)))
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous))
        .scaleEffect(focused ? 1 : 232.0 / 290.0, anchor: UnitPoint(x: 0.5, y: 150.0 / 435.0))
        .animation(.easeOut(duration: 0.16), value: focused)
    }

    // MARK: - Horizontal Shelves

    private func shelfSection(title: LocalizedStringKey, items: [GameSelection]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showingLibrary = true } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 20))
                        .foregroundStyle(NightjarTheme.label)
                    Text("\(items.count)")
                        .font(.system(size: 14))
                        .foregroundStyle(NightjarTheme.labelSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16))
                        .foregroundStyle(NightjarTheme.label)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
            }
            .buttonStyle(.plain)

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
                if libraryOnly && searchQuery.isEmpty && hasCollections {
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
                if !libraryOnly && searchQuery.isEmpty {
                    Button("See all") { showingLibrary = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.moonInk)
                }
                Text("\(libraryEntries.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }

            let entriesByID = Dictionary(uniqueKeysWithValues: libraryEntries.map { ($0.id, $0) })
            if searchQuery.isEmpty && presentation.group != .none {
                ForEach(presentation.rows) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        if presentation.rows.count > 1 || section.title != "All Games" {
                            HStack {
                                Text(LocalizedStringKey(section.title))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(NightjarTheme.labelSecondary)
                                Spacer()
                                Text("\(section.games.count)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(NightjarTheme.labelSecondary)
                            }
                        }
                        libraryEntriesView(section.games.compactMap { entriesByID[$0] })
                    }
                }
            } else {
                libraryEntriesView(presentation.order.compactMap { entriesByID[$0] })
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
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(entries) { entry in
                        GameCoverCard(host: entry.primary.host, app: entry.primary.app) { openEntry(entry) }
                            .frame(width: shelfCardWidth)
                    }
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
            onHeroArtwork(nil)
            return
        }
        ambientColor = store.coverAccent(hostUuid: hero.host.id, appId: hero.app.id)
        onHeroArtwork(store.cover(hostUuid: hero.host.id, appId: hero.app.id))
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
