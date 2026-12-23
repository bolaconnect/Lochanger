import Foundation
import NetworkExtension

/// Swaps the source and destination of IPv4 packets and hands them back to the iPhone.
/// This lets the app reach services on the same device through 10.7.0.1.
class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue = DispatchQueue(label: "lochanger.watchdog")
    private var lastBeat = Date()
    private var watchdog: DispatchSourceTimer?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.7.1.1")
        let ipv4 = NEIPv4Settings(addresses: ["10.7.1.1"], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: "10.7.0.1", subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500
        setTunnelNetworkSettings(settings) { error in
            if error == nil {
                self.pump()
                self.watch()
            }
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        queue.async { self.lastBeat = Date() }
        completionHandler?(nil)
    }

    /// If the app dies without notice, stop the VPN after 3 minutes of silence.
    private func watch() {
        queue.async {
            self.lastBeat = Date()
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + 15, repeating: 15)
            timer.setEventHandler { [weak self] in
                guard let self = self, Date().timeIntervalSince(self.lastBeat) > 180 else { return }
                self.watchdog?.cancel()
                self.cancelTunnelWithError(nil)
            }
            timer.resume()
            self.watchdog = timer
        }
    }

    private func pump() {
        packetFlow.readPackets { packets, protocols in
            self.packetFlow.writePackets(packets.map(PacketTunnelProvider.swapped), withProtocols: protocols)
            self.pump()
        }
    }

    /// Checksums stay valid because addition does not depend on order.
    static func swapped(_ packet: Data) -> Data {
        var bytes = [UInt8](packet)
        guard bytes.count >= 20, bytes[0] >> 4 == 4 else { return packet }
        for i in 12..<16 { bytes.swapAt(i, i + 4) }
        return Data(bytes)
    }
}
