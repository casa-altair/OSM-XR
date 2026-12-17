import SwiftUI

@main
struct OmniXRApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            SpatialContainer()
                .ignoresSafeArea()
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Glasses mode narrows this to landscape.
    static var orientations: UIInterfaceOrientationMask = .allButUpsideDown

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientations
    }
}

struct SpatialContainer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SpatialViewController { SpatialViewController() }
    func updateUIViewController(_ vc: SpatialViewController, context: Context) {}
}
