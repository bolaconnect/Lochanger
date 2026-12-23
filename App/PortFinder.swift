import Foundation

/// Finds this iPhone's own Remote Pairing port with Bonjour. Use from the main thread.
final class PortFinder: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    static let shared = PortFinder()
    private let key = "remotePairingPort"
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var running = false

    /// Ports to try, most recently found first. Safe to call from any thread.
    var candidates: [UInt16] {
        let saved = UInt16(clamping: UserDefaults.standard.integer(forKey: key))
        return saved == 0 || saved == 49152 ? [49152] : [saved, 49152]
    }

    func restart() {
        if running { browser.stop() }
        services.forEach { $0.stop() }
        services = []
        running = true
        browser.delegate = self
        browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        running = false
        AppLog.shared.add(L("Bonjour is not working. Turn on Local Network for Lochanger in Settings"))
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port > 0, sender.port <= 65535 else { return }
        let own = PortFinder.ownAddresses()
        let found = (sender.addresses ?? []).compactMap { PortFinder.host(from: $0) }
        // Skip other iPhones, iPads and Apple TVs on the same network.
        guard found.contains(where: { own.contains($0) }) else { return }
        if UserDefaults.standard.integer(forKey: key) != sender.port {
            UserDefaults.standard.set(sender.port, forKey: key)
        }
        AppLog.shared.add(L("Remote Pairing port: \(String(sender.port))"))
    }

    private static func host(from data: Data) -> String? {
        data.withUnsafeBytes { raw -> String? in
            guard let address = raw.bindMemory(to: sockaddr.self).baseAddress else { return nil }
            return host(address, socklen_t(data.count))
        }
    }

    private static func host(_ address: UnsafePointer<sockaddr>, _ length: socklen_t) -> String? {
        var name = [CChar](repeating: 0, count: 1025)
        guard getnameinfo(address, length, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return String(cString: name).components(separatedBy: "%").first
    }

    private static func ownAddresses() -> Set<String> {
        var result = Set<String>()
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return result }
        defer { freeifaddrs(list) }
        var item = list
        while let current = item {
            if let address = current.pointee.ifa_addr {
                let family = Int32(address.pointee.sa_family)
                if family == AF_INET || family == AF_INET6,
                   let text = host(address, socklen_t(address.pointee.sa_len)) {
                    result.insert(text)
                }
            }
            item = current.pointee.ifa_next
        }
        return result
    }
}
