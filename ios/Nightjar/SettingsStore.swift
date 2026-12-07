import Foundation
import SwiftUI
import UIKit
import VideoToolbox

enum StreamResolution: String, CaseIterable, Identifiable, Codable {
    case hd720 = "720p"
    case fhd1080 = "1080p"
    case qhd1440 = "1440p"
    case uhd4k = "4K"
    case native = "Native"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .hd720: return "720p"
        case .fhd1080: return "1080p"
        case .qhd1440: return "1440p"
        case .uhd4k: return "4K"
        case .native: return "Native"
        }
    }

    @MainActor
    var dimensions: (width: Int32, height: Int32) {
        switch self {
        case .hd720: return (1280, 720)
        case .fhd1080: return (1920, 1080)
        case .qhd1440: return (2560, 1440)
        case .uhd4k: return (3840, 2160)
        case .native:
            let bounds = UIScreen.main.nativeBounds
            let longEdge = Int32(max(bounds.width, bounds.height).rounded()) & ~1
            let shortEdge = Int32(min(bounds.width, bounds.height).rounded()) & ~1
            return (max(longEdge, 640), max(shortEdge, 360))
        }
    }
}

enum StreamFrameRate: Int, CaseIterable, Identifiable, Codable {
    case fps30 = 30
    case fps60 = 60
    case fps90 = 90
    case fps120 = 120

    var id: Int { rawValue }
    var title: String { "\(rawValue) FPS" }
}

enum StreamCodec: Int32, CaseIterable, Identifiable, Codable {
    case auto = 0
    case h264 = 1
    case hevc = 2
    case av1 = 3

    var id: Int32 { rawValue }

    static var isAv1HardwareSupported: Bool {
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
    }

    static var availableCases: [StreamCodec] {
        isAv1HardwareSupported ? allCases : [.auto, .h264, .hevc]
    }

    var label: LocalizedStringKey {
        switch self {
        case .auto: return "Automatic"
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        case .av1: return "AV1"
        }
    }
}

enum StreamScaleMode: String, CaseIterable, Identifiable, Codable {
    case fit = "fit"
    case fill = "fill"
    case stretch = "stretch"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .fit: return "Fit"
        case .fill: return "Fill"
        case .stretch: return "Stretch"
        }
    }
}

/// Android `performance_overlay_position`; raw values match Android's.
enum OverlayPosition: String, CaseIterable, Identifiable, Codable {
    case topLeft = "top_left"
    case topRight = "top_right"
    case bottomLeft = "bottom_left"
    case bottomRight = "bottom_right"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        }
    }

    var alignment: Alignment {
        switch self {
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        }
    }
}

/// Android `list_gamepad_quit_combo`; raw values and masks match `nightjar_policy::controller::state_machine`.
enum GamepadQuitCombo: String, CaseIterable, Identifiable, Codable {
    case off = "off"
    case selectLbRbY = "select_lb_rb_y"
    case startLbRbA = "start_lb_rb_a"
    case startLbRbB = "start_lb_rb_b"
    case lbRbXY = "lb_rb_x_y"
    case lbRbAB = "lb_rb_a_b"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .off: return "Off"
        case .selectLbRbY: return "Select+LB+RB+Y"
        case .startLbRbA: return "Start+LB+RB+A"
        case .startLbRbB: return "Start+LB+RB+B"
        case .lbRbXY: return "LB+RB+X+Y"
        case .lbRbAB: return "LB+RB+A+B"
        }
    }

    /// Physical button mask before face-button flip.
    var mask: UInt32 {
        let shoulders: UInt32 = 0x0100 | 0x0200
        switch self {
        case .off: return 0
        case .selectLbRbY: return shoulders | 0x0020 | 0x8000
        case .startLbRbA: return shoulders | 0x0010 | 0x1000
        case .startLbRbB: return shoulders | 0x0010 | 0x2000
        case .lbRbXY: return shoulders | 0x4000 | 0x8000
        case .lbRbAB: return shoulders | 0x1000 | 0x2000
        }
    }
}

/// Android `list_control_center_scale`: scales the in-stream Control Center card.
enum ControlCenterScale: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case p75 = "75"
    case p85 = "85"
    case p100 = "100"
    case p115 = "115"
    case p130 = "130"
    case p150 = "150"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .auto: return "Automatic"
        case .p75: return "75%"
        case .p85: return "85%"
        case .p100: return "100%"
        case .p115: return "115%"
        case .p130: return "130%"
        case .p150: return "150%"
        }
    }

    var multiplier: CGFloat {
        switch self {
        case .auto, .p100: return 1.0
        case .p75: return 0.75
        case .p85: return 0.85
        case .p115: return 1.15
        case .p130: return 1.30
        case .p150: return 1.50
        }
    }
}

