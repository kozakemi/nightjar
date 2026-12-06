import SwiftUI

struct VirtualControllerLayout: Codable, Equatable {
    struct OffsetPoint: Codable, Equatable {
        var x: Double = 0
        var y: Double = 0

        var cgSize: CGSize { CGSize(width: x, height: y) }
    }

    var scale: Double = 1.0
    var snapToGrid: Bool = true
    var leftShoulder = OffsetPoint()
    var rightShoulder = OffsetPoint()
    var dpad = OffsetPoint()
    var leftStick = OffsetPoint()
    var centerBar = OffsetPoint()
    var faceButtons = OffsetPoint()
    var rightStick = OffsetPoint()

    private static let storageKey = "nightjar.osc.layout.v1"

    static func load() -> VirtualControllerLayout {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(VirtualControllerLayout.self, from: data) else {
            return VirtualControllerLayout()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

/// Multi-touch Obsidian Ruby on-screen virtual Xbox/Moonlight controller with an in-stream layout editor.
struct VirtualControllerOverlay: View {
    var opacity: Double
    var vibrateOnPress: Bool = true
    var isEditing: Bool = false
    var onDoneEditing: () -> Void = {}
    var onState: (GamepadState) -> Void

    @State private var buttons: UInt32 = 0
    @State private var leftTrigger: UInt8 = 0
    @State private var rightTrigger: UInt8 = 0
    @State private var leftStick: (Int16, Int16) = (0, 0)
    @State private var rightStick: (Int16, Int16) = (0, 0)
    @State private var layout = VirtualControllerLayout.load()

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 430
            let s = CGFloat(layout.scale)
            let stickSize: CGFloat = (compact ? 104 : 122) * s
            let dpadSize: CGFloat = (compact ? 96 : 112) * s
            let faceSize: CGFloat = (compact ? 114 : 132) * s

            ZStack {
                if isEditing {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    if layout.snapToGrid {
                        EditorGridOverlay()
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                }

                VStack {
                    if isEditing {
                        editorToolbar
                            .padding(.top, 10)
                            .padding(.horizontal, 16)
                    }

                    // Top shoulder / trigger row
                    HStack {
                        editableCluster($layout.leftShoulder, label: "LT/LB") {
                            HStack(spacing: 8) {
                                triggerButton("LT", isRight: false)
                                holdButton("LB", mask: 0x0100)
                            }
                        }
                        Spacer()
                        editableCluster($layout.rightShoulder, label: "RB/RT") {
                            HStack(spacing: 8) {
                                holdButton("RB", mask: 0x0200)
                                triggerButton("RT", isRight: true)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, isEditing ? 8 : (compact ? 54 : 72))

                    Spacer()

                    // Main thumb controls + center menu pills
                    HStack(alignment: .bottom) {
                        // Left cluster: D-Pad + Left Stick
                        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
                            editableCluster($layout.dpad, label: "D-Pad") {
                                DPadCluster(size: dpadSize, buttons: buttons) { mask, down in
                                    guard !isEditing else { return }
                                    setButton(mask, down: down)
                                }
                            }
                            editableCluster($layout.leftStick, label: "L Stick") {
                                AnalogStickView(size: stickSize) { x, y in
                                    guard !isEditing else { return }
                                    leftStick = (x, y)
                                    emit()
                                }
                            }
                        }

                        Spacer()

                        // Center menu buttons: Back / Guide / Start + L3 / R3
                        editableCluster($layout.centerBar, label: "Menu") {
                            HStack(spacing: 10) {
                                holdButton("L3", mask: 0x0040, compact: true)
                                holdIconButton("rectangle.on.rectangle", mask: 0x0020) // Back / Select
                                holdIconButton("moon.fill", mask: 0x0400)              // Guide
                                holdIconButton("line.3.horizontal", mask: 0x0010)      // Start
                                holdButton("R3", mask: 0x0080, compact: true)
                            }
                        }
                        .padding(.bottom, 6)

                        Spacer()

                        // Right cluster: A/B/X/Y + Right Stick
                        VStack(alignment: .trailing, spacing: compact ? 10 : 14) {
                            editableCluster($layout.faceButtons, label: "ABXY") {
                                FaceButtonsCluster(size: faceSize, buttons: buttons) { mask, down in
                                    guard !isEditing else { return }
                                    setButton(mask, down: down)
                                }
                            }
                            editableCluster($layout.rightStick, label: "R Stick") {
                                AnalogStickView(size: stickSize) { x, y in
                                    guard !isEditing else { return }
                                    rightStick = (x, y)
                                    emit()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, compact ? 14 : 24)
                }
            }
            .opacity(isEditing ? 1.0 : opacity)
        }
        .ignoresSafeArea(.keyboard)
        .onDisappear {
            buttons = 0
            leftTrigger = 0
            rightTrigger = 0
            leftStick = (0, 0)
            rightStick = (0, 0)
            emit()
        }
    }

    private var editorToolbar: some View {
        HStack(spacing: 12) {
            Text("Drag controls to move")
                .font(.caption.weight(.semibold))
                .foregroundStyle(NightjarTheme.label)
                .lineLimit(1)

            HStack(spacing: 6) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption2)
                    .foregroundStyle(NightjarTheme.labelSecondary)
                Slider(value: $layout.scale, in: 0.75...1.35, step: 0.05) { _ in
                    layout.save()
                }
                .tint(NightjarTheme.moon)
                .frame(width: 90)
            }

            Button {
                layout.snapToGrid.toggle()
                layout.save()
            } label: {
                Label("Snap", systemImage: "grid")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(layout.snapToGrid ? NightjarTheme.moonInk : NightjarTheme.labelSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(layout.snapToGrid ? NightjarTheme.rubySoft : NightjarTheme.surfaceHigh))
            }
            .buttonStyle(.plain)

            Button("Reset") {
                withAnimation(.spring(response: 0.25)) {
                    layout = VirtualControllerLayout()
                    layout.save()
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(NightjarTheme.dangerText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(NightjarTheme.dangerSoftFill))
            .buttonStyle(.plain)

            Button("Done") {
                layout.save()
                onDoneEditing()
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(NightjarTheme.moon))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(cornerRadius: 22)
    }

    private func editableCluster<Content: View>(
        _ offsetBinding: Binding<VirtualControllerLayout.OffsetPoint>,
        label: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DraggableCluster(
            offset: offsetBinding,
            isEditing: isEditing,
            snapToGrid: layout.snapToGrid,
            label: label,
            onCommit: { layout.save() },
            content: content
        )
    }

    private func setButton(_ mask: UInt32, down: Bool) {
        let next = down ? (buttons | mask) : (buttons & ~mask)
        guard next != buttons else { return }
        buttons = next
        if down && vibrateOnPress {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        emit()
    }

    private func emit() {
        onState(
            GamepadState(
                number: 0,
                activeMask: 1,
                buttons: buttons,
                leftTrigger: leftTrigger,
                rightTrigger: rightTrigger,
                leftStickX: leftStick.0,
                leftStickY: leftStick.1,
                rightStickX: rightStick.0,
                rightStickY: rightStick.1
            )
        )
    }

    private func holdButton(_ title: String, mask: UInt32, compact: Bool = false) -> some View {
        let pressed = (buttons & mask) != 0
        return Text(title)
            .font(compact ? .caption2.weight(.bold) : .caption.weight(.bold))
            .foregroundStyle(pressed ? .white : NightjarTheme.label)
            .frame(width: compact ? 34 : 52, height: compact ? 28 : 34)
            .background(
                Capsule()
                    .fill(pressed ? NightjarTheme.moon : NightjarTheme.surfaceHigh.opacity(0.75))
            )
            .overlay(
                Capsule()
                    .strokeBorder(pressed ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: 1)
            )
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in guard !isEditing else { return }; setButton(mask, down: true) }
                    .onEnded { _ in guard !isEditing else { return }; setButton(mask, down: false) }
            )
    }

    private func holdIconButton(_ systemName: String, mask: UInt32) -> some View {
        let pressed = (buttons & mask) != 0
        return Image(systemName: systemName)
            .font(.caption.weight(.semibold))
            .foregroundStyle(pressed ? .white : NightjarTheme.label)
            .frame(width: 34, height: 28)
            .background(
                Capsule()
                    .fill(pressed ? NightjarTheme.moon : NightjarTheme.surfaceHigh.opacity(0.75))
            )
            .overlay(
                Capsule()
                    .strokeBorder(pressed ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: 1)
            )
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in guard !isEditing else { return }; setButton(mask, down: true) }
                    .onEnded { _ in guard !isEditing else { return }; setButton(mask, down: false) }
            )
    }

    private func triggerButton(_ title: String, isRight: Bool) -> some View {
        let pressed = (isRight ? rightTrigger : leftTrigger) > 0
        return Text(title)
            .font(.caption.weight(.bold))
            .foregroundStyle(pressed ? .white : NightjarTheme.label)
            .frame(width: 52, height: 34)
            .background(
                Capsule()
                    .fill(pressed ? NightjarTheme.moon : NightjarTheme.surfaceHigh.opacity(0.75))
            )
            .overlay(
                Capsule()
                    .strokeBorder(pressed ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: 1)
            )
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isEditing else { return }
                        let val: UInt8 = 255
                        if isRight {
                            guard rightTrigger != val else { return }
                            rightTrigger = val
                        } else {
                            guard leftTrigger != val else { return }
                            leftTrigger = val
                        }
                        if vibrateOnPress {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        emit()
                    }
                    .onEnded { _ in
                        guard !isEditing else { return }
                        if isRight {
                            rightTrigger = 0
                        } else {
                            leftTrigger = 0
                        }
                        emit()
                    }
            )
    }
}

private struct DraggableCluster<Content: View>: View {
    @Binding var offset: VirtualControllerLayout.OffsetPoint
    let isEditing: Bool
    let snapToGrid: Bool
    let label: String
    let onCommit: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragStart: CGSize?

    var body: some View {
        content()
            .allowsHitTesting(!isEditing)
            .overlay {
                if isEditing {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(NightjarTheme.moonInk.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(NightjarTheme.rubySoft.opacity(0.25))
                        )
                }
            }
            .offset(offset.cgSize)
            .gesture(
                isEditing ? DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = dragStart ?? offset.cgSize
                        if dragStart == nil { dragStart = start }
                        var nx = start.width + value.translation.width
                        var ny = start.height + value.translation.height
                        if snapToGrid {
                            nx = (nx / 8.0).rounded() * 8.0
                            ny = (ny / 8.0).rounded() * 8.0
                        }
                        offset = .init(x: nx, y: ny)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        onCommit()
                    } : nil
            )
    }
}

private struct EditorGridOverlay: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 24
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            context.stroke(path, with: .color(Color.white.opacity(0.08)), lineWidth: 0.5)
        }
    }
}

