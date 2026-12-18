import Foundation
import CoreGraphics

@main
struct GridCheck {
    @MainActor
    static func main() throws {
        checkGeometry()
        checkPixels()
        try checkStorage()
        try checkUpgradeAndFavorites()
        print("Grid checks passed (geometry, compositing, preferences, 0.1 upgrade, favorites, swatches and layout settings).")
    }

    private static func checkGeometry() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 150)
        func rects(_ pattern: GridPattern, scale: CGFloat = 1) -> [CGRect] {
            GridRenderer.lineRects(in: bounds, scale: scale, pattern: pattern, weight: 1)
        }
        let thirds = rects(.thirds)
        precondition(thirds.filter { $0.height == 150 }.map(\.minX) == [100, 200])
        precondition(thirds.filter { $0.width == 300 }.map(\.minY) == [50, 100])
        let center = rects(.center, scale: 2)
        precondition(center.contains(CGRect(x: 149.5, y: 0, width: 1, height: 150)))
        precondition(center.contains(CGRect(x: 0, y: 74.5, width: 300, height: 1)))
        let squares = rects(.squares)
        precondition(squares.filter { $0.height == 150 }.map(\.minX) == [64, 128, 192, 256])
        precondition(squares.filter { $0.width == 300 }.map(\.minY) == [64, 128])
        let custom = rects(.divisions(rows: 4, columns: 1), scale: 2)
        precondition(custom.map(\.minY) == [37, 74.5, 112])
        precondition(custom.allSatisfy { $0.width == 300 && $0.height == 1 })
        let odd = GridRenderer.lineRects(in: CGRect(x: 8, y: 11, width: 103, height: 77),
                                         scale: 2, pattern: .thirds, weight: 1.25)
        precondition(odd.count == 4)
        for rect in odd {
            for edge in [rect.minX, rect.minY, rect.maxX, rect.maxY] {
                precondition((edge * 2).rounded() == edge * 2)
            }
        }
        precondition(rects(.center, scale: 0).isEmpty)
        precondition(rects(.divisions(rows: -1, columns: 100)).isEmpty)
    }

    private static func checkPixels() {
        let size = 16
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let style = GridStyle(red: 1, green: 0, blue: 0, opacity: 0.5, weight: 1)
        for scale in [1, 2] {
            let dimension = size * scale
            let context = CGContext(data: nil, width: dimension, height: dimension,
                                    bitsPerComponent: 8, bytesPerRow: dimension * 4, space: colorSpace,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                CGBitmapInfo.byteOrder32Big.rawValue)!
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            GridRenderer.draw(in: context, bounds: CGRect(x: 0, y: 0, width: size, height: size),
                              scale: CGFloat(scale), pattern: .center, style: style)
            context.flush()
            let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
            func rgba(x: Int, y: Int) -> [UInt8] {
                let start = ((dimension - y - 1) * dimension + x) * 4
                return Array(UnsafeBufferPointer(start: pixels + start, count: 4))
            }
            let first = scale == 1 ? 8 : 15
            for y in 0..<dimension {
                for x in 0..<dimension {
                    let line = (first..<first + scale).contains(x) || (first..<first + scale).contains(y)
                    let sample = rgba(x: x, y: y)
                    if line {
                        precondition((127...128).contains(sample[0]) && sample[3] == sample[0])
                        precondition(sample[1] == 0 && sample[2] == 0)
                    } else {
                        precondition(sample == [0, 0, 0, 0])
                    }
                }
            }
        }
    }

    @MainActor
    private static func checkStorage() throws {
        let suite = "GridOverlay.Checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GridStore(defaults: defaults)
        let builtInCount = store.presets.count
        precondition(store.selectedPreset.pattern == .thirds && store.presets.allSatisfy { !$0.isCustom })
        var notifications = 0
        store.onChange = { notifications += 1 }
        try store.select(id: store.presets[2].id)
        try store.saveCustom(name: "  Mobile  ", rows: 4, columns: 2)
        let id = store.selectedPreset.id
        precondition(store.selectedPreset.name == "Mobile" && store.selectedPreset.isCustom)
        try store.saveCustom(id: id, name: "Compact", rows: 5, columns: 3)
        let style = GridStyle(red: 0.1, green: 0.9, blue: 0.4, opacity: 0.45, weight: 1.5)
        try store.setStyle(style)
        let restored = GridStore(defaults: UserDefaults(suiteName: suite)!)
        precondition(restored.style == style && restored.presets.count == builtInCount + 1)
        precondition(restored.selectedPreset.name == "Compact" && restored.selectedPreset.id == id)
        precondition(restored.selectedPreset.pattern == .divisions(rows: 5, columns: 3))
        precondition(notifications == 4)
        func mustReject(_ operation: () throws -> Void) {
            do {
                try operation()
                preconditionFailure("An invalid edit succeeded.")
            } catch {}
        }
        let before = defaults.persistentDomain(forName: suite)! as NSDictionary
        mustReject { try store.select(id: "missing") }
        mustReject { try store.saveCustom(name: " ", rows: 3, columns: 3) }
        mustReject { try store.saveCustom(name: "compact", rows: 3, columns: 3) }
        mustReject { try store.saveCustom(id: id, name: "Compact", rows: 0, columns: 12) }
        mustReject { try store.deleteCustom(id: store.presets[0].id) }
        var invalidStyle = style
        invalidStyle.opacity = .nan
        mustReject { try store.setStyle(invalidStyle) }
        precondition(notifications == 4 && store.style == style)
        precondition(before.isEqual(to: defaults.persistentDomain(forName: suite)!))
        let key = GridStore.preferencesKey
        let savedData = defaults.data(forKey: key)!
        var damaged = try JSONSerialization.jsonObject(with: savedData) as! [String: Any]
        var entries = damaged["custom"] as! [Any]
        entries.insert(["name": "Incomplete"], at: 0)
        damaged["custom"] = entries
        damaged["style"] = "Unreadable"
        let damagedData = try JSONSerialization.data(withJSONObject: damaged)
        defaults.set(damagedData, forKey: key)
        let partial = GridStore(defaults: defaults)
        precondition(partial.style == .standard && partial.selectedPreset == restored.selectedPreset)
        precondition(defaults.data(forKey: key) == damagedData)

        try store.deleteCustom(id: id)
        precondition(store.selectedPreset.pattern == .thirds && store.presets.count == builtInCount)

        let malformed = Data([0xFF, 0xC0])
        defaults.set(malformed, forKey: key)
        let recovered = GridStore(defaults: defaults)
        precondition(recovered.presets.count == builtInCount && recovered.selectedPreset.pattern == .thirds)
        precondition(defaults.data(forKey: key) == malformed)
    }

    @MainActor
    private static func checkUpgradeAndFavorites() throws {
        let suite = "GridOverlay.Upgrade.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID().uuidString
        let old: [String: Any] = [
            "selection": id, "custom": [["id": id, "name": "Baseline", "columns": 2, "rows": 3]],
            "style": ["red": 0.12, "green": 0.32, "blue": 0.52, "opacity": 0.36, "weight": 2.5]
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: old), forKey: GridStore.preferencesKey)
        let store = GridStore(defaults: defaults)
        precondition(store.selectedPreset.id == id && store.selectedPreset.isCustom)
        precondition(store.presets.filter { $0.name == "Baseline" }.count == 2)
        try store.saveCustom(id: id, name: "Baseline", rows: 4, columns: 4)
        let cycle = ["center", "spacing", "columns", "baseline"]
        precondition(store.favoritePresets.map(\.id) == cycle)
        for (index, expected) in (cycle + ["center"]).enumerated() {
            let selection = try store.selectNextFavorite()
            precondition(store.selectedPreset.id == expected)
            precondition(selection == GridCycleSelection(name: store.selectedPreset.name,
                                                         position: index % cycle.count + 1, total: cycle.count))
        }
        try store.setFavorite(id: id, included: true)
        try store.select(id: "baseline")
        let custom = try store.selectNextFavorite()
        precondition(custom == GridCycleSelection(name: "Baseline", position: 5, total: 5))
        precondition(store.selectedPreset.id == id)
        let previousStyle = store.style
        precondition(previousStyle == GridStyle(red: 0.12, green: 0.32, blue: 0.52, opacity: 0.36, weight: 2.5))
        let swatches: [(GridLineColor, [Double])] = [
            (.blue, [0, 0.53, 1]), (.white, [1, 1, 1]), (.black, [0, 0, 0]), (.red, [1, 0, 0])
        ]
        for (color, rgb) in swatches {
            let style = color.applying(to: previousStyle)
            precondition([style.red, style.green, style.blue] == rgb)
            precondition(style.isValid && style.weight == 2.5 && style.opacity == 0.36)
            try store.setStyle(style)
        }
        try store.setColumns(count: 6, margin: 20, gutter: 10)
        try store.setBaseline(step: 17, offset: 23)
        let restored = GridStore(defaults: defaults)
        precondition(restored.isFavorite(id: id) && restored.selectedPreset.id == id)
        try restored.select(id: "columns")
        precondition(restored.selectedPreset.pattern == .columns(count: 6, margin: 20, gutter: 10))
        try restored.select(id: "baseline")
        precondition(restored.selectedPreset.pattern == .baseline(step: 17, offset: 23))
        try restored.deleteCustom(id: id)
        precondition(!restored.isFavorite(id: id))
        for preset in restored.favoritePresets { try restored.setFavorite(id: preset.id, included: false) }
        let empty = try restored.selectNextFavorite()
        precondition(empty == nil)
        precondition(restored.selectedPreset.id == "baseline" && GridStore(defaults: defaults).favoritePresets.isEmpty)
        try restored.setFavorite(id: "columns", included: true)
        for _ in 0..<2 {
            let only = try restored.selectNextFavorite()
            precondition(only == GridCycleSelection(name: "6 Columns", position: 1, total: 1))
        }
    }
}