enum StreamSharpness: Int, CaseIterable, Identifiable, Codable {
    case off = 0
    case low = 1
    case high = 2

    var id: Int { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .off: return "Off"
        case .low: return "Balanced"
        case .high: return "Sharp"
        }
    }

    var amount: Float {
        switch self {
        case .off: return 0.0
        case .low: return 0.3
        case .high: return 0.65
        }
    }
}

enum AudioLayout: Int32, CaseIterable, Identifiable, Codable {
    case stereo = 2
    case surround51 = 6
    case surround71 = 8

    var id: Int32 { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .stereo: return "Stereo"
        case .surround51: return "5.1 Surround"
        case .surround71: return "7.1 Surround"
        }
    }
}

enum StartScreenMode: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case home = "home"
    case pcs = "pcs"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .auto: return "Automatic"
        case .home: return "Home"
        case .pcs: return "PCs"
        }
    }
}

enum HomeViewLayout: String, CaseIterable, Identifiable, Codable {
    case grid = "grid"
    case rows = "rows"
    case list = "list"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .grid: return "Grid"
        case .rows: return "Rows"
        case .list: return "List"
        }
    }

    var icon: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .rows: return "rectangle.grid.1x2"
        case .list: return "list.bullet"
        }
    }
}

enum HomeCardSize: String, CaseIterable, Identifiable, Codable {
    case small = "small"
    case medium = "medium"
    case large = "large"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }
}

enum TouchMode: String, CaseIterable, Identifiable, Codable {
    case trackpad = "trackpad"
    case directMouse = "direct_mouse"
    case multiTouch = "multi_touch"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .trackpad: return "Trackpad"
        case .directMouse: return "Direct mouse"
        case .multiTouch: return "Multi-touch"
        }
    }
}

enum StreamOrientationMode: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case landscape = "landscape"
    case portrait = "portrait"
    case rotate = "rotate"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .auto: return "Automatic"
        case .landscape: return "Landscape"
        case .portrait: return "Portrait"
        case .rotate: return "Follow device"
        }
    }
}

struct StreamOverride: Codable, Equatable {
    var resolution: StreamResolution?
    var frameRate: StreamFrameRate?
    var bitrateMbps: Double?
    var codec: StreamCodec?
    var hdrEnabled: Bool?
    var yuv444: Bool?
    var scaleMode: StreamScaleMode?
    var sharpness: StreamSharpness?
    var audioLayout: AudioLayout?
    var touchMode: TouchMode?
    var onScreenController: Bool?
    var quitOnLeave: Bool?
    var orientation: StreamOrientationMode?

    var playAudioOnPC: Bool?
    var muteAudioByDefault: Bool?
    var trackpadSensitivity: Double?
    var invertScroll: Bool?
    var enableHaptics: Bool?
    var stickDeadzonePercent: Double?
    var triggerDeadzonePercent: Double?
    var mouseSpeedPercent: Double?
    var overlayPosition: OverlayPosition?
    var controlCenterScale: ControlCenterScale?
    var pcKeyboardSizePercent: Double?
    var pcKeyboardOpacityPercent: Double?
    var micGainPercent: Double?
    var micVoiceProcessing: Bool?
    var flipFaceButtons: Bool?
    var gamepadQuitCombo: GamepadQuitCombo?
    var vibrateOnScreenControls: Bool?
    var autoHideOnScreenControls: Bool?
    var onScreenControllerOpacity: Double?
    var showPerformanceOverlay: Bool?
    var autoRecoverStream: Bool?
    var useExternalDisplay: Bool?

    var automaticBitrate: Bool?
    var fullColorRange: Bool?
    var sdrTenBit: Bool?
    var networkGrace: NetworkGrace?
    var isEmpty: Bool {
        self == StreamOverride()
    }
}

