import Combine
import CoreLocation
import Foundation
import Network

/// Keeps the connection and sends locations. Retries constantly, and at once when the network changes.
final class Engine: ObservableObject {
    static let shared = Engine()

    enum Phase: Equatable { case off, connecting, connected }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var detail = L("Not connected")
    @Published private(set) var simulating = false
    /// iOS refuses the connection, usually because cellular data is in use.
    @Published private(set) var blocked = false
    /// The place being simulated.
    @Published private(set) var active: Place?

    private let log = AppLog.shared
    private let condition = NSCondition()
    // Read and write the following only while holding `condition`.
    private var wanted = false
    private var looping = false
    private var wake = false
    private var target: CLLocationCoordinate2D?

    // Used only by the connection thread.
    private var session: OpaquePointer?
    private var applied = false
    private var idle = 0
    private var lastVPN = Date.distantPast
    private var lostAt: Date?
    private var warned = false

    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            var parts: [String] = []
            if path.usesInterfaceType(.wifi) { parts.append("Wi-Fi") }
            if path.usesInterfaceType(.cellular) { parts.append(L("cellular")) }
            if path.usesInterfaceType(.other) { parts.append(L("VPN/other")) }
            let names = path.availableInterfaces.map { $0.name }.joined(separator: ",")
            let kinds = parts.isEmpty ? L("none") : parts.joined(separator: "+")
            self?.log.add(L("Network: \(kinds) [\(names)]"))
            self?.poke()
        }
        monitor.start(queue: DispatchQueue(label: "lochanger.path"))
    }

    // MARK: Called from the UI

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
        detail = L("Connecting")
        KeepAlive.shared.begin()
        PortFinder.shared.restart()
        let thread = Thread { [self] in loop() }
        thread.name = "lochanger.engine"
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

    /// Moves the simulated location while travelling.
    func move(to coordinate: CLLocationCoordinate2D) {
        guard simulating else { return }
        condition.lock()
        target = coordinate
        condition.unlock()
        poke()
    }

    /// Updates the name once the address is known, or the place where movement stopped.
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

    /// Redraws the status text after a language change. The connecting text updates by itself.
    func refreshDetail() {
        if phase == .connected { detail = L("Connected") }
        if phase == .off { detail = L("Not connected") }
    }

    private func poke() {
        condition.lock()
        wake = true
        condition.signal()
        condition.unlock()
    }

    // MARK: Connection thread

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
                    drop(L("Lost connection while sending location: \(result.1)"))
                    continue
                }
                if !applied { log.add(L("Simulated location sent")) }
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
                    drop(L("Could not restore real GPS: \(result.1)"))
                    continue
                }
                log.add(L("Real GPS restored"))
            }
            // Nothing to send while idle, so check now and then that the link is still alive.
            idle = goal == nil ? idle + 1 : 0
            if idle >= 5 {
                idle = 0
                let result = withError { vt_clear_location(session, 8000, $0, $1) }
                if result.0 != VT_OK {
                    drop(L("Connection lost: \(result.1)"))
                    continue
                }
            }
            // Resend regularly to hold the location and notice a lost connection.
            pause(3)
        }
        if session != nil {
            if applied { _ = withError { vt_clear_location(session, 5000, $0, $1) } }
            applied = false
            vt_session_release(session)
            session = nil
        }
        log.add(L("Disconnected"))
        DispatchQueue.main.async {
            KeepAlive.shared.end()
            LocalVPN.shared.stop()
            self.phase = .off
            self.blocked = false
            self.detail = L("Not connected")
            // Allow a new loop only after the old one has cleaned up its session.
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
            // Publish only on change so the map is not redrawn every second.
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
            show(.connecting, L("Not paired"))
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
            show(.connecting, L("Could not reach the pairing service.") + reason, blocked: reason.contains("errno \(ECONNREFUSED)"))
            return false
        }
        log.add(L("Reached port \(String(port)), opening tunnel"))

        guard openTunnel(port) else { return false }
        if openLocation() { return ready() }
        guard session != nil else { return false }
        guard mountDDI() else { return false }

        // The service list is read when the tunnel opens, so reopen it after mounting.
        guard openTunnel(port), openLocation() else {
            if session != nil { drop(L("Disk image mounted, but the location channel did not open")) }
            return false
        }
        return ready()
    }

    private func ready() -> Bool {
        show(.connected, L("Connected"))
        return true
    }

    private func openTunnel(_ port: UInt16) -> Bool {
        if session != nil { vt_session_release(session) }
        session = vt_session_create()
        let result = withError {
            vt_open_tunnel(session, Files.pairing.path, "Lochanger", LocalVPN.targetIP, port, 20000, $0, $1)
        }
        if result.0 != VT_OK {
            drop(L("Tunnel failed: \(result.1)"))
            return false
        }
        log.add(L("Tunnel open"))
        return true
    }

    private func openLocation() -> Bool {
        let result = withError { vt_open_location(session, 15000, $0, $1) }
        if result.0 == VT_OK { return true }
        log.add(L("Location channel did not open: \(result.1)"))
        if result.0 == VT_TIMEOUT { drop(L("Location channel is not responding")) }
        return false
    }

    private func mountDDI() -> Bool {
        guard DDI.supported else {
            drop(L("Mounting the disk image automatically needs iOS 26.4 or later"))
            return false
        }
        var installed: Int32 = 0
        let check = withError { vt_ddi_installed(session, &installed, 15000, $0, $1) }
        if check.0 != VT_OK { log.add(L("Could not check the disk image: \(check.1)")) }
        if check.0 == VT_TIMEOUT {
            drop(L("Disk image check is not responding"))
            return false
        }
        if installed != 0 {
            drop(L("The disk image is mounted but the location channel will not open. Restart your iPhone and try again"))
            return false
        }
        if !DDI.ready {
            show(.connecting, L("Downloading the disk image (about 20 MB)"))
            if let error = DDI.download() {
                drop(error)
                pause(3)
                return false
            }
        }
        // Mounting needs Internet for Apple's signature, so wait if the network is briefly off.
        for attempt in 1...8 {
            guard stillWanted else { return false }
            show(.connecting, L("Mounting the disk image, Internet required (attempt \(attempt))"))
            let result = withError { vt_ddi_install(session, Files.ddi.path, 120000, $0, $1) }
            if result.0 == VT_OK {
                log.add(L("Disk image mounted"))
                return true
            }
            log.add(L("Disk image did not mount: \(result.1)"))
            if result.0 == VT_TIMEOUT { break }
            pause(4)
        }
        drop(L("Could not mount the disk image"))
        return false
    }
}
