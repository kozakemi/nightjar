import AVFoundation
import CoreGraphics
import Foundation
import Network
import NightjarCore
import UIKit

struct StreamStatsSnapshot: Sendable {
    let fps: Int
    let rttMs: Int?
    let rttVarMs: Int?
    let framesCompleted: UInt64
    let frameDrops: UInt64
    let packetsReceived: UInt64
    let packetsRecovered: UInt64
    let decodeQueueLen: UInt32
    let audioQueueLen: UInt32
}

@MainActor
final class StreamCursorModel: ObservableObject {
    @Published var visible = false
    @Published var image: UIImage?
    @Published var hotspot: CGPoint = .zero
    @Published var position: CGPoint = CGPoint(x: 0.5, y: 0.5)
    @Published var videoSize: CGSize = .zero
}

/// Manages an active `NightjarStream` and bridges Rust callbacks to VideoToolbox, AudioToolbox, and input.
struct StreamCurtain: Decodable {
    struct Attention: Decodable { let text: String; let launcher: String; let title: String }
    let down: Bool
    let stage: String?
    let dismissible: Bool
    let attention: Attention?
    let notify_host: Bool
}

@MainActor
final class StreamController: ObservableObject {
    @Published private(set) var curtain: StreamCurtain?
    @Published fileprivate(set) var stageText = "Connecting…"
    @Published private(set) var isReceivingVideo = false
    @Published fileprivate(set) var errorMessage: String?
    @Published fileprivate(set) var ended = false
    @Published private(set) var isMuted = false
    @Published private(set) var isMicActive = false
    @Published private(set) var stats: StreamStatsSnapshot?
    @Published fileprivate(set) var videoSize: CGSize = .zero

    let cursor = StreamCursorModel()
    let renderer = MetalVideoRenderer()
    private let audioPlayer = OpusAudioPlayer()
    private let micCapturer = MicCapturer()
    private var cursorCache: [UInt32: (image: UIImage, hotspot: CGPoint)] = [:]
    fileprivate var hasHostCursorPosition = false
    private var statsTimer: Timer?
    private var pathMonitor: NWPathMonitor?
    private var hasSeenInitialPath = false
    private var lastFrames: UInt64 = 0
    private var lastStatsTimeNs: UInt64 = 0
    fileprivate var hapticsEnabled = true
    var onQuitCombo: (() -> Void)?
    fileprivate lazy var controllerBridge = GameControllerBridge { [weak self] state in
        self?.sendController(state, remap: true)
    }
    private lazy var hardwareInput = HardwareInputBridge(
        onKey: { [weak self] vk, down, mods in self?.sendKey(vk: vk, down: down, modifiers: mods) },
        onMouseMove: { [weak self] dx, dy in self?.sendMouseMove(dx: dx, dy: dy) },
        onMouseButton: { [weak self] btn, down in self?.sendMouseButton(btn, down: down) },
        onScroll: { [weak self] amount in self?.sendHighResScroll(amount) }
    )

    private var streamHandle: OpaquePointer?
    private var bridgeRef: Unmanaged<StreamBridge>?