struct EffectiveStreamSettings: Sendable {
    let resolution: StreamResolution
    let frameRate: StreamFrameRate
    let bitrateMbps: Double
    let codec: StreamCodec
    let hdrEnabled: Bool
    let yuv444: Bool
    let scaleMode: StreamScaleMode
    let sharpness: StreamSharpness
    let audioLayout: AudioLayout
    let playAudioOnPC: Bool
    let muteAudioByDefault: Bool
    let trackpadSensitivity: Double
    let invertScroll: Bool
    let touchMode: TouchMode
    let enableHaptics: Bool
    let stickDeadzonePercent: Double
    let triggerDeadzonePercent: Double
    let mouseSpeedPercent: Double
    let overlayPosition: OverlayPosition
    let controlCenterScale: ControlCenterScale
    let pcKeyboardSizePercent: Double
    let pcKeyboardOpacityPercent: Double
    let micGainPercent: Double
    let micVoiceProcessing: Bool
    let flipFaceButtons: Bool
    let gamepadQuitCombo: GamepadQuitCombo
    let vibrateOnScreenControls: Bool
    let autoHideOnScreenControls: Bool
    let onScreenController: Bool
    let onScreenControllerOpacity: Double
    let showPerformanceOverlay: Bool
    let autoRecoverStream: Bool
    let useExternalDisplay: Bool
    let quitOnLeave: Bool
    let orientation: StreamOrientationMode

    let automaticBitrate: Bool
    let fullColorRange: Bool
    let sdrTenBit: Bool
    let networkGrace: NetworkGrace
    var summaryText: String {
        automaticBitrate ? "\(resolution.rawValue) · \(frameRate.rawValue) FPS · \(String(localized: "Automatic bitrate"))" : "\(resolution.rawValue) · \(frameRate.rawValue) FPS · \(Int(bitrateMbps.rounded())) Mbps"
    }
}

/// Persistent client preferences for video, audio, and touch controls, with per-PC and per-game overrides.
@MainActor
final class SettingsStore: ObservableObject {
    private typealias Catalog = SettingsCatalogGen
    private enum Keys {
        static let hostOverrides = "nightjar.overrides.hosts"
        static let gameOverrides = "nightjar.overrides.games"
    }

    @Published private(set) var profiles: [StreamProfile] = []
    @Published private(set) var activeProfileID: String?
    var activeProfile: StreamProfile? { profiles.first { $0.id == activeProfileID } }

    private let defaults: UserDefaults