private struct AnalogStickView: View {
    let size: CGFloat
    var onChange: (Int16, Int16) -> Void

    @State private var offset: CGSize = .zero
    @State private var active = false

    private var maxRadius: CGFloat { size * 0.34 }

    var body: some View {
        ZStack {
            // Double-ring dark metal socket
            Circle()
                .fill(NightjarTheme.surface.opacity(0.62))
                .overlay(
                    Circle()
                        .strokeBorder(active ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: 1.5)
                )
            Circle()
                .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
                .frame(width: size * 0.72, height: size * 0.72)
            Circle()
                .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
                .frame(width: size * 0.52, height: size * 0.52)
            Circle()
                .fill(active ? NightjarTheme.moon : NightjarTheme.surfaceHighest.opacity(0.92))
                .frame(width: size * 0.42, height: size * 0.42)
                .overlay(
                    Circle()
                        .strokeBorder(NightjarTheme.rimTop, lineWidth: 1)
                )
                .shadow(color: active ? NightjarTheme.moon.opacity(0.55) : .clear, radius: 10)
                .offset(offset)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    active = true
                    let dx = value.location.x - size / 2
                    let dy = value.location.y - size / 2
                    let dist = hypot(dx, dy)
                    let clamped = min(dist, maxRadius)
                    let scale = dist > 0 ? clamped / dist : 0
                    let cx = dx * scale
                    let cy = dy * scale
                    offset = CGSize(width: cx, height: cy)

                    let nx = max(-1.0, min(1.0, cx / maxRadius))
                    let ny = max(-1.0, min(1.0, -cy / maxRadius))
                    onChange(
                        Int16((nx * 32767.0).rounded()),
                        Int16((ny * 32767.0).rounded())
                    )
                }
                .onEnded { _ in
                    active = false
                    offset = .zero
                    onChange(0, 0)
                }
        )
    }
}

