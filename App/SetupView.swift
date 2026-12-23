import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var pairer: Pairer
    @AppStorage("ownVPN") private var ownVPN = true
    @State private var importing = false
    @State private var importError: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    step(done: pairer.paired, busy: pairer.running, title: "Ghép đôi",
                         detail: pairer.paired ? "iPhone đã tin cậy ViTri" : "Chỉ cần làm một lần")
                    if pairer.running {
                        guide
                        Button("Hủy ghép đôi", role: .destructive) { pairer.cancel() }
                    } else {
                        Button(pairer.paired ? "Ghép đôi lại" : "Ghép đôi trên máy này") {
                            engine.disconnect()
                            pairer.start()
                        }
                        Button("Nhập pairing file có sẵn") { importing = true }
                    }
                    if let importError = importError { Text(importError).font(.footnote).foregroundStyle(.red) }
                }
                Section {
                    step(done: engine.phase == .connected, busy: engine.phase == .connecting, title: "Kết nối",
                         detail: engine.detail)
                    if engine.phase == .off {
                        Button("Kết nối") { engine.connect() }.disabled(!pairer.paired)
                    } else {
                        Button("Ngắt kết nối", role: .destructive) { engine.disconnect() }
                    }
                } footer: {
                    if engine.blocked { Text("Bật chế độ máy bay vài giây rồi tắt. ViTri tự nối lại.") }
                }
                Section {
                    Toggle("Dùng VPN có sẵn trong ViTri", isOn: $ownVPN)
                    NavigationLink("Nhật ký kết nối") { LogView() }
                } footer: {
                    Text("Tắt VPN này nếu bạn muốn dùng LocalDevVPN.")
                }
            }
            .navigationTitle("Kết nối")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                do {
                    try Files.importPairing(from: result.get())
                    importError = nil
                    pairer.refresh()
                } catch {
                    importError = error.localizedDescription
                }
            }
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("1. Giữ Wi-Fi bật và mở app Cài đặt.")
            Text("2. Vào Quyền riêng tư & Bảo mật, rồi Chế độ nhà phát triển.")
            Text("3. Chọn ghép đôi với ViTri rồi quay lại đây.")
            if let pin = pairer.pin { Text("Nếu được hỏi mã: \(pin)").font(.headline.monospacedDigit()) }
        }
        .font(.subheadline)
    }

    private func step(done: Bool, busy: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            Group {
                if busy {
                    ProgressView()
                } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(done ? Theme.real : Color.secondary)
                }
            }
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct LogView: View {
    @ObservedObject private var log = AppLog.shared

    var body: some View {
        List {
            ForEach(Array(log.lines.enumerated().reversed()), id: \.offset) { line in
                Text(line.element).font(.footnote.monospacedDigit()).textSelection(.enabled)
            }
        }
        .overlay {
            if log.lines.isEmpty { Text("Chưa có gì. Bấm Kết nối để bắt đầu ghi.").foregroundStyle(.secondary) }
        }
        .navigationTitle("Nhật ký")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: log.text) { Label("Gửi nhật ký", systemImage: "square.and.arrow.up") }
                Button { log.clear() } label: { Label("Xóa nhật ký", systemImage: "trash") }
            }
        }
    }
}