    @Published var automaticBitrate: Bool {
        didSet { defaults.set(automaticBitrate, forKey: Catalog.automaticBitrate.key) }
    }
    @Published var fullColorRange: Bool {
        didSet { defaults.set(fullColorRange, forKey: Catalog.fullColorRange.key) }
    }
    @Published var sdrTenBit: Bool {
        didSet { defaults.set(sdrTenBit, forKey: Catalog.sdrTenBit.key) }
    }
    @Published var networkGrace: NetworkGrace {
        didSet { defaults.set(networkGrace.rawValue, forKey: Catalog.networkGrace.key) }
    }
    @Published var resolution: StreamResolution {
        didSet { defaults.set(resolution.rawValue, forKey: Catalog.resolution.key) }
    }
    @Published var frameRate: StreamFrameRate {
        didSet { defaults.set(frameRate.rawValue, forKey: Catalog.frameRate.key) }
    }
    @Published var bitrateMbps: Double {
        didSet { defaults.set(bitrateMbps, forKey: Catalog.bitrateMbps.key) }
    }
    @Published var codec: StreamCodec {
        didSet { defaults.set(codec.rawValue, forKey: Catalog.codec.key) }
    }
    @Published var hdrEnabled: Bool {
        didSet { defaults.set(hdrEnabled, forKey: Catalog.hdrEnabled.key) }
    }
    @Published var muteAudioByDefault: Bool {
        didSet { defaults.set(muteAudioByDefault, forKey: Catalog.muteAudioByDefault.key) }
    }
    @Published var playAudioOnPC: Bool {
        didSet { defaults.set(playAudioOnPC, forKey: Catalog.playAudioOnPC.key) }
    }
    @Published var trackpadSensitivity: Double {
        didSet { defaults.set(trackpadSensitivity, forKey: Catalog.trackpadSensitivity.key) }
    }
    @Published var invertScroll: Bool {
        didSet { defaults.set(invertScroll, forKey: Catalog.invertScroll.key) }
    }
    @Published var onScreenController: Bool {
        didSet { defaults.set(onScreenController, forKey: Catalog.onScreenController.key) }
    }
    @Published var onScreenControllerOpacity: Double {
        didSet { defaults.set(onScreenControllerOpacity, forKey: Catalog.onScreenControllerOpacity.key) }
    }
    @Published var showPerformanceOverlay: Bool {
        didSet { defaults.set(showPerformanceOverlay, forKey: Catalog.showPerformanceOverlay.key) }
    }
    @Published var autoRecoverStream: Bool {
        didSet { defaults.set(autoRecoverStream, forKey: Catalog.autoRecoverStream.key) }
    }
    @Published var touchMode: TouchMode {
        didSet { defaults.set(touchMode.rawValue, forKey: Catalog.touchMode.key) }
    }
    @Published var enableHaptics: Bool {
        didSet { defaults.set(enableHaptics, forKey: Catalog.enableHaptics.key) }
    }
    @Published var yuv444: Bool {
        didSet { defaults.set(yuv444, forKey: Catalog.yuv444.key) }
    }
    @Published var scaleMode: StreamScaleMode {
        didSet { defaults.set(scaleMode.rawValue, forKey: Catalog.scaleMode.key) }
    }
    @Published var sharpness: StreamSharpness {
        didSet { defaults.set(sharpness.rawValue, forKey: Catalog.sharpness.key) }
    }
    @Published var audioLayout: AudioLayout {
        didSet { defaults.set(audioLayout.rawValue, forKey: Catalog.audioLayout.key) }
    }
    @Published var useExternalDisplay: Bool {
        didSet { defaults.set(useExternalDisplay, forKey: Catalog.useExternalDisplay.key) }
    }
    @Published var streamOrientation: StreamOrientationMode {
        didSet { defaults.set(streamOrientation.rawValue, forKey: Catalog.streamOrientation.key) }
    }
    @Published var stickDeadzonePercent: Double {
        didSet { defaults.set(stickDeadzonePercent, forKey: Catalog.stickDeadzonePercent.key) }
    }
    /// Android `seekbar_mouse_speed` (25-400 %, default 100): physical mouse pointer speed.
    @Published var mouseSpeedPercent: Double {
        didSet { defaults.set(mouseSpeedPercent, forKey: Catalog.mouseSpeedPercent.key) }
    }
    /// Android `seekbar_mic_gain` (25-400 %, default 100).
    @Published var micGainPercent: Double {
        didSet { defaults.set(micGainPercent, forKey: Catalog.micGainPercent.key) }
    }
    /// Android echo cancellation + noise suppression, merged: iOS voice-chat processing.
    @Published var micVoiceProcessing: Bool {
        didSet { defaults.set(micVoiceProcessing, forKey: Catalog.micVoiceProcessing.key) }
    }
    /// Android `seekbar_pc_keyboard_size` (30-70 %, default 50): scales key height.
    @Published var pcKeyboardSizePercent: Double {
        didSet { defaults.set(pcKeyboardSizePercent, forKey: Catalog.pcKeyboardSizePercent.key) }
    }
    /// Android `seekbar_pc_keyboard_opacity` (30-100 %, default 90).
    @Published var pcKeyboardOpacityPercent: Double {
        didSet { defaults.set(pcKeyboardOpacityPercent, forKey: Catalog.pcKeyboardOpacityPercent.key) }
    }
    @Published var overlayPosition: OverlayPosition {
        didSet { defaults.set(overlayPosition.rawValue, forKey: Catalog.overlayPosition.key) }
    }
    /// Android `list_control_center_scale` (default Automatic).
    @Published var controlCenterScale: ControlCenterScale {
        didSet { defaults.set(controlCenterScale.rawValue, forKey: Catalog.controlCenterScale.key) }
    }
    @Published var triggerDeadzonePercent: Double {
        didSet { defaults.set(triggerDeadzonePercent, forKey: Catalog.triggerDeadzonePercent.key) }
    }
    /// Android `checkbox_flip_face_buttons`: swaps A/B and X/Y.
    @Published var flipFaceButtons: Bool {
        didSet { defaults.set(flipFaceButtons, forKey: Catalog.flipFaceButtons.key) }
    }
    /// Android `list_gamepad_quit_combo`: physical button combo to leave the stream.
    @Published var gamepadQuitCombo: GamepadQuitCombo {
        didSet { defaults.set(gamepadQuitCombo.rawValue, forKey: Catalog.gamepadQuitCombo.key) }
    }
    /// Android `checkbox_vibrate_osc` (default true).
    @Published var vibrateOnScreenControls: Bool {
        didSet { defaults.set(vibrateOnScreenControls, forKey: Catalog.vibrateOnScreenControls.key) }
    }
    /// Android `checkbox_osc_auto_hide` (default true).
    @Published var autoHideOnScreenControls: Bool {
        didSet { defaults.set(autoHideOnScreenControls, forKey: Catalog.autoHideOnScreenControls.key) }
    }
    @Published var themeMode: AppThemeMode {
        didSet {
            NightjarTheme.preference = themeMode
            defaults.set(themeMode.rawValue, forKey: Catalog.themeMode.key)
        }
    }
    @Published var startScreen: StartScreenMode {
        didSet { defaults.set(startScreen.rawValue, forKey: Catalog.startScreen.key) }
    }
    @Published var homeViewLayout: HomeViewLayout {
        didSet { defaults.set(homeViewLayout.rawValue, forKey: Catalog.homeViewLayout.key) }
    }
    @Published var homeGroup: HomeGrouping {
        didSet { defaults.set(homeGroup.rawValue, forKey: Catalog.homeGroup.key) }
    }
    @Published var homeSort: HomeSorting {
        didSet { defaults.set(homeSort.rawValue, forKey: Catalog.homeSort.key) }
    }
    @Published var homeOrder: HomeOrdering {
        didSet { defaults.set(homeOrder.rawValue, forKey: Catalog.homeOrder.key) }
    }
    @Published var homeCardSize: HomeCardSize {
        didSet { defaults.set(homeCardSize.rawValue, forKey: Catalog.homeCardSize.key) }
    }
    @Published var consoleHomeEnabled: Bool {
        didSet { defaults.set(consoleHomeEnabled, forKey: Catalog.consoleHomeEnabled.key) }
    }
    @Published var homeSetupCardDismissed: Bool {
        didSet { defaults.set(homeSetupCardDismissed, forKey: Catalog.homeSetupCardDismissed.key) }
    }
    @Published var settingsMoreExpanded: Bool {
        didSet { defaults.set(settingsMoreExpanded, forKey: Catalog.settingsMoreExpanded.key) }
    }
    @Published private(set) var hostOverrides: [String: StreamOverride] = [:]
    @Published private(set) var gameOverrides: [String: StreamOverride] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.automaticBitrate = Catalog.automaticBitrate.read(from: defaults)
        self.fullColorRange = Catalog.fullColorRange.read(from: defaults)
        self.sdrTenBit = Catalog.sdrTenBit.read(from: defaults)
        self.networkGrace = Catalog.networkGrace.read(from: defaults)

