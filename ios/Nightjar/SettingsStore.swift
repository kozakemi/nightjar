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
enum OverlayPosition: String, CaseIterable, Identifiable {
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
enum GamepadQuitCombo: String, CaseIterable, Identifiable {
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
enum ControlCenterScale: String, CaseIterable, Identifiable {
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

    var summaryText: String {
        "\(resolution.rawValue) · \(frameRate.rawValue) FPS · \(Int(bitrateMbps.rounded())) Mbps"
    }
}

/// Persistent client preferences for video, audio, and touch controls, with per-PC and per-game overrides.
@MainActor
final class SettingsStore: ObservableObject {
    private enum Keys {
        static let resolution = "nightjar.stream.resolution"
        static let fps = "nightjar.stream.fps"
        static let bitrateMbps = "nightjar.stream.bitrate_mbps"
        static let codec = "nightjar.stream.codec"
        static let hdr = "nightjar.stream.hdr"
        static let muteByDefault = "nightjar.audio.mute_default"
        static let playAudioOnPC = "nightjar.audio.play_on_pc"
        static let trackpadSensitivity = "nightjar.controls.trackpad_sensitivity"
        static let mouseSpeed = "nightjar.controls.mouse_speed"
        static let micGain = "nightjar.audio.mic_gain"
        static let micVoiceProcessing = "nightjar.audio.mic_voice_processing"
        static let pcKeyboardSize = "nightjar.keyboard.pc_size"
        static let pcKeyboardOpacity = "nightjar.keyboard.pc_opacity"
        static let overlayPosition = "nightjar.stream.overlay_position"
        static let controlCenterScale = "nightjar.stream.control_center_scale"
        static let invertScroll = "nightjar.controls.invert_scroll"
        static let triggerDeadzone = "nightjar.controls.trigger_deadzone"
        static let flipFaceButtons = "nightjar.controls.flip_face_buttons"
        static let gamepadQuitCombo = "nightjar.controls.gamepad_quit_combo"
        static let oscVibrate = "nightjar.controls.osc_vibrate"
        static let oscAutoHide = "nightjar.controls.osc_auto_hide"
        static let onScreenController = "nightjar.controls.on_screen_controller"
        static let onScreenControllerOpacity = "nightjar.controls.on_screen_controller_opacity"
        static let performanceOverlay = "nightjar.video.performance_overlay"
        static let autoRecoverStream = "nightjar.stream.auto_recover"
        static let touchMode = "nightjar.controls.touch_mode"
        static let haptics = "nightjar.controls.haptics"
        static let yuv444 = "nightjar.video.yuv444"
        static let scaleMode = "nightjar.video.scale_mode"
        static let sharpness = "nightjar.video.sharpness"
        static let audioLayout = "nightjar.audio.layout"
        static let externalDisplay = "nightjar.video.external_display"
        static let orientation = "nightjar.video.orientation"
        static let stickDeadzone = "nightjar.controls.stick_deadzone"
        static let themeMode = "nightjar.app.theme"
        static let startScreen = "nightjar.app.start_screen"
        static let homeViewLayout = "nightjar.home.view_layout"
        static let homeCardSize = "nightjar.home.card_size"
        static let homeSetupCardDismissed = "nightjar.home.setup_dismissed"
        static let settingsMoreExpanded = "nightjar.settings.more_expanded"
        static let hostOverrides = "nightjar.overrides.hosts"
        static let gameOverrides = "nightjar.overrides.games"
    }

    private let defaults: UserDefaults

