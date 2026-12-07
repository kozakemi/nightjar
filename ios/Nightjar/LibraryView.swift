import SwiftUI

/// Separate library destination using Home's shared cards and multi-PC game picker.
struct LibraryView: View {
    var initialHostUuid: String? = nil
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var host: String?
    @State private var collections = false
    @State private var favorites = false
    @State private var ambient: Color?
    @State private var pendingGame: GameSelection?
    var onSelectGame: (GameSelection) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                HomeView(libraryOnly: true, favoritesOnly: favorites, searchQuery: query,
                         selectedHostUuid: $host, groupByCollection: $collections, ambientColor: $ambient,
                         onOpenPCs: { dismiss() }, onSelectGame: { game in
                             pendingGame = game
                             dismiss()
                         })
            }
            .navigationTitle("All Games")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search games…")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("PCs", selection: $host) {
                            Text("All PCs").tag(String?.none)
                            ForEach(store.hosts.filter(\.paired)) { pc in
                                Text(store.displayName(for: pc)).tag(String?.some(pc.id))
                            }
                        }
                        Toggle("Favorites", isOn: $favorites)
                        Toggle("By collection", isOn: $collections)
                        Picker("Layout", selection: $settings.homeViewLayout) {
                            ForEach(HomeViewLayout.allCases) { layout in Text(layout.label).tag(layout) }
                        }
                        Picker("Card size", selection: $settings.homeCardSize) {
                            ForEach(HomeCardSize.allCases) { size in Text(size.label).tag(size) }
                        }
                    } label: { Label("Filter and layout", systemImage: "line.3.horizontal.decrease.circle") }
                }
            }
        }
        .onDisappear { if let pendingGame { onSelectGame(pendingGame) } }
        .tint(NightjarTheme.moonInk)
        .onAppear { host = initialHostUuid }

    }
}
