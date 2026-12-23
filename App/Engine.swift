import Combine
import CoreLocation
import Foundation
import Network

/// Giữ kết nối và gửi vị trí. Tự thử lại liên tục, thử ngay khi mạng vừa đổi.
final class Engine: ObservableObject {
    static let shared = Engine()

    enum Phase: Equatable { case off, connecting, connected }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var detail = "Chưa kết nối"
    @Published private(set) var simulating = false
    /// iOS từ chối kết nối, thường do đang dùng mạng di động.
    @Published private(set) var blocked = false
    /// Nơi đang được giả lập.
    @Published private(set) var active: Place?

    private let log = AppLog.shared
    private let condition = NSCondition()
    // Các biến dưới đây chỉ đọc/ghi khi giữ `condition`.
    private var wanted = false
    private var looping = false
    private var wake = false
    private var target: CLLocationCoordinate2D?

    // Chỉ luồng kết nối dùng.
    private var session: OpaquePointer?
    private var applied = false
    private var lastVPN = Date.distantPast
    private var lostAt: Date?
    private var warned = false

    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            var parts: [String] = []
            if path.usesInterfaceType(.wifi) { parts.append("Wi-Fi") }
            if path.usesInterfaceType(.cellular) { parts.append("di động") }
            if path.usesInterfaceType(.other) { parts.append("VPN/khác") }
            let names = path.availableInterfaces.map { $0.name }.joined(separator: ",")
            self?.log.add("Mạng: \(parts.isEmpty ? "không có" : parts.joined(separator: "+")) [\(names)]")
            self?.poke()
        }
        monitor.start(queue: DispatchQueue(label: "vitri.path"))
    }

    // MARK: Gọi từ giao diện

    func connect() {
        condition.lock()
        wanted = true
        wake = true
        let begin = !looping
        if begin { looping = true }
        condition.signal()
        condition.unlock()
        guard begin else { return }
        phase = .connecting
        detail = "Đang kết nối"
        KeepAlive.shared.begin()
        PortFinder.shared.restart()
        let thread = Thread { [self] in loop() }
        thread.name = "vitri.engine"
        thread.start()
    }

    func disconnect() {
        condition.lock()
        wanted = false
        target = nil
        condition.signal()
        condition.unlock()
        simulating = false
        active = nil
        SavedSession.clear()
    }

    func simulate(_ place: Place) {
        condition.lock()
        target = place.coordinate
        condition.unlock()
        active = place
        simulating = true
        SavedSession.save(place)
        Notifier.askPermission()
        connect()
        poke()
    }

    /// Dời vị trí đang giả lập, dùng khi di chuyển.
    func move(to coordinate: CLLocationCoordinate2D) {
        guard simulating else { return }
        condition.lock()
        target = coordinate
        condition.unlock()
        poke()
    }

    /// Cập nhật tên sau khi tra được địa chỉ, hoặc nơi dừng sau khi di chuyển.
    func relabel(_ place: Place) {
        guard simulating else { return }
        active = place
        SavedSession.save(place)
    }

    func stopSimulating() {
        condition.lock()
        target = nil
        condition.unlock()
        simulating = false
        active = nil
        SavedSession.clear()
        poke()
    }

    private func poke() {
        condition.lock()
        wake = true
        condition.signal()
        condition.unlock()
    }

    // MARK: Luồng kết nối

    private func loop() {
        while true {
            condition.lock()
            let go = wanted
            let goal = target
            condition.unlock()
            if !go { break }

            if goal == nil {
                lostAt = nil
                warned = false
            }
            if session == nil && !open() {
                if goal != nil, !warned, let since = lostAt, Date().timeIntervalSince(since) > 8 {
                    warned = true
                    Notifier.lost()
                }
                pause(0.6)
                continue
            }
            if let goal = goal {
                let result = withError { vt_set_location(session, goal.latitude, goal.longitude, 8000, $0, $1) }
                if result.0 != VT_OK {
                    drop("Mất kết nối khi gửi vị trí: \(result.1)")
                    continue
                }
                if !applied { log.add("Đã gửi vị trí giả lập") }
                lostAt = nil
                if warned {
                    warned = false
                    Notifier.clearLost()
                }
                applied = true
            } else if applied {
                let result = withError { vt_clear_location(session, 8000, $0, $1) }
                applied = false
                if result.0 != VT_OK {
                    drop("Lỗi khi trả lại GPS thật: \(result.1)")
                    continue
                }
                log.add("Đã trả lại GPS thật")
            }
            // Gửi lại định kỳ để giữ vị trí và phát hiện mất kết nối.
            pause(3)
        }
        if session != nil {
            if applied { _ = withError { vt_clear_location(session, 5000, $0, $1) } }
            applied = false
            vt_session_release(session)
            session = nil
        }
        log.add("Đã ngắt")
        DispatchQueue.main.async {
            KeepAlive.shared.end()
            LocalVPN.shared.stop()
            self.phase = .off
            self.blocked = false
            self.detail = "Chưa kết nối"
            // Chỉ cho phép vòng lặp mới sau khi vòng cũ đã dọn xong phiên.
            self.condition.lock()
            self.looping = false
            let again = self.wanted
            self.condition.unlock()
            if again { self.connect() }
        }
    }

    private func pause(_ seconds: TimeInterval) {
        condition.lock()
        let until = Date().addingTimeInterval(seconds)
        while wanted && !wake {
            if !condition.wait(until: until) { break }
        }
        wake = false
        condition.unlock()
    }

    private var stillWanted: Bool {
        condition.lock()
        defer { condition.unlock() }
        return wanted
    }

    private func show(_ phase: Phase, _ detail: String, blocked: Bool = false) {
        log.add(detail)
        DispatchQueue.main.async {
            // Chỉ cập nhật khi đổi, để bản đồ không vẽ lại mỗi giây.
            if self.phase != phase { self.phase = phase }
            if self.detail != detail { self.detail = detail }
            if self.blocked != blocked { self.blocked = blocked }
        }
    }

    private func drop(_ reason: String) {
        if session != nil { vt_session_release(session) }
        session = nil
        if applied, lostAt == nil { lostAt = Date() }
        applied = false
        show(.connecting, reason)
    }

    private func open() -> Bool {
        guard Files.hasPairing else {
            show(.connecting, "Chưa ghép đôi")
            return false
        }
        if UserDefaults.standard.object(forKey: "ownVPN") as? Bool ?? true,
           vt_is_local_ip(LocalVPN.deviceIP) == 0,
           Date().timeIntervalSince(lastVPN) > 6 {
            lastVPN = Date()
            DispatchQueue.main.async { LocalVPN.shared.start() }
        }

        var reachable: UInt16?
        var reason = ""
        for candidate in PortFinder.shared.candidates {
            let result = withError { vt_probe(LocalVPN.targetIP, candidate, 1200, $0, $1) }
            if result.0 == VT_OK {
                reachable = candidate
                break
            }
            reason += " \(candidate): \(result.1)."
        }
        guard let port = reachable else {
            show(.connecting, "Chưa tới được dịch vụ ghép đôi." + reason, blocked: reason.contains("errno \(ECONNREFUSED)"))
            return false
        }
        log.add("Tới được cổng \(port), đang mở tunnel")

        guard openTunnel(port) else { return false }
        if openLocation() { return ready() }
        guard session != nil else { return false }
        guard mountDDI() else { return false }

        // Danh sách dịch vụ chỉ được đọc lúc mở tunnel nên phải mở lại sau khi mount.
        guard openTunnel(port), openLocation() else {
            if session != nil { drop("Đã mount DDI nhưng chưa mở được kênh vị trí") }
            return false
        }
        return ready()
    }

    private func ready() -> Bool {
        show(.connected, "Đã kết nối")
        return true
    }

    private func openTunnel(_ port: UInt16) -> Bool {
        if session != nil { vt_session_release(session) }
        session = vt_session_create()
        let result = withError {
            vt_open_tunnel(session, Files.pairing.path, "ViTri", LocalVPN.targetIP, port, 20000, $0, $1)
        }
        if result.0 != VT_OK {
            drop("Tunnel lỗi: \(result.1)")
            return false
        }
        log.add("Tunnel đã mở")
        return true
    }

    private func openLocation() -> Bool {
        let result = withError { vt_open_location(session, 15000, $0, $1) }
        if result.0 == VT_OK { return true }
        log.add("Kênh vị trí chưa mở được: \(result.1)")
        if result.0 == VT_TIMEOUT { drop("Kênh vị trí không phản hồi") }
        return false
    }

    private func mountDDI() -> Bool {
        guard DDI.supported else {
            drop("Bản này chỉ tự mount DDI trên iOS 26.4 trở lên")
            return false
        }
        var installed: Int32 = 0
        let check = withError { vt_ddi_installed(session, &installed, 15000, $0, $1) }
        if check.0 != VT_OK { log.add("Không kiểm tra được DDI: \(check.1)") }
        if check.0 == VT_TIMEOUT {
            drop("Kiểm tra DDI không phản hồi")
            return false
        }
        if installed != 0 {
            drop("DDI đã có nhưng kênh vị trí không mở. Hãy khởi động lại iPhone rồi thử lại")
            return false
        }
        if !DDI.ready {
            show(.connecting, "Đang tải DDI (khoảng 20 MB)")
            if let error = DDI.download() {
                drop(error)
                pause(3)
                return false
            }
        }
        // Mount cần Internet để Apple ký, nên chờ nếu mạng đang tắt tạm.
        for attempt in 1...8 {
            guard stillWanted else { return false }
            show(.connecting, "Đang mount DDI, cần Internet (lần \(attempt))")
            let result = withError { vt_ddi_install(session, Files.ddi.path, 120000, $0, $1) }
            if result.0 == VT_OK {
                log.add("Đã mount DDI")
                return true
            }
            log.add("Mount DDI lỗi: \(result.1)")
            if result.0 == VT_TIMEOUT { break }
            pause(4)
        }
        drop("Mount DDI không thành công")
        return false
    }
}