        self.consoleHomeEnabled = Catalog.consoleHomeEnabled.read(from: defaults)
        self.resolution = Catalog.resolution.read(from: defaults)
        self.frameRate = Catalog.frameRate.read(from: defaults)
        self.bitrateMbps = Catalog.bitrateMbps.read(from: defaults)
        self.codec = Catalog.codec.read(from: defaults)
        self.hdrEnabled = Catalog.hdrEnabled.read(from: defaults)
        self.muteAudioByDefault = Catalog.muteAudioByDefault.read(from: defaults)
        self.playAudioOnPC = Catalog.playAudioOnPC.read(from: defaults)
        self.trackpadSensitivity = Catalog.trackpadSensitivity.read(from: defaults)
        self.invertScroll = Catalog.invertScroll.read(from: defaults)
        self.onScreenController = Catalog.onScreenController.read(from: defaults)
        self.onScreenControllerOpacity = Catalog.onScreenControllerOpacity.read(from: defaults)
        self.showPerformanceOverlay = Catalog.showPerformanceOverlay.read(from: defaults)
        self.autoRecoverStream = Catalog.autoRecoverStream.read(from: defaults)
        self.touchMode = Catalog.touchMode.read(from: defaults)
        self.enableHaptics = Catalog.enableHaptics.read(from: defaults)
        self.yuv444 = Catalog.yuv444.read(from: defaults)
        self.scaleMode = Catalog.scaleMode.read(from: defaults)
        self.sharpness = Catalog.sharpness.read(from: defaults)
        self.audioLayout = Catalog.audioLayout.read(from: defaults)
        self.useExternalDisplay = Catalog.useExternalDisplay.read(from: defaults)
        self.streamOrientation = Catalog.streamOrientation.read(from: defaults)
        self.stickDeadzonePercent = Catalog.stickDeadzonePercent.read(from: defaults)
        self.mouseSpeedPercent = Catalog.mouseSpeedPercent.read(from: defaults)
        self.micGainPercent = Catalog.micGainPercent.read(from: defaults)
        self.micVoiceProcessing = Catalog.micVoiceProcessing.read(from: defaults)
        self.pcKeyboardSizePercent = Catalog.pcKeyboardSizePercent.read(from: defaults)
        self.pcKeyboardOpacityPercent = Catalog.pcKeyboardOpacityPercent.read(from: defaults)
        self.overlayPosition = Catalog.overlayPosition.read(from: defaults)
        self.controlCenterScale = Catalog.controlCenterScale.read(from: defaults)
        self.triggerDeadzonePercent = Catalog.triggerDeadzonePercent.read(from: defaults)
        self.flipFaceButtons = Catalog.flipFaceButtons.read(from: defaults)
        self.gamepadQuitCombo = Catalog.gamepadQuitCombo.read(from: defaults)
        self.vibrateOnScreenControls = Catalog.vibrateOnScreenControls.read(from: defaults)
        self.autoHideOnScreenControls = Catalog.autoHideOnScreenControls.read(from: defaults)
        self.themeMode = Catalog.themeMode.read(from: defaults)
        self.startScreen = Catalog.startScreen.read(from: defaults)
        self.homeViewLayout = Catalog.homeViewLayout.read(from: defaults)
        self.homeCardSize = Catalog.homeCardSize.read(from: defaults)
        self.homeGroup = Catalog.homeGroup.read(from: defaults)
        self.homeSort = Catalog.homeSort.read(from: defaults)
        self.homeOrder = Catalog.homeOrder.read(from: defaults)
        self.homeSetupCardDismissed = Catalog.homeSetupCardDismissed.read(from: defaults)
        self.settingsMoreExpanded = Catalog.settingsMoreExpanded.read(from: defaults)
        NightjarTheme.preference = themeMode

