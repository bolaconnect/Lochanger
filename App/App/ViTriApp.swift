import SwiftUI

@main
struct ViTriApp: App {
    init() { vt_init() }

    var body: some Scene {
        WindowGroup { MapScreen().tint(Theme.fake) }
    }
}