private struct DPadCluster: View {
    let size: CGFloat
    let buttons: UInt32
    var onButton: (UInt32, Bool) -> Void

    var body: some View {
        let arm = size * 0.34
        ZStack {
            dpadButton("chevron.up", mask: 0x0001, width: arm, height: arm)
                .offset(y: -arm * 0.92)
            dpadButton("chevron.down", mask: 0x0002, width: arm, height: arm)
                .offset(y: arm * 0.92)
            dpadButton("chevron.left", mask: 0x0004, width: arm, height: arm)
                .offset(x: -arm * 0.92)
            dpadButton("chevron.right", mask: 0x0008, width: arm, height: arm)
                .offset(x: arm * 0.92)
        }
        .frame(width: size, height: size)
    }

    private func dpadButton(_ icon: String, mask: UInt32, width: CGFloat, height: CGFloat) -> some View {
        let pressed = (buttons & mask) != 0
        return Image(systemName: icon)
            .font(.caption.weight(.bold))
            .foregroundStyle(pressed ? .white : NightjarTheme.label)
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(pressed ? NightjarTheme.moon : NightjarTheme.surfaceHigh.opacity(0.72))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(pressed ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in onButton(mask, true) }
                    .onEnded { _ in onButton(mask, false) }
            )
    }
}