    func start(hostsHandle: OpaquePointer?, hostUuid: String, appId: Int32, settings: EffectiveStreamSettings) {
        guard streamHandle == nil, let hostsHandle else {
            errorMessage = String(localized: "Engine is not ready.")
            return
        }

        isReceivingVideo = false
        errorMessage = nil
        ended = false
        cursor.visible = false
        cursor.image = nil
        cursor.hotspot = .zero
        cursorCache.removeAll()
        hasHostCursorPosition = false
        curtain = nil
        stageText = String(localized: "Connecting…")
        hapticsEnabled = settings.enableHaptics
        controllerBridge.deadzoneFraction = Float(settings.stickDeadzonePercent / 100.0)
        micCapturer.gain = Float(settings.micGainPercent / 100.0)
        micCapturer.voiceProcessing = settings.micVoiceProcessing
        hardwareInput.mouseSpeed = settings.mouseSpeedPercent / 100.0
        controllerBridge.triggerDeadzoneFraction = Float(settings.triggerDeadzonePercent / 100.0)
        controllerBridge.flipFaceButtons = settings.flipFaceButtons
        controllerBridge.quitCombo = settings.gamepadQuitCombo
        controllerBridge.onQuitCombo = { [weak self] in
            self?.onQuitCombo?()
        }
        isMuted = settings.muteAudioByDefault
        audioPlayer.setMuted(isMuted)
        renderer.setPresentationOptions(scaleMode: settings.scaleMode, sharpness: settings.sharpness.amount)

        renderer.onFirstFrame = { [weak self] in
            Task { @MainActor [weak self] in
                self?.isReceivingVideo = true
                self?.updateCurtain(action: 1)
            }
        }

        let bridge = StreamBridge(controller: self, renderer: renderer, audioPlayer: audioPlayer)
        let retained = Unmanaged.passRetained(bridge)
        bridgeRef = retained

        let callbacks = StreamBridge.makeCallbacks(user: retained.toOpaque())

        let dims = settings.resolution.dimensions
        let fps = Int32(settings.frameRate.rawValue)
        let bitrateKbps = Int32(settings.bitrateMbps.rounded()) * 1000
        let hdr = settings.hdrEnabled && settings.codec != .h264

        let options: [String: Any] = ["automatic_bitrate": settings.automaticBitrate, "full_range": settings.fullColorRange,
                                      "sdr_ten_bit": settings.sdrTenBit, "network_grace_ms": settings.networkGrace.milliseconds]
        let optionsJSON = String(decoding: (try? JSONSerialization.data(withJSONObject: options)) ?? Data("{}".utf8), as: UTF8.self)
        streamHandle = nightjar_ios_stream_start(
            hostsHandle,
            hostUuid,
            appId,
            dims.width,
            dims.height,
            fps,
            bitrateKbps,
            hdr,
            settings.codec.rawValue,
            settings.yuv444,
            StreamCodec.isAv1HardwareSupported,
            settings.audioLayout.rawValue,
            settings.playAudioOnPC,
            optionsJSON,
            callbacks
        )
        if streamHandle == nil {
            errorMessage = String(localized: "Could not start stream thread.")
            bridgeRef?.release()
            bridgeRef = nil
        } else {
            nightjar_ios_stream_set_button_map(streamHandle, UserDefaults.standard.string(forKey: "nightjar.controller.button_map.v1") ?? "")
            controllerBridge.start()
            hardwareInput.start()
            startStatsPolling()
            startNetworkMonitor()
        }
    }

    func stop() {
        micCapturer.stop()
        isMicActive = false
        pathMonitor?.cancel()
        pathMonitor = nil
        hasSeenInitialPath = false
        statsTimer?.invalidate()
        statsTimer = nil
        stats = nil
        hardwareInput.stop()
        controllerBridge.stop()
        audioPlayer.stop()
        let handle = streamHandle
        let retained = bridgeRef
        streamHandle = nil
        bridgeRef = nil
        if handle != nil || retained != nil {
            let handleAddr = handle.map { UInt(bitPattern: $0) }
            DispatchQueue.global(qos: .userInitiated).async {
                if let addr = handleAddr, let ptr = OpaquePointer(bitPattern: addr) {
                    nightjar_ios_stream_stop(ptr)
                }
                retained?.release()
            }
        }
    }

    func reconnect(hostsHandle: OpaquePointer?, hostUuid: String, appId: Int32, settings: EffectiveStreamSettings) {
        stop()
        start(hostsHandle: hostsHandle, hostUuid: hostUuid, appId: appId, settings: settings)
    }

