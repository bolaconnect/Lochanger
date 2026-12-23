import CoreLocation
import SwiftUI

extension Binding where Value == Double {
    /// Rounds to whole numbers. The slider's own step option draws a tick for each of the 120 values.
    var whole: Binding<Double> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0.rounded() })
    }
}

struct SpeedSlider: View {
    @Binding var speed: Double

    var body: some View {
        HStack(spacing: 12) {
            Text(L("Speed")).font(.subheadline)
            Slider(value: $speed.whole, in: 1...120) { Text(L("Speed")) }
            Text("\(Int(speed)) km/h").font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(width: 72, alignment: .trailing)
        }
    }
}

/// Card for preparing a route.
struct RoutePanel: View {
    @ObservedObject var plan: RoutePlan
    let canStart: Bool
    let changeStart: () -> Void
    @AppStorage("travel") private var travel = Travel.motorbike
    @AppStorage("ending") private var ending = Ending.stop
    @State private var speed = Travel.motorbike.speed
    private var startName: String { plan.from?.name ?? L("Choose start") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.to?.name ?? "").font(.title3.weight(.bold)).fontWidth(.expanded).lineLimit(2)
                    Button(action: changeStart) {
                        Label(L("From: \(startName)"), systemImage: "pencil")
                            .font(.subheadline).lineLimit(1)
                    }
                    .disabled(plan.imported)
                }
                Spacer(minLength: 0)
                Button { plan.close() } label: {
                    Image(systemName: "xmark").font(.title3).foregroundStyle(Theme.soft).frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Close route"))
            }
            Picker(L("Travel mode"), selection: $travel) {
                ForEach(Travel.allCases) { Image(systemName: $0.icon).accessibilityLabel($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            SpeedSlider(speed: $speed)
            HStack {
                Text(L("On arrival")).font(.subheadline)
                Spacer()
                Picker(L("On arrival"), selection: $ending) {
                    ForEach(Ending.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
            }
            if plan.loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(L("Finding a route")).font(.subheadline).foregroundStyle(Theme.soft)
                }
            } else if let message = plan.message {
                Text(message).font(.subheadline).foregroundStyle(Theme.soft)
                Button(L("Go in a straight line")) { plan.straight() }.buttonStyle(QuietButton())
            } else if let path = plan.path {
                Text(L("\(MotionText.distance(path.length)), about \(MotionText.time(path.length, speed: speed))"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.fake)
            }
            Button(L("Start moving")) {
                guard let path = plan.path, let to = plan.to else { return }
                PlaceStore.shared.used(to)
                Mover.shared.startRoute(path, to: to, speed: speed, ending: ending)
                plan.close()
            }
            .buttonStyle(PrimaryButton())
            .disabled(plan.path == nil || !canStart)
        }
        .onAppear { speed = travel.speed }
        .onChange(of: travel) { old, new in
            speed = new.speed
            // Walking and driving use different routes, so search again.
            if (old == .walk || old == .bike) != (new == .walk || new == .bike) { plan.load(new) }
        }
    }
}

/// Card shown while moving.
struct MovePanel: View {
    @ObservedObject var mover: Mover
    /// Current map heading in degrees, for the joystick.
    let heading: Double
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title3.weight(.bold)).fontWidth(.expanded).lineLimit(2)
            if mover.mode == .route {
                ProgressView(value: mover.progress).tint(Theme.fake)
                Text(L("\(MotionText.distance(mover.remaining)) left, about \(MotionText.time(mover.remaining, speed: mover.speed))"))
                    .font(.subheadline).foregroundStyle(Theme.soft)
                SpeedSlider(speed: $mover.speed)
            } else {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(Int(mover.speed)) km/h").font(.title2.weight(.bold).monospacedDigit())
                        Slider(value: $mover.speed.whole, in: 1...120) { Text(L("Speed")) }
                        Text(L("Drag the joystick to move. Up follows the top of the map."))
                            .font(.footnote).foregroundStyle(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Joystick(heading: heading)
                }
            }
            HStack(spacing: 10) {
                if mover.mode == .route {
                    Button(mover.paused ? L("Resume") : L("Pause")) { mover.paused.toggle() }.buttonStyle(QuietButton())
                }
                Button(L("Stay here")) { mover.stay() }.buttonStyle(PrimaryButton())
            }
            Button(L("Use real GPS")) { Control.real() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
    }
}

enum MotionText {
    static func distance(_ meters: Double) -> String {
        meters < 1000 ? "\(Int(meters)) m"
            : String(format: "%.1f km", locale: Language.locale, meters / 1000)
    }

    static func time(_ meters: Double, speed: Double) -> String {
        let minutes = Int((meters / 1000 / max(1, speed) * 60).rounded(.up))
        return minutes < 60 ? L("\(minutes) min") : L("\(minutes / 60) hr \(minutes % 60) min")
    }
}

struct Joystick: View {
    /// Current map heading in degrees.
    let heading: Double
    @State private var knob = CGSize.zero
    private let reach: CGFloat = 44

    var body: some View {
        Circle().fill(Color.primary.opacity(0.08)).frame(width: 136, height: 136)
            .overlay {
                Circle().fill(Theme.action).frame(width: 56, height: 56)
                    .overlay(Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.headline).foregroundStyle(.white))
                    .offset(knob)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let x = value.location.x - 68, y = value.location.y - 68
                    let length = hypot(x, y)
                    let scale = length > reach ? reach / length : 1
                    knob = CGSize(width: x * scale, height: y * scale)
                    Mover.shared.push = (atan2(Double(x), Double(-y)) + heading * .pi / 180,
                                         Double(min(1, length / reach)))
                }
                .onEnded { _ in
                    withAnimation(.snappy(duration: 0.2)) { knob = .zero }
                    Mover.shared.push = (0, 0)
                })
            .accessibilityLabel(L("Movement joystick"))
    }
}
