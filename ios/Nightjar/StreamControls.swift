import CoreHaptics
import GameController
import SwiftUI
import UIKit

struct GamepadState: Sendable {
    let number: UInt16
    let activeMask: UInt16
    let buttons: UInt32
    let leftTrigger: UInt8
    let rightTrigger: UInt8
    let leftStickX: Int16
    let leftStickY: Int16
    let rightStickX: Int16
    let rightStickY: Int16
}

/// Bridges connected physical `GCController` devices (Xbox, PlayStation, Backbone, MFi) and rumble haptics.
@MainActor
final class GameControllerBridge {
    private let onState: (GamepadState) -> Void
    private var observers: [NSObjectProtocol] = []
    private var hapticEngines: [Int: CHHapticEngine] = [:]
    var deadzoneFraction: Float = 0.05
    var triggerDeadzoneFraction: Float = 0.02
    var flipFaceButtons = false
    var quitCombo: GamepadQuitCombo = .off
    var onQuitCombo: (() -> Void)?
    private var quitComboPending = false

    init(onState: @escaping (GamepadState) -> Void) {
        self.onState = onState
    }

    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.bindAll() }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.bindAll() }
        })
        GCController.startWirelessControllerDiscovery {}
        bindAll()
    }

    func stop() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
        quitComboPending = false
        for controller in GCController.controllers() {
            controller.extendedGamepad?.valueChangedHandler = nil
        }
        for engine in hapticEngines.values {
            engine.stop()
        }
        hapticEngines.removeAll()
        GCController.stopWirelessControllerDiscovery()
    }

    func rumble(controller index: UInt16, lowFreq: UInt16, highFreq: UInt16) {
        let idx = Int(index)
        let intensity = max(Float(lowFreq), Float(highFreq)) / 65535.0
        guard intensity > 0.02 else { return }

        let controllers = Array(GCController.controllers().prefix(4))
        guard idx < controllers.count else {
            let gen = UIImpactFeedbackGenerator(style: intensity > 0.5 ? .heavy : .light)
            gen.impactOccurred(intensity: CGFloat(intensity))
            return
        }

        let engine: CHHapticEngine?
        if let existing = hapticEngines[idx] {
            engine = existing
        } else if let created = controllers[idx].haptics?.createEngine(withLocality: .default) {
            try? created.start()
            hapticEngines[idx] = created
            engine = created
        } else {
            engine = nil
        }

        guard let engine else { return }
        let sharpness = Float(highFreq) / 65535.0
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: 0,
            duration: 0.12
        )
        if let pattern = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? engine.makePlayer(with: pattern) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }

    private func bindAll() {
        for engine in hapticEngines.values {
            engine.stop()
        }
        hapticEngines.removeAll()
        quitComboPending = false

        let controllers = Array(GCController.controllers().prefix(4))
        var activeMask: UInt16 = 0
        for idx in controllers.indices {
            activeMask |= (1 << idx)
        }
        for (idx, controller) in controllers.enumerated() {
            guard let pad = controller.extendedGamepad else { continue }
            let number = UInt16(idx)
            pad.valueChangedHandler = { [weak self] gp, _ in
                let dz = self?.deadzoneFraction ?? 0.05
                let tdz = self?.triggerDeadzoneFraction ?? 0.02
                let flip = self?.flipFaceButtons ?? false
                let (state, rawButtons) = Self.snapshot(gp, number: number, activeMask: activeMask, deadzone: dz, triggerDeadzone: tdz, flipFace: flip)
                Task { @MainActor in
                    self?.handleSnapshot(state: state, rawButtons: rawButtons)
                }
            }
        }
    }

    private func handleSnapshot(state: GamepadState, rawButtons: UInt32) {
        let mask = quitCombo.mask
        if mask != 0 && rawButtons == mask {
            quitComboPending = true
        } else if quitComboPending && rawButtons == 0 {
            quitComboPending = false
            onQuitCombo?()
            return
        }
        onState(state)
    }

    private static func snapshot(_ pad: GCExtendedGamepad, number: UInt16, activeMask: UInt16, deadzone: Float, triggerDeadzone: Float, flipFace: Bool) -> (GamepadState, UInt32) {
        var buttons: UInt32 = 0
        if pad.dpad.up.isPressed { buttons |= 0x0001 }
        if pad.dpad.down.isPressed { buttons |= 0x0002 }
        if pad.dpad.left.isPressed { buttons |= 0x0004 }
        if pad.dpad.right.isPressed { buttons |= 0x0008 }
        if pad.buttonMenu.isPressed { buttons |= 0x0010 }
        if pad.buttonOptions?.isPressed == true { buttons |= 0x0020 }
        if pad.leftThumbstickButton?.isPressed == true { buttons |= 0x0040 }
        if pad.rightThumbstickButton?.isPressed == true { buttons |= 0x0080 }
        if pad.leftShoulder.isPressed { buttons |= 0x0100 }
        if pad.rightShoulder.isPressed { buttons |= 0x0200 }
        if pad.buttonHome?.isPressed == true { buttons |= 0x0400 }
        var rawButtons = buttons
        if pad.buttonA.isPressed { rawButtons |= 0x1000 }
        if pad.buttonB.isPressed { rawButtons |= 0x2000 }
        if pad.buttonX.isPressed { rawButtons |= 0x4000 }
        if pad.buttonY.isPressed { rawButtons |= 0x8000 }

        let aMask: UInt32 = flipFace ? 0x2000 : 0x1000
        let bMask: UInt32 = flipFace ? 0x1000 : 0x2000
        let xMask: UInt32 = flipFace ? 0x8000 : 0x4000
        let yMask: UInt32 = flipFace ? 0x4000 : 0x8000
        if pad.buttonA.isPressed { buttons |= aMask }
        if pad.buttonB.isPressed { buttons |= bMask }
        if pad.buttonX.isPressed { buttons |= xMask }
        if pad.buttonY.isPressed { buttons |= yMask }

        func stickPair(_ x: Float, _ y: Float) -> (Int16, Int16) {
            let mag = hypot(x, y)
            guard mag > deadzone else { return (0, 0) }
            let scaled = min(1.0, (mag - deadzone) / max(1.0 - deadzone, 0.001)) / mag
            return (
                Int16((max(-1, min(1, x * scaled)) * 32767.0).rounded()),
                Int16((max(-1, min(1, y * scaled)) * 32767.0).rounded())
            )
        }
        func trigger(_ v: Float) -> UInt8 {
            guard v > triggerDeadzone else { return 0 }
            let scaled = min(1.0, (v - triggerDeadzone) / max(1.0 - triggerDeadzone, 0.001))
            return UInt8((scaled * 255.0).rounded())
        }

        let left = stickPair(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
        let right = stickPair(pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)

        return (GamepadState(
            number: number,
            activeMask: activeMask,
            buttons: buttons,
            leftTrigger: trigger(pad.leftTrigger.value),
            rightTrigger: trigger(pad.rightTrigger.value),
            leftStickX: left.0,
            leftStickY: left.1,
            rightStickX: right.0,
            rightStickY: right.1
        ), rawButtons)
    }
}

