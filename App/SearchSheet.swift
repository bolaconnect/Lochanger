import MapKit
import SwiftUI

struct SearchSheet: View {
    @ObservedObject var store: PlaceStore
    var title = L("Choose a place")
    let pick: (Place) -> Void

    @StateObject private var search = PlaceSearch()
    @State private var text = ""
    @State private var renaming: Place?
    @State private var newName = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if text.isEmpty { saved } else { results }
            }
            .listStyle(.plain)
            .safeAreaInset(edge: .top) { field }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Close")) { dismiss() } }
                if store.favorites.count > 1 {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink { FavoritesView() } label: {
                            Label(L("Arrange favorites"), systemImage: "arrow.up.arrow.down")
                        }
                    }
                }
            }
            .onAppear { focused = store.favorites.isEmpty && store.recents.isEmpty }
            .onChange(of: text) { _, value in search.update(value) }
            .alert(L("Rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField(L("Name"), text: $newName)
                Button(L("Cancel"), role: .cancel) {}
                Button(L("Save name")) {
                    if let place = renaming { store.rename(place, to: newName) }
                }
            }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("Place, address, coordinates, Google Maps link"), text: $text)
                .focused($focused)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { if let place = typedPlace { pick(place) } }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel(L("Clear text"))
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .glass(Capsule())
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var typedPlace: Place? {
        Geo.parse(text).map {
            Place(name: L("Entered coordinates"), detail: "", latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    @ViewBuilder private var results: some View {
        if let place = typedPlace {
            Button { pick(place) } label: { row(place.coordinateText, L("Go to these coordinates"), "scope") }
        } else {
            if let message = search.message { Text(message).foregroundStyle(.secondary) }
            ForEach(Array(search.results.enumerated()), id: \.offset) { item in
                Button { search.resolve(item.element, done: pick) } label: {
                    row(item.element.title, item.element.subtitle, "mappin.circle.fill")
                }
            }
        }
    }

    @ViewBuilder private var saved: some View {
        if store.favorites.isEmpty && store.recents.isEmpty {
            Text(L("Tap the star on a place to save it here.")).foregroundStyle(.secondary)
        }
        if !store.favorites.isEmpty {
            ForEach(PlaceGroup.allCases) { group in
                let places = store.favorites.filter { ($0.group ?? .other) == group }
                if !places.isEmpty { favorites(group, places) }
            }
        }
        if !store.recents.isEmpty {
            Section(L("Recent")) {
                ForEach(store.recents) { place in
                    Button { pick(place) } label: { row(place.name, subtitle(place), "clock") }
                }
                .onDelete { store.removeRecents(at: $0) }
            }
        }
    }

    private func favorites(_ group: PlaceGroup, _ places: [Place]) -> some View {
        Section(group == .other ? L("Favorites") : group.title) {
            ForEach(places) { place in
                Button { pick(place) } label: { row(place.name, subtitle(place), group.icon) }
                    .contextMenu {
                        Button {
                            newName = place.name
                            renaming = place
                        } label: { Label(L("Rename"), systemImage: "pencil") }
                        Menu(L("Move to group")) {
                            ForEach(PlaceGroup.allCases) { choice in
                                Button { store.setGroup(choice, for: place) } label: {
                                    Label(choice.title, systemImage: choice.icon)
                                }
                            }
                        }
                        Button(role: .destructive) { store.toggleFavorite(place) } label: {
                            Label(L("Remove from favorites"), systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(L("Remove"), role: .destructive) { store.toggleFavorite(place) }
                    }
            }
        }
    }

    private func subtitle(_ place: Place) -> String { place.detail.isEmpty ? place.coordinateText : place.detail }

    private func row(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(Theme.fake).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
