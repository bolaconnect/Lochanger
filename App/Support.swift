import AVFoundation
import Foundation
import NetworkExtension
import UserNotifications

/// In-app log that shows which step is stuck.
final class AppLog: ObservableObject {
    static let shared = AppLog()
    @Published private(set) var lines: [String] = []
    private var last = ""
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func add(_ text: String) {
        DispatchQueue.main.async {
            // Log an error that repeats every second only once.
            if text == self.last { return }
            self.last = text
            self.lines.append("\(self.formatter.string(from: Date()))  \(text)")
            if self.lines.count > 500 { self.lines.removeFirst(100) }
        }
    }

    func clear() {
        lines = []
        last = ""
    }

    var text: String { lines.joined(separator: "\n") }
}

/// Calls a C function that has an error buffer. Returns (code, error text).
func withError(_ body: (UnsafeMutablePointer<CChar>, Int) -> Int32) -> (Int32, String) {
    var buffer = [CChar](repeating: 0, count: 700)
    let code: Int32 = buffer.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
    return (code, String(cString: buffer))
}

enum Files {
    static var support: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var pairing: URL { support.appendingPathComponent("pairing.plist") }
    static var ddi: URL { support.appendingPathComponent("DDI", isDirectory: true) }
    static var hasPairing: Bool { FileManager.default.fileExists(atPath: pairing.path) }

    static func importPairing(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let temp = support.appendingPathComponent("import.plist")
        try Data(contentsOf: url).write(to: temp, options: .atomic)
        defer { try? FileManager.default.removeItem(at: temp) }
        let result = withError { vt_pairing_file_valid(temp.path, $0, $1) }
        guard result.0 == VT_OK else {
            throw NSError(domain: "Lochanger", code: 1, userInfo: [
                NSLocalizedDescriptionKey: L("Not an RPPairing pairing file: \(result.1)"),
            ])
        }
        try Data(contentsOf: temp).write(to: pairing, options: .atomic)
    }
}

/// Apple's Developer Disk Image, in the form that this iOS version accepts.
enum DDI {
    private static let folder = "https://github.com/doronz88/DeveloperDiskImage/raw/refs/heads/main/PersonalizedImages/"

    static var form: Int32 {
        if #available(iOS 26.4, *) { return VT_DDI_CRYPTEX }
        return VT_DDI_PERSONALIZED
    }

    private static var cryptex: Bool { form == VT_DDI_CRYPTEX }
    private static var base: String { folder + (cryptex ? "Xcode_iOS_DDI_Cryptex/" : "Xcode_iOS_DDI_Personalized/") }
    private static var names: [String] {
        ["BuildManifest.plist", "Image.dmg", "Image.dmg.trustcache"]
            + (cryptex ? ["Image.dmg.cryptex_info", "Image.dmg.root_hash"] : [])
    }

    /// Named after the form, so an iOS update that needs the other form downloads it again.
    private static var marker: URL { Files.ddi.appendingPathComponent(cryptex ? "done-cryptex" : "done-personalized") }
    static var ready: Bool { FileManager.default.fileExists(atPath: marker.path) }

    /// Blocks until the download finishes. Do not call from the main thread.
    static func download() -> String? {
        let log = AppLog.shared
        try? FileManager.default.removeItem(at: Files.ddi)
        do {
            try FileManager.default.createDirectory(at: Files.ddi, withIntermediateDirectories: true)
        } catch {
            return error.localizedDescription
        }
        for name in names {
            log.add(L("Downloading \(name)"))
            let done = DispatchSemaphore(value: 0)
            var failure: String?
            let task = URLSession.shared.downloadTask(with: URL(string: base + name)!) { file, response, error in
                defer { done.signal() }
                if let error = error { failure = error.localizedDescription; return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200, let file = file else { failure = "HTTP \(status)"; return }
                do {
                    try FileManager.default.moveItem(at: file, to: Files.ddi.appendingPathComponent(name))
                } catch {
                    failure = error.localizedDescription
                }
            }
            task.resume()
            done.wait()
            if let failure = failure { return L("Could not download \(name): \(failure)") }
        }
        FileManager.default.createFile(atPath: marker.path, contents: Data())
        return nil
    }
}

/// On-device VPN: only loops packets sent to 10.7.0.1 back to this iPhone.
final class LocalVPN {
    static let shared = LocalVPN()
    static let deviceIP = "10.7.1.1"
    static let targetIP = "10.7.0.1"
    private var busy = false
    private var manager: NETunnelProviderManager?
    private var beat: Timer?