/// Bridges connected physical keyboards (`GCKeyboard`) and mice (`GCMouse`) on iPad/iPhone.
@MainActor
final class HardwareInputBridge {
    private let onKey: (UInt16, Bool, UInt8) -> Void
    private let onMouseMove: (Int16, Int16) -> Void
    private let onMouseButton: (UInt8, Bool) -> Void
    private let onScroll: (Int16) -> Void
    private var observers: [NSObjectProtocol] = []
    var mouseSpeed: Double = 1.0

    init(
        onKey: @escaping (UInt16, Bool, UInt8) -> Void,
        onMouseMove: @escaping (Int16, Int16) -> Void,
        onMouseButton: @escaping (UInt8, Bool) -> Void,
        onScroll: @escaping (Int16) -> Void
    ) {
        self.onKey = onKey
        self.onMouseMove = onMouseMove
        self.onMouseButton = onMouseButton
        self.onScroll = onScroll
    }

    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.bindKeyboard() }
        })
        observers.append(center.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.bindMice() }
        })
        bindKeyboard()
        bindMice()
    }

    func stop() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = nil
        for mouse in GCMouse.mice() {
            mouse.mouseInput?.mouseMovedHandler = nil
            mouse.mouseInput?.leftButton.pressedChangedHandler = nil
            mouse.mouseInput?.rightButton?.pressedChangedHandler = nil
            mouse.mouseInput?.middleButton?.pressedChangedHandler = nil
            mouse.mouseInput?.scroll.valueChangedHandler = nil
        }
    }

    private func bindKeyboard() {
        guard let input = GCKeyboard.coalesced?.keyboardInput else { return }
        input.keyChangedHandler = { [weak self] kb, _, keyCode, pressed in
            guard let vk = Self.windowsVK(for: keyCode) else { return }
            let mods = Self.modifiers(from: kb)
            Task { @MainActor in
                self?.onKey(vk, pressed, mods)
            }
        }
    }

    private func bindMice() {
        for mouse in GCMouse.mice() {
            guard let input = mouse.mouseInput else { continue }
            input.mouseMovedHandler = { [weak self] _, dx, dy in
                let speed = Float(self?.mouseSpeed ?? 1.0)
                let ix = Int16(clamping: Int((dx * speed).rounded()))
                let iy = Int16(clamping: Int((-dy * speed).rounded()))
                guard ix != 0 || iy != 0 else { return }
                Task { @MainActor in
                    self?.onMouseMove(ix, iy)
                }
            }
            input.leftButton.pressedChangedHandler = { [weak self] _, _, pressed in
                Task { @MainActor in self?.onMouseButton(1, pressed) }
            }
            input.rightButton?.pressedChangedHandler = { [weak self] _, _, pressed in
                Task { @MainActor in self?.onMouseButton(3, pressed) }
            }
            input.middleButton?.pressedChangedHandler = { [weak self] _, _, pressed in
                Task { @MainActor in self?.onMouseButton(2, pressed) }
            }
            input.scroll.valueChangedHandler = { [weak self] _, _, y in
                let step = Int16(clamping: Int((y * 120.0).rounded()))
                guard step != 0 else { return }
                Task { @MainActor in self?.onScroll(step) }
            }
        }
    }

    private static func modifiers(from kb: GCKeyboardInput) -> UInt8 {
        var m: UInt8 = 0
        if kb.button(forKeyCode: .leftShift)?.isPressed == true || kb.button(forKeyCode: .rightShift)?.isPressed == true {
            m |= 0x01
        }
        if kb.button(forKeyCode: .leftControl)?.isPressed == true || kb.button(forKeyCode: .rightControl)?.isPressed == true {
            m |= 0x02
        }
        if kb.button(forKeyCode: .leftAlt)?.isPressed == true || kb.button(forKeyCode: .rightAlt)?.isPressed == true {
            m |= 0x04
        }
        if kb.button(forKeyCode: .leftGUI)?.isPressed == true || kb.button(forKeyCode: .rightGUI)?.isPressed == true {
            m |= 0x08
        }
        return m
    }

    private static func windowsVK(for code: GCKeyCode) -> UInt16? {
        switch code {
        case .keyA: return 0x41
        case .keyB: return 0x42
        case .keyC: return 0x43
        case .keyD: return 0x44
        case .keyE: return 0x45
        case .keyF: return 0x46
        case .keyG: return 0x47
        case .keyH: return 0x48
        case .keyI: return 0x49
        case .keyJ: return 0x4A
        case .keyK: return 0x4B
        case .keyL: return 0x4C
        case .keyM: return 0x4D
        case .keyN: return 0x4E
        case .keyO: return 0x4F
        case .keyP: return 0x50
        case .keyQ: return 0x51
        case .keyR: return 0x52
        case .keyS: return 0x53
        case .keyT: return 0x54
        case .keyU: return 0x55
        case .keyV: return 0x56
        case .keyW: return 0x57
        case .keyX: return 0x58
        case .keyY: return 0x59
        case .keyZ: return 0x5A
        case .one: return 0x31
        case .two: return 0x32
        case .three: return 0x33
        case .four: return 0x34
        case .five: return 0x35
        case .six: return 0x36
        case .seven: return 0x37
        case .eight: return 0x38
        case .nine: return 0x39
        case .zero: return 0x30
        case .returnOrEnter: return 0x0D
        case .escape: return 0x1B
        case .deleteOrBackspace: return 0x08
        case .tab: return 0x09
        case .spacebar: return 0x20
        case .hyphen: return 0xBD
        case .equalSign: return 0xBB
        case .openBracket: return 0xDB
        case .closeBracket: return 0xDD
        case .backslash: return 0xDC
        case .semicolon: return 0xBA
        case .quote: return 0xDE
        case .graveAccentAndTilde: return 0xC0
        case .comma: return 0xBC
        case .period: return 0xBE
        case .slash: return 0xBF
        case .capsLock: return 0x14
        case .F1: return 0x70
        case .F2: return 0x71
        case .F3: return 0x72
        case .F4: return 0x73
        case .F5: return 0x74
        case .F6: return 0x75
        case .F7: return 0x76
        case .F8: return 0x77
        case .F9: return 0x78
        case .F10: return 0x79
        case .F11: return 0x7A
        case .F12: return 0x7B
        case .deleteForward: return 0x2E
        case .home: return 0x24
        case .end: return 0x23
        case .pageUp: return 0x21
        case .pageDown: return 0x22
        case .rightArrow: return 0x27
        case .leftArrow: return 0x25
        case .downArrow: return 0x28
        case .upArrow: return 0x26
        case .leftControl: return 0xA2
        case .rightControl: return 0xA3
        case .leftShift: return 0xA0
        case .rightShift: return 0xA1
        case .leftAlt: return 0xA4
        case .rightAlt: return 0xA5
        case .leftGUI: return 0x5B
        case .rightGUI: return 0x5C
        default: return nil
        }
    }
}

