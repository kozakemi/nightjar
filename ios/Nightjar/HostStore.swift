import Foundation
import Network
import SwiftUI
import UIKit
import NightjarCore

/// One host as the engine reports it (`HostSnapshot` JSON); only the fields the UI shows.
struct HostSummary: Identifiable, Decodable, Hashable {
    struct Entry: Decodable, Hashable {
        let uuid: String
        let name: String
        let mac: String?

        enum CodingKeys: String, CodingKey {
            case uuid = "unique_id"
            case name
            case mac
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            uuid = try c.decode(String.self, forKey: .uuid)
            name = try c.decode(String.self, forKey: .name)
            mac = try c.decodeIfPresent(String.self, forKey: .mac)
        }
    }
    let entry: Entry
    let state: String
    let paired: Bool
    let anotherCertificate: Bool
    let runningGameId: Int32
    let runningGameUuid: String?
    let unreachable: String?
    let internetPath: String?
    let cachedRubylightVersion: String?
    var id: String { entry.uuid }
    var hasRunningGame: Bool {
        runningGameId != 0 || !(runningGameUuid?.isEmpty ?? true)
    }

    enum CodingKeys: String, CodingKey {
        case entry, state, paired, unreachable
        case anotherCertificate = "another_certificate"
        case runningGameId = "running_game_id"
        case runningGameUuid = "running_game_uuid"
        case internetPath = "internet_path"
        case capabilitiesJson = "capabilities_json"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entry = try c.decode(Entry.self, forKey: .entry)
        state = try c.decode(String.self, forKey: .state)
        paired = try c.decode(Bool.self, forKey: .paired)
        anotherCertificate = try c.decodeIfPresent(Bool.self, forKey: .anotherCertificate) ?? false
        runningGameId = try c.decodeIfPresent(Int32.self, forKey: .runningGameId) ?? 0
        runningGameUuid = try c.decodeIfPresent(String.self, forKey: .runningGameUuid)
        unreachable = try c.decodeIfPresent(String.self, forKey: .unreachable)
        internetPath = try c.decodeIfPresent(String.self, forKey: .internetPath)
        if let capsRaw = try c.decodeIfPresent(String.self, forKey: .capabilitiesJson),
           let data = capsRaw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ver = obj["rustHostVersion"] as? String, !ver.isEmpty {
            cachedRubylightVersion = ver
        } else {
            cachedRubylightVersion = nil
        }
    }
}

/// Mirrors Android's `PcGridAdapter.RowState`.
enum HostRowState: Int, Hashable {
    case running = 0
    case ready = 1
    case notPaired = 2
    case checking = 3
    case waking = 4
    case offline = 5

    var group: Int {
        self == .waking ? HostRowState.offline.rawValue : rawValue
    }
}

enum SemVer {
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parse(candidate)
        let b = parse(current)
        guard !a.isEmpty, !b.isEmpty else { return false }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    private static func parse(_ raw: String) -> [Int] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let noV = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        let core = noV.split(separator: "-", maxSplits: 1).first.map(String.init) ?? noV
        let parts = core.split(separator: ".")
        guard !parts.isEmpty else { return [] }
        var nums: [Int] = []
        for p in parts {
            guard let n = Int(p) else { return [] }
            nums.append(n)
        }
        return nums
    }
}

/// One app returned by `nightjar_ios_hosts_apps`.
struct GameApp: Identifiable, Decodable, Hashable {
    struct Metadata: Decodable, Hashable {
        struct Store: Decodable, Hashable { let source: String; let name: String }
        let store: Store?
        let installed: Bool?
        let last_played: UInt64?
        let playtime_minutes: UInt64?
    }
    let metadata: Metadata?
    let id: Int32
    let name: String
    let uuid: String
    let hdrSupported: Bool
    let artVersion: String
    let running: Bool
    let collections: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, uuid, running, collections, metadata
        case hdrSupported = "hdr_supported"
        case artVersion = "art_version"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int32.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        uuid = try c.decode(String.self, forKey: .uuid)
        hdrSupported = try c.decode(Bool.self, forKey: .hdrSupported)
        artVersion = try c.decode(String.self, forKey: .artVersion)
        running = try c.decode(Bool.self, forKey: .running)
        collections = try c.decodeIfPresent([String].self, forKey: .collections) ?? []
        metadata = try c.decodeIfPresent(Metadata.self, forKey: .metadata)
    }
}

