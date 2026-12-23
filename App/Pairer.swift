import Combine
import Foundation

/// Lets the iPhone pair with this app (iOS 27 or later). Use from the main thread.
final class Pairer: ObservableObject {
    static let shared = Pairer()
    static let computerTool = URL(string: "https://iloader.app")!

    /// Older versions can only use a pairing file made on a computer.
    static var onDevice: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    @Published private(set) var running = false
    @Published private(set) var paired = Files.hasPairing
    @Published private(set) var pin: String?
    /// Increases whenever there is a new pairing file.
    @Published private(set) var version = 0

    private var handle: OpaquePointer?
    private var service: NetService?

    private final class PinBox {
        let show: (String) -> Void
        init(_ show: @escaping (String) -> Void) { self.show = show }
    }

    func refresh() {
        paired = Files.hasPairing
        version += 1
    }

    func start() {
        guard !running else { return }
        var serviceID = [CChar](repeating: 0, count: 256)
        let capacity = serviceID.count
        var port: UInt16 = 0
        var created: OpaquePointer?
        let result = withError { err, len -> Int32 in
            created = vt_pair_prepare("Lochanger", &serviceID, capacity, &port, err, len)
            return created == nil ? VT_ERR : VT_OK
        }
        guard result.0 == VT_OK, let handle = created else {
            AppLog.shared.add(L("Pairing: \(result.1)"))
            return
        }
        self.handle = handle
        running = true
        pin = nil
        KeepAlive.shared.begin()

        let net = NetService(domain: "local.", type: "_remotepairing-pairable-host._tcp.",
                             name: String(cString: serviceID), port: Int32(port))
        net.setTXTRecord(NetService.data(fromTXTRecord: Pairer.txt(handle)))
        net.publish()
        service = net
        AppLog.shared.add(L("Pairing: waiting. Open Settings > Privacy & Security > Developer Mode > Lochanger"))

        let box = Unmanaged.passRetained(PinBox { code in
            DispatchQueue.main.async { self.pin = code }
        })
        let path = Files.pairing.path
        Thread.detachNewThread {
            let outcome = withError { err, len in
                vt_pair_run(handle, path, { code, context in
                    guard let code = code, let context = context else { return }
                    Unmanaged<PinBox>.fromOpaque(context).takeUnretainedValue().show(String(cString: code))
                }, box.toOpaque(), err, len)
            }
            box.release()
            DispatchQueue.main.async {
                self.service?.stop()
                self.service = nil
                self.handle = nil
                vt_pair_free(handle)
                self.running = false
                self.pin = nil
                if outcome.0 == VT_OK { self.refresh() }
                KeepAlive.shared.end()
                AppLog.shared.add(outcome.0 == VT_OK ? L("Paired") : L("Pairing failed: \(outcome.1)"))
            }
        }
    }

    func cancel() {
        if let handle = handle { vt_pair_cancel(handle) }
    }

    private static func txt(_ handle: OpaquePointer) -> [String: Data] {
        var length = 0
        guard let bytes = vt_pair_txt(handle, &length) else { return [:] }
        let data = Data(bytes: bytes, count: length)
        let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return (plist as? [String: String] ?? [:]).mapValues { Data($0.utf8) }
    }
}