    @Published var resolution: StreamResolution {
        didSet { defaults.set(resolution.rawValue, forKey: Keys.resolution) }
    }
    @Published var frameRate: StreamFrameRate {
        didSet { defaults.set(frameRate.rawValue, forKey: Keys.fps) }
    }
    @Published var bitrateMbps: Double {
        didSet { defaults.set(bitrateMbps, forKey: Keys.bitrateMbps) }
    }
    @Published var codec: StreamCodec {
        didSet { defaults.set(codec.rawValue, forKey: Keys.codec) }
    }
    @Published var hdrEnabled: Bool {
        didSet { defaults.set(hdrEnabled, forKey: Keys.hdr) }
    }
    @Published var muteAudioByDefault: Bool {
        didSet { defaults.set(muteAudioByDefault, forKey: Keys.muteByDefault) }
    }
    @Published var playAudioOnPC: Bool {
        didSet { defaults.set(playAudioOnPC, forKey: Keys.playAudioOnPC) }
    }
    @Published var trackpadSensitivity: Double {
        didSet { defaults.set(trackpadSensitivity, forKey: Keys.trackpadSensitivity) }
    }
    @Published var invertScroll: Bool {
        didSet { defaults.set(invertScroll, forKey: Keys.invertScroll) }
    }
    @Published var onScreenController: Bool {
        didSet { defaults.set(onScreenController, forKey: Keys.onScreenController) }
    }
    @Published var onScreenControllerOpacity: Double {
        didSet { defaults.set(onScreenControllerOpacity, forKey: Keys.onScreenControllerOpacity) }
    }
    @Published var showPerformanceOverlay: Bool {
        didSet { defaults.set(showPerformanceOverlay, forKey: Keys.performanceOverlay) }
    }
    @Published var autoRecoverStream: Bool {
        didSet { defaults.set(autoRecoverStream, forKey: Keys.autoRecoverStream) }
    }
    @Published var touchMode: TouchMode {
        didSet { defaults.set(touchMode.rawValue, forKey: Keys.touchMode) }
    }
    @Published var enableHaptics: Bool {
        didSet { defaults.set(enableHaptics, forKey: Keys.haptics) }
    }
    @Published var yuv444: Bool {
        didSet { defaults.set(yuv444, forKey: Keys.yuv444) }
    }
    @Published var scaleMode: StreamScaleMode {
        didSet { defaults.set(scaleMode.rawValue, forKey: Keys.scaleMode) }
    }
    @Published var sharpness: StreamSharpness {
        didSet { defaults.set(sharpness.rawValue, forKey: Keys.sharpness) }
    }
    @Published var audioLayout: AudioLayout {
        didSet { defaults.set(audioLayout.rawValue, forKey: Keys.audioLayout) }
    }
    @Published var useExternalDisplay: Bool {
        didSet { defaults.set(useExternalDisplay, forKey: Keys.externalDisplay) }
    }
    @Published var streamOrientation: StreamOrientationMode {
        didSet { defaults.set(streamOrientation.rawValue, forKey: Keys.orientation) }
    }
    @Published var stickDeadzonePercent: Double {
        didSet { defaults.set(stickDeadzonePercent, forKey: Keys.stickDeadzone) }
    }
    /// Android `seekbar_trigger_deadzone` (0-30 %, default 2).
    /// Android `seekbar_mouse_speed` (25-400 %, default 100): physical mouse pointer speed.
    @Published var mouseSpeedPercent: Double {
        didSet { defaults.set(mouseSpeedPercent, forKey: Keys.mouseSpeed) }
    }
    /// Android `seekbar_mic_gain` (25-400 %, default 100).
    @Published var micGainPercent: Double {
        didSet { defaults.set(micGainPercent, forKey: Keys.micGain) }
    }
    /// Android echo cancellation + noise suppression, merged: iOS voice-chat processing.
    @Published var micVoiceProcessing: Bool {
        didSet { defaults.set(micVoiceProcessing, forKey: Keys.micVoiceProcessing) }
    }
    /// Android `seekbar_pc_keyboard_size` (30-70 %, default 50): scales key height.
    @Published var pcKeyboardSizePercent: Double {
        didSet { defaults.set(pcKeyboardSizePercent, forKey: Keys.pcKeyboardSize) }
    }
    /// Android `seekbar_pc_keyboard_opacity` (30-100 %, default 90).
    @Published var pcKeyboardOpacityPercent: Double {
        didSet { defaults.set(pcKeyboardOpacityPercent, forKey: Keys.pcKeyboardOpacity) }
    }
    @Published var overlayPosition: OverlayPosition {
        didSet { defaults.set(overlayPosition.rawValue, forKey: Keys.overlayPosition) }
    }
    /// Android `list_control_center_scale` (default Automatic).
    @Published var controlCenterScale: ControlCenterScale {
        didSet { defaults.set(controlCenterScale.rawValue, forKey: Keys.controlCenterScale) }
    }
    @Published var triggerDeadzonePercent: Double {
        didSet { defaults.set(triggerDeadzonePercent, forKey: Keys.triggerDeadzone) }
    }
    /// Android `checkbox_flip_face_buttons`: swaps A/B and X/Y.
    @Published var flipFaceButtons: Bool {
        didSet { defaults.set(flipFaceButtons, forKey: Keys.flipFaceButtons) }
    }
    /// Android `list_gamepad_quit_combo`: physical button combo to leave the stream.
    @Published var gamepadQuitCombo: GamepadQuitCombo {
        didSet { defaults.set(gamepadQuitCombo.rawValue, forKey: Keys.gamepadQuitCombo) }
    }
    /// Android `checkbox_vibrate_osc` (default true).
    @Published var vibrateOnScreenControls: Bool {
        didSet { defaults.set(vibrateOnScreenControls, forKey: Keys.oscVibrate) }
    }
    /// Android `checkbox_osc_auto_hide` (default true).
    @Published var autoHideOnScreenControls: Bool {
        didSet { defaults.set(autoHideOnScreenControls, forKey: Keys.oscAutoHide) }
    }
    @Published var themeMode: AppThemeMode {
        didSet {
            NightjarTheme.mode = themeMode
            defaults.set(themeMode.rawValue, forKey: Keys.themeMode)
        }
    }
    @Published var startScreen: StartScreenMode {
        didSet { defaults.set(startScreen.rawValue, forKey: Keys.startScreen) }
    }
    @Published var homeViewLayout: HomeViewLayout {
        didSet { defaults.set(homeViewLayout.rawValue, forKey: Keys.homeViewLayout) }
    }
    @Published var homeCardSize: HomeCardSize {
        didSet { defaults.set(homeCardSize.rawValue, forKey: Keys.homeCardSize) }
    }
    @Published var homeSetupCardDismissed: Bool {
        didSet { defaults.set(homeSetupCardDismissed, forKey: Keys.homeSetupCardDismissed) }
    }
    @Published var settingsMoreExpanded: Bool {
        didSet { defaults.set(settingsMoreExpanded, forKey: Keys.settingsMoreExpanded) }
    }
    @Published private(set) var hostOverrides: [String: StreamOverride] = [:]
    @Published private(set) var gameOverrides: [String: StreamOverride] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let resRaw = defaults.string(forKey: Keys.resolution) ?? StreamResolution.fhd1080.rawValue
        self.resolution = StreamResolution(rawValue: resRaw) ?? .fhd1080