/// Computes the rendered video frame rect inside a container view, matching `MetalVideoRenderer`.
func streamVideoRect(
    in containerSize: CGSize,
    videoSize: CGSize,
    scaleMode: StreamScaleMode,
    zoom: CGFloat = 1.0
) -> CGRect {
    guard containerSize.width > 0, containerSize.height > 0,
          videoSize.width > 0, videoSize.height > 0 else {
        return CGRect(origin: .zero, size: containerSize)
    }
    let videoAspect = videoSize.width / videoSize.height
    let viewAspect = containerSize.width / containerSize.height
    let sx: CGFloat
    let sy: CGFloat
    switch scaleMode {
    case .fit:
        sx = videoAspect > viewAspect ? 1.0 : (videoAspect / viewAspect)
        sy = videoAspect > viewAspect ? (viewAspect / videoAspect) : 1.0
    case .fill:
        sx = videoAspect > viewAspect ? (videoAspect / viewAspect) : 1.0
        sy = videoAspect > viewAspect ? 1.0 : (viewAspect / videoAspect)
    case .stretch:
        sx = 1.0
        sy = 1.0
    }
    let w = containerSize.width * sx * zoom
    let h = containerSize.height * sy * zoom
    return CGRect(
        x: (containerSize.width - w) * 0.5,
        y: (containerSize.height - h) * 0.5,
        width: w,
        height: h
    )
}

