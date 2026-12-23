import CoreLocation
import MapKit
import SwiftUI
import UIKit

enum Panel: String, Identifiable {
    case welcome, setup, search, routeStart, settings
    var id: String { rawValue }
}

enum MapLook: String, CaseIterable, Identifiable {
    case standard, hybrid, satellite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return L("Map")
        case .hybrid: return L("Satellite with labels")
        case .satellite: return L("Satellite")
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
    @State private var statusOpen = true
    @State private var showHint = false
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var language = Language.shared
    @ObservedObject private var reconnect = Reconnect.shared
    @StateObject private var plan = RoutePlan()
    @AppStorage("travel") private var travel = Travel.motorbike
    @AppStorage("mapLook") private var look = MapLook.standard
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var selected: Place?
    @State private var heading = 0.0
    /// Areas covered by controls, in global coordinates. Taps there never reach the map.
    @State private var toolsFrame = CGRect.zero
    @State private var bottomFrame = CGRect.zero
    @State private var panel: Panel?

    var body: some View {
        map
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .overlay(alignment: .top) { top }
            .sheet(item: $panel) { sheet($0) }
            .sensoryFeedback(.success, trigger: engine.phase == .connected) { _, now in now }
            .sensoryFeedback(.impact, trigger: simulated)
            .onChange(of: pairer.version) { _, _ in
                if pairer.paired { engine.connect() }
            }
            .onAppear {
                Appearance.saved.apply()
                updates.check()
                // The setup asks for permissions itself, one step at a time.
                guard pairer.paired else {
                    panel = .welcome
                    return
                }
                verifier.start()
                // If iOS killed the app while simulating, restore the last place.
                if !engine.simulating, let place = SavedSession.place {
                    engine.simulate(place)
                } else {
                    engine.connect()
                }
            }
            .onChange(of: engine.simulating) { _, simulating in
                guard !simulating else { return }
                verifier.returnedToReal()
                selected = nil
                if let real = verifier.real { withAnimation { camera = around(real) } }
            }
            .onOpenURL { reconnect.returned($0) }
            .alert(L("The shortcut did not run"), isPresented: $reconnect.failed) {
                Button(L("Get the shortcut")) { SystemLink.reconnectShortcut() }
                Button(L("Close"), role: .cancel) {}
            } message: {
                Text(L("Add the shortcut \(Reconnect.shortcut) and keep its name, then try again."))
            }
            .onChange(of: mover.ticks) { _, _ in follow() }
            .onChange(of: plan.path?.length) { _, length in
                if length != nil { withAnimation { camera = .automatic } }
            }
    }

    @ViewBuilder private func sheet(_ panel: Panel) -> some View {
        switch panel {
        case .welcome:
            WelcomeView { self.panel = nil }
        case .setup: SetupView(engine: engine, pairer: pairer)
        case .search:
            SearchSheet(store: store) { place in
                self.panel = nil
                select(place, move: true)
            }
        case .routeStart:
            SearchSheet(store: store, title: L("Choose start")) { place in
                self.panel = nil
                if let to = plan.to { plan.open(from: place, to: to, travel: travel) }
            }
        case .settings:
            SettingsView(plan: plan, path: mover.mode == .route ? mover.path : plan.path) { self.panel = nil }
        }
    }

    /// True only while this app simulates and iOS confirms it. iOS can keep reporting the old point
    /// for a moment after simulation stops, and that must not be drawn as active.
    private var simulated: Bool { engine.simulating && verifier.isFake }

    /// The point where the phone is, as far as the user should see. While moving, the point sent last.
    private var shown: CLLocationCoordinate2D? {
        if let point = mover.position { return point }
        return engine.simulating ? verifier.reported : verifier.real ?? verifier.reported
    }