enum PcPowerAction: Int32, Identifiable {
    case sleep = 0
    case restart = 1
    case shutdown = 2

    var id: Int32 { rawValue }
}

struct LinkTestResult: Decodable, Sendable {
    let ok: Bool
    let latencyMs: Double
    let bandwidthMbps: Double?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, error
        case latencyMs = "latency_ms"
        case bandwidthMbps = "bandwidth_mbps"
    }
}

/// Selected game + its owning host, used for navigation to `GameDetailView`.
struct GameSelection: Identifiable, Hashable {
    let host: HostSummary
    let app: GameApp
    var id: String { "\(host.id)/\(app.id)" }
}

private struct AppsReply: Decodable {
    let ok: Bool
    let error: String?
    let apps: [GameApp]
}

/// Swift face of the engine's host registry (`NightjarHosts`).
@MainActor
final class HostStore: ObservableObject {
    @Published private(set) var hosts: [HostSummary] = []
    @Published private(set) var localNetworkDenied = false
    @Published private(set) var appsByHost: [String: [GameApp]] = [:]
    @Published private(set) var appsErrorByHost: [String: String] = [:]
    @Published private(set) var loadingAppsHosts: Set<String> = []
    @Published private(set) var covers: [String: UIImage] = [:]
    @Published private(set) var coverAccents: [String: Color] = [:]
    @Published private(set) var favoriteKeys: Set<String> = []
    @Published private(set) var lastPlayedByKey: [String: TimeInterval] = [:]
    @Published private(set) var hostAliases: [String: String] = [:]
    @Published private(set) var wakingHostIds: Set<String> = []
    @Published private(set) var latestRubylightVersion: String?

    private let favoritesStorageKey = "nightjar.favorites.app_keys"
    private let recentStorageKey = "nightjar.recent.app_timestamps"
    private let aliasesStorageKey = "nightjar.hosts.aliases"
    private let latestRubylightKey = "nightjar.host_update.latest_version"
    private let latestRubylightCheckedAtKey = "nightjar.host_update.checked_at"
    private var checkingLatestRubylight = false

    nonisolated(unsafe) private var handle: OpaquePointer?
    var rawHandle: OpaquePointer? { handle }
    private var timer: Timer?
    private var localNetworkBrowser: NWBrowser?
    private var discoveredServiceKeys: Set<String> = []
    private var activeResolvers: [String: NWConnection] = [:]
    private var loadingCovers: Set<String> = []
    private var failedCovers: Set<String> = []

