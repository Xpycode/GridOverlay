import CoreGraphics

/// One integral window frame with pixel-aligned drawing rectangles inside it.
struct GuideStrip {
    let frame: CGRect
    let segments: [CGRect]

    static func layout(lines: [CGRect], on screen: CGRect) -> [GuideStrip] {
        // Frame outlines have partial edges. Keep their panels just as thin as
        // full-length grid lines and remove shared corners before compositing.
        if lines.contains(where: { $0.height != screen.height && $0.width != screen.width }) {
            var result: [GuideStrip] = []
            for (index, line) in lines.enumerated() {
                let pieces = lines[..<index].reduce([line]) { remaining, earlier in
                    remaining.flatMap { $0.subtracting(earlier) }
                }
                if !pieces.isEmpty { result.append(GuideStrip(line: line, pieces: pieces, origin: screen.origin)) }
            }
            return result
        }
        let columns = coalesced(lines.filter { $0.height == screen.height }.sorted { $0.minX < $1.minX }, vertical: true)
        let rows = coalesced(lines.filter { $0.height != screen.height }.sorted { $0.minY < $1.minY }, vertical: false)
        return columns.map { GuideStrip(line: $0, pieces: [$0], origin: screen.origin) }
            + rows.map { row in
                GuideStrip(line: row, pieces: gaps(in: row, between: columns), origin: screen.origin)
            }.filter { !$0.segments.isEmpty }
    }

    init(maskFrame: CGRect, origin: CGPoint) {
        frame = maskFrame.offsetBy(dx: origin.x, dy: origin.y)
        segments = []
    }

    private init(line: CGRect, pieces: [CGRect], origin: CGPoint) {
        let frame = line.offsetBy(dx: origin.x, dy: origin.y).integral
        self.frame = frame
        segments = pieces.map { $0.offsetBy(dx: origin.x - frame.minX, dy: origin.y - frame.minY) }
    }

    // Thick neighboring
    // lines can touch on small displays. Paint their union once at the chosen alpha.
    private static func coalesced(_ lines: [CGRect], vertical: Bool) -> [CGRect] {
        var merged: [CGRect] = []
        for line in lines {
            if let last = merged.last, vertical ? line.minX <= last.maxX : line.minY <= last.maxY {
                merged[merged.count - 1] = last.union(line)
            } else {
                merged.append(line)
            }
        }
        return merged
    }

    private static func gaps(in row: CGRect, between columns: [CGRect]) -> [CGRect] {
        var left = row.minX
        var parts: [CGRect] = []
        for column in columns {
            let end = min(row.maxX, column.minX)
            if end > left { parts.append(CGRect(x: left, y: row.minY, width: end - left, height: row.height)) }
            left = max(left, column.maxX)
        }
        if left < row.maxX {
            parts.append(CGRect(x: left, y: row.minY, width: row.maxX - left, height: row.height))
        }
        return parts
    }
}

private extension CGRect {
    /// Disjoint rectangles left after removing an overlap.
    func subtracting(_ other: CGRect) -> [CGRect] {
        let hole = intersection(other)
        guard !hole.isEmpty else { return [self] }
        return [
            CGRect(x: minX, y: minY, width: width, height: hole.minY - minY),
            CGRect(x: minX, y: hole.maxY, width: width, height: maxY - hole.maxY),
            CGRect(x: minX, y: hole.minY, width: hole.minX - minX, height: hole.height),
            CGRect(x: hole.maxX, y: hole.minY, width: maxX - hole.maxX, height: hole.height)
        ].filter { !$0.isEmpty }
    }
}

/// A dense 8-point grid can have over a thousand lines. Rasterize its coverage
/// once at the display's backing scale; all panels share this single-channel image.
final class GuideMask {
    private let bitmap: CGContext
    private let image: CGImage
    private let scale: CGFloat
    let bounds: CGRect
    private var tiles: [CGRect] = []

    init?(geometry: GridGeometry, size: CGSize, scale: CGFloat) {
        guard size.width > 0, size.height > 0, scale.isFinite, scale > 0 else { return nil }
        bounds = CGRect(origin: .zero, size: size)
        let width = Int(ceil(size.width * scale)), height = Int(ceil(size.height * scale))
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.setFillColor(gray: 0, alpha: 1)
        bitmap.fill(bounds)
        geometry.draw(in: bitmap, color: CGColor(gray: 1, alpha: 1))
        guard let image = bitmap.makeImage() else { return nil }
        self.image = image
        self.bitmap = bitmap
        self.scale = scale

        // Fixed tiles allow the views outside the pointer's tile to stay cached.
        let side = max(512, ceil(size.width / 8), ceil(size.height / 6))
        for y in stride(from: 0 as CGFloat, to: size.height, by: side) {
            for x in stride(from: 0 as CGFloat, to: size.width, by: side) {
                let tile = CGRect(x: x, y: y, width: side, height: side).intersection(bounds)
                let ink = inkBounds(in: tile)
                if !ink.isEmpty { tiles.append(ink) }
            }
        }
    }

