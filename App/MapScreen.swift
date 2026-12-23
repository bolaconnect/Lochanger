import CoreLocation
import MapKit
import SwiftUI

enum MapLook: String, CaseIterable, Identifiable {
    case standard, hybrid, satellite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Bản đồ"
        case .hybrid: return "Vệ tinh có tên đường"
        case .satellite: return "Vệ tinh"
        }
    }

    var style: MapStyle {
        switch self {
        case .standard: return .standard(elevation: .realistic)
        case .hybrid: return .hybrid(elevation: .realistic)
        case .satellite: return .imagery(elevation: .realistic)
        }
    }
}

struct MapScreen: View {
    @StateObject private var engine = Engine()
    @StateObject private var pairer = Pairer()
    @StateObject private var verifier = Verifier()
    @StateObject private var store = PlaceStore()
    @AppStorage("mapLook") private var look = MapLook.standard
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var selected: Place?
    @State private var active: Place?
    @State private var showSetup = false
    @State private var showSearch = false

    var body: some View {
        map
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .overlay(alignment: .top) { top }
            .sheet(isPresented: $showSetup) { SetupView(engine: engine, pairer: pairer) }
            .sheet(isPresented: $showSearch) {
                SearchSheet(store: store) { place in
                    showSearch = false
                    select(place, move: true)
                }
            }
            .sensoryFeedback(.success, trigger: engine.phase == .connected) { _, now in now }
            .sensoryFeedback(.impact, trigger: verifier.isFake)
            .onChange(of: pairer.version) { _, _ in
                if pairer.paired { engine.connect() }
            }
            .onAppear {
                verifier.start()
                if pairer.paired { engine.connect() } else { showSetup = true }
            }
    }

