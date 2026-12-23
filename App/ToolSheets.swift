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
                Section(L("Return to real GPS")) {
                    if let end = automation.stopAt {
                        Text(L("Will stop at \(end.formatted(date: .omitted, time: .shortened))"))
                        Button(L("Cancel timer"), role: .destructive) { automation.stopAt = nil }
                    } else {
                        ForEach([15, 30, 60, 120], id: \.self) { minutes in
                            Button(minutes < 60 ? L("In \(minutes) minutes") : L("In \(minutes / 60) hr")) {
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
                                Text(item.place?.name ?? L("Use real GPS")).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { automation.remove(at: $0) }
                    DatePicker(L("At"), selection: $time, displayedComponents: .hourAndMinute)
                    Picker(L("Switch to"), selection: $placeID) {
                        Text(L("Real GPS")).tag(UUID?.none)
                        ForEach(store.favorites) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    Button(L("Add schedule")) {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                        automation.add(minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                                       place: store.favorites.first { $0.id == placeID })
                    }
                } header: {
                    Text(L("Daily schedule"))
                } footer: {
                    Text(L("Schedules run only while Lochanger is connected. If the app is closed, they are skipped."))
                }
            }
            .navigationTitle(L("Timer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
    }
}

struct DataSheet: View {
    @ObservedObject var plan: RoutePlan
    /// The route being travelled or previewed, if any.
    let path: Path?
    @ObservedObject private var store = PlaceStore.shared
    @State private var importing = false
    @State private var wantsRoute = true
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section(L("Route")) {
                    Button(L("Open GPX file")) {
                        wantsRoute = true
                        importing = true
                    }
                    if let path = path, path.points.count > 1, let file = write(GPX.write(path), "Lochanger.gpx") {
                        ShareLink(L("Export current route"), item: file)
                    }
                }
                Section(L("Favorites")) {
                    if !store.favorites.isEmpty, let data = store.backup(), let file = write(data, "Lochanger-favorites.json") {
                        ShareLink(L("Back up favorites (\(store.favorites.count))"), item: file)
                    }
                    Button(L("Restore from backup")) {
                        wantsRoute = false
                        importing = true
                    }
                }
                if let message = message { Text(message).font(.subheadline) }
            }
            .navigationTitle(L("Data"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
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
                    message = L("This file has no route. Choose another GPX file.")
                    return
                }
                plan.use(points: points, name: url.deletingPathExtension().lastPathComponent)
                dismiss()
            } else {
                let added = try store.restore(data)
                message = L("Favorites added: \(added)")
            }
        } catch {
            message = wantsRoute ? L("Could not open this file.") : L("This file is not a Lochanger backup.")
        }
    }

    private func write(_ data: Data, _ name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        return (try? data.write(to: url, options: .atomic)) == nil ? nil : url
    }
}