    /// The small patch is split into runs of occupied whole points. Empty
    /// points here have no window at all, including during native window picking.
    func patch(near point: CGPoint) -> CGRect {
        let side: CGFloat = 32
        let x = floor(point.x / side) * side, y = floor(point.y / side) * side
        // Keep a margin across cell boundaries while the next pointer sample arrives.
        return CGRect(x: x, y: y, width: side, height: side).insetBy(dx: -8, dy: -8).intersection(bounds)
    }

    func frames(around patch: CGRect) -> [CGRect] {
        var frames = tiles.flatMap { $0.subtracting(patch) }
        guard !patch.isEmpty else { return frames }
        // Join identical runs on consecutive rows into one integral panel.
        var previous: [Range<Int>: Int] = [:]
        for y in Int(patch.minY)..<Int(patch.maxY) {
            var next: [Range<Int>: Int] = [:]
            var x = Int(patch.minX)
            while x < Int(patch.maxX) {
                guard occupied(x: x, y: y) else { x += 1; continue }
                let start = x
                repeat { x += 1 } while x < Int(patch.maxX) && occupied(x: x, y: y)
                let run = start..<x
                if let index = previous[run] {
                    frames[index].size.height += 1
                    next[run] = index
                } else {
                    next[run] = frames.count
                    frames.append(CGRect(x: start, y: y, width: run.count, height: 1))
                }
            }
            previous = next
        }
        return frames
    }

    func slice(in rect: CGRect) -> CGImage? {
        image.cropping(to: CGRect(x: rect.minX * scale, y: CGFloat(image.height) - rect.maxY * scale,
                                  width: rect.width * scale, height: rect.height * scale))
    }

    private func occupied(x: Int, y: Int) -> Bool {
        let data = bitmap.data!.assumingMemoryBound(to: UInt8.self)
        let x0 = Int(CGFloat(x) * scale), x1 = Int(ceil(CGFloat(x + 1) * scale))
        let y0 = Int(CGFloat(y) * scale), y1 = Int(ceil(CGFloat(y + 1) * scale))
        for row in y0..<y1 {
            let offset = (image.height - 1 - row) * bitmap.bytesPerRow
            for col in x0..<x1 where data[offset + col] != 0 { return true }
        }
        return false
    }

    private func inkBounds(in tile: CGRect) -> CGRect {
        let x0 = Int(tile.minX * scale), x1 = Int(ceil(tile.maxX * scale))
        let y0 = Int(tile.minY * scale), y1 = Int(ceil(tile.maxY * scale))
        var left = x1, right = x0, bottom = y1, top = y0
        let data = bitmap.data!.assumingMemoryBound(to: UInt8.self)
        let zeros = [UInt8](repeating: 0, count: x1 - x0)
        for y in y0..<y1 {
            let row = data + (image.height - 1 - y) * bitmap.bytesPerRow
            if memcmp(row + x0, zeros, zeros.count) == 0 { continue }
            bottom = min(bottom, y)
            top = y + 1
            if let first = (x0..<left).first(where: { row[$0] != 0 }) { left = first }
            if let last = (right..<x1).last(where: { row[$0] != 0 }) { right = last + 1 }
        }
        guard right > left, top > bottom else { return .null }
        return CGRect(x: CGFloat(left) / scale, y: CGFloat(bottom) / scale,
                      width: CGFloat(right - left) / scale, height: CGFloat(top - bottom) / scale).integral.intersection(tile)
    }
}

/// The inexpensive full-length strips cover sparse grids. Other layouts need
/// a bounded number of panels and real picker openings near the pointer.
struct GuideSurface {
    let screen: CGRect
    let strips: [GuideStrip]
    let mask: GuideMask?

    init(geometry: GridGeometry, screen: CGRect, scale: CGFloat) {
        self.screen = screen
        if geometry.path == nil, geometry.rects.count <= 128 {
            strips = GuideStrip.layout(lines: geometry.rects, on: screen)
            mask = nil
        } else {
            strips = []
            mask = GuideMask(geometry: geometry, size: screen.size, scale: scale)
        }
    }

    func strips(around patch: CGRect) -> [GuideStrip] {
        guard let mask else { return strips }
        return mask.frames(around: patch).map { GuideStrip(maskFrame: $0, origin: screen.origin) }
    }
}
