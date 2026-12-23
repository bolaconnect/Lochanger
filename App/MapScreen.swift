import CoreLocation
import MapKit
import SwiftUI

enum Panel: String, Identifiable {
    case setup, search, routeStart, timer, data
    var id: String { rawValue }
}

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
    @ObservedObject private var engine = Engine.shared
    @ObservedObject private var pairer = Pairer.shared
    @ObservedObject private var verifier = Verifier.shared
    @ObservedObject private var store = PlaceStore.shared
    @ObservedObject private var mover = Mover.shared
    @ObservedObject private var automation = Automation.shared
    @StateObject private var plan = RoutePlan()
    @AppStorage("travel") private var travel = Travel.motorbike
    @AppStorage("mapLook") private var look = MapLook.standard
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var selected: Place?
    @State private var heading = 0.0
    @State private var panel: Panel?

    var body: some View {
        map
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .overlay(alignment: .top) { top }
            .sheet(item: $panel) { sheet($0) }
            .sensoryFeedback(.success, trigger: engine.phase == .connected) { _, now in now }
            .sensoryFeedback(.impact, trigger: verifier.isFake)
            .onChange(of: pairer.version) { _, _ in
                if pairer.paired { engine.connect() }
            }
            .onAppear {
                verifier.start()
                guard pairer.paired else {
                    panel = .setup
                    return
                }
                // App bị iOS tắt đột ngột khi đang giả lập thì đặt lại nơi cũ.
                if !engine.simulating, let place = SavedSession.place {
                    engine.simulate(place)
                } else {
                    engine.connect()
                }
            }
            .onChange(of: mover.ticks) { _, _ in follow() }
            .onChange(of: plan.path?.length) { _, length in
                if length != nil { withAnimation { camera = .automatic } }
            }
    }

    @ViewBuilder private func sheet(_ panel: Panel) -> some View {
        switch panel {
        case .setup: SetupView(engine: engine, pairer: pairer)
        case .search:
            SearchSheet(store: store) { place in
                self.panel = nil
                select(place, move: true)
            }
        case .routeStart:
            SearchSheet(store: store, title: "Chọn điểm đầu") { place in
                self.panel = nil
                if let to = plan.to { plan.open(from: place, to: to, travel: travel) }
            }
        case .timer: TimerSheet()
        case .data: DataSheet(plan: plan, path: mover.mode == .route ? mover.path : plan.path)
        }
    }

    /// Vị trí giả đang hiển thị. Khi di chuyển thì lấy điểm mới nhất vừa gửi đi.
    private var shown: CLLocationCoordinate2D? { mover.position ?? verifier.reported }

    // MARK: Bản đồ

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if let path = plan.path, mover.mode == .idle {
                    MapPolyline(coordinates: path.points).stroke(Theme.fake, lineWidth: 6)
                }
                if mover.mode == .route {
                    MapPolyline(coordinates: mover.path.points).stroke(Theme.fake.opacity(0.75), lineWidth: 6)
                }
                if verifier.isFake {
                    if let real = verifier.real {
                        if let fake = shown, mover.mode == .idle {
                            MapPolyline(coordinates: [real, fake], contourStyle: .geodesic)
                                .stroke(Theme.fake, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 7]))
                        }
                        Annotation("Vị trí thật", coordinate: real) { RealMarker() }
                    }
                    if let fake = shown {
                        Annotation(engine.active?.name ?? "Vị trí giả lập", coordinate: fake) { FakeMarker(live: true) }
                    }
                } else {
                    UserAnnotation()
                }
                if let place = plan.to ?? selected, !isActive(place) {
                    Annotation(place.name, coordinate: place.coordinate) { FakeMarker(live: false) }
                }
            }
            .mapStyle(look.style)
            .mapControls {}
            .onMapCameraChange { heading = $0.camera.heading }
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                guard mover.mode == .idle else { return }
                let place = Place(name: "Điểm đã chọn", detail: "", latitude: coordinate.latitude,
                                  longitude: coordinate.longitude)
                if plan.isOpen, !plan.imported, let from = plan.from {
                    plan.open(from: from, to: place, travel: travel)
                } else if !plan.isOpen {
                    select(place, move: false)
                }
            }
        }
    }

    // MARK: Phía trên

    private var top: some View {
        HStack(alignment: .top) {
            Button { panel = .setup } label: {
                HStack(spacing: 8) {
                    Image(systemName: statusIcon).foregroundStyle(statusColor).frame(width: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(statusText).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        if let end = automation.stopAt {
                            Text("Dừng lúc \(end.formatted(date: .omitted, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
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
                Button { toggleStick() } label: {
                    toolIcon(mover.mode == .stick ? "gamecontroller.fill" : "gamecontroller")
                }
                .disabled(!pairer.paired || plan.isOpen || shown == nil)
                .accessibilityLabel(mover.mode == .stick ? "Tắt cần điều khiển" : "Đi bằng cần điều khiển")
                Menu {
                    Button { panel = .timer } label: { Label("Hẹn giờ", systemImage: "timer") }
                    Button { panel = .data } label: { Label("GPX và sao lưu", systemImage: "folder") }
                    if verifier.isFake, verifier.real != nil {
                        Button { showBoth() } label: { Label("Xem cả vị trí thật và giả", systemImage: "map") }
                    }
                } label: { toolIcon("ellipsis") }
                .accessibilityLabel("Công cụ khác")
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
            if mover.mode == .stick {
                Joystick(heading: heading).frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 14) {
                if mover.mode != .idle {
                    MovePanel(mover: mover, title: engine.active?.name ?? "Đang di chuyển")
                } else if plan.isOpen {
                    RoutePanel(plan: plan, canStart: pairer.paired) { panel = .routeStart }
                } else if let place = selected ?? engine.active {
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
        Button { panel = .search } label: {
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
                            Label(place.name, systemImage: store.icon(place))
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
                if isActive(place) { panel = .search } else { selected = nil }
            } label: {
                Image(systemName: isActive(place) ? "magnifyingglass" : "xmark")
                    .font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
            }
            .accessibilityLabel(isActive(place) ? "Tìm nơi khác" : "Bỏ chọn")
        }
        .buttonStyle(.plain)
        if isActive(place) {
            Button("Về GPS thật") {
                Control.real()
                selected = nil
            }
            .buttonStyle(QuietButton())
        } else {
            HStack(spacing: 10) {
                Button("Đi tới đây") {
                    plan.open(from: currentPlace, to: place, travel: travel)
                    selected = nil
                }
                .buttonStyle(QuietButton())
                .disabled(shown == nil)
                Button(engine.phase == .connected ? "Đặt ở đây" : "Đặt khi nối xong") {
                    selected = nil
                    Control.set(place)
                }
                .buttonStyle(PrimaryButton())
                .disabled(!pairer.paired)
            }
        }
    }

    // MARK: Hành động

    private func isActive(_ place: Place) -> Bool { engine.simulating && place.isSame(as: engine.active) }

    private var currentPlace: Place {
        if let place = engine.active { return place }
        let point = shown ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
        return Place(name: "Vị trí hiện tại", detail: "", latitude: point.latitude, longitude: point.longitude)
    }

    private func toggleStick() {
        if mover.mode == .stick {
            mover.stay()
        } else if let point = shown {
            mover.startStick(from: point)
            withAnimation { camera = around(point) }
        }
    }

    /// Bản đồ chạy theo khi di chuyển. Người dùng tự kéo bản đồ thì thôi.
    private func follow() {
        guard mover.mode != .idle, !camera.positionedByUser, let point = mover.position else { return }
        withAnimation(.linear(duration: 1)) {
            camera = .camera(MapCamera(centerCoordinate: point, distance: 2500, heading: heading))
        }
    }

    private func select(_ place: Place, move: Bool) {
        selected = place
        if move { withAnimation { camera = around(place.coordinate) } }
        guard place.detail.isEmpty else { return }
        Geo.describe(place.coordinate) { name, detail in
            if selected?.id == place.id {
                selected?.name = name
                selected?.detail = detail
            } else if var current = engine.active, current.id == place.id {
                current.name = name
                current.detail = detail
                engine.relabel(current)
            }
        }
    }

    private func around(_ center: CLLocationCoordinate2D) -> MapCameraPosition {
        .region(MKCoordinateRegion(center: center, latitudinalMeters: 1500, longitudinalMeters: 1500))
    }

    private func goToReported() {
        withAnimation {
            if let point = shown { camera = around(point) } else { camera = .userLocation(fallback: .automatic) }
        }
    }

    private func showBoth() { withAnimation { camera = .automatic } }
}
