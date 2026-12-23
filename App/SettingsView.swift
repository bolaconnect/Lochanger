import SwiftUI
import UIKit

/// Shows content in its own navigation stack, or bare when pushed from Settings.
struct SheetShell<Content: View>: View {
    let embedded: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if embedded {
            content()
        } else {
            NavigationStack {
                content().toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
                }
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var plan: RoutePlan
    let path: Path?
    /// Closes the whole sheet, also from a pushed screen.
    let close: () -> Void
    @ObservedObject private var engine = Engine.shared
    @ObservedObject private var store = PlaceStore.shared
    @ObservedObject private var automation = Automation.shared
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var language = Language.shared
    @AppStorage("mapLook") private var look = MapLook.standard
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        SheetShell(embedded: false) {
            List {
                if let version = updates.available {
                    Section {
                        Link(destination: Updates.page) {
                            Label(L("Version \(version) is available. Tap to download"), systemImage: "arrow.down.circle.fill")
                                .font(.headline)
                        }
                    }
                }
                Section {
                    NavigationLink {
                        SetupView(engine: engine, pairer: Pairer.shared, embedded: true, close: close)
                    } label: { row(L("Connection"), "bolt.horizontal.fill", connection) }
                    NavigationLink { TimerSheet(embedded: true) } label: {
                        row(L("Timer"), "timer",
                            automation.stopAt?.formatted(date: .omitted, time: .shortened) ?? "")
                    }
                }
                Section {
                    NavigationLink { FavoritesView() } label: {
                        row(L("Arrange favorites"), "star.fill", "\(store.favorites.count)")
                    }
                    NavigationLink { DataSheet(plan: plan, path: path, embedded: true, close: close) } label: {
                        row(L("GPX and backup"), "folder.fill", "")
                    }
                }
                Section {
                    Picker(selection: $look) {
                        ForEach(MapLook.allCases) { Text($0.title).tag($0) }
                    } label: { Label(L("Map style"), systemImage: "map.fill") }
                    Picker(selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    } label: { Label(L("Appearance"), systemImage: "circle.lefthalf.filled") }
                    .onChange(of: appearance) { _, new in new.apply() }
                    Picker(selection: Binding(get: { language.choice }, set: { language.set($0) })) {
                        Text(L("Same as iPhone")).tag(Language.system)
                        ForEach(language.codes, id: \.self) { Text(language.name($0)).tag($0) }
                    } label: { Label(L("Language"), systemImage: "globe") }
                }
                Section {
                    NavigationLink { GuideView() } label: { row(L("Guide"), "book.fill", "") }
                    Button(action: SystemLink.app) {
                        Label(L("Open iPhone Settings"), systemImage: "gear")
                    }
                } footer: {
                    Text(L("Local Network, Location and Notifications for Lochanger."))
                }
                Section {
                    Link(destination: URL(string: "https://github.com/bolaconnect/Lochanger")!) {
                        LabeledContent("Lochanger \(Updates.current)", value: "bolaconnect")
                    }
                }
            }
            .navigationTitle(L("Settings"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var connection: String {
        switch engine.phase {
        case .off: return L("Not connected")
        case .connecting: return L("Connecting")
        case .connected: return L("Connected")
        }
    }

    private func row(_ title: String, _ icon: String, _ value: String) -> some View {
        LabeledContent { Text(value).monospacedDigit() } label: { Label(title, systemImage: icon) }
    }
}

/// Drag to reorder, change group, rename or remove favorites.
struct FavoritesView: View {
    @ObservedObject private var store = PlaceStore.shared
    @State private var renaming: Place?
    @State private var newName = ""

    var body: some View {
        List {
            if store.favorites.isEmpty {
                Text(L("Tap the star on a place to save it here.")).foregroundStyle(.secondary)
            }
            ForEach(PlaceGroup.allCases) { group in
                let places = store.places(in: group)
                if !places.isEmpty {
                    Section(group.title) {
                        ForEach(places) { row($0, group) }
                            .onMove { store.move(in: group, from: $0, to: $1) }
                            .onDelete { offsets in offsets.map { places[$0] }.forEach(store.toggleFavorite) }
                    }
                }
            }
            if store.favorites.count > 1 {
                Section {} footer: {
                    Text(L("Drag the handles to reorder. The buttons on the map screen use this order."))
                }
            }
        }
        // Handles are always visible, so nobody has to look for an Edit button.
        .environment(\.editMode, .constant(.active))
        .navigationTitle(L("Arrange favorites"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(L("Rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("Name"), text: $newName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save name")) {
                if let place = renaming { store.rename(place, to: newName) }
            }
        }
    }

    private func row(_ place: Place, _ group: PlaceGroup) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).lineLimit(1)
                Text(place.detail.isEmpty ? place.coordinateText : place.detail)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Menu {
                Button {
                    newName = place.name
                    renaming = place
                } label: { Label(L("Rename"), systemImage: "pencil") }
                Section(L("Move to group")) {
                    ForEach(PlaceGroup.allCases) { choice in
                        Button { store.setGroup(choice, for: place) } label: {
                            Label(choice.title, systemImage: choice == group ? "checkmark" : choice.icon)
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Theme.fake)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L("Options for \(place.name)"))
        }
    }
}