    private let coverCacheDir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("NightjarCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    init() {
        let savedFavs = UserDefaults.standard.stringArray(forKey: favoritesStorageKey) ?? []
        self.favoriteKeys = Set(savedFavs)
        if let savedRecent = UserDefaults.standard.dictionary(forKey: recentStorageKey) as? [String: TimeInterval] {
            self.lastPlayedByKey = savedRecent
        }
        if let savedAliases = UserDefaults.standard.dictionary(forKey: aliasesStorageKey) as? [String: String] {
            self.hostAliases = savedAliases
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nightjar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        handle = nightjar_ios_hosts_open(dir.path)
        refresh()
    }

    func start() {
        requestLocalNetworkPermission()
        guard let handle else { return }
        nightjar_ios_hosts_start_polling(handle)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        localNetworkBrowser?.cancel()
        localNetworkBrowser = nil
        for conn in activeResolvers.values {
            conn.cancel()
        }
        activeResolvers.removeAll()
        discoveredServiceKeys.removeAll()
        if let handle { nightjar_ios_hosts_stop_polling(handle) }
    }

    /// Starts a Bonjour browse for `_nvstream._tcp` to prompt for Local Network permission
    /// and automatically discover and add PCs on the local network.
    private func requestLocalNetworkPermission() {
        guard localNetworkBrowser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_nvstream._tcp", domain: nil), using: .tcp)
        browser.stateUpdateHandler = { [weak self] state in
            let denied: Bool
            switch state {
            case .waiting(let error), .failed(let error):
                if case .dns(let code) = error, code == -65570 { // kDNSServiceErr_PolicyDenied
                    denied = true
                } else {
                    denied = false
                }
            default:
                denied = false
            }
            Task { @MainActor [weak self] in
                self?.localNetworkDenied = denied
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor [weak self] in
                self?.handleBrowseResults(results)
            }
        }
        browser.start(queue: .main)
        localNetworkBrowser = browser
    }

    private func handleBrowseResults(_ results: Set<NWBrowser.Result>) {
        var currentKeys: Set<String> = []
        for result in results {
            guard case .service(let name, let type, let domain, _) = result.endpoint else { continue }
            let key = "\(name)|\(type)|\(domain)"
            currentKeys.insert(key)
            if !discoveredServiceKeys.contains(key) {
                discoveredServiceKeys.insert(key)
                resolveDiscoveredService(endpoint: result.endpoint, key: key)
            }
        }
        discoveredServiceKeys = discoveredServiceKeys.intersection(currentKeys)
    }

    private func resolveDiscoveredService(endpoint: NWEndpoint, key: String) {
        activeResolvers[key]?.cancel()
        let conn = NWConnection(to: endpoint, using: .tcp)
        activeResolvers[key] = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                let resolved = conn.currentPath?.remoteEndpoint
                conn.cancel()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeResolvers.removeValue(forKey: key)
                    if let resolved, let (host, port) = Self.extractHostPort(from: resolved) {
                        await self.addDiscoveredHost(address: host, port: port)
                    }
                }
            case .failed:
                conn.cancel()
                Task { @MainActor [weak self] in
                    self?.activeResolvers.removeValue(forKey: key)
                    self?.discoveredServiceKeys.remove(key)
                }
            case .cancelled:
                Task { @MainActor [weak self] in
                    self?.activeResolvers.removeValue(forKey: key)
                }
            default:
                break
            }
        }
        conn.start(queue: .main)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, let pending = self.activeResolvers[key], pending === conn else { return }
            pending.cancel()
            self.activeResolvers.removeValue(forKey: key)
        }
    }

    private func addDiscoveredHost(address: String, port: UInt16) async {
        guard let handle else { return }
        let h = UInt(bitPattern: handle)
        let added = await Task.detached { () -> Bool in
            guard let raw = nightjar_ios_hosts_add_address(OpaquePointer(bitPattern: h), address, port) else {
                return false
            }
            nightjar_ios_string_free(raw)
            return true
        }.value
        if added {
            refresh()
        }
    }

    private static func extractHostPort(from endpoint: NWEndpoint) -> (String, UInt16)? {
        guard case .hostPort(let host, let port) = endpoint else { return nil }
        let hostString: String
        switch host {
        case .ipv4(let addr):
            let bytes = [UInt8](addr.rawValue)
            guard bytes.count == 4 else { return nil }
            hostString = "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3])"
        case .ipv6(let addr):
            let raw = addr.debugDescription
            let base = raw.split(separator: "%").first.map(String.init) ?? raw
            hostString = base
        case .name(let hostname, _):
            hostString = hostname
        @unknown default:
            return nil
        }
        return (hostString, port.rawValue)
    }

    func refresh() {
        guard let handle, let raw = nightjar_ios_hosts_snapshots(handle) else { return }
        defer { nightjar_ios_string_free(raw) }
        hosts = (try? JSONDecoder().decode([HostSummary].self, from: Data(String(cString: raw).utf8))) ?? []

        for host in hosts where host.paired && host.isOnline {
            if appsByHost[host.id] == nil && !loadingAppsHosts.contains(host.id) && appsErrorByHost[host.id] == nil {
                Task { await loadApps(for: host.id) }
            }
        }
    }

    func loadAllApps() async {
        for host in hosts where host.paired && host.isOnline {
            await loadApps(for: host.id)
        }
    }

    func loadApps(for hostUuid: String) async {
        guard let handle, !loadingAppsHosts.contains(hostUuid) else { return }
        loadingAppsHosts.insert(hostUuid)
        let h = UInt(bitPattern: handle)
        let data = await Task.detached { () -> Data? in
            guard let raw = nightjar_ios_hosts_apps(OpaquePointer(bitPattern: h), hostUuid) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return Data(String(cString: raw).utf8)
        }.value
        loadingAppsHosts.remove(hostUuid)

        guard let data, let reply = try? JSONDecoder().decode(AppsReply.self, from: data) else {
            appsErrorByHost[hostUuid] = String(localized: "Could not load games from this PC.")
            return
        }
        if reply.ok {
            appsErrorByHost.removeValue(forKey: hostUuid)
            appsByHost[hostUuid] = reply.apps
        } else {
            appsErrorByHost[hostUuid] = reply.error ?? String(localized: "Could not load games.")
        }
    }

    func coverKey(hostUuid: String, appId: Int32) -> String {
        "\(hostUuid)_\(appId)"
    }

    func displayName(for host: HostSummary) -> String {
        if let alias = hostAliases[host.id], !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return alias
        }
        return host.entry.name
    }

    func renameHost(uuid: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            hostAliases.removeValue(forKey: uuid)
        } else {
            hostAliases[uuid] = trimmed
        }
        UserDefaults.standard.set(hostAliases, forKey: aliasesStorageKey)
    }

    func cover(hostUuid: String, appId: Int32) -> UIImage? {
        covers[coverKey(hostUuid: hostUuid, appId: appId)]
    }

    func coverAccent(hostUuid: String, appId: Int32) -> Color? {
        coverAccents[coverKey(hostUuid: hostUuid, appId: appId)]
    }

    func recordPlayed(hostUuid: String, appId: Int32) {
        let key = "\(hostUuid):\(appId)"
        lastPlayedByKey[key] = Date().timeIntervalSince1970
        UserDefaults.standard.set(lastPlayedByKey, forKey: recentStorageKey)
    }

    func lastPlayed(hostUuid: String, appId: Int32) -> TimeInterval? {
        lastPlayedByKey["\(hostUuid):\(appId)"]
    }

    func relativePlayedText(for timestamp: TimeInterval) -> String {
        let delta = max(0, Date().timeIntervalSince1970 - timestamp)
        if delta < 60 { return String(localized: "Just now") }
        if delta < 3600 { return String(localized: "Played \(Int(delta / 60))m ago") }
        if delta < 86400 { return String(localized: "Played \(Int(delta / 3600))h ago") }
        return String(localized: "Played \(Int(delta / 86400))d ago")
    }

    func loadCoverIfNeeded(hostUuid: String, appId: Int32) {
        let key = coverKey(hostUuid: hostUuid, appId: appId)
        if covers[key] != nil || loadingCovers.contains(key) || failedCovers.contains(key) {
            return
        }
        let diskUrl = coverCacheDir.appendingPathComponent("\(key).img")
        if let diskData = try? Data(contentsOf: diskUrl), let image = UIImage(data: diskData) {
            covers[key] = image
            coverAccents[key] = image.dominantAccentColor()
            return
        }
        guard let handle else { return }
        loadingCovers.insert(key)
        let h = UInt(bitPattern: handle)
        Task {
            let bytes = await Task.detached { () -> Data? in
                var length: Int = 0
                guard let ptr = nightjar_ios_hosts_box_art(OpaquePointer(bitPattern: h), hostUuid, appId, &length),
                      length > 0 else {
                    return nil
                }
                defer { nightjar_ios_bytes_free(ptr, length) }
                return Data(bytes: ptr, count: length)
            }.value
            loadingCovers.remove(key)
            if let bytes, let image = UIImage(data: bytes) {
                covers[key] = image
                coverAccents[key] = image.dominantAccentColor()
                try? bytes.write(to: diskUrl, options: .atomic)
            } else {
                failedCovers.insert(key)
            }
        }
    }

    func quitRunningApp(hostUuid: String) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        let error = await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_quit_app(OpaquePointer(bitPattern: h), hostUuid) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
        await loadApps(for: hostUuid)
        return error
    }

    /// Outcome of adding a PC manually.
    enum AddOutcome {
        case added(HostSummary)
        case failed(String)
    }

    /// Adds a PC by address; returns the added host or an error text.
    func add(address typed: String, port: UInt16) async -> AddOutcome {
        guard let handle else { return .failed(String(localized: "The engine did not start.")) }
        let (address, port) = Self.split(typed, defaultPort: port)
        let h = UInt(bitPattern: handle)
        let jsonData = await Task.detached { () -> Data? in
            guard let raw = nightjar_ios_hosts_add_address(OpaquePointer(bitPattern: h), address, port) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return Data(String(cString: raw).utf8)
        }.value
        refresh()
        if let jsonData, let host = try? JSONDecoder().decode(HostSummary.self, from: jsonData) {
            return .added(host)
        }
        return .failed(String(localized: "That PC did not answer. Check the address and that the host is running. If iOS asked to find devices on your local network, allow it (Settings › Nightjar › Local Network)."))
    }

    /// Accepts "host", "host:port" and "[v6]:port", with or without a scheme.
    static func split(_ typed: String, defaultPort: UInt16) -> (String, UInt16) {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scheme = text.range(of: "://") { text = String(text[scheme.upperBound...]) }
        text = String(text.prefix { $0 != "/" })
        if text.hasPrefix("["), let close = text.firstIndex(of: "]") {
            let host = String(text[text.index(after: text.startIndex)..<close])
            let rest = text[text.index(after: close)...]
            return (host, rest.hasPrefix(":") ? UInt16(rest.dropFirst()) ?? defaultPort : defaultPort)
        }
        if text.filter({ $0 == ":" }).count == 1, let colon = text.firstIndex(of: ":") {
            return (String(text[..<colon]), UInt16(text[text.index(after: colon)...]) ?? defaultPort)
        }
        return (text, defaultPort)
    }

    /// Pairs with the PIN typed into the PC; returns an error text, or nil on success.
    func pair(uuid: String, pin: String) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        let message = await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_pair(OpaquePointer(bitPattern: h), uuid, pin) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
        refresh()
        return message
    }

    func isFavorite(hostUuid: String, appId: Int32) -> Bool {
        favoriteKeys.contains(coverKey(hostUuid: hostUuid, appId: appId))
    }

    func toggleFavorite(hostUuid: String, appId: Int32) {
        let key = coverKey(hostUuid: hostUuid, appId: appId)
        if favoriteKeys.contains(key) {
            favoriteKeys.remove(key)
        } else {
            favoriteKeys.insert(key)
        }
        UserDefaults.standard.set(Array(favoriteKeys), forKey: favoritesStorageKey)
    }

    /// Sends Wake-on-LAN magic packets for `uuid`; returns nil on success or an error message.
    func wake(uuid: String) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        wakingHostIds.insert(uuid)
        let h = UInt(bitPattern: handle)
        let err = await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_wake(OpaquePointer(bitPattern: h), uuid) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
        if err != nil {
            wakingHostIds.remove(uuid)
        } else {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                self?.wakingHostIds.remove(uuid)
            }
        }
        return err
    }

    func rowState(for host: HostSummary) -> HostRowState {
        if host.isOnline {
            if !host.paired { return .notPaired }
            return host.hasRunningGame ? .running : .ready
        }
        if wakingHostIds.contains(host.id) { return .waking }
        return host.state.caseInsensitiveCompare("Offline") == .orderedSame ? .offline : .checking
    }

    func runningApp(for host: HostSummary) -> GameApp? {
        guard host.hasRunningGame, let apps = appsByHost[host.id] else { return nil }
        return apps.first(where: { app in
            if let ru = host.runningGameUuid, !ru.isEmpty, app.uuid == ru { return true }
            if host.runningGameId != 0, app.id == host.runningGameId { return true }
            return app.running
        })
    }

    /// Checks GitHub for the latest Rubylight host release (throttled to 12 hours, matching Android's `HostUpdateChecker`).
    func checkLatestRubylightVersionIfNeeded() {
        let defaults = UserDefaults.standard
        if latestRubylightVersion == nil {
            let cached = defaults.string(forKey: latestRubylightKey)
            if let cached, !cached.isEmpty { latestRubylightVersion = cached }
        }
        let last = defaults.double(forKey: latestRubylightCheckedAtKey)
        let now = Date().timeIntervalSince1970
        guard !checkingLatestRubylight, now - last >= 12 * 3600 else { return }
        checkingLatestRubylight = true
        Task { [weak self] in
            defer { self?.checkingLatestRubylight = false }
            guard let url = URL(string: "https://api.github.com/repos/RamazanKara/Rubylight/releases/latest") else { return }
            var req = URLRequest(url: url)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 10
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = obj["tag_name"] as? String else { return }
            let clean = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
            guard !clean.isEmpty else { return }
            defaults.set(clean, forKey: self?.latestRubylightKey ?? "nightjar.host_update.latest_version")
            defaults.set(Date().timeIntervalSince1970, forKey: self?.latestRubylightCheckedAtKey ?? "nightjar.host_update.checked_at")
            self?.latestRubylightVersion = clean
        }
    }

    /// Sends Sleep, Restart, or Shut down to `uuid`; returns nil on success or an error message.
    func power(uuid: String, action: PcPowerAction) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        let code = action.rawValue
        let err = await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_power(OpaquePointer(bitPattern: h), uuid, code) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
        refresh()
        return err
    }

    /// Saves an Instant Replay clip on the PC; returns nil on success or an error message.
    func saveDvrClip(uuid: String) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        return await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_dvr_clip(OpaquePointer(bitPattern: h), uuid) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
    }

    /// Starts or stops DVR recording on the PC; returns nil on success or an error message.
    func setDvrRecording(uuid: String, start: Bool) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        return await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_dvr_record(OpaquePointer(bitPattern: h), uuid, start) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
    }

    /// Suspends or resumes the running game on the PC; returns nil on success or an error message.
    func setGameSuspended(uuid: String, suspend: Bool) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        return await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_suspend(OpaquePointer(bitPattern: h), uuid, suspend) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
    }

    /// Runs a latency and link bandwidth test against `uuid`.
    func linkTest(uuid: String) async -> LinkTestResult {
        guard let handle else {
            return LinkTestResult(ok: false, latencyMs: -1, bandwidthMbps: nil, error: String(localized: "The engine did not start."))
        }
        let h = UInt(bitPattern: handle)
        let data = await Task.detached { () -> Data? in
            guard let raw = nightjar_ios_hosts_link_test(OpaquePointer(bitPattern: h), uuid) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return Data(String(cString: raw).utf8)
        }.value
        if let data, let parsed = try? JSONDecoder().decode(LinkTestResult.self, from: data) {
            return parsed
        }
        return LinkTestResult(ok: false, latencyMs: -1, bandwidthMbps: nil, error: String(localized: "Link test failed."))
    }

    /// Adds and pairs a PC from a `rubylight://pair?...` QR link; returns nil on success or an error message.
    func pairByUri(_ uri: String) async -> String? {
        guard let handle else { return String(localized: "The engine did not start.") }
        let h = UInt(bitPattern: handle)
        let message = await Task.detached { () -> String? in
            guard let raw = nightjar_ios_hosts_pair_uri(OpaquePointer(bitPattern: h), uri) else { return nil }
            defer { nightjar_ios_string_free(raw) }
            return String(cString: raw)
        }.value
        refresh()
        return message
    }

    /// Removes a PC from the host registry.
    func remove(uuid: String) {
        guard let handle else { return }
        _ = nightjar_ios_hosts_remove(handle, uuid)
        appsByHost.removeValue(forKey: uuid)
        appsErrorByHost.removeValue(forKey: uuid)
        refresh()
    }

    deinit {
        if let handle { nightjar_ios_hosts_free(handle) }
    }
}