    // MARK: Map

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if let path = plan.path, mover.mode == .idle {
                    MapPolyline(coordinates: path.points).stroke(Theme.fake, lineWidth: 6)
                }
                if mover.mode == .route {
                    MapPolyline(coordinates: mover.path.points).stroke(Theme.fake.opacity(0.75), lineWidth: 6)
                }
                if simulated {
                    if let real = verifier.real {
                        if let fake = shown, mover.mode == .idle {
                            MapPolyline(coordinates: [real, fake], contourStyle: .geodesic)
                                .stroke(Theme.fake, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 7]))
                        }
                        Annotation(L("Real location"), coordinate: real) { RealMarker() }
                    }
                    if let fake = shown {
                        Annotation(engine.active?.name ?? L("Simulated location"), coordinate: fake) { FakeMarker(live: true) }
                    }
                } else if verifier.isFake {
                    if let real = verifier.real {
                        Annotation(L("Real location"), coordinate: real) { RealMarker() }
                    }
                } else {
                    UserAnnotation()
                }
                if let place = plan.to ?? selected, !isActive(place) {
                    Annotation(place.name, coordinate: place.coordinate) { FakeMarker(live: false) }
                }
            }
            .mapStyle(look.style)
            // The system location dot and its accuracy circle take this colour.
            .tint(Theme.real)
            .mapControls {}
            .onMapCameraChange { heading = $0.camera.heading }
            .onTapGesture(coordinateSpace: .global) { point in
                guard !toolsFrame.contains(point), !bottomFrame.contains(point),
                      let coordinate = proxy.convert(point, from: .global) else { return }
                guard mover.mode == .idle else { return }
                let place = Place(name: L("Selected point"), detail: "", latitude: coordinate.latitude,
                                  longitude: coordinate.longitude)
                if plan.isOpen, !plan.imported, let from = plan.from {
                    plan.open(from: from, to: place, travel: travel)
                } else if !plan.isOpen {
                    select(place, move: false)
                }
            }
        }
    }

    // MARK: Top

    private var top: some View {
        HStack(alignment: .top) {
            Button { panel = pairer.paired ? .setup : .welcome } label: {
                HStack(spacing: 8) {
                    Image(systemName: statusIcon).font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .symbolEffect(.pulse, isActive: engine.phase == .connecting)
                        .frame(width: 22)
                    if statusOpen {
                        Text(statusLine).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            .lineLimit(1).fixedSize()
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, statusOpen ? 16 : 12)
                .frame(minWidth: 46, minHeight: 46)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .clipShape(Capsule())
            .glass(Capsule(), interactive: true)
            .accessibilityLabel(statusLine)
            .accessibilityHint(L("Opens connection settings"))
            // Show the words for 3 seconds after every change, then shrink to the icon.
            .task(id: statusLine) {
                withAnimation(.snappy(duration: 0.3)) { statusOpen = true }
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.3)) { statusOpen = false }
            }
            Spacer()
            Button { panel = .settings } label: {
                toolIcon("gearshape.fill")
                    .overlay(alignment: .topTrailing) {
                        if updates.available != nil {
                            Circle().fill(Theme.fake).frame(width: 10, height: 10).offset(x: -9, y: 9)
                        }
                    }
            }
            .buttonStyle(.plain)
            .glass(Circle(), interactive: true)
            .accessibilityLabel(updates.available == nil ? L("Settings") : L("Settings, update available"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// Map controls, floating just above the bottom card.
    private var tools: some View {
        VStack(spacing: 0) {
            Menu {
                Picker(L("Map style"), selection: $look) {
                    ForEach(MapLook.allCases) { Text($0.title).tag($0) }
                }
            } label: { toolIcon("square.3.layers.3d") }
            .accessibilityLabel(L("Map style"))
            Button { goToReported() } label: { toolIcon("location.fill") }
                .accessibilityLabel(L("Go to the location iOS reports"))
            if simulated, verifier.real != nil {
                Button { showBoth() } label: { toolIcon("arrow.up.left.and.arrow.down.right") }
                    .accessibilityLabel(L("Show real and simulated locations"))
            }
            Button { toggleStick() } label: {
                toolIcon(mover.mode == .stick ? "gamecontroller.fill" : "gamecontroller")
            }
            .disabled(!pairer.paired || plan.isOpen || shown == nil)
            .accessibilityLabel(mover.mode == .stick ? L("Turn off joystick") : L("Move with joystick"))
        }
        .buttonStyle(.plain)
        .glass(Capsule(), interactive: true)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { toolsFrame = $0 }
    }

    private var statusLine: String {
        guard let end = automation.stopAt else { return statusText }
        return statusText + ", " + L("Stops at \(end.formatted(date: .omitted, time: .shortened))")
    }

    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.primary)
            .frame(width: 46, height: 46)
            .contentShape(Rectangle())
    }

    private var statusText: String {
        if engine.simulating {
            if engine.phase != .connected { return L("Reconnecting") }
            return verifier.isFake ? L("Simulating") : L("Setting location")
        }
        if verifier.isFake, engine.phase == .connected { return L("Returning to real GPS") }
        switch engine.phase {
        case .off: return pairer.paired ? L("Not connected") : L("Not paired")
        case .connecting: return L("Connecting")
        case .connected: return L("Ready")
        }
    }

    private var statusIcon: String {
        if engine.simulating, engine.phase == .connected { return "location.north.circle.fill" }
        switch engine.phase {
        case .off: return "bolt.slash.fill"
        case .connecting: return "arrow.triangle.2.circlepath"
        case .connected: return "checkmark.circle.fill"
        }
    }

    private var statusColor: Color {
        if engine.phase == .connecting { return Theme.wait }
        if engine.simulating { return Theme.fake }
        return engine.phase == .connected ? Theme.real : .secondary
    }

    // MARK: Bottom

    private var bottom: some View {
        VStack(spacing: 10) {
            if showHint { cellularHint }
            VStack(alignment: .leading, spacing: 14) {
                if mover.mode != .idle {
                    MovePanel(mover: mover, heading: heading, title: engine.active?.name ?? L("Moving"))
                } else if plan.isOpen {
                    RoutePanel(plan: plan, canStart: pairer.paired) { panel = .routeStart }
                } else if let place = selected ?? engine.active {
                    card(place)
                } else {
                    browse
                }
            }
            .id(language.choice)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .card(radius: 30)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bottomFrame = $0 }
        // An overlay keeps the buttons out of the map's safe area, so the map centre does not shift.
        // Shifted up by its own measured height, so it always clears the card.
        .overlay(alignment: .topTrailing) { tools.offset(y: -(toolsFrame.height + 10)) }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .animation(.snappy(duration: 0.28), value: selected)
        .animation(.snappy(duration: 0.28), value: showHint)
        // The shortcut needs a few seconds after launch, so show the hint only if it did not help.
        .task(id: engine.blocked) {
            guard engine.blocked else {
                showHint = false
                return
            }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { showHint = true }
        }
    }

    private var cellularHint: some View {
        HStack(spacing: 12) {
            Image(systemName: "airplane").font(.title3).foregroundStyle(Theme.wait)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("iOS is blocking the connection")).font(.subheadline.weight(.semibold))
                Text(L("Turn Airplane Mode on for a few seconds, then off. Lochanger reconnects by itself."))
                    .font(.footnote).foregroundStyle(Theme.soft)
            }
            Spacer(minLength: 0)
            Button { reconnect.run() } label: {
                Text(L("Reconnect")).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Theme.action, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .card(radius: 22)
    }

    @ViewBuilder private var browse: some View {
        Button { panel = .search } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                Text(L("Search or paste coordinates"))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.soft)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        if quick.isEmpty {
            Text(L("Or tap the map to choose a point.")).font(.footnote).foregroundStyle(Theme.soft)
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
            // Scrolls edge to edge inside the card and is clipped by its rounded shape.
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
        }
    }

    /// Favorites first, then recent places.
    private var quick: [Place] {
        store.favorites + store.recents.filter { !store.isFavorite($0) }.prefix(5)
    }

    @ViewBuilder private func card(_ place: Place) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name).font(.title3.weight(.bold)).fontWidth(.expanded).lineLimit(2)
                if !place.detail.isEmpty {
                    Text(place.detail).font(.subheadline).foregroundStyle(Theme.soft).lineLimit(2)
                }
                Text(place.coordinateText).font(.footnote.monospacedDigit()).foregroundStyle(Theme.soft)
                    .textSelection(.enabled)
                if let real = verifier.real {
                    Text(L("\(Geo.distanceText(real, place.coordinate)) from your real location"))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.fake)
                }
            }
            Spacer(minLength: 0)
            Button { store.toggleFavorite(place) } label: {
                Image(systemName: store.isFavorite(place) ? "star.fill" : "star")
                    .font(.title3).foregroundStyle(Theme.fake).frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(store.isFavorite(place) ? L("Remove from favorites") : L("Add to favorites"))
            Button {
                if isActive(place) { panel = .search } else { selected = nil }
            } label: {
                Image(systemName: isActive(place) ? "magnifyingglass" : "xmark")
                    .font(.title3).foregroundStyle(Theme.soft).frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(isActive(place) ? L("Search for another place") : L("Clear selection"))
        }
        .buttonStyle(.plain)
        if isActive(place) {
            Button(L("Use real GPS")) {
                Control.real()
                selected = nil
            }
            .buttonStyle(QuietButton())
        } else {
            HStack(spacing: 10) {
                Button(L("Travel here")) {
                    plan.open(from: currentPlace, to: place, travel: travel)
                    selected = nil
                }
                .buttonStyle(QuietButton())
                .disabled(shown == nil)
                Button(engine.phase == .connected ? L("Set here") : L("Set when connected")) {
                    selected = nil
                    Control.set(place)
                }
                .buttonStyle(PrimaryButton())
                .disabled(!pairer.paired)
            }
        }
    }

    // MARK: Actions

    private func isActive(_ place: Place) -> Bool { engine.simulating && place.isSame(as: engine.active) }

    private var currentPlace: Place {
        if let place = engine.active { return place }
        let point = shown ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
        return Place(name: L("Current location"), detail: "", latitude: point.latitude, longitude: point.longitude)
    }

    private func toggleStick() {
        if mover.mode == .stick {
            mover.stay()
        } else if let point = shown {
            mover.startStick(from: point)
            withAnimation { camera = around(point) }
        }
    }

    /// The map follows movement until the user drags it.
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
            store.describe(place, name: name, detail: detail)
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
