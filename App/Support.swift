import AVFoundation
import Foundation
import NetworkExtension
import UserNotifications

/// Nhật ký hiển thị trong app, giúp biết đang kẹt ở bước nào.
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
            // Lỗi lặp lại mỗi giây thì chỉ ghi một lần.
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

/// Gọi hàm C có bộ đệm lỗi, trả về (mã, nội dung lỗi).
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
            throw NSError(domain: "ViTri", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Không phải pairing file loại RPPairing: \(result.1)",
            ])
        }
        try Data(contentsOf: temp).write(to: pairing, options: .atomic)
    }
}

/// Developer Disk Image dạng cryptex, dùng cho iOS 26.4 trở lên.
enum DDI {
    private static let names = [
        "BuildManifest.plist", "Image.dmg", "Image.dmg.trustcache",
        "Image.dmg.cryptex_info", "Image.dmg.root_hash",
    ]
    private static let base =
        "https://github.com/doronz88/DeveloperDiskImage/raw/refs/heads/main/PersonalizedImages/Xcode_iOS_DDI_Cryptex/"

    static var supported: Bool {
        if #available(iOS 26.4, *) { return true }
        return false
    }

    private static var marker: URL { Files.ddi.appendingPathComponent("done") }
    static var ready: Bool { FileManager.default.fileExists(atPath: marker.path) }

    /// Chặn luồng gọi cho tới khi tải xong. Không gọi từ luồng chính.
    static func download() -> String? {
        let log = AppLog.shared
        try? FileManager.default.removeItem(at: Files.ddi)
        do {
            try FileManager.default.createDirectory(at: Files.ddi, withIntermediateDirectories: true)
        } catch {
            return error.localizedDescription
        }
        for name in names {
            log.add("Đang tải \(name)")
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
            if let failure = failure { return "Tải \(name) lỗi: \(failure)" }
        }
        FileManager.default.createFile(atPath: marker.path, contents: Data())
        return nil
    }
}

/// VPN nội bộ: chỉ chuyển gói tin gửi tới 10.7.0.1 quay lại chính iPhone.
final class LocalVPN {
    static let shared = LocalVPN()
    static let deviceIP = "10.7.1.1"
    static let targetIP = "10.7.0.1"
    private var busy = false
    private var manager: NETunnelProviderManager?
    private var beat: Timer?

    /// Nạp sẵn cấu hình để tắt được VPN ngay khi app bị đóng. Gọi từ luồng chính.
    func prepare() {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            DispatchQueue.main.async {
                if self.manager == nil { self.manager = managers?.first }
                self.startBeat()
            }
        }
    }

    /// Tắt VPN của ViTri. VPN của app khác không bị ảnh hưởng.
    func stop() {
        beat?.invalidate()
        beat = nil
        manager?.connection.stopVPNTunnel()
    }

    /// Báo cho extension biết app còn sống. Mất tín hiệu quá lâu thì extension tự tắt VPN.
    private func startBeat() {
        guard beat == nil else { return }
        beat = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            guard let session = self?.manager?.connection as? NETunnelProviderSession,
                  session.status == .connected else { return }
            try? session.sendProviderMessage(Data([1]), responseHandler: nil)
        }
    }

    /// ESign có thể đổi bundle ID của extension nên đọc trực tiếp từ gói app.
    private var providerID: String? {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return nil }
        return items.first { $0.pathExtension == "appex" }.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// Gọi từ luồng chính.
    func start() {
        guard !busy else { return }
        guard let id = providerID else {
            AppLog.shared.add("VPN: không thấy TunnelProv trong app, có thể ESign đã gỡ extension")
            return
        }
        busy = true
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error = error { return self.finish("VPN: không đọc được cấu hình: \(error.localizedDescription)") }
            let manager = managers?.first ?? NETunnelProviderManager()
            DispatchQueue.main.async {
                self.manager = manager
                self.startBeat()
            }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = id
            proto.serverAddress = "ViTri (nội bộ)"
            manager.protocolConfiguration = proto
            manager.localizedDescription = "ViTri"
            manager.isEnabled = true
            manager.saveToPreferences { error in
                if let error = error {
                    return self.finish("VPN: không lưu được, chứng chỉ có thể thiếu quyền Network Extension: \(error.localizedDescription)")
                }
                manager.loadFromPreferences { error in
                    if let error = error { return self.finish("VPN: \(error.localizedDescription)") }
                    do {
                        try manager.connection.startVPNTunnel()
                        self.finish("VPN: đang bật")
                    } catch {
                        self.finish("VPN: không bật được: \(error.localizedDescription)")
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

/// Phát âm thanh câm để iOS không tạm dừng app khi chạy nền.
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
            AppLog.shared.add("Chạy nền: \(error.localizedDescription)")
        }
    }

    /// WAV 1 giây, 8 kHz, 16 bit, mono, toàn số 0.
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

/// Vị trí đang giả lập, để đặt lại nếu app bị iOS tắt đột ngột.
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
        send(id: "lost", title: "Mất kết nối giả lập",
             body: "iPhone có thể đang báo vị trí thật. Mở ViTri để nối lại.")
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