        if let data = defaults.data(forKey: "nightjar.profiles.v1"),
           let decoded = try? JSONDecoder().decode([StreamProfile].self, from: data) {
            profiles = decoded
        }
        activeProfileID = defaults.string(forKey: "nightjar.profiles.active")
        if !profiles.contains(where: { $0.id == activeProfileID }) { activeProfileID = nil }

        if let data = defaults.data(forKey: Keys.hostOverrides),
           let decoded = try? JSONDecoder().decode([String: StreamOverride].self, from: data) {
            self.hostOverrides = decoded
        }
        if let data = defaults.data(forKey: Keys.gameOverrides),
           let decoded = try? JSONDecoder().decode([String: StreamOverride].self, from: data) {
            self.gameOverrides = decoded
        }
    }

    func profileNameProblem(_ name: String, exceptID: String? = nil) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.count > 32 { return String(localized: "Use a name between 1 and 32 characters.") }
        if profiles.contains(where: { $0.id != exceptID && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
            return String(localized: "A profile with this name already exists.")
        }
        return nil
    }

    func saveProfile(id: String? = nil, name: String) -> String? {
        if let problem = profileNameProblem(name, exceptID: id) { return problem }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id, let index = profiles.firstIndex(where: { $0.id == id }) {
            profiles[index].name = title
        } else {
            guard profiles.count < 50 else { return String(localized: "You can save up to 50 profiles.") }
            profiles.append(StreamProfile(id: UUID().uuidString, name: title, values: currentProfileValues()))
        }
        persistProfiles()
        return nil
    }

    func setProfileValues(_ values: StreamOverride, id: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].values = values
        persistProfiles()
    }

    func useProfile(_ id: String?) {
        activeProfileID = profiles.contains { $0.id == id } ? id : nil
        defaults.set(activeProfileID, forKey: "nightjar.profiles.active")
    }

    func removeProfile(_ id: String) {
        if activeProfileID == id { useProfile(nil) }
        profiles.removeAll { $0.id == id }
        persistProfiles()
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) { defaults.set(data, forKey: "nightjar.profiles.v1") }
    }

    func currentProfileValues() -> StreamOverride {
        let resolved = effective(hostUuid: "", appId: -1)
        return StreamOverride(
            resolution: resolved.resolution,
            frameRate: resolved.frameRate,
            bitrateMbps: resolved.bitrateMbps,
            codec: resolved.codec,
            hdrEnabled: resolved.hdrEnabled,
            yuv444: resolved.yuv444,
            scaleMode: resolved.scaleMode,
            sharpness: resolved.sharpness,
            audioLayout: resolved.audioLayout,
            touchMode: resolved.touchMode,
            onScreenController: resolved.onScreenController,
            quitOnLeave: resolved.quitOnLeave,
            orientation: resolved.orientation,
            playAudioOnPC: resolved.playAudioOnPC,
            muteAudioByDefault: resolved.muteAudioByDefault,
            trackpadSensitivity: resolved.trackpadSensitivity,
            invertScroll: resolved.invertScroll,
            enableHaptics: resolved.enableHaptics,
            stickDeadzonePercent: resolved.stickDeadzonePercent,
            triggerDeadzonePercent: resolved.triggerDeadzonePercent,
            mouseSpeedPercent: resolved.mouseSpeedPercent,
            overlayPosition: resolved.overlayPosition,
            controlCenterScale: resolved.controlCenterScale,
            pcKeyboardSizePercent: resolved.pcKeyboardSizePercent,
            pcKeyboardOpacityPercent: resolved.pcKeyboardOpacityPercent,
            micGainPercent: resolved.micGainPercent,
            micVoiceProcessing: resolved.micVoiceProcessing,
            flipFaceButtons: resolved.flipFaceButtons,
            gamepadQuitCombo: resolved.gamepadQuitCombo,
            vibrateOnScreenControls: resolved.vibrateOnScreenControls,
            autoHideOnScreenControls: resolved.autoHideOnScreenControls,
            onScreenControllerOpacity: resolved.onScreenControllerOpacity,
            showPerformanceOverlay: resolved.showPerformanceOverlay,
            autoRecoverStream: resolved.autoRecoverStream,
            useExternalDisplay: resolved.useExternalDisplay,
            automaticBitrate: resolved.automaticBitrate,
            fullColorRange: resolved.fullColorRange,
            sdrTenBit: resolved.sdrTenBit,
            networkGrace: resolved.networkGrace
        )
    }

    func hostOverride(for hostUuid: String) -> StreamOverride {
        hostOverrides[hostUuid] ?? StreamOverride()
    }

    func setHostOverride(_ value: StreamOverride, for hostUuid: String) {
        if value.isEmpty {
            hostOverrides.removeValue(forKey: hostUuid)
        } else {
            hostOverrides[hostUuid] = value
        }
        if let data = try? JSONEncoder().encode(hostOverrides) {
            defaults.set(data, forKey: Keys.hostOverrides)
        }
    }

    func gameOverride(hostUuid: String, appId: Int32) -> StreamOverride {
        gameOverrides["\(hostUuid)/\(appId)"] ?? StreamOverride()
    }

    func setGameOverride(_ value: StreamOverride, hostUuid: String, appId: Int32) {
        let key = "\(hostUuid)/\(appId)"
        if value.isEmpty {
            gameOverrides.removeValue(forKey: key)
        } else {
            gameOverrides[key] = value
        }
        if let data = try? JSONEncoder().encode(gameOverrides) {
            defaults.set(data, forKey: Keys.gameOverrides)
        }
    }

    func effective(hostUuid: String, appId: Int32) -> EffectiveStreamSettings {
        let p = activeProfile?.values ?? StreamOverride()
        let h = hostOverride(for: hostUuid)
        let g = gameOverride(hostUuid: hostUuid, appId: appId)
        return EffectiveStreamSettings(
            resolution: g.resolution ?? h.resolution ?? p.resolution ?? resolution,
            frameRate: g.frameRate ?? h.frameRate ?? p.frameRate ?? frameRate,
            bitrateMbps: Catalog.bitrateMbps.validated(g.bitrateMbps ?? h.bitrateMbps ?? p.bitrateMbps ?? bitrateMbps),
            codec: g.codec ?? h.codec ?? p.codec ?? codec,
            hdrEnabled: g.hdrEnabled ?? h.hdrEnabled ?? p.hdrEnabled ?? hdrEnabled,
            yuv444: g.yuv444 ?? h.yuv444 ?? p.yuv444 ?? yuv444,
            scaleMode: g.scaleMode ?? h.scaleMode ?? p.scaleMode ?? scaleMode,
            sharpness: g.sharpness ?? h.sharpness ?? p.sharpness ?? sharpness,
            audioLayout: g.audioLayout ?? h.audioLayout ?? p.audioLayout ?? audioLayout,
            playAudioOnPC: g.playAudioOnPC ?? h.playAudioOnPC ?? p.playAudioOnPC ?? playAudioOnPC,
            muteAudioByDefault: g.muteAudioByDefault ?? h.muteAudioByDefault ?? p.muteAudioByDefault ?? muteAudioByDefault,
            trackpadSensitivity: Catalog.trackpadSensitivity.validated(g.trackpadSensitivity ?? h.trackpadSensitivity ?? p.trackpadSensitivity ?? trackpadSensitivity),
            invertScroll: g.invertScroll ?? h.invertScroll ?? p.invertScroll ?? invertScroll,
            touchMode: g.touchMode ?? h.touchMode ?? p.touchMode ?? touchMode,
            enableHaptics: g.enableHaptics ?? h.enableHaptics ?? p.enableHaptics ?? enableHaptics,
            stickDeadzonePercent: Catalog.stickDeadzonePercent.validated(g.stickDeadzonePercent ?? h.stickDeadzonePercent ?? p.stickDeadzonePercent ?? stickDeadzonePercent),
            triggerDeadzonePercent: Catalog.triggerDeadzonePercent.validated(g.triggerDeadzonePercent ?? h.triggerDeadzonePercent ?? p.triggerDeadzonePercent ?? triggerDeadzonePercent),
            mouseSpeedPercent: Catalog.mouseSpeedPercent.validated(g.mouseSpeedPercent ?? h.mouseSpeedPercent ?? p.mouseSpeedPercent ?? mouseSpeedPercent),
            overlayPosition: g.overlayPosition ?? h.overlayPosition ?? p.overlayPosition ?? overlayPosition,
            controlCenterScale: g.controlCenterScale ?? h.controlCenterScale ?? p.controlCenterScale ?? controlCenterScale,
            pcKeyboardSizePercent: Catalog.pcKeyboardSizePercent.validated(g.pcKeyboardSizePercent ?? h.pcKeyboardSizePercent ?? p.pcKeyboardSizePercent ?? pcKeyboardSizePercent),
            pcKeyboardOpacityPercent: Catalog.pcKeyboardOpacityPercent.validated(g.pcKeyboardOpacityPercent ?? h.pcKeyboardOpacityPercent ?? p.pcKeyboardOpacityPercent ?? pcKeyboardOpacityPercent),
            micGainPercent: Catalog.micGainPercent.validated(g.micGainPercent ?? h.micGainPercent ?? p.micGainPercent ?? micGainPercent),
            micVoiceProcessing: g.micVoiceProcessing ?? h.micVoiceProcessing ?? p.micVoiceProcessing ?? micVoiceProcessing,
            flipFaceButtons: g.flipFaceButtons ?? h.flipFaceButtons ?? p.flipFaceButtons ?? flipFaceButtons,
            gamepadQuitCombo: g.gamepadQuitCombo ?? h.gamepadQuitCombo ?? p.gamepadQuitCombo ?? gamepadQuitCombo,
            vibrateOnScreenControls: g.vibrateOnScreenControls ?? h.vibrateOnScreenControls ?? p.vibrateOnScreenControls ?? vibrateOnScreenControls,
            autoHideOnScreenControls: g.autoHideOnScreenControls ?? h.autoHideOnScreenControls ?? p.autoHideOnScreenControls ?? autoHideOnScreenControls,
            onScreenController: g.onScreenController ?? h.onScreenController ?? p.onScreenController ?? onScreenController,
            onScreenControllerOpacity: Catalog.onScreenControllerOpacity.validated(g.onScreenControllerOpacity ?? h.onScreenControllerOpacity ?? p.onScreenControllerOpacity ?? onScreenControllerOpacity),
            showPerformanceOverlay: g.showPerformanceOverlay ?? h.showPerformanceOverlay ?? p.showPerformanceOverlay ?? showPerformanceOverlay,
            autoRecoverStream: g.autoRecoverStream ?? h.autoRecoverStream ?? p.autoRecoverStream ?? autoRecoverStream,
            useExternalDisplay: g.useExternalDisplay ?? h.useExternalDisplay ?? p.useExternalDisplay ?? useExternalDisplay,
            quitOnLeave: g.quitOnLeave ?? h.quitOnLeave ?? p.quitOnLeave ?? false,
            orientation: g.orientation ?? h.orientation ?? p.orientation ?? streamOrientation,
            automaticBitrate: g.automaticBitrate ?? h.automaticBitrate ?? p.automaticBitrate ?? automaticBitrate,
            fullColorRange: g.fullColorRange ?? h.fullColorRange ?? p.fullColorRange ?? fullColorRange,
            sdrTenBit: g.sdrTenBit ?? h.sdrTenBit ?? p.sdrTenBit ?? sdrTenBit,
            networkGrace: g.networkGrace ?? h.networkGrace ?? p.networkGrace ?? networkGrace
        )
    }
}
