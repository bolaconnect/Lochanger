import Combine
import Foundation
import UIKit

/// Runs the user's shortcut that turns cellular data off and on. Apps cannot do that themselves.
/// Use from the main thread.
final class Reconnect: ObservableObject {
    static let shared = Reconnect()
    /// Must match the name of the shared shortcut below, because Shortcuts finds it by name.
    static let shortcut = "Kết nối DDI"
    static let download = URL(string: "https://www.icloud.com/shortcuts/63e29fc87a8a431f88afae80ffa63b1c")!

    /// Set when Shortcuts reports that the shortcut is missing or failed.
    @Published var failed = false

    func run() {
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "x-callback-url"
        parts.path = "/run-shortcut"
        parts.queryItems = [
            URLQueryItem(name: "name", value: Reconnect.shortcut),
            URLQueryItem(name: "x-success", value: "lochanger://done"),
            URLQueryItem(name: "x-cancel", value: "lochanger://cancel"),
            URLQueryItem(name: "x-error", value: "lochanger://error"),
        ]
        guard let url = parts.url else { return }
        AppLog.shared.add(L("Running the reconnect shortcut"))
        UIApplication.shared.open(url) { opened in
            if !opened { self.failed = true }
        }
    }

    func returned(_ url: URL) {
        guard url.scheme == "lochanger" else { return }
        if url.host == "error" { failed = true }
    }
}
