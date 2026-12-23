import NetworkExtension

/// Đổi chỗ địa chỉ nguồn và đích của gói IPv4 rồi trả lại cho iPhone.
/// Nhờ vậy app nói chuyện được với dịch vụ trên chính máy qua 10.7.0.1.
class PacketTunnelProvider: NEPacketTunnelProvider {
    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.7.1.1")
        let ipv4 = NEIPv4Settings(addresses: ["10.7.1.1"], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: "10.7.0.1", subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500
        setTunnelNetworkSettings(settings) { error in
            if error == nil { self.pump() }
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    private func pump() {
        packetFlow.readPackets { packets, protocols in
            self.packetFlow.writePackets(packets.map(PacketTunnelProvider.swapped), withProtocols: protocols)
            self.pump()
        }
    }

    /// Checksum không đổi vì phép cộng không phụ thuộc thứ tự.
    static func swapped(_ packet: Data) -> Data {
        var bytes = [UInt8](packet)
        guard bytes.count >= 20, bytes[0] >> 4 == 4 else { return packet }
        for i in 12..<16 { bytes.swapAt(i, i + 4) }
        return Data(bytes)
    }
}
