import AVFoundation
import SwiftUI

/// Mirrors `activity_add_computer_manually.xml` in Obsidian Ruby styling.
struct AddHostView: View {
    var onAdded: (HostSummary) -> Void = { _ in }
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var busy = false
    @State private var scanningQR = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                VStack(alignment: .leading, spacing: 18) {
                    Text("Enter the IP address or hostname of the PC running Sunshine.")
                        .font(.subheadline)
                        .foregroundStyle(NightjarTheme.labelSecondary)

                    TextField("192.168.1.10 or pc.local:47989", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(NightjarTheme.label)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                                .fill(NightjarTheme.surfaceHigh)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                                .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
                        )

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(NightjarTheme.dangerText)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(NightjarTheme.dangerSoftFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1)
                            )
                    }

                    Spacer()

                    Button {
                        scanningQR = true
                    } label: {
                        Label("Scan QR code", systemImage: "qrcode.viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassControlButtonStyle())
                    .disabled(busy)

                    Button {
                        submit()
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? LocalizedStringKey("Connecting…") : LocalizedStringKey("Add PC"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(RubyPlayButtonStyle())
                    .disabled(busy || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(20)
            }
            .navigationTitle("Add PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(settings.themeMode.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }
        .preferredColorScheme(settings.themeMode.colorScheme)
        .sheet(isPresented: $scanningQR) {
            QRScannerSheet { scanned in
                scanningQR = false
                pairWithLink(scanned)
            }
        }
    }

    private func submit() {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("rubylight://") {
            pairWithLink(trimmed)
            return
        }
        busy = true
        error = nil
        Task {
            switch await store.add(address: trimmed, port: 0) {
            case .added(let host):
                busy = false
                dismiss()
                onAdded(host)
            case .failed(let message):
                busy = false
                error = message
            }
        }
    }

    private func pairWithLink(_ uri: String) {
        busy = true
        error = nil
        Task {
            if let message = await store.pairByUri(uri) {
                busy = false
                error = message
            } else {
                busy = false
                dismiss()
            }
        }
    }
}

/// Mirrors `dialog_pairing_pin.xml` + `PinSlots` in Obsidian Ruby styling.
struct PairView: View {
    let host: HostSummary
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var pin = String(format: "%04d", Int.random(in: 0...9999))
    @State private var attempt = 0
    @State private var busy = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                VStack(spacing: 22) {
                    Text("Enter this PIN on \(host.entry.name)")
                        .font(.headline)
                        .foregroundStyle(NightjarTheme.label)
                        .multilineTextAlignment(.center)

                    // Mirrors Android's `PinSlots`
                    HStack(spacing: 12) {
                        ForEach(Array(pin.enumerated()), id: \.offset) { _, ch in
                            Text(String(ch))
                                .font(.system(size: 36, weight: .bold, design: .monospaced))
                                .foregroundStyle(NightjarTheme.label)
                                .frame(width: 58, height: 72)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(NightjarTheme.surfaceHigh)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1.5)
                                )
                        }
                    }

                    if busy {
                        HStack(spacing: 10) {
                            ProgressView().tint(NightjarTheme.moonInk)
                            Text("Waiting for PIN entry on \(host.entry.name)…")
                                .font(.subheadline)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(NightjarTheme.dangerText)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(NightjarTheme.dangerSoftFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1)
                            )

                        Button {
                            pin = String(format: "%04d", Int.random(in: 0...9999))
                            attempt += 1
                        } label: {
                            Label("Try Again", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(RubyPlayButtonStyle())
                    }

                    Spacer()
                }
                .padding(24)
            }
            .navigationTitle("Pair PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(settings.themeMode.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
            .task(id: attempt) {
                busy = true
                error = nil
                let result = await store.pair(uuid: host.entry.uuid, pin: pin)
                guard !Task.isCancelled else { return }
                busy = false
                if let result {
                    error = result
                } else {
                    dismiss()
                }
            }
        }
        .preferredColorScheme(settings.themeMode.colorScheme)
    }
}

private struct QRScannerSheet: View {
    var onScanned: (String) -> Void
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var cameraDenied = false

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                if cameraDenied {
                    VStack(spacing: 14) {
                        Image(systemName: "camera.fill")
                            .font(.largeTitle)
                            .foregroundStyle(NightjarTheme.dangerText)
                        Text("Camera access is off")
                            .font(.headline)
                            .foregroundStyle(NightjarTheme.label)
                        Text("Allow camera access in Settings to scan a pairing QR code.")
                            .font(.subheadline)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                } else {
                    QRScannerRepresentable(
                        onCode: onScanned,
                        onDenied: { cameraDenied = true }
                    )
                    .ignoresSafeArea()

                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(NightjarTheme.moonInk, lineWidth: 2)
                        .frame(width: 240, height: 240)
                }
            }
            .navigationTitle("Scan QR code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(settings.themeMode.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }
        .preferredColorScheme(settings.themeMode.colorScheme)
    }
}

private struct QRScannerRepresentable: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    var onDenied: () -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let vc = ScannerViewController()
        vc.onCode = onCode
        vc.onDenied = onDenied
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}

    final class ScannerViewController: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        var onDenied: (() -> Void)?
        private let session = AVCaptureSession()
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var handled = false

        override func viewDidLoad() {
            super.viewDidLoad()
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configureSession()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    Task { @MainActor in
                        if granted { self?.configureSession() } else { self?.onDenied?() }
                    }
                }
            default:
                onDenied?()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if session.isRunning {
                let s = session
                DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
            }
        }

        private func configureSession() {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                onDenied?()
                return
            }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]

            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            previewLayer = layer

            let s = session
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard !handled,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue else { return }
            handled = true
            onCode?(value)
        }
    }
}
