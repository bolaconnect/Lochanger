import SwiftUI
import UniformTypeIdentifiers

struct TimerSheet: View {
    @ObservedObject private var automation = Automation.shared
    @ObservedObject private var store = PlaceStore.shared
    @ObservedObject private var engine = Engine.shared
    @State private var time = Date()
    @State private var placeID: UUID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Tự về GPS thật") {
                    if let end = automation.stopAt {
                        Text("Sẽ dừng lúc \(end.formatted(date: .omitted, time: .shortened))")
                        Button("Bỏ hẹn", role: .destructive) { automation.stopAt = nil }
                    } else {
                        ForEach([15, 30, 60, 120], id: \.self) { minutes in
                            Button(minutes < 60 ? "Sau \(minutes) phút" : "Sau \(minutes / 60) giờ") {
                                automation.stopAt = Date().addingTimeInterval(Double(minutes) * 60)
                            }
                            .disabled(!engine.simulating)
                        }
                    }
                }
                Section {
                    ForEach(automation.schedules) { item in
                        Toggle(isOn: Binding(get: { item.enabled }, set: { _ in automation.toggle(item) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.timeText).font(.title3.weight(.semibold).monospacedDigit())
                                Text(item.place?.name ?? "Về GPS thật").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { automation.remove(at: $0) }
                    DatePicker("Lúc", selection: $time, displayedComponents: .hourAndMinute)
                    Picker("Chuyển tới", selection: $placeID) {
                        Text("GPS thật").tag(UUID?.none)
                        ForEach(store.favorites) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    Button("Thêm lịch") {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                        automation.add(minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                                       place: store.favorites.first { $0.id == placeID })
                    }
                } header: {
                    Text("Lịch hằng ngày")
                } footer: {
                    Text("Lịch chỉ chạy khi ViTri đang kết nối. Nếu app đã bị tắt, lịch sẽ bỏ qua.")
                }
            }
            .navigationTitle("Hẹn giờ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        }
    }
}

struct DataSheet: View {
    @ObservedObject var plan: RoutePlan
    /// Tuyến đang đi hoặc đang xem, nếu có.
    let path: Path?
    @ObservedObject private var store = PlaceStore.shared
    @State private var importing = false
    @State private var wantsRoute = true
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Tuyến đường") {
                    Button("Mở file GPX") {
                        wantsRoute = true
                        importing = true
                    }
                    if let path = path, path.points.count > 1, let file = write(GPX.write(path), "ViTri.gpx") {
                        ShareLink("Xuất tuyến hiện tại", item: file)
                    }
                }
                Section("Yêu thích") {
                    if !store.favorites.isEmpty, let data = store.backup(), let file = write(data, "ViTri-yeu-thich.json") {
                        ShareLink("Sao lưu \(store.favorites.count) địa điểm", item: file)
                    }
                    Button("Khôi phục từ file sao lưu") {
                        wantsRoute = false
                        importing = true
                    }
                }
                if let message = message { Text(message).font(.subheadline) }
            }
            .navigationTitle("Dữ liệu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { read($0) }
        }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if wantsRoute {
                let points = GPX.read(data)
                guard points.count > 1 else {
                    message = "File này không có tuyến đường nào. Chọn file GPX khác."
                    return
                }
                plan.use(points: points, name: url.deletingPathExtension().lastPathComponent)
                dismiss()
            } else {
                message = "Đã thêm \(try store.restore(data)) địa điểm."
            }
        } catch {
            message = wantsRoute ? "Không mở được file này." : "File này không phải bản sao lưu của ViTri."
        }
    }

    private func write(_ data: Data, _ name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        return (try? data.write(to: url, options: .atomic)) == nil ? nil : url
    }
}