    // MARK: Bản đồ

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if verifier.isFake {
                    if let real = verifier.real {
                        if let fake = verifier.reported {
                            MapPolyline(coordinates: [real, fake], contourStyle: .geodesic)
                                .stroke(Theme.fake, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 7]))
                        }
                        Annotation("Vị trí thật", coordinate: real) { RealMarker() }
                    }
                    if let fake = verifier.reported {
                        Annotation(active?.name ?? "Vị trí giả lập", coordinate: fake) { FakeMarker(live: true) }
                    }
                } else {
                    UserAnnotation()
                }
                if let place = selected, !isActive(place) {
                    Annotation(place.name, coordinate: place.coordinate) { FakeMarker(live: false) }
                }
            }
            .mapStyle(look.style)
            .mapControls {}
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                select(Place(name: "Điểm đã chọn", detail: "", latitude: coordinate.latitude,
                             longitude: coordinate.longitude), move: false)
            }
        }
    }

    // MARK: Phía trên

    private var top: some View {
        HStack(alignment: .top) {
            Button { showSetup = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: statusIcon).foregroundStyle(statusColor).frame(width: 20)
                    Text(statusText).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 46)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glass(Capsule(), interactive: true)
            .accessibilityHint("Mở phần kết nối")
            Spacer()
            VStack(spacing: 0) {
                Menu {
                    Picker("Kiểu bản đồ", selection: $look) {
                        ForEach(MapLook.allCases) { Text($0.title).tag($0) }
                    }
                } label: { toolIcon("square.3.layers.3d") }
                .accessibilityLabel("Kiểu bản đồ")
                Button { goToReported() } label: { toolIcon("location.fill") }
                    .accessibilityLabel("Tới vị trí iOS đang báo")
                if verifier.isFake, verifier.real != nil {
                    Button { showBoth() } label: { toolIcon("arrow.up.left.and.arrow.down.right") }
                        .accessibilityLabel("Xem cả vị trí thật và giả")
                }
            }
            .buttonStyle(.plain)
            .glass(Capsule(), interactive: true)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.primary)
            .frame(width: 46, height: 46)
            .contentShape(Rectangle())
    }

    private var statusText: String {
        if verifier.isFake { return engine.phase == .connected ? "Đang giả lập" : "Giả lập, đang nối lại" }
        switch engine.phase {
        case .off: return pairer.paired ? "Chưa kết nối" : "Chưa ghép đôi"
        case .connecting: return "Đang kết nối"
        case .connected: return "Sẵn sàng"
        }
    }

    private var statusIcon: String {
        if verifier.isFake { return "location.north.circle.fill" }
        switch engine.phase {
        case .off: return "bolt.slash.fill"
        case .connecting: return "arrow.triangle.2.circlepath"
        case .connected: return "checkmark.circle.fill"
        }
    }

    private var statusColor: Color {
        if engine.phase == .connecting { return Theme.wait }
        if verifier.isFake { return Theme.fake }
        return engine.phase == .connected ? Theme.real : .secondary
    }

    // MARK: Phía dưới

    private var bottom: some View {
        VStack(spacing: 10) {
            if engine.blocked { cellularHint }
            VStack(alignment: .leading, spacing: 14) {
                if let place = selected ?? (engine.simulating ? active : nil) {
                    card(place)
                } else {
                    browse
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .animation(.snappy(duration: 0.28), value: selected)
        .animation(.snappy(duration: 0.28), value: engine.blocked)
    }

    private var cellularHint: some View {
        HStack(spacing: 12) {
            Image(systemName: "airplane").font(.title3).foregroundStyle(Theme.wait)
            VStack(alignment: .leading, spacing: 2) {
                Text("iOS đang chặn kết nối").font(.subheadline.weight(.semibold))
                Text("Bật chế độ máy bay vài giây rồi tắt. ViTri tự nối lại.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var browse: some View {
        Button { showSearch = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                Text("Tìm địa điểm hoặc dán tọa độ")
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        if quick.isEmpty {
            Text("Hoặc chạm vào bản đồ để chọn điểm.").font(.footnote).foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quick) { place in
                        Button { select(place, move: true) } label: {
                            Label(place.name, systemImage: store.isFavorite(place) ? "star.fill" : "clock")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 40)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    /// Yêu thích trước, rồi tới các nơi vừa dùng.
    private var quick: [Place] {
        store.favorites + store.recents.filter { !store.isFavorite($0) }.prefix(5)
    }

    @ViewBuilder private func card(_ place: Place) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name).font(.title3.weight(.bold)).fontWidth(.expanded).lineLimit(2)
                if !place.detail.isEmpty {
                    Text(place.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(place.coordinateText).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let real = verifier.real {
                    Text("Cách vị trí thật \(Geo.distanceText(real, place.coordinate))")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.fake)
                }
            }
            Spacer(minLength: 0)
            Button { store.toggleFavorite(place) } label: {
                Image(systemName: store.isFavorite(place) ? "star.fill" : "star")
                    .font(.title3).foregroundStyle(Theme.fake).frame(width: 44, height: 44)
            }
            .accessibilityLabel(store.isFavorite(place) ? "Bỏ yêu thích" : "Lưu vào yêu thích")
            Button {
                if isActive(place) { showSearch = true } else { selected = nil }
            } label: {
                Image(systemName: isActive(place) ? "magnifyingglass" : "xmark")
                    .font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
            }
            .accessibilityLabel(isActive(place) ? "Tìm nơi khác" : "Bỏ chọn")
        }
        .buttonStyle(.plain)
        if isActive(place) {
            Button("Về GPS thật") {
                engine.stopSimulating()
                active = nil
                selected = nil
            }
            .buttonStyle(QuietButton())
        } else {
            Button(engine.phase == .connected ? "Đặt vị trí ở đây" : "Đặt khi kết nối xong") {
                active = place
                selected = nil
                store.used(place)
                engine.simulate(place.coordinate)
            }
            .buttonStyle(PrimaryButton())
            .disabled(!pairer.paired)
        }
    }

    // MARK: Hành động

    private func isActive(_ place: Place) -> Bool { engine.simulating && place.isSame(as: active) }

    private func select(_ place: Place, move: Bool) {
        selected = place
        if move { withAnimation { camera = around(place.coordinate) } }
        guard place.detail.isEmpty else { return }
        Geo.describe(place.coordinate) { name, detail in
            if selected?.id == place.id {
                selected?.name = name
                selected?.detail = detail
            } else if active?.id == place.id {
                active?.name = name
                active?.detail = detail
            }
        }
    }

    private func around(_ center: CLLocationCoordinate2D) -> MapCameraPosition {
        .region(MKCoordinateRegion(center: center, latitudinalMeters: 1500, longitudinalMeters: 1500))
    }

    private func goToReported() {
        withAnimation {
            if let point = verifier.reported { camera = around(point) } else { camera = .userLocation(fallback: .automatic) }
        }
    }

    private func showBoth() { withAnimation { camera = .automatic } }
}
