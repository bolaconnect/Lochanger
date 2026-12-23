import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        LocalVPN.shared.prepare()
        Automation.shared.start()
        return true
    }

    /// Runs when the app is swiped away: restores real GPS and stops the VPN.
    func applicationWillTerminate(_ application: UIApplication) {
        SavedSession.clear()
        LocalVPN.shared.stop()
        // Give the system a moment to receive the stop request.
        Thread.sleep(forTimeInterval: 0.6)
    }
}

@main
struct LochangerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        // Load the chosen language before any text is created.
        _ = Language.shared
        vt_init()
    }

    var body: some Scene {
        WindowGroup { MapScreen().tint(Theme.fake) }
    }
}