    /// Loads the configuration early so the VPN can stop as soon as the app closes. Call from the main thread.
    func prepare() {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            DispatchQueue.main.async {
                if self.manager == nil { self.manager = managers?.first }
                self.startBeat()
            }
        }
    }

    /// Stops Lochanger's VPN. Other apps' VPNs are not affected.
    func stop() {
        beat?.invalidate()
        beat = nil
        manager?.connection.stopVPNTunnel()
    }

    /// Tells the extension that the app is alive. After a long silence the extension stops the VPN.
    private func startBeat() {
        guard beat == nil else { return }
        beat = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            guard let session = self?.manager?.connection as? NETunnelProviderSession,
                  session.status == .connected else { return }
            try? session.sendProviderMessage(Data([1]), responseHandler: nil)
        }
    }

    /// Signing tools may change the extension's bundle ID, so read it from the app bundle.
    private var providerID: String? {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return nil }
        return items.first { $0.pathExtension == "appex" }.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// Call from the main thread.
    func start() {
        guard !busy else { return }
        guard let id = providerID else {
            AppLog.shared.add(L("VPN: TunnelProv is missing from the app. The signing tool may have removed the extension"))
            return
        }
        busy = true
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error = error { return self.finish(L("VPN: could not read the configuration: \(error.localizedDescription)")) }
            let manager = managers?.first ?? NETunnelProviderManager()
            DispatchQueue.main.async {
                self.manager = manager
                self.startBeat()
            }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = id
            proto.serverAddress = L("Lochanger (on device)")
            manager.protocolConfiguration = proto
            manager.localizedDescription = "Lochanger"
            manager.isEnabled = true
            manager.saveToPreferences { error in
                if let error = error {
                    return self.finish(L("VPN: could not save. The certificate may lack the Network Extension entitlement: \(error.localizedDescription)"))
                }
                manager.loadFromPreferences { error in
                    if let error = error { return self.finish("VPN: \(error.localizedDescription)") }
                    do {
                        try manager.connection.startVPNTunnel()
                        self.finish(L("VPN: starting"))
                    } catch {
                        self.finish(L("VPN: could not start: \(error.localizedDescription)"))
                    }
                }
            }
        }
    }

    private func finish(_ message: String) {
        AppLog.shared.add(message)
        DispatchQueue.main.async { self.busy = false }
    }
}

/// Plays silence so iOS does not suspend the app in the background.
final class KeepAlive {
    static let shared = KeepAlive()
    private var player: AVAudioPlayer?
    private var users = 0

    private init() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.ended.rawValue else { return }
            self?.resume()
        }
    }

    func begin() {
        users += 1
        resume()
    }

    func end() {
        users = max(0, users - 1)
        if users == 0 { player?.stop() }
    }

    private func resume() {
        guard users > 0 else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            if player == nil {
                player = try AVAudioPlayer(data: KeepAlive.silence())
                player?.numberOfLoops = -1
            }
            player?.play()
        } catch {
            AppLog.shared.add(L("Background audio: \(error.localizedDescription)"))
        }
    }

    /// One second of silent WAV: 8 kHz, 16-bit, mono.
    private static func silence() -> Data {
        let bytes: UInt32 = 16000
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(8000); u32(16000); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(bytes)
        data.append(Data(count: Int(bytes)))
        return data
    }
}

/// The simulated location, restored if iOS kills the app.
enum SavedSession {
    private static let key = "session"

    static func save(_ place: Place) {
        UserDefaults.standard.set(try? JSONEncoder().encode(place), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    static var place: Place? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }
}

enum Notifier {
    static func askPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func lost() {
        send(id: "lost", title: L("Simulation connection lost"),
             body: L("Your iPhone may be reporting your real location. Open Lochanger to reconnect."))
    }

    static func clearLost() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["lost"])
    }

    static func send(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
