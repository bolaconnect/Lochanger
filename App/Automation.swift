import Combine
import Foundation

struct Schedule: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Số phút tính từ 0 giờ.
    var minute: Int
    /// nil nghĩa là về GPS thật.
    var place: Place?
    var enabled = true
    var lastDay: String?

    var timeText: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

/// Những việc cả giao diện, Phím tắt và lịch cùng dùng. Gọi từ luồng chính.
enum Control {
    static func set(_ place: Place) {
        Mover.shared.halt()
        PlaceStore.shared.used(place)
        Engine.shared.simulate(place)
    }

    static func real() {
        Mover.shared.halt()
        Automation.shared.stopAt = nil
        Engine.shared.stopSimulating()
    }
}

/// Hẹn giờ. Chỉ chạy đúng khi app còn mở hoặc đang chạy nền.
final class Automation: ObservableObject {
    static let shared = Automation()
    @Published var stopAt: Date?
    @Published private(set) var schedules: [Schedule] = {
        guard let data = UserDefaults.standard.data(forKey: "schedules") else { return [] }
        return (try? JSONDecoder().decode([Schedule].self, from: data)) ?? []
    }()
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func add(minute: Int, place: Place?) {
        schedules.append(Schedule(minute: minute, place: place))
        schedules.sort { $0.minute < $1.minute }
        save()
    }

    func remove(at offsets: IndexSet) {
        schedules.remove(atOffsets: offsets)
        save()
    }

    func toggle(_ schedule: Schedule) {
        guard let index = schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
        schedules[index].enabled.toggle()
        save()
    }

    private func check() {
        let now = Date()
        if let stopAt = stopAt, now >= stopAt {
            Control.real()
            Notifier.send(id: "timer", title: "Hết giờ", body: "Đã về GPS thật.")
        }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let day = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        guard let index = schedules.firstIndex(where: { $0.enabled && $0.minute == minute && $0.lastDay != day }) else { return }
        schedules[index].lastDay = day
        save()
        if let place = schedules[index].place {
            Control.set(place)
            Notifier.send(id: "schedule", title: "Đổi vị trí theo lịch", body: place.name)
        } else {
            Control.real()
            Notifier.send(id: "schedule", title: "Đổi vị trí theo lịch", body: "Đã về GPS thật.")
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(schedules), forKey: "schedules")
    }
}
