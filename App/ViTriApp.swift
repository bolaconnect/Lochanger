import CoreLocation
import MapKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct ViTriApp: App {
    init() { vt_init() }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// Đọc vị trí mà iOS đang báo cho các app, để biết giả lập có ăn không.
final class Verifier: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var text = "Chưa có vị trí"
    private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let fake = last.sourceInformation?.isSimulatedBySoftware ?? false
        text = String(format: "%@: %.5f, %.5f", fake ? "GIẢ LẬP" : "GPS thật",
                      last.coordinate.latitude, last.coordinate.longitude)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        text = "iOS chưa trả về vị trí"
    }
}

struct ContentView: View {
    @StateObject private var engine = Engine()
    @StateObject private var pairer = Pairer()
    @StateObject private var verifier = Verifier()
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var pin: CLLocationCoordinate2D?
    @State private var typed = ""
    @State private var showSetup = false
    @FocusState private var typing: Bool

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                UserAnnotation()
                if let pin = pin { Marker("Điểm chọn", coordinate: pin) }
            }
            .onTapGesture { point in
                typing = false
                if let coordinate = proxy.convert(point, from: .local) { choose(coordinate) }
            }
        }
        .safeAreaInset(edge: .bottom) { panel }
        .sheet(isPresented: $showSetup) { SetupView(engine: engine, pairer: pairer) }
        .onChange(of: pairer.version) { _, _ in
            if pairer.paired { engine.connect() }
        }
        .onAppear {
            verifier.start()
            if pairer.paired { engine.connect() } else { showSetup = true }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(engine.detail).font(.footnote).lineLimit(3)
                Spacer()
                Button { showSetup = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Cài đặt và nhật ký")
            }
            Text(verifier.text).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            HStack {
                TextField("Vĩ độ, kinh độ", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numbersAndPunctuation)
                    .submitLabel(.go)
                    .focused($typing)
                    .onSubmit(readTyped)
                Button("Tới", action: readTyped).buttonStyle(.bordered)
            }
            HStack {
                Button {
                    if let pin = pin { engine.simulate(pin) }
                } label: {
                    Text(engine.simulating ? "Chuyển tới đây" : "Bắt đầu").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pin == nil || !pairer.paired)
                if engine.simulating {
                    Button { engine.stopSimulating() } label: { Text("Dừng").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                        .tint(.red)
                }
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    private var color: Color {
        switch engine.phase {
        case .off: return .gray
        case .connecting: return .orange
        case .connected: return .green
        }
    }

    private func choose(_ coordinate: CLLocationCoordinate2D) {
        pin = coordinate
        typed = String(format: "%.6f, %.6f", locale: Locale(identifier: "en_US_POSIX"),
                       coordinate.latitude, coordinate.longitude)
    }

    private func readTyped() {
        let parts = typed.split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }
        guard parts.count == 2 else { return }
        let coordinate = CLLocationCoordinate2D(latitude: parts[0], longitude: parts[1])
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        typing = false
        choose(coordinate)
        camera = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))
    }
}

struct SetupView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var pairer: Pairer
    @ObservedObject private var log = AppLog.shared
    @AppStorage("ownVPN") private var ownVPN = true
    @State private var importing = false
    @State private var importError: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("1. Ghép đôi") {
                    Label(pairer.paired ? "Đã ghép đôi" : "Chưa ghép đôi",
                          systemImage: pairer.paired ? "checkmark.circle.fill" : "circle")
                    if pairer.running {
                        Text("Giữ Wi-Fi bật. Mở Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển, rồi chọn ghép đôi với ViTri.")
                            .font(.footnote)
                        if let pin = pairer.pin { Text("Nếu được hỏi mã: \(pin)").font(.headline.monospacedDigit()) }
                        Button("Hủy", role: .destructive) { pairer.cancel() }
                    } else {
                        Button(pairer.paired ? "Ghép đôi lại" : "Ghép đôi trên máy này") {
                            engine.disconnect()
                            pairer.start()
                        }
                        Button("Nhập pairing file có sẵn") { importing = true }
                    }
                    if let importError = importError { Text(importError).font(.footnote).foregroundStyle(.red) }
                }
                Section("2. Kết nối") {
                    Text(engine.detail).font(.footnote)
                    if engine.phase == .off {
                        Button("Kết nối") { engine.connect() }.disabled(!pairer.paired)
                    } else {
                        Button("Ngắt", role: .destructive) { engine.disconnect() }
                    }
                    Toggle("Dùng VPN có sẵn trong app", isOn: $ownVPN)
                    Text("Tắt mục này nếu bạn muốn dùng LocalDevVPN.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Nhật ký") {
                    ShareLink("Gửi nhật ký", item: log.text)
                    Button("Xóa nhật ký") { log.clear() }
                    ForEach(Array(log.lines.enumerated().reversed()), id: \.offset) { line in
                        Text(line.element).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Xong") { dismiss() } }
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
}
