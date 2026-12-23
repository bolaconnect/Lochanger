import CoreLocation
import SwiftUI

struct SpeedSlider: View {
    @Binding var speed: Double

    var body: some View {
        HStack(spacing: 12) {
            Text("Tốc độ").font(.subheadline)
            Slider(value: $speed, in: 1...120, step: 1) { Text("Tốc độ") }
            Text("\(Int(speed)) km/h").font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(width: 72, alignment: .trailing)
        }
    }
}

/// Thẻ chuẩn bị tuyến đường.
struct RoutePanel: View {
    @ObservedObject var plan: RoutePlan
    let canStart: Bool
    let changeStart: () -> Void
    @AppStorage("travel") private var travel = Travel.motorbike
    @AppStorage("ending") private var ending = Ending.stop
    @State private var speed = Travel.motorbike.speed

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.to?.name ?? "").font(.title3.weight(.bold)).fontWidth(.expanded).lineLimit(2)
                    Button(action: changeStart) {
                        Label("Từ: \(plan.from?.name ?? "Chọn điểm đầu")", systemImage: "pencil")
                            .font(.subheadline).lineLimit(1)
                    }
                    .disabled(plan.imported)
                }
                Spacer(minLength: 0)
                Button { plan.close() } label: {
                    Image(systemName: "xmark").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng tuyến đường")
            }
            Picker("Cách đi", selection: $travel) {
                ForEach(Travel.allCases) { Image(systemName: $0.icon).accessibilityLabel($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            SpeedSlider(speed: $speed)
            HStack {
                Text("Khi tới nơi").font(.subheadline)
                Spacer()
                Picker("Khi tới nơi", selection: $ending) {
                    ForEach(Ending.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
            }
            if plan.loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Đang tìm đường").font(.subheadline).foregroundStyle(.secondary)
                }
            } else if let message = plan.message {
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                Button("Đi theo đường thẳng") { plan.straight() }.buttonStyle(QuietButton())
            } else if let path = plan.path {
                Text("\(MotionText.distance(path.length)), khoảng \(MotionText.time(path.length, speed: speed))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.fake)
            }
            Button("Bắt đầu đi") {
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
            // Đi bộ và đi xe dùng đường khác nhau nên phải tìm lại.
            if (old == .walk || old == .bike) != (new == .walk || new == .bike) { plan.load(new) }
        }
    }
}

/// Thẻ hiện khi đang di chuyển.
struct MovePanel: View {
    @ObservedObject var mover: Mover
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title3.weight(.bold)).fontWidth(.expanded).lineLimit(2)
            if mover.mode == .route {
                ProgressView(value: mover.progress).tint(Theme.fake)
                Text("Còn \(MotionText.distance(mover.remaining)), khoảng \(MotionText.time(mover.remaining, speed: mover.speed))")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Kéo cần điều khiển để đi. Hướng lên là hướng lên của bản đồ.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            SpeedSlider(speed: $mover.speed)
            HStack(spacing: 10) {
                if mover.mode == .route {
                    Button(mover.paused ? "Đi tiếp" : "Tạm dừng") { mover.paused.toggle() }.buttonStyle(QuietButton())
                }
                Button("Đứng lại đây") { mover.stay() }.buttonStyle(PrimaryButton())
            }
            Button("Về GPS thật") { Control.real() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.real)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
    }
}

enum MotionText {
    static func distance(_ meters: Double) -> String {
        meters < 1000 ? "\(Int(meters)) m"
            : String(format: "%.1f km", locale: Locale(identifier: "vi_VN"), meters / 1000)
    }

    static func time(_ meters: Double, speed: Double) -> String {
        let minutes = Int((meters / 1000 / max(1, speed) * 60).rounded(.up))
        return minutes < 60 ? "\(minutes) phút" : "\(minutes / 60) giờ \(minutes % 60) phút"
    }
}

struct Joystick: View {
    /// Hướng bản đồ đang xoay, tính bằng độ.
    let heading: Double
    @State private var knob = CGSize.zero
    private let reach: CGFloat = 44

    var body: some View {
        Circle().fill(Color.clear).frame(width: 136, height: 136)
            .glass(Circle())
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
            .accessibilityLabel("Cần điều khiển di chuyển")
    }
}
