import Foundation

enum GridPattern: Equatable {
    case thirds
    case center
    case squares
    case divisions(rows: Int, columns: Int)
    case spacing
    case columns(count: Int, margin: Int, gutter: Int)
    case baseline(step: Int, offset: Int)
    case modular
    case goldenRatio
    case goldenSpiral
    case triangles
    case isometric
    case aspectFrames
    case safeAreas

    static func validDivisions(rows: Int, columns: Int) -> Bool {
        (1...64).contains(rows) && (1...64).contains(columns) && (rows > 1 || columns > 1)
    }
}

struct GridPreset: Equatable {
    let id: String
    let name: String
    let pattern: GridPattern

    var isCustom: Bool {
        UUID(uuidString: id) != nil
    }

    var isCompositionGuide: Bool {
        switch pattern {
        case .goldenRatio, .goldenSpiral, .triangles, .isometric, .aspectFrames, .safeAreas: true
        default: false
        }
    }

    static let ruleOfThirds = GridPreset(id: "thirds", name: "Rule of Thirds", pattern: .thirds)

    static func builtIns(columns: ColumnSettings, baseline: BaselineSettings) -> [GridPreset] {
        [
            .ruleOfThirds,
            GridPreset(id: "center", name: "Center Lines", pattern: .center),
            GridPreset(id: "spacing", name: "8-Point Spacing", pattern: .spacing),
            GridPreset(id: "columns", name: columns.count == 1 ? "1 Column" : "\(columns.count) Columns",
                       pattern: .columns(count: columns.count, margin: columns.margin, gutter: columns.gutter)),
            GridPreset(id: "baseline", name: "Baseline", pattern: .baseline(step: baseline.step, offset: baseline.offset)),
            GridPreset(id: "squares", name: "Square Grid", pattern: .squares),
            GridPreset(id: "quarters", name: "4 × 4", pattern: .divisions(rows: 4, columns: 4)),
            GridPreset(id: "modular", name: "Modular Grid", pattern: .modular),
            GridPreset(id: "golden-ratio", name: "Golden Ratio", pattern: .goldenRatio),
            GridPreset(id: "golden-spiral", name: "Golden Spiral", pattern: .goldenSpiral),
            GridPreset(id: "triangles", name: "Harmonious Triangles", pattern: .triangles),
            GridPreset(id: "isometric", name: "Isometric", pattern: .isometric),
            GridPreset(id: "aspect-frames", name: "Aspect-Ratio Frames", pattern: .aspectFrames),
            GridPreset(id: "safe-areas", name: "Title and Action Safe Areas", pattern: .safeAreas)
        ]
    }
}

struct ColumnSettings: Codable, Equatable {
    var count = 12
    var margin = 32
    var gutter = 16
    var isValid: Bool { (1...64).contains(count) && (0...256).contains(margin) && (0...256).contains(gutter) }
}

struct BaselineSettings: Codable, Equatable {
    var step = 8
    var offset = 0
    var isValid: Bool { (2...256).contains(step) && (0...512).contains(offset) }
}

struct GridStyle: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var opacity: Double
    var weight: Double

    static let standard = GridStyle(red: 0, green: 0.53, blue: 1, opacity: 0.8, weight: 1)

    var isValid: Bool {
        [red, green, blue, opacity].allSatisfy { (0...1).contains($0) } && (0.5...8).contains(weight)
    }
}

private struct CustomGrid: Codable, Equatable {
    var id: String
    var name: String
    var rows: Int
    var columns: Int

    var preset: GridPreset {
        GridPreset(id: id, name: name, pattern: .divisions(rows: rows, columns: columns))
    }
}

private struct GridPreferences: Codable, Equatable {
    var selection = GridPreset.ruleOfThirds.id
    var custom: [CustomGrid] = []
    var style = GridStyle.standard
    var columns = ColumnSettings()
    var baseline = BaselineSettings()
    var favorites: Set<String> = ["center", "spacing", "columns", "baseline"]

    init() {}

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        if let savedStyle = try? fields.decode(GridStyle.self, forKey: .style), savedStyle.isValid {
            style = savedStyle
        }
        if let saved = try? fields.decode(ColumnSettings.self, forKey: .columns), saved.isValid {
            columns = saved
        }
        if let saved = try? fields.decode(BaselineSettings.self, forKey: .baseline), saved.isValid {
            baseline = saved
        }
        if var items = try? fields.nestedUnkeyedContainer(forKey: .custom) {
            while !items.isAtEnd {
                let entry = try items.superDecoder()
                guard var item = try? CustomGrid(from: entry) else { continue }
                item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard UUID(uuidString: item.id) != nil, !item.name.isEmpty,
                      GridPattern.validDivisions(rows: item.rows, columns: item.columns),
                      !custom.contains(where: { $0.id == item.id }),
                      !custom.contains(where: { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }) else { continue }
                custom.append(item)
            }
        }
        if let id = try? fields.decode(String.self, forKey: .selection), presets.contains(where: { $0.id == id }) {
            selection = id
        }
        if let saved = try? fields.decode(Set<String>.self, forKey: .favorites) {
            favorites = saved.intersection(presets.map(\.id))
        }
    }

    var presets: [GridPreset] { GridPreset.builtIns(columns: columns, baseline: baseline) + custom.map(\.preset) }

    func containsName(_ name: String, excluding id: String) -> Bool {
        presets.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func load(from data: Data?) -> GridPreferences {
        guard let data, let saved = try? JSONDecoder().decode(Self.self, from: data) else {
            return GridPreferences()
        }
        return saved
    }
}