        let fpsRaw = defaults.object(forKey: Keys.fps) as? Int ?? StreamFrameRate.fps60.rawValue
        self.frameRate = StreamFrameRate(rawValue: fpsRaw) ?? .fps60

        let br = defaults.object(forKey: Keys.bitrateMbps) as? Double ?? 20.0
        self.bitrateMbps = min(max(br, 5.0), 150.0)

        let codecRaw = defaults.object(forKey: Keys.codec) as? Int ?? Int(StreamCodec.auto.rawValue)
        self.codec = StreamCodec(rawValue: Int32(codecRaw)) ?? .auto

        self.hdrEnabled = defaults.bool(forKey: Keys.hdr)
        self.muteAudioByDefault = defaults.bool(forKey: Keys.muteByDefault)
        self.playAudioOnPC = defaults.bool(forKey: Keys.playAudioOnPC)

        let sens = defaults.object(forKey: Keys.trackpadSensitivity) as? Double ?? 1.4
        self.trackpadSensitivity = min(max(sens, 0.5), 3.0)

        self.invertScroll = defaults.bool(forKey: Keys.invertScroll)
        self.onScreenController = defaults.bool(forKey: Keys.onScreenController)

        let opacity = defaults.object(forKey: Keys.onScreenControllerOpacity) as? Double ?? 0.75
        self.onScreenControllerOpacity = min(max(opacity, 0.25), 1.0)
        self.showPerformanceOverlay = defaults.bool(forKey: Keys.performanceOverlay)
        self.autoRecoverStream = defaults.object(forKey: Keys.autoRecoverStream) as? Bool ?? true
        let tmRaw = defaults.string(forKey: Keys.touchMode) ?? TouchMode.trackpad.rawValue
        self.touchMode = TouchMode(rawValue: tmRaw) ?? .trackpad
        self.enableHaptics = defaults.object(forKey: Keys.haptics) as? Bool ?? true
        self.yuv444 = defaults.bool(forKey: Keys.yuv444)
        let smRaw = defaults.string(forKey: Keys.scaleMode) ?? StreamScaleMode.fit.rawValue
        self.scaleMode = StreamScaleMode(rawValue: smRaw) ?? .fit
        let shRaw = defaults.object(forKey: Keys.sharpness) as? Int ?? StreamSharpness.off.rawValue
        self.sharpness = StreamSharpness(rawValue: shRaw) ?? .off
        let alRaw = defaults.object(forKey: Keys.audioLayout) as? Int ?? Int(AudioLayout.stereo.rawValue)
        self.audioLayout = AudioLayout(rawValue: Int32(alRaw)) ?? .stereo
        self.useExternalDisplay = defaults.object(forKey: Keys.externalDisplay) as? Bool ?? true