    private func startStatsPolling() {
        statsTimer?.invalidate()
        lastFrames = 0
        lastStatsTimeNs = DispatchTime.now().uptimeNanoseconds
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollStats()
            }
        }
    }

    private func pollStats() {
        updateCurtain()
        guard let streamHandle else { return }
        var raw = NightjarStreamStats()
        guard nightjar_ios_stream_stats(streamHandle, &raw) else { return }
        let nowNs = DispatchTime.now().uptimeNanoseconds
        let elapsed = Double(nowNs &- lastStatsTimeNs) / 1_000_000_000.0
        let deltaFrames = raw.frames_completed >= lastFrames ? raw.frames_completed - lastFrames : 0
        let fps = elapsed > 0.1 ? Int((Double(deltaFrames) / elapsed).rounded()) : 0
        lastFrames = raw.frames_completed
        lastStatsTimeNs = nowNs

        let rtt: Int? = raw.rtt_ms >= 0 ? Int(raw.rtt_ms.rounded()) : nil
        let rttVar: Int? = raw.rtt_var_ms >= 0 ? Int(raw.rtt_var_ms.rounded()) : nil
        stats = StreamStatsSnapshot(
            fps: fps,
            rttMs: rtt,
            rttVarMs: rttVar,
            framesCompleted: raw.frames_completed,
            frameDrops: raw.frame_drops,
            packetsReceived: raw.packets_received,
            packetsRecovered: raw.packets_recovered,
            decodeQueueLen: raw.decode_queue_len,
            audioQueueLen: raw.audio_queue_len
        )
    }

    func diagnose(host: [String: Any]? = nil) -> [String: Any]? {
        guard let streamHandle else { return nil }
        let hostJSON = host.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) }
        let raw = hostJSON.map { json in json.withCString { nightjar_ios_stream_doctor(streamHandle, $0) } } ?? nightjar_ios_stream_doctor(streamHandle, nil)
        guard let raw else { return nil }
        defer { nightjar_ios_string_free(raw) }
        return (try? JSONSerialization.jsonObject(with: Data(String(cString: raw).utf8))) as? [String: Any]
    }

    @discardableResult
    func updateCurtain(action: UInt8 = 0) -> Bool {
        guard let streamHandle, let raw = nightjar_ios_stream_curtain(streamHandle, action) else { return false }
        defer { nightjar_ios_string_free(raw) }
        curtain = try? JSONDecoder().decode(StreamCurtain.self, from: Data(String(cString: raw).utf8))
        return curtain?.notify_host ?? false
    }

    func updatePresentationOptions(scaleMode: StreamScaleMode, sharpness: StreamSharpness) {
        renderer.setPresentationOptions(scaleMode: scaleMode, sharpness: sharpness.amount)
    }

    private func startNetworkMonitor() {
        pathMonitor?.cancel()
        hasSeenInitialPath = false
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            let metered = path.isExpensive
            Task { @MainActor [weak self] in
                guard let self, let handle = self.streamHandle else { return }
                if !self.hasSeenInitialPath {
                    self.hasSeenInitialPath = true
                    return
                }
                nightjar_ios_stream_network_changed(handle, metered)
            }
        }
        monitor.start(queue: DispatchQueue(label: "nightjar.network.monitor"))
        pathMonitor = monitor
    }

    func toggleMute() {
        isMuted.toggle()
        audioPlayer.setMuted(isMuted)
    }

    func toggleMic() {
        if isMicActive {
            micCapturer.stop()
            isMicActive = false
            return
        }
        Task { @MainActor in
            let granted = await AVAudioApplication.requestRecordPermission()
            guard granted else { return }
            let started = micCapturer.start { [weak self] opusData in
                Task { @MainActor [weak self] in
                    guard let self, let handle = self.streamHandle else { return }
                    opusData.withUnsafeBytes { raw in
                        guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                        nightjar_ios_stream_send_microphone(handle, ptr, opusData.count)
                    }
                }
            }
            isMicActive = started
        }
    }

    func sendMouseMove(dx: Int16, dy: Int16) {
        guard let streamHandle else { return }
        if !hasHostCursorPosition {
            cursor.position = CGPoint(
                x: max(0, min(1, cursor.position.x + CGFloat(dx) / 1920.0)),
                y: max(0, min(1, cursor.position.y + CGFloat(dy) / 1080.0))
            )
        }
        nightjar_ios_stream_send_mouse_move(streamHandle, dx, dy)
    }

    func sendMousePosition(x: Int16, y: Int16, width: Int16, height: Int16) {
        guard let streamHandle else { return }
        if !hasHostCursorPosition && width > 0 && height > 0 {
            cursor.position = CGPoint(
                x: max(0, min(1, CGFloat(x) / CGFloat(width))),
                y: max(0, min(1, CGFloat(y) / CGFloat(height)))
            )
        }
        nightjar_ios_stream_send_mouse_position(streamHandle, x, y, width, height)
    }

    fileprivate func handleCursorShape(
        kind: UInt8,
        id: UInt32,
        width: Int,
        height: Int,
        hotX: Int,
        hotY: Int,
        rgba: Data?
    ) {
        switch kind {
        case 0: // Hide
            cursor.visible = false
        case 1: // Default
            cursor.visible = true
            cursor.image = nil
            cursor.hotspot = .zero
        case 2: // Show cached
            if let entry = cursorCache[id] {
                cursor.visible = true
                cursor.image = entry.image
                cursor.hotspot = entry.hotspot
            }
        case 3: // Image
            guard let rgba, width > 0, height > 0, rgba.count >= width * height * 4,
                  let image = Self.makeCursorImage(rgba: rgba, width: width, height: height) else {
                return
            }
            let hotspot = CGPoint(x: hotX, y: hotY)
            cursorCache[id] = (image, hotspot)
            cursor.visible = true
            cursor.image = image
            cursor.hotspot = hotspot
        default:
            break
        }
    }

    private static func makeCursorImage(rgba: Data, width: Int, height: Int) -> UIImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
        guard let provider = CGDataProvider(data: rgba as CFData),
              let cgImage = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    func sendTouch(
        event: UInt8,
        pointerId: UInt32,
        x: Float,
        y: Float,
        pressure: Float,
        major: Float,
        minor: Float,
        rotation: UInt16
    ) {
        guard let streamHandle else { return }
        nightjar_ios_stream_send_touch(streamHandle, event, pointerId, x, y, pressure, major, minor, rotation)
    }

    func sendMouseButton(_ button: UInt8, down: Bool) {
        guard let streamHandle else { return }
        nightjar_ios_stream_send_mouse_button(streamHandle, button, down)
    }

    func sendHighResScroll(_ amount: Int16) {
        guard let streamHandle else { return }
        nightjar_ios_stream_send_high_res_scroll(streamHandle, amount)
    }

    func sendKey(vk: UInt16, down: Bool, modifiers: UInt8 = 0) {
        guard let streamHandle else { return }
        nightjar_ios_stream_send_keyboard(streamHandle, vk, down, modifiers, 0)
    }

    func tapKey(vk: UInt16, modifiers: UInt8 = 0) {
        sendKey(vk: vk, down: true, modifiers: modifiers)
        sendKey(vk: vk, down: false, modifiers: modifiers)
    }

    func sendText(_ text: String) {
        guard let streamHandle, !text.isEmpty else { return }
        nightjar_ios_stream_send_text(streamHandle, text)
    }

    func sendController(_ state: GamepadState, remap: Bool = false) {
        guard let streamHandle else { return }
        nightjar_ios_stream_send_controller(
            streamHandle,
            state.number,
            state.activeMask,
            remap ? nightjar_ios_stream_mapped_buttons(streamHandle, state.buttons) : state.buttons,
            state.leftTrigger,
            state.rightTrigger,
            state.leftStickX,
            state.leftStickY,
            state.rightStickX,
            state.rightStickY
        )
    }
}

