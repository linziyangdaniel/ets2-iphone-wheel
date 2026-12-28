import SwiftUI
import UIKit

final class Orientation: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .landscape

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.mask
    }
    private static var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
    }
    static func lock() {
        guard let scene else {return}
        mask = scene.interfaceOrientation == .landscapeLeft ? .landscapeLeft : .landscapeRight
        scene.windows.first(where: { $0.isKeyWindow })?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
    static func unlock() {
        mask = .landscape
        scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

@main
struct WheelApp: App {
    @UIApplicationDelegateAdaptor(Orientation.self) var orientation
    @StateObject private var driver = Driver()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Cockpit()
                .environmentObject(driver)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .onAppear {driver.start()}
                .onChange(of: phase) { _, newPhase in
                    switch newPhase {
                    case .active: driver.start()
                    case .inactive: driver.standBy()
                    case .background: driver.background()
                    @unknown default: driver.disarm()
                    }
                }
        }
    }
}

extension Color {
    static let sea = Color(red:0.38,green:0.93,blue:0.84)
    static let amber = Color(red:1,green:0.77,blue:0.38)
    static let coral = Color(red:1,green:0.48,blue:0.38)
    static let ocean = Color(red:0.025,green:0.072,blue:0.11)
    static let oceanLight = Color(red:0.065,green:0.18,blue:0.225)
}

extension View {
    @ViewBuilder func controlGlass(tint:Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint.opacity(0.32)).interactive(), in: Capsule())
            } else {
                self.glassEffect(.regular.interactive(), in: Capsule())
            }
        } else {
            self.background(.ultraThinMaterial,in:Capsule())
                .background((tint ?? .white).opacity(tint == nil ? 0.03 : 0.28),in:Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.15),lineWidth:0.6))
        }
    }
    @ViewBuilder func glassButton() -> some View {
        if #available(iOS 26.0, *) {self.buttonStyle(.glass)}
        else {self.buttonStyle(.bordered)}
    }
}