        let orientRaw = defaults.string(forKey: Keys.orientation) ?? StreamOrientationMode.auto.rawValue
        self.streamOrientation = StreamOrientationMode(rawValue: orientRaw) ?? .auto

        let dz = defaults.object(forKey: Keys.stickDeadzone) as? Double ?? 5.0
        self.stickDeadzonePercent = min(max(dz, 0.0), 30.0)

        let tdz = defaults.object(forKey: Keys.triggerDeadzone) as? Double ?? 2.0
        self.triggerDeadzonePercent = min(max(tdz, 0.0), 30.0)
        let ms = defaults.object(forKey: Keys.mouseSpeed) as? Double ?? 100.0
        self.mouseSpeedPercent = min(max(ms, 25.0), 400.0)
        let mg = defaults.object(forKey: Keys.micGain) as? Double ?? 100.0
        self.micGainPercent = min(max(mg, 25.0), 400.0)
        self.micVoiceProcessing = defaults.object(forKey: Keys.micVoiceProcessing) as? Bool ?? true
        let kbs = defaults.object(forKey: Keys.pcKeyboardSize) as? Double ?? 50.0
        self.pcKeyboardSizePercent = min(max(kbs, 30.0), 70.0)
        let kbo = defaults.object(forKey: Keys.pcKeyboardOpacity) as? Double ?? 90.0
        self.pcKeyboardOpacityPercent = min(max(kbo, 30.0), 100.0)
        self.overlayPosition = OverlayPosition(rawValue: defaults.string(forKey: Keys.overlayPosition) ?? "") ?? .topLeft
        self.controlCenterScale = ControlCenterScale(rawValue: defaults.string(forKey: Keys.controlCenterScale) ?? "") ?? .auto
        self.flipFaceButtons = defaults.bool(forKey: Keys.flipFaceButtons)
        self.gamepadQuitCombo = GamepadQuitCombo(rawValue: defaults.string(forKey: Keys.gamepadQuitCombo) ?? "") ?? .off
        self.vibrateOnScreenControls = defaults.object(forKey: Keys.oscVibrate) as? Bool ?? true
        self.autoHideOnScreenControls = defaults.object(forKey: Keys.oscAutoHide) as? Bool ?? true

        let themeRaw = defaults.string(forKey: Keys.themeMode) ?? AppThemeMode.dark.rawValue
        let loadedTheme = AppThemeMode(rawValue: themeRaw) ?? .dark
        self.themeMode = loadedTheme
        NightjarTheme.mode = loadedTheme

        let startRaw = defaults.string(forKey: Keys.startScreen) ?? StartScreenMode.auto.rawValue
        self.startScreen = StartScreenMode(rawValue: startRaw) ?? .auto

        let layoutRaw = defaults.string(forKey: Keys.homeViewLayout) ?? HomeViewLayout.grid.rawValue
        self.homeViewLayout = HomeViewLayout(rawValue: layoutRaw) ?? .grid

        let sizeRaw = defaults.string(forKey: Keys.homeCardSize) ?? HomeCardSize.medium.rawValue
        self.homeCardSize = HomeCardSize(rawValue: sizeRaw) ?? .medium

