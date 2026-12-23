import Combine
import Foundation

/// Checks GitHub for a newer release, at most once every 6 hours.
final class Updates: ObservableObject {
    static let shared = Updates()
    static let page = URL(string: "https://github.com/bolaconnect/Emulater-GPS/releases/latest")!
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The newer version number, or nil when up to date.
    @Published private(set) var available: String?

    private struct Release: Decodable { let tag_name: String }

    private init() { show(UserDefaults.standard.string(forKey: "latestVersion")) }

    /// Call from the main thread.
    func check() {
        let last = UserDefaults.standard.double(forKey: "updateCheck")
        guard Date().timeIntervalSince1970 - last > 6 * 3600 else { return }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/bolaconnect/Emulater-GPS/releases/latest")!)
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data = data,
                  let release = try? JSONDecoder().decode(Release.self, from: data) else { return }
            let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
            DispatchQueue.main.async {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updateCheck")
                UserDefaults.standard.set(version, forKey: "latestVersion")
                self.show(version)
            }
        }.resume()
    }

    private func show(_ version: String?) {
        guard let version = version else { return }
        available = version.compare(Updates.current, options: .numeric) == .orderedDescending ? version : nil
    }
}
