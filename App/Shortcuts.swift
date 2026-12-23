import AppIntents

struct PlaceEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Favorite place"
    static var defaultQuery = PlaceQuery()

    let id: UUID
    let name: String
    let detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    init(_ place: Place) {
        id = place.id
        name = place.name
        detail = place.detail
    }
}

struct PlaceQuery: EntityQuery {
    @MainActor func entities(for identifiers: [UUID]) async throws -> [PlaceEntity] {
        PlaceStore.shared.favorites.filter { identifiers.contains($0.id) }.map { PlaceEntity($0) }
    }

    @MainActor func suggestedEntities() async throws -> [PlaceEntity] {
        PlaceStore.shared.favorites.map { PlaceEntity($0) }
    }
}

enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case notPaired, missing

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notPaired: return "Open Lochanger and pair first."
        case .missing: return "This place is no longer in your favorites."
        }
    }
}

struct SetPlaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Set location"
    static var description = IntentDescription("Simulates GPS at a favorite place.")
    static var openAppWhenRun = true

    @Parameter(title: "Place") var place: PlaceEntity

    static var parameterSummary: some ParameterSummary { Summary("Set location to \(\.$place)") }

    @MainActor func perform() async throws -> some IntentResult {
        guard Files.hasPairing else { throw ShortcutError.notPaired }
        guard let found = PlaceStore.shared.favorites.first(where: { $0.id == place.id }) else { throw ShortcutError.missing }
        Control.set(found)
        return .result()
    }
}

struct RealLocationIntent: AppIntent {
    static var title: LocalizedStringResource = "Use real GPS"
    static var description = IntentDescription("Stops simulating and restores real GPS.")
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Control.real()
        return .result()
    }
}

struct LochangerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetPlaceIntent(), phrases: ["Set location with \(.applicationName)"],
                    shortTitle: "Set location", systemImageName: "mappin.and.ellipse")
        AppShortcut(intent: RealLocationIntent(), phrases: ["Use real GPS with \(.applicationName)"],
                    shortTitle: "Use real GPS", systemImageName: "location.fill")
    }
}
