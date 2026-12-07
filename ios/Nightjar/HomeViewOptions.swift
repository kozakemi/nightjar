import SwiftUI
import NightjarCore

enum HomeGrouping: String, CaseIterable, Identifiable, Codable {
    case store, type, collection, installation, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .store: return "Store"
        case .type: return "Type"
        case .collection: return "Collection"
        case .installation: return "Installation"
        case .none: return "None"
        }
    }
    var icon: String {
        switch self {
        case .store: return "bag"
        case .type: return "gamecontroller"
        case .collection: return "folder"
        case .installation: return "arrow.down.circle"
        case .none: return "square.stack"
        }
    }
}

enum HomeSorting: String, CaseIterable, Identifiable, Codable {
    case title, last_played, playtime
    var id: String { rawValue }
    var title: String {
        switch self {
        case .title: return "Title"
        case .last_played: return "Last played"
        case .playtime: return "Play time"
        }
    }
    var icon: String {
        switch self {
        case .title: return "list.bullet"
        case .last_played: return "arrow.counterclockwise"
        case .playtime: return "timer"
        }
    }
}

enum HomeOrdering: String, Codable { case ascending, descending }

/// Platform data binding; grouping, available options and ordering are shared Rust policy.
struct HomePresentation: Decodable {
    struct Row: Decodable, Identifiable {
        let id: String
        let title: String
        let games: [String]
    }
    let groups: [HomeGrouping]
    let sorts: [HomeSorting]
    let group: HomeGrouping
    let rows: [Row]
    let order: [String]

    @MainActor
    static func project(_ games: [GameSelection], store: HostStore, settings: SettingsStore,
                        group: HomeGrouping? = nil) -> HomePresentation {
        let facts: [[String: Any]] = games.map { item in
            let metadata = item.app.metadata
            let played = max(UInt64(max(0, store.lastPlayed(hostUuid: item.host.id, appId: item.app.id) ?? 0)),
                             metadata?.last_played ?? 0)
            return ["id": item.id, "title": item.app.name,
                    "store": metadata?.store?.source as Any? ?? NSNull(),
                    "store_name": metadata?.store?.name as Any? ?? NSNull(),
                    "installed": metadata?.installed as Any? ?? NSNull(),
                    "last_played": played,
                    "playtime_minutes": metadata?.playtime_minutes as Any? ?? NSNull(),
                    "collections": item.app.collections]
        }
        let request: [String: Any] = ["games": facts, "group": (group ?? settings.homeGroup).rawValue,
                                     "sort": settings.homeSort.rawValue, "order": settings.homeOrder.rawValue]
        if let data = try? JSONSerialization.data(withJSONObject: request),
           let json = String(data: data, encoding: .utf8),
           let result = json.withCString({ nightjar_ios_home_view($0) }) {
            defer { nightjar_ios_string_free(result) }
            if let value = try? JSONDecoder().decode(Self.self, from: Data(String(cString: result).utf8)) {
                return value
            }
        }
        return HomePresentation(groups: [], sorts: [], group: .none, rows: [], order: games.map(\.id))
    }
}

/// Android HomeViewSheet: one row each for Layout, Group by, Sort by and Card size.
struct HomeViewOptions: View {
    var selectedHostUuid: String? = nil
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var layout: HomeViewLayout = .grid
    @State private var group: HomeGrouping = .none
    @State private var sort: HomeSorting = .title
    @State private var order: HomeOrdering = .ascending
    @State private var size: HomeCardSize = .medium

    private var games: [GameSelection] {
        store.hosts.filter { $0.paired && (selectedHostUuid == nil || $0.id == selectedHostUuid) }.flatMap { host in
            (store.appsByHost[host.id] ?? []).map { GameSelection(host: host, app: $0) }
        }
    }
    private var projection: HomePresentation { HomePresentation.project(games, store: store, settings: settings) }

    private var sheetHeight: CGFloat {
        (layout == .list ? 444 : 540) + (projection.groups.count > 3 ? 80 : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("View").font(.system(size: 24, weight: .semibold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Close"))
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    section("Layout") {
                        HStack(spacing: 8) {
                            ForEach([HomeViewLayout.grid, .list, .rows]) { option in
                                tile(option.label, icon: option.icon, selected: layout == option) { layout = option }
                            }
                        }
                    }
                    section("Group by") {
                        // Android's toggle row wraps when all five metadata choices are available.
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(projection.groups) { option in
                                tile(LocalizedStringKey(option.title), icon: option.icon, selected: group == option) { group = option }
                            }
                        }
                    }
                    section("Sort by") {
                        HStack(spacing: 8) {
                            ForEach(projection.sorts) { option in
                                tile(LocalizedStringKey(option.title),
                                     icon: sort == option ? (order == .ascending ? "chevron.up" : "chevron.down") : option.icon,
                                     selected: sort == option) {
                                    if sort == option { order = order == .ascending ? .descending : .ascending }
                                    else { sort = option }
                                }
                                .accessibilityValue(sort == option ? Text(order == .ascending ? "Ascending" : "Descending") : Text(""))
                            }
                        }
                    }
                    if layout != .list {
                        section("Card size") {
                            HStack(spacing: 8) {
                                ForEach(HomeCardSize.allCases) { option in
                                    tile(option.label, icon: option == .small ? "square.grid.3x3" : option == .medium ? "square.grid.2x2" : "square", selected: size == option) { size = option }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
        }
        .foregroundStyle(NightjarTheme.label)
        .presentationBackground(NightjarTheme.surface)
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(sheetHeight), .large])
        .onAppear {
            layout = settings.homeViewLayout; group = projection.group
            sort = projection.sorts.contains(settings.homeSort) ? settings.homeSort : .title
            order = settings.homeOrder; size = settings.homeCardSize
        }
        .onDisappear {
            settings.homeViewLayout = layout; settings.homeGroup = group
            settings.homeSort = sort; settings.homeOrder = order; settings.homeCardSize = size
        }
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(NightjarTheme.labelSecondary)
            content()
        }
    }

    private func tile(_ title: LocalizedStringKey, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 22))
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .foregroundStyle(selected ? NightjarTheme.moonInk : NightjarTheme.label)
            .background(selected ? NightjarTheme.rubySoft : Color.clear,
                        in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? NightjarTheme.rubyHairline : NightjarTheme.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