/// Touch surface supporting Trackpad (relative mouse), Direct Mouse (absolute), and Native Multi-Touch / Pencil.
struct StreamTouchpadView: UIViewRepresentable {
    var touchMode: TouchMode
    var videoSize: CGSize = .zero
    var scaleMode: StreamScaleMode = .fit
    var zoom: CGFloat = 1.0
    var sensitivity: CGFloat
    var invertScroll: Bool
    var onMove: (Int16, Int16) -> Void
    var onPosition: (Int16, Int16, Int16, Int16) -> Void
    var onButton: (UInt8, Bool) -> Void
    var onScroll: (Int16) -> Void
    var onTouch: (UInt8, UInt32, Float, Float, Float, Float, Float, UInt16) -> Void
    var onThreeFingerTap: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(
            touchMode: touchMode,
            videoSize: videoSize,
            scaleMode: scaleMode,
            zoom: zoom,
            sensitivity: sensitivity,
            invertScroll: invertScroll,
            onMove: onMove,
            onPosition: onPosition,
            onButton: onButton,
            onScroll: onScroll,
            onTouch: onTouch,
            onThreeFingerTap: onThreeFingerTap
        )
    }

    func makeUIView(context: Context) -> TouchSurfaceUIView {
        let view = TouchSurfaceUIView()
        view.coordinator = context.coordinator
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let twoPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerPan(_:)))
        twoPan.minimumNumberOfTouches = 2
        twoPan.maximumNumberOfTouches = 2
        view.addGestureRecognizer(twoPan)

        let twoTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerTap(_:)))
        twoTap.numberOfTouchesRequired = 2
        view.addGestureRecognizer(twoTap)

        let threeTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleThreeFingerTap(_:)))
        threeTap.numberOfTouchesRequired = 3
        view.addGestureRecognizer(threeTap)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        view.addGestureRecognizer(longPress)

        context.coordinator.trackpadRecognizers = [twoPan, twoTap, longPress]
        context.coordinator.syncRecognizerState()
        return view
    }

    func updateUIView(_ uiView: TouchSurfaceUIView, context: Context) {
        context.coordinator.touchMode = touchMode
        context.coordinator.videoSize = videoSize
        context.coordinator.scaleMode = scaleMode
        context.coordinator.zoom = zoom
        context.coordinator.sensitivity = sensitivity
        context.coordinator.invertScroll = invertScroll
        context.coordinator.onMove = onMove
        context.coordinator.onPosition = onPosition
        context.coordinator.onButton = onButton
        context.coordinator.onScroll = onScroll
        context.coordinator.onTouch = onTouch
        context.coordinator.onThreeFingerTap = onThreeFingerTap
        context.coordinator.syncRecognizerState()
    }

    final class TouchSurfaceUIView: UIView {
        weak var coordinator: Coordinator?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            coordinator?.handleRawTouches(touches, eventType: 1, in: self)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            coordinator?.handleRawTouches(touches, eventType: 2, in: self)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            coordinator?.handleRawTouches(touches, eventType: 3, in: self)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            coordinator?.handleRawTouches(touches, eventType: 5, in: self)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var touchMode: TouchMode
        var videoSize: CGSize
        var scaleMode: StreamScaleMode
        var zoom: CGFloat
        var sensitivity: CGFloat
        var invertScroll: Bool
        var onMove: (Int16, Int16) -> Void
        var onPosition: (Int16, Int16, Int16, Int16) -> Void
        var onButton: (UInt8, Bool) -> Void
        var onScroll: (Int16) -> Void
        var onTouch: (UInt8, UInt32, Float, Float, Float, Float, Float, UInt16) -> Void
        var onThreeFingerTap: () -> Void

        var trackpadRecognizers: [UIGestureRecognizer] = []
        private var remX: CGFloat = 0
        private var remY: CGFloat = 0
        private var remScroll: CGFloat = 0
        private var dragLastPoint: CGPoint = .zero
        private var pointerIds: [ObjectIdentifier: UInt32] = [:]
        private var nextPointerId: UInt32 = 1
        private weak var activeTrackpadTouch: UITouch?
        private var trackpadLastPt: CGPoint = .zero
        private var trackpadDownPt: CGPoint = .zero
        private var trackpadMoved = false
        private var longPressDragging = false

        init(
            touchMode: TouchMode,
            videoSize: CGSize,
            scaleMode: StreamScaleMode,
            zoom: CGFloat,
            sensitivity: CGFloat,
            invertScroll: Bool,
            onMove: @escaping (Int16, Int16) -> Void,
            onPosition: @escaping (Int16, Int16, Int16, Int16) -> Void,
            onButton: @escaping (UInt8, Bool) -> Void,
            onScroll: @escaping (Int16) -> Void,
            onTouch: @escaping (UInt8, UInt32, Float, Float, Float, Float, Float, UInt16) -> Void,
            onThreeFingerTap: @escaping () -> Void
        ) {
            self.touchMode = touchMode
            self.videoSize = videoSize
            self.scaleMode = scaleMode
            self.zoom = zoom
            self.sensitivity = sensitivity
            self.invertScroll = invertScroll
            self.onMove = onMove
            self.onPosition = onPosition
            self.onButton = onButton
            self.onScroll = onScroll
            self.onTouch = onTouch
            self.onThreeFingerTap = onThreeFingerTap
        }

        func syncRecognizerState() {
            let trackpadEnabled = (touchMode == .trackpad)
            for gr in trackpadRecognizers {
                gr.isEnabled = trackpadEnabled
            }
        }

        @MainActor
        func handleRawTouches(_ touches: Set<UITouch>, eventType: UInt8, in view: UIView) {
            if touchMode == .trackpad {
                handleTrackpadTouches(touches, eventType: eventType, in: view)
                return
            }
            let bounds = view.bounds
            guard bounds.width > 1, bounds.height > 1 else { return }
            let videoRect = streamVideoRect(
                in: bounds.size,
                videoSize: videoSize,
                scaleMode: scaleMode,
                zoom: zoom
            )
            guard videoRect.width > 1, videoRect.height > 1 else { return }

            if touchMode == .directMouse {
                guard let touch = touches.first else { return }
                let pt = touch.location(in: view)
                let nx = max(0, min(1, (pt.x - videoRect.minX) / videoRect.width))
                let ny = max(0, min(1, (pt.y - videoRect.minY) / videoRect.height))
                let refW: CGFloat = videoSize.width > 0 ? videoSize.width : videoRect.width
                let refH: CGFloat = videoSize.height > 0 ? videoSize.height : videoRect.height
                let w = Int16(clamping: Int(refW.rounded()))
                let h = Int16(clamping: Int(refH.rounded()))
                let x = Int16(clamping: Int((nx * refW).rounded()))
                let y = Int16(clamping: Int((ny * refH).rounded()))
                onPosition(x, y, w, h)
                if eventType == 1 {
                    onButton(1, true)
                } else if eventType == 3 || eventType == 5 {
                    onButton(1, false)
                }
                return
            }

            // Multi-touch / Apple Pencil mode (`TOUCH` packets with normalized 0..1 coordinates)
            for touch in touches {
                let key = ObjectIdentifier(touch)
                let pid: UInt32
                if let existing = pointerIds[key] {
                    pid = existing
                } else {
                    pid = nextPointerId
                    nextPointerId &+= 1
                    pointerIds[key] = pid
                }
                let pt = touch.location(in: view)
                let nx = Float(max(0, min(1, (pt.x - videoRect.minX) / videoRect.width)))
                let ny = Float(max(0, min(1, (pt.y - videoRect.minY) / videoRect.height)))
                let pressure: Float = touch.maximumPossibleForce > 0
                    ? Float(max(0, min(1, touch.force / touch.maximumPossibleForce)))
                    : (eventType == 3 || eventType == 5 ? 0.0 : 0.5)
                let radius = Float(touch.majorRadius)
                onTouch(eventType, pid, nx, ny, pressure, radius, radius, 0xFFFF)
                if eventType == 3 || eventType == 5 {
                    pointerIds.removeValue(forKey: key)
                }
            }
        }

        @MainActor
        private func handleTrackpadTouches(_ touches: Set<UITouch>, eventType: UInt8, in view: UIView) {
            switch eventType {
            case 1: // Began
                if activeTrackpadTouch == nil, touches.count == 1, let touch = touches.first {
                    let pt = touch.location(in: view)
                    activeTrackpadTouch = touch
                    trackpadLastPt = pt
                    trackpadDownPt = pt
                    trackpadMoved = false
                    remX = 0
                    remY = 0
                } else {
                    // Multi-finger gesture started (2-finger scroll/tap or 3-finger menu)
                    activeTrackpadTouch = nil
                }
            case 2: // Moved
                guard !longPressDragging, let active = activeTrackpadTouch, touches.contains(active) else { return }
                let pt = active.location(in: view)
                let dx = pt.x - trackpadLastPt.x
                let dy = pt.y - trackpadLastPt.y
                trackpadLastPt = pt
                if !trackpadMoved && hypot(pt.x - trackpadDownPt.x, pt.y - trackpadDownPt.y) > 4 {
                    trackpadMoved = true
                }
                emitMove(dx: dx, dy: dy)
            case 3: // Ended
                if let active = activeTrackpadTouch, touches.contains(active) {
                    if !trackpadMoved && !longPressDragging {
                        onButton(1, true)
                        onButton(1, false)
                    }
                    activeTrackpadTouch = nil
                }
            case 5: // Cancelled
                if let active = activeTrackpadTouch, touches.contains(active) {
                    activeTrackpadTouch = nil
                }
            default:
                break
            }
        }

        private func emitMove(dx: CGFloat, dy: CGFloat) {
            remX += dx * sensitivity
            remY += dy * sensitivity
            let ix = Int16(clamping: Int(remX.rounded(.towardZero)))
            let iy = Int16(clamping: Int(remY.rounded(.towardZero)))
            if ix != 0 || iy != 0 {
                remX -= CGFloat(ix)
                remY -= CGFloat(iy)
                onMove(ix, iy)
            }
        }

        @objc func handleTwoFingerPan(_ gr: UIPanGestureRecognizer) {
            guard let view = gr.view else { return }
            if gr.state == .began {
                remScroll = 0
            }
            let delta = gr.translation(in: view)
            gr.setTranslation(.zero, in: view)
            let direction: CGFloat = invertScroll ? -1.0 : 1.0
            remScroll += delta.y * 4.0 * direction
            let step = Int16(clamping: Int(remScroll.rounded(.towardZero)))
            if step != 0 {
                remScroll -= CGFloat(step)
                onScroll(step)
            }
        }

        @objc func handleTwoFingerTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended else { return }
            onButton(3, true)
            onButton(3, false)
        }

        @objc func handleThreeFingerTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended else { return }
            onThreeFingerTap()
        }

        @objc func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            guard let view = gr.view else { return }
            let pt = gr.location(in: view)
            switch gr.state {
            case .began:
                longPressDragging = true
                activeTrackpadTouch = nil
                remX = 0
                remY = 0
                dragLastPoint = pt
                onButton(1, true)
            case .changed:
                emitMove(dx: pt.x - dragLastPoint.x, dy: pt.y - dragLastPoint.y)
                dragLastPoint = pt
            case .ended, .cancelled, .failed:
                longPressDragging = false
                onButton(1, false)
            default:
                break
            }
        }
    }
}