/// Non-isolated C-callback bridge so Swift 6 never inserts `@MainActor` queue assertions on Rust stream threads.
private final class StreamBridge: @unchecked Sendable {
    weak var controller: StreamController?
    let renderer: MetalVideoRenderer
    let audioPlayer: OpusAudioPlayer
    var decoder: VideoToolboxDecoder?

    init(controller: StreamController, renderer: MetalVideoRenderer, audioPlayer: OpusAudioPlayer) {
        self.controller = controller
        self.renderer = renderer
        self.audioPlayer = audioPlayer
    }

    static func makeCallbacks(user: UnsafeMutableRawPointer) -> NightjarStreamCallbacks {
        var callbacks = NightjarStreamCallbacks()
        callbacks.user = user
        callbacks.on_stage = { user, stagePtr in
            guard let user, let stagePtr else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            let text = String(cString: stagePtr)
            Task { @MainActor in
                let stages = ["finding_pc": "Finding PC", "setting_up_stream": "Setting up stream", "starting_stream": "Starting stream", "starting_video": "Starting video", "starting_audio": "Starting audio", "connecting_input": "Connecting input", "starting_app": "Starting app"]
                bridge.controller?.stageText = NSLocalizedString(stages[text] ?? text, comment: "")
            }
        }
        callbacks.on_video_setup = { user, format, width, height, _, colorSpace, colorRange in
            guard let user else { return -1 }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            bridge.decoder = VideoToolboxDecoder(
                format: format,
                width: width,
                height: height,
                colorSpace: colorSpace,
                colorRange: colorRange,
                renderer: bridge.renderer
            )
            let size = CGSize(width: Int(width), height: Int(height))
            Task { @MainActor in
                bridge.controller?.videoSize = size
                bridge.controller?.cursor.videoSize = size
            }
            return 0
        }
        callbacks.on_video_frame = { user, data, len, ptsUs, isIdr in
            guard let user, let data else { return false }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            guard let decoder = bridge.decoder else { return false }
            return decoder.decode(data: data, length: len, ptsUs: ptsUs, isIdr: isIdr)
        }
        callbacks.on_video_stop = { user in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            bridge.decoder?.stop()
            bridge.decoder = nil
        }
        callbacks.on_audio_setup = { user, sampleRate, channels, samplesPerFrame in
            guard let user else { return -1 }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            return bridge.audioPlayer.setup(
                sampleRate: Int(sampleRate),
                channels: Int(channels),
                samplesPerFrame: Int(samplesPerFrame)
            ) ? 0 : -1
        }
        callbacks.on_audio_packet = { user, data, len in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            bridge.audioPlayer.enqueue(data: data, length: Int(len))
        }
        callbacks.on_audio_stop = { user in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            bridge.audioPlayer.stop()
        }
        callbacks.on_rumble = { user, controller, lowFreq, highFreq in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            Task { @MainActor in
                guard let ctrl = bridge.controller, ctrl.hapticsEnabled else { return }
                ctrl.controllerBridge.rumble(controller: controller, lowFreq: lowFreq, highFreq: highFreq)
            }
        }
        callbacks.on_cursor_shape = { user, kind, id, width, height, hotX, hotY, rgbaPtr, rgbaLen in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            let rgbaData: Data? = (kind == 3 && rgbaPtr != nil && rgbaLen > 0)
                ? Data(bytes: rgbaPtr!, count: Int(rgbaLen))
                : nil
            Task { @MainActor in
                bridge.controller?.handleCursorShape(
                    kind: kind,
                    id: id,
                    width: Int(width),
                    height: Int(height),
                    hotX: Int(hotX),
                    hotY: Int(hotY),
                    rgba: rgbaData
                )
            }
        }
        callbacks.on_cursor_position = { user, visible, xNorm, yNorm in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            Task { @MainActor in
                guard let ctrl = bridge.controller else { return }
                ctrl.hasHostCursorPosition = true
                ctrl.cursor.visible = visible
                ctrl.cursor.position = CGPoint(
                    x: CGFloat(xNorm) / 65535.0,
                    y: CGFloat(yNorm) / 65535.0
                )
            }
        }
        callbacks.on_terminated = { user, code, messagePtr in
            guard let user else { return }
            let bridge = Unmanaged<StreamBridge>.fromOpaque(user).takeUnretainedValue()
            let msg = messagePtr.map { String(cString: $0) } ?? ""
            Task { @MainActor in
                if code != 0 && !msg.isEmpty {
                    bridge.controller?.errorMessage = msg
                }
                bridge.controller?.ended = true
            }
        }
        return callbacks
    }
}