private struct FaceButtonsCluster: View {
    let size: CGFloat
    let buttons: UInt32
    var onButton: (UInt32, Bool) -> Void

    var body: some View {
        let btn = size * 0.34
        let spread = size * 0.32
        ZStack {
            faceButton("Y", mask: 0x8000, diameter: btn)
                .offset(y: -spread)
            faceButton("A", mask: 0x1000, diameter: btn)
                .offset(y: spread)
            faceButton("X", mask: 0x4000, diameter: btn)
                .offset(x: -spread)
            faceButton("B", mask: 0x2000, diameter: btn)
                .offset(x: spread)
        }
        .frame(width: size, height: size)
    }

    private func faceButton(_ title: String, mask: UInt32, diameter: CGFloat) -> some View {
        let pressed = (buttons & mask) != 0
        return Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(pressed ? .white : NightjarTheme.label)
            .frame(width: diameter, height: diameter)
            .background(
                Circle()
                    .fill(pressed ? NightjarTheme.moon : NightjarTheme.surfaceHigh.opacity(0.75))
            )
            .overlay(
                Circle()
                    .strokeBorder(pressed ? NightjarTheme.moonInk : NightjarTheme.rimTop, lineWidth: 1.2)
            )
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in onButton(mask, true) }
                    .onEnded { _ in onButton(mask, false) }
            )
    }
}
