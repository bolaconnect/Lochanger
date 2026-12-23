import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        LocalVPN.shared.prepare()
        Automation.shared.start()
        return true
    }

    /// Chạy khi vuốt tắt app trong đa nhiệm: trả GPS thật và tắt VPN.
    func applicationWillTerminate(_ application: UIApplication) {
        SavedSession.clear()
        LocalVPN.shared.stop()
        // Chờ một chút để lệnh tắt VPN kịp tới hệ thống.
        Thread.sleep(forTimeInterval: 0.6)
    }
}

@main
struct ViTriApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() { vt_init() }

    var body: some Scene {
        WindowGroup { MapScreen().tint(Theme.fake) }
    }
}