enum GridEditError: LocalizedError {
    case missingPreset, emptyName, duplicateName, invalidDivisions, invalidStyle, invalidColumns, invalidBaseline

    var errorDescription: String? {
        switch self {
        case .missingPreset: "Choose an available grid layout."
        case .emptyName: "Enter a name for this layout."
        case .duplicateName: "A layout already uses this name. Choose another name."
        case .invalidDivisions: "Use 1 to 64 rows and columns, with at least two rows or two columns."
        case .invalidStyle: "Use a color and opacity from 0 to 100% and a line weight from 0.5 to 8 points."
        case .invalidColumns: "Use 1 to 64 columns, with margins and gutters from 0 to 256 points."
        case .invalidBaseline: "Use an interval from 2 to 256 points and a starting offset from 0 to 512 points."
        }
    }
}

struct GridCycleSelection: Equatable {
    let name: String
    let position: Int
    let total: Int
}

@MainActor
final class GridStore {
    static let preferencesKey = "grid.preferences.v1"

    private let defaults: UserDefaults
    private var preferences: GridPreferences
    var onChange: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.preferences = GridPreferences.load(from: defaults.data(forKey: Self.preferencesKey))
    }

    var presets: [GridPreset] { preferences.presets }
    var selectedPreset: GridPreset { presets.first { $0.id == preferences.selection } ?? .ruleOfThirds }
    var style: GridStyle { preferences.style }
    var favoritePresets: [GridPreset] { presets.filter { isFavorite(id: $0.id) } }

    func isFavorite(id: String) -> Bool { preferences.favorites.contains(id) }

    func setFavorite(id: String, included: Bool) throws {
        guard presets.contains(where: { $0.id == id }) else { throw GridEditError.missingPreset }
        var next = preferences
        if included { next.favorites.insert(id) } else { next.favorites.remove(id) }
        try apply(next)
    }

    func selectNextFavorite() throws -> GridCycleSelection? {
        let favorites = favoritePresets
        guard !favorites.isEmpty else { return nil }
        let current = favorites.firstIndex { $0.id == preferences.selection }
        let index = current.map { ($0 + 1) % favorites.count } ?? 0
        let preset = favorites[index]
        try select(id: preset.id)
        return GridCycleSelection(name: preset.name, position: index + 1, total: favorites.count)
    }

    func setColumns(count: Int, margin: Int, gutter: Int) throws {
        let columns = ColumnSettings(count: count, margin: margin, gutter: gutter)
        guard columns.isValid else { throw GridEditError.invalidColumns }
        var next = preferences
        next.columns = columns
        try apply(next)
    }

    func setBaseline(step: Int, offset: Int) throws {
        let baseline = BaselineSettings(step: step, offset: offset)
        guard baseline.isValid else { throw GridEditError.invalidBaseline }
        var next = preferences
        next.baseline = baseline
        try apply(next)
    }

    func select(id: String) throws {
        guard presets.contains(where: { $0.id == id }) else { throw GridEditError.missingPreset }
        var next = preferences
        next.selection = id
        try apply(next)
    }

    func saveCustom(id: String? = nil, name: String, rows: Int, columns: Int) throws {
        let newID = id ?? UUID().uuidString
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw GridEditError.emptyName }
        let previousName = preferences.custom.first { $0.id == newID }?.name
        if previousName?.caseInsensitiveCompare(trimmedName) != .orderedSame,
           preferences.containsName(trimmedName, excluding: newID) { throw GridEditError.duplicateName }
        guard GridPattern.validDivisions(rows: rows, columns: columns) else { throw GridEditError.invalidDivisions }
        let item = CustomGrid(id: newID, name: trimmedName, rows: rows, columns: columns)
        var next = preferences
        if let id {
            guard let index = next.custom.firstIndex(where: { $0.id == id }) else { throw GridEditError.missingPreset }
            next.custom[index] = item
        } else {
            next.custom.append(item)
        }
        next.selection = item.id
        try apply(next)
    }

    func deleteCustom(id: String) throws {
        var next = preferences
        guard let index = next.custom.firstIndex(where: { $0.id == id }) else { throw GridEditError.missingPreset }
        next.custom.remove(at: index)
        next.favorites.remove(id)
        if next.selection == id { next.selection = GridPreset.ruleOfThirds.id }
        try apply(next)
    }

    func setStyle(_ style: GridStyle) throws {
        guard style.isValid else { throw GridEditError.invalidStyle }
        var next = preferences
        next.style = style
        try apply(next)
    }

    private func apply(_ next: GridPreferences) throws {
        guard preferences != next else { return }
        let encoded = try JSONEncoder().encode(next)
        defaults.set(encoded, forKey: Self.preferencesKey)
        preferences = next
        onChange?()
    }
}
