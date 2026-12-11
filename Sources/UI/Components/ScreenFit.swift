import SwiftUI
import UIKit

/// The usable screen size (inside the safe area), published once at the root so any
/// screen can scale its fixed pieces between the smallest supported iPhone in
/// landscape (iPhone SE / 8: 667×375, 12/13 mini: ~724×354 after the notch and
/// home-bar insets) and the biggest (Pro Max: ~830×410 usable).
private struct ScreenSizeKey: EnvironmentKey {
    static let defaultValue = CGSize(width: 812, height: 375)
}

/// True when the notch / Dynamic Island is on the physical LEFT (the usual
/// landscape hold); false when the phone is turned the other way round.
private struct CameraOnLeftKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var screenSize: CGSize {
        get { self[ScreenSizeKey.self] }
        set { self[ScreenSizeKey.self] = newValue }
    }
    var cameraOnLeft: Bool {
        get { self[CameraOnLeftKey.self] }
        set { self[CameraOnLeftKey.self] = newValue }
    }
}

extension CGSize {
    /// Short landscape screens (SE / 8 / mini / standard non-Max).
    var isShort: Bool { height < 400 }
    /// Narrow landscape screens (SE / 8 — about 667pt wide).
    var isNarrow: Bool { width < 720 }
}

extension CGFloat {
    func clamped(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { Swift.min(Swift.max(self, lo), hi) }
}

/// Measures the safe-area size of the view it's attached to and publishes it as
/// `\.screenSize` to everything inside.
private struct ScreenSizeReader: ViewModifier {
    @State private var size = ScreenSizeKey.defaultValue
    @State private var cameraOnLeft = true
    func body(content: Content) -> some View {
        content
            .environment(\.screenSize, size)
            .environment(\.cameraOnLeft, cameraOnLeft)
            .onAppear {
                UIDevice.current.beginGeneratingDeviceOrientationNotifications()
                refreshOrientation()
            }
            // A 180° turn (landscape left ↔ right) keeps the same size, so watch the
            // rotation itself; re-check after the rotation animation settles.
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                refreshOrientation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { refreshOrientation() }
            }
            .background(
                GeometryReader { g in
                    Color.clear
                        .onAppear { update(g.size) }
                        .onChange(of: g.size) { update($0) }
                }
            )
    }
    private func refreshOrientation() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        // Interface .landscapeLeft = home side on the left → camera on the RIGHT.
        let left = scene?.interfaceOrientation != .landscapeLeft
        if left != cameraOnLeft { cameraOnLeft = left }
    }

    private func update(_ s: CGSize) {
        guard s.width > 100, s.height > 100, s != size else { return }
        size = s
    }
}

extension View {
    func readsScreenSize() -> some View { modifier(ScreenSizeReader()) }
}