/// Floating keyboard input & Windows virtual key bar for sending text and shortcuts during a stream.
struct StreamKeyboardBar: View {
    var onSendText: (String) -> Void
    var onKey: (UInt16, Bool, UInt8) -> Void
    var onTapKey: (UInt16, UInt8) -> Void
    var onClose: () -> Void

    @State private var text = ""
    @State private var ctrlHeld = false
    @State private var altHeld = false
    @State private var shiftHeld = false
    @FocusState private var focused: Bool

    private var activeModifiers: UInt8 {
        var m: UInt8 = 0
        if shiftHeld { m |= 0x01 }
        if ctrlHeld { m |= 0x02 }
        if altHeld { m |= 0x04 }
        return m
    }

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    modifierChip("Ctrl", vk: 0x11, active: $ctrlHeld)
                    modifierChip("Alt", vk: 0x12, active: $altHeld)
                    modifierChip("Shift", vk: 0x10, active: $shiftHeld)
                    keyChip("Esc", vk: 0x1B)
                    keyChip("Tab", vk: 0x09)
                    keyChip("Win", vk: 0x5B)
                    keyChip("Enter", vk: 0x0D)
                    keyChip("⌫", vk: 0x08)
                    keyChip("↑", vk: 0x26)
                    keyChip("↓", vk: 0x28)
                    keyChip("←", vk: 0x25)
                    keyChip("→", vk: 0x27)
                    Button("Alt+Tab") {
                        onKey(0x12, true, 0x04)
                        onTapKey(0x09, 0x04)
                        onKey(0x12, false, 0)
                    }
                    .buttonStyle(KeyChipStyle(active: false))
                    Button("Ctrl+Alt+Del") {
                        onKey(0x11, true, 0x02)
                        onKey(0x12, true, 0x06)
                        onTapKey(0x2E, 0x06)
                        onKey(0x12, false, 0x02)
                        onKey(0x11, false, 0)
                    }
                    .buttonStyle(KeyChipStyle(active: false))
                }
                .padding(.horizontal, 12)
            }

            HStack(spacing: 10) {
                TextField("Type text to send…", text: $text)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit {
                        submitText()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(NightjarTheme.surfaceHigh)
                    )
                    .foregroundStyle(NightjarTheme.label)

                Button("Send") {
                    submitText()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Capsule().fill(NightjarTheme.moon))

                Button {
                    releaseModifiers()
                    onClose()
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                        .frame(width: 40, height: 40)
                        .glassSurface(cornerRadius: 20)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(NightjarTheme.surface.opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(NightjarTheme.rimTop, lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .onAppear { focused = true }
        .onDisappear { releaseModifiers() }
    }

    private func submitText() {
        if text.isEmpty {
            onTapKey(0x0D, activeModifiers)
        } else {
            onSendText(text)
            text = ""
        }
    }

    private func keyChip(_ title: String, vk: UInt16) -> some View {
        Button(title) {
            onTapKey(vk, activeModifiers)
        }
        .buttonStyle(KeyChipStyle(active: false))
    }

    private func modifierChip(_ title: String, vk: UInt16, active: Binding<Bool>) -> some View {
        Button(title) {
            active.wrappedValue.toggle()
            onKey(vk, active.wrappedValue, activeModifiers)
        }
        .buttonStyle(KeyChipStyle(active: active.wrappedValue))
    }

    private func releaseModifiers() {
        if ctrlHeld { ctrlHeld = false; onKey(0x11, false, 0) }
        if altHeld { altHeld = false; onKey(0x12, false, 0) }
        if shiftHeld { shiftHeld = false; onKey(0x10, false, 0) }
    }
}

private struct KeyChipStyle: ButtonStyle {
    var active: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .foregroundStyle(active ? .white : NightjarTheme.label)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule().fill(active ? NightjarTheme.moon : NightjarTheme.surfaceHigh)
            )
            .overlay(
                Capsule().strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

/// Proportional-width horizontal row layout for `PcKeyboardView` keys.
private struct KeyWeightKey: LayoutValueKey {
    static let defaultValue: CGFloat = 1.0
}

private struct WeightedRowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 32
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let totalWeight = subviews.reduce(CGFloat(0)) { $0 + $1[KeyWeightKey.self] }
        let totalSpacing = spacing * CGFloat(max(subviews.count - 1, 0))
        let unitWidth = totalWeight > 0 ? max(0, bounds.width - totalSpacing) / totalWeight : 0

        var x = bounds.minX
        for subview in subviews {
            let w = unitWidth * subview[KeyWeightKey.self]
            subview.place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: w, height: bounds.height)
            )
            x += w + spacing
        }
    }
}

