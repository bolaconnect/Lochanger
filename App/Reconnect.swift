import Combine
import Foundation
import UIKit

/// Runs the user's shortcut that turns cellular data off and on. Apps cannot do that themselves.
/// Use from the main thread.
final class Reconnect: ObservableObject {
    static let shared = Reconnect()
    static let shortcut = "Lochanger Reconnect"

    /// Set when Shortcuts reports that the shortcut is missing or failed.
    @Published var failed = false
    private var lastRun = Date.distantPast

    func run() {
        lastRun = Date()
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

    /// Automatic runs happen at most once a minute, so a broken shortcut cannot loop.
    func runIfAllowed() {
        guard UserDefaults.standard.bool(forKey: "autoReconnect"), !failed,
              UIApplication.shared.applicationState == .active,
              Date().timeIntervalSince(lastRun) > 60 else { return }
        run()
    }

    func returned(_ url: URL) {
        guard url.scheme == "lochanger" else { return }
        if url.host == "error" { failed = true }
    }
}