        self.homeSetupCardDismissed = defaults.bool(forKey: Keys.homeSetupCardDismissed)
        self.settingsMoreExpanded = defaults.bool(forKey: Keys.settingsMoreExpanded)

        if let data = defaults.data(forKey: Keys.hostOverrides),
           let decoded = try? JSONDecoder().decode([String: StreamOverride].self, from: data) {
            self.hostOverrides = decoded
        }
        if let data = defaults.data(forKey: Keys.gameOverrides),
           let decoded = try? JSONDecoder().decode([String: StreamOverride].self, from: data) {
            self.gameOverrides = decoded
        }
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
        let h = hostOverride(for: hostUuid)
        let g = gameOverride(hostUuid: hostUuid, appId: appId)
        return EffectiveStreamSettings(
            resolution: g.resolution ?? h.resolution ?? resolution,
            frameRate: g.frameRate ?? h.frameRate ?? frameRate,
            bitrateMbps: g.bitrateMbps ?? h.bitrateMbps ?? bitrateMbps,
            codec: g.codec ?? h.codec ?? codec,
            hdrEnabled: g.hdrEnabled ?? h.hdrEnabled ?? hdrEnabled,
            yuv444: g.yuv444 ?? h.yuv444 ?? yuv444,
            scaleMode: g.scaleMode ?? h.scaleMode ?? scaleMode,
            sharpness: g.sharpness ?? h.sharpness ?? sharpness,
            audioLayout: g.audioLayout ?? h.audioLayout ?? audioLayout,
            playAudioOnPC: playAudioOnPC,
            muteAudioByDefault: muteAudioByDefault,
            trackpadSensitivity: trackpadSensitivity,
            invertScroll: invertScroll,
            touchMode: g.touchMode ?? h.touchMode ?? touchMode,
            enableHaptics: enableHaptics,
            stickDeadzonePercent: stickDeadzonePercent,
            triggerDeadzonePercent: triggerDeadzonePercent,
            mouseSpeedPercent: mouseSpeedPercent,
            overlayPosition: overlayPosition,
            controlCenterScale: controlCenterScale,
            pcKeyboardSizePercent: pcKeyboardSizePercent,
            pcKeyboardOpacityPercent: pcKeyboardOpacityPercent,
            micGainPercent: micGainPercent,
            micVoiceProcessing: micVoiceProcessing,
            flipFaceButtons: flipFaceButtons,
            gamepadQuitCombo: gamepadQuitCombo,
            vibrateOnScreenControls: vibrateOnScreenControls,
            autoHideOnScreenControls: autoHideOnScreenControls,
            onScreenController: g.onScreenController ?? h.onScreenController ?? onScreenController,
            onScreenControllerOpacity: onScreenControllerOpacity,
            showPerformanceOverlay: showPerformanceOverlay,
            autoRecoverStream: autoRecoverStream,
            useExternalDisplay: useExternalDisplay,
            quitOnLeave: g.quitOnLeave ?? h.quitOnLeave ?? false,
            orientation: g.orientation ?? h.orientation ?? streamOrientation
        )
    }

    func resetDefaults() {
        resolution = .fhd1080
        frameRate = .fps60
        bitrateMbps = 20.0
        codec = .auto
        hdrEnabled = false
        muteAudioByDefault = false
        playAudioOnPC = false
        trackpadSensitivity = 1.4
        invertScroll = false
        triggerDeadzonePercent = 2.0
        mouseSpeedPercent = 100.0
        overlayPosition = .topLeft
        controlCenterScale = .auto
        pcKeyboardSizePercent = 50.0
        pcKeyboardOpacityPercent = 90.0
        micGainPercent = 100.0
        micVoiceProcessing = true
        flipFaceButtons = false
        gamepadQuitCombo = .off
        vibrateOnScreenControls = true
        autoHideOnScreenControls = true
        onScreenController = false
        onScreenControllerOpacity = 0.75
        showPerformanceOverlay = false
        autoRecoverStream = true
        touchMode = .trackpad
        enableHaptics = true
        yuv444 = false
        scaleMode = .fit
        sharpness = .off
        audioLayout = .stereo
        useExternalDisplay = true
    }
}