/// Full QWERTY PC virtual keyboard panel (`PcKeyboardView`), matching Android's `PcKeyboardView`.
struct PcKeyboardView: View {
    var onKey: (UInt16, Bool, UInt8) -> Void
    var onTapKey: (UInt16, UInt8) -> Void
    var onClose: () -> Void
    /// Key height multiplier (1 = the default 50 % size).
    var keyScale: CGFloat = 1

    @State private var shiftHeld = false
    @State private var ctrlHeld = false
    @State private var altHeld = false

    private struct KeyDef: Identifiable {
        let id: String
        let label: String
        let vk: UInt16
        let weight: CGFloat
        var modifier: ModifierKind? = nil

        enum ModifierKind { case shift, ctrl, alt }

        init(_ label: String, vk: UInt16, weight: CGFloat = 1, modifier: ModifierKind? = nil, idSuffix: String = "") {
            self.id = "\(label)_\(vk)_\(idSuffix)"
            self.label = label
            self.vk = vk
            self.weight = weight
            self.modifier = modifier
        }
    }

    private var activeModifiers: UInt8 {
        var m: UInt8 = 0
        if shiftHeld { m |= 0x01 }
        if ctrlHeld { m |= 0x02 }
        if altHeld { m |= 0x04 }
        return m
    }

