import SwiftUI
import UIKit

/// Apply the user's choice once, at the window. Child sheets inherit it without leaving
/// a preferredColorScheme override behind when switching back to the system appearance.
struct AppAppearanceBridge: UIViewRepresentable {
    let preference: AppThemeMode

    func makeUIView(context: Context) -> AppearanceTrackingView {
        AppearanceTrackingView(preference: preference)
    }

    func updateUIView(_ view: AppearanceTrackingView, context: Context) {
        view.preference = preference
        view.applyWindowAppearance()
    }
}

final class AppearanceTrackingView: UIView {
    var preference: AppThemeMode

    init(preference: AppThemeMode) {
        self.preference = preference
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: AppearanceTrackingView, _: UITraitCollection) in
            view.publishAppearance()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyWindowAppearance()
    }

    func applyWindowAppearance() {
        guard let window else { return }
        let style: UIUserInterfaceStyle
        switch preference {
        case .system: style = .unspecified
        case .light: style = .light
        case .dark, .oled, .highContrast: style = .dark
        }
        if window.overrideUserInterfaceStyle != style {
            window.overrideUserInterfaceStyle = style
        }
        publishAppearance()
    }

    private func publishAppearance() {
        // Trait callbacks can arrive while SwiftUI is updating this representable.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            NightjarTheme.systemIsDark = self.traitCollection.userInterfaceStyle == .dark
        }
    }
}
