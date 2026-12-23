import AppIntents

struct PlaceEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Địa điểm yêu thích"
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
        case .notPaired: return "Mở ViTri và ghép đôi trước."
        case .missing: return "Địa điểm này không còn trong yêu thích."
        }
    }
}

struct SetPlaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Đặt vị trí"
    static var description = IntentDescription("Giả lập GPS tại một địa điểm yêu thích.")
    static var openAppWhenRun = true

    @Parameter(title: "Địa điểm") var place: PlaceEntity

    static var parameterSummary: some ParameterSummary { Summary("Đặt vị trí tại \(\.$place)") }

    @MainActor func perform() async throws -> some IntentResult {
        guard Files.hasPairing else { throw ShortcutError.notPaired }
        guard let found = PlaceStore.shared.favorites.first(where: { $0.id == place.id }) else { throw ShortcutError.missing }
        Control.set(found)
        return .result()
    }
}

struct RealLocationIntent: AppIntent {
    static var title: LocalizedStringResource = "Về GPS thật"
    static var description = IntentDescription("Dừng giả lập và trả lại GPS thật.")
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Control.real()
        return .result()
    }
}

struct ViTriShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetPlaceIntent(), phrases: ["Đặt vị trí bằng \(.applicationName)"],
                    shortTitle: "Đặt vị trí", systemImageName: "mappin.and.ellipse")
        AppShortcut(intent: RealLocationIntent(), phrases: ["Về GPS thật bằng \(.applicationName)"],
                    shortTitle: "Về GPS thật", systemImageName: "location.fill")
    }
}