    private static let rows: [[KeyDef]] = [
        [
            KeyDef("Esc", vk: 0x1B, weight: 1.1),
            KeyDef("F1", vk: 0x70),
            KeyDef("F2", vk: 0x71),
            KeyDef("F3", vk: 0x72),
            KeyDef("F4", vk: 0x73),
            KeyDef("F5", vk: 0x74),
            KeyDef("F6", vk: 0x75),
            KeyDef("F7", vk: 0x76),
            KeyDef("F8", vk: 0x77),
            KeyDef("F9", vk: 0x78),
            KeyDef("F10", vk: 0x79),
            KeyDef("F11", vk: 0x7A),
            KeyDef("F12", vk: 0x7B),
            KeyDef("Del", vk: 0x2E, weight: 1.1)
        ],
        [
            KeyDef("`", vk: 0xC0),
            KeyDef("1", vk: 0x31),
            KeyDef("2", vk: 0x32),
            KeyDef("3", vk: 0x33),
            KeyDef("4", vk: 0x34),
            KeyDef("5", vk: 0x35),
            KeyDef("6", vk: 0x36),
            KeyDef("7", vk: 0x37),
            KeyDef("8", vk: 0x38),
            KeyDef("9", vk: 0x39),
            KeyDef("0", vk: 0x30),
            KeyDef("-", vk: 0xBD),
            KeyDef("=", vk: 0xBB),
            KeyDef("⌫", vk: 0x08, weight: 1.5)
        ],
        [
            KeyDef("Tab", vk: 0x09, weight: 1.4),
            KeyDef("Q", vk: 0x51),
            KeyDef("W", vk: 0x57),
            KeyDef("E", vk: 0x45),
            KeyDef("R", vk: 0x52),
            KeyDef("T", vk: 0x54),
            KeyDef("Y", vk: 0x59),
            KeyDef("U", vk: 0x55),
            KeyDef("I", vk: 0x49),
            KeyDef("O", vk: 0x4F),
            KeyDef("P", vk: 0x50),
            KeyDef("[", vk: 0xDB),
            KeyDef("]", vk: 0xDD),
            KeyDef("\\", vk: 0xDC, weight: 1.1)
        ],
        [
            KeyDef("Caps", vk: 0x14, weight: 1.6),
            KeyDef("A", vk: 0x41),
            KeyDef("S", vk: 0x53),
            KeyDef("D", vk: 0x44),
            KeyDef("F", vk: 0x46),
            KeyDef("G", vk: 0x47),
            KeyDef("H", vk: 0x48),
            KeyDef("J", vk: 0x4A),
            KeyDef("K", vk: 0x4B),
            KeyDef("L", vk: 0x4C),
            KeyDef(";", vk: 0xBA),
            KeyDef("'", vk: 0xDE),
            KeyDef("Enter", vk: 0x0D, weight: 1.9)
        ],
        [
            KeyDef("Shift", vk: 0x10, weight: 1.8, modifier: .shift, idSuffix: "L"),
            KeyDef("Z", vk: 0x5A),
            KeyDef("X", vk: 0x58),
            KeyDef("C", vk: 0x43),
            KeyDef("V", vk: 0x56),
            KeyDef("B", vk: 0x42),
            KeyDef("N", vk: 0x4E),
            KeyDef("M", vk: 0x4D),
            KeyDef(",", vk: 0xBC),
            KeyDef(".", vk: 0xBE),
            KeyDef("/", vk: 0xBF),
            KeyDef("↑", vk: 0x26),
            KeyDef("Shift", vk: 0x10, weight: 1.5, modifier: .shift, idSuffix: "R")
        ],
        [
            KeyDef("Ctrl", vk: 0x11, weight: 1.4, modifier: .ctrl),
            KeyDef("Win", vk: 0x5B, weight: 1.2),
            KeyDef("Alt", vk: 0x12, weight: 1.3, modifier: .alt),
            KeyDef("Space", vk: 0x20, weight: 5.5),
            KeyDef("←", vk: 0x25),
            KeyDef("↓", vk: 0x28),
            KeyDef("→", vk: 0x27)
        ]
    ]

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text("PC Keyboard")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                Spacer()
                Button {
                    releaseModifiers()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(NightjarTheme.label)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(NightjarTheme.surfaceHigh))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ForEach(Self.rows.indices, id: \.self) { rowIdx in
                let row = Self.rows[rowIdx]
                WeightedRowLayout(spacing: 4) {
                    ForEach(row) { key in
                        let active = isModifierActive(key.modifier)
                        Button {
                            handleKey(key)
                        } label: {
                            Text(key.label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(active ? .white : NightjarTheme.label)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32 * keyScale)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? NightjarTheme.moon : NightjarTheme.surfaceHigh)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(active ? NightjarTheme.moonInk : NightjarTheme.hairline, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .layoutValue(key: KeyWeightKey.self, value: key.weight)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: 740)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(NightjarTheme.surface.opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(NightjarTheme.rimTop, lineWidth: 1)
        )
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .onDisappear { releaseModifiers() }
    }

    private func isModifierActive(_ kind: KeyDef.ModifierKind?) -> Bool {
        switch kind {
        case .shift: return shiftHeld
        case .ctrl: return ctrlHeld
        case .alt: return altHeld
        case nil: return false
        }
    }

    private func handleKey(_ key: KeyDef) {
        if let mod = key.modifier {
            switch mod {
            case .shift:
                shiftHeld.toggle()
                onKey(key.vk, shiftHeld, activeModifiers)
            case .ctrl:
                ctrlHeld.toggle()
                onKey(key.vk, ctrlHeld, activeModifiers)
            case .alt:
                altHeld.toggle()
                onKey(key.vk, altHeld, activeModifiers)
            }
        } else {
            onTapKey(key.vk, activeModifiers)
        }
    }

    private func releaseModifiers() {
        if ctrlHeld { ctrlHeld = false; onKey(0x11, false, 0) }
        if altHeld { altHeld = false; onKey(0x12, false, 0) }
        if shiftHeld { shiftHeld = false; onKey(0x10, false, 0) }
    }
}
