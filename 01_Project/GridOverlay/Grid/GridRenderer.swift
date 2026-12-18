import CoreGraphics
import Foundation

struct GridGeometry {
    var rects: [CGRect] = []
    var path: CGPath?
    var weight: CGFloat = 1

    func redraw(in context: CGContext, dirtyRect: CGRect, color: CGColor) {
        // AppKit clips drawing to the dirty region. Erase the previous layout
        // there before painting the replacement on the transparent canvas.
        context.clear(dirtyRect)
        draw(in: context, color: color)
    }

    func draw(in context: CGContext, color: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.beginPath()
        if let path {
            context.setShouldAntialias(true)
            context.setStrokeColor(color)
            context.setLineWidth(weight)
            context.setLineJoin(.round)
            context.addPath(path)
            context.strokePath()
        } else {
            // One fill makes the opacity at a crossing the same as along a line.
            context.setShouldAntialias(false)
            context.setFillColor(color)
            context.addRects(rects)
            context.fillPath()
        }
    }
}

enum GridRenderer {
    static func geometry(in bounds: CGRect, scale: CGFloat, pattern: GridPattern, weight: Double) -> GridGeometry {
        guard !bounds.isNull, !bounds.isInfinite, bounds.width > 0, bounds.height > 0,
              scale.isFinite, scale > 0, (0.5...8).contains(weight) else { return GridGeometry() }

        func snapped(_ point: CGFloat) -> CGFloat { (point * scale).rounded() / scale }
        let thickness = max(1 / scale, snapped(weight))
        let x = bounds.minX, y = bounds.minY, w = bounds.width, h = bounds.height
        let pixelBounds = CGRect(x: snapped(x), y: snapped(y),
                                 width: snapped(bounds.maxX) - snapped(x), height: snapped(bounds.maxY) - snapped(y))
        var geometry = GridGeometry(weight: thickness)
        func add(_ rect: CGRect) {
            let clipped = rect.intersection(pixelBounds)
            if !clipped.isEmpty { geometry.rects.append(clipped) }
        }
        func origin(at offset: CGFloat, length: CGFloat, minEdge: CGFloat, maxEdge: CGFloat,
                    line: CGFloat, reference: CGFloat) -> CGFloat {
            if offset <= 0 { return minEdge }
            if offset >= length { return maxEdge - line }
            return snapped(reference + offset - line / 2)
        }
        func column(_ offset: CGFloat, width: CGFloat? = nil) {
            let line = width ?? thickness
            let left = origin(at: offset, length: w, minEdge: pixelBounds.minX, maxEdge: pixelBounds.maxX, line: line, reference: x)
            add(CGRect(x: left, y: pixelBounds.minY, width: line, height: pixelBounds.height))
        }
        func row(_ offset: CGFloat, width: CGFloat? = nil) {
            let line = width ?? thickness
            let bottom = origin(at: offset, length: h, minEdge: pixelBounds.minY, maxEdge: pixelBounds.maxY, line: line, reference: y)
            add(CGRect(x: pixelBounds.minX, y: bottom, width: pixelBounds.width, height: line))
        }
        func divisions(rows: Int, columns: Int) {
            for i in 1..<columns { column(w * CGFloat(i) / CGFloat(columns)) }
            for i in 1..<rows { row(h * CGFloat(i) / CGFloat(rows)) }
        }
        func frame(width: CGFloat, height: CGFloat) {
            let left = snapped(bounds.midX - width / 2), bottom = snapped(bounds.midY - height / 2)
            let right = snapped(bounds.midX + width / 2), top = snapped(bounds.midY + height / 2)
            guard right > left, top > bottom else { return }
            // Paint inside the frame so a crop that meets a display edge stays visible.
            let dx = min(thickness, right - left), dy = min(thickness, top - bottom)
            add(CGRect(x: left, y: bottom, width: dx, height: top - bottom))
            add(CGRect(x: right - dx, y: bottom, width: dx, height: top - bottom))
            add(CGRect(x: left, y: bottom, width: right - left, height: dy))
            add(CGRect(x: left, y: top - dy, width: right - left, height: dy))
        }
        switch pattern {
        case .center: divisions(rows: 2, columns: 2)
        case .thirds: divisions(rows: 3, columns: 3)
        case let .divisions(rows, columns):
            if GridPattern.validDivisions(rows: rows, columns: columns) { divisions(rows: rows, columns: columns) }
        case .spacing, .squares:
            let step: CGFloat = pattern == .spacing ? 8 : 64
            func width(at index: Int) -> CGFloat {
                guard pattern == .spacing else { return thickness }
                let minor = min(4, thickness)
                return index.isMultiple(of: 4) ? min(8, max(minor + 1 / scale, minor * 2)) : minor
            }
            for (i, offset) in stride(from: step, to: w, by: step).enumerated() { column(offset, width: width(at: i + 1)) }
            for (i, offset) in stride(from: step, to: h, by: step).enumerated() { row(offset, width: width(at: i + 1)) }
        case let .columns(count, margin, gutter):
            guard ColumnSettings(count: count, margin: margin, gutter: gutter).isValid else { break }
            for edge in trackEdges(length: w, count: count, margin: CGFloat(margin), gutter: CGFloat(gutter)) { column(edge) }
        case let .baseline(step, offset):
            guard BaselineSettings(step: step, offset: offset).isValid else { break }
            let interval = CGFloat(step)
            let line = min(thickness, interval - 1)
            for fromTop in stride(from: CGFloat(offset), to: h, by: interval) {
                if interval - line < 2 {
                    // With less than two points of clearance a half-point edge
                    // can touch both candidate picker rows. Leave one entire
                    // point open even on Retina displays with a heavy stroke.
                    let bottom = floor(bounds.maxY - fromTop - line / 2)
                    add(CGRect(x: pixelBounds.minX, y: bottom, width: pixelBounds.width, height: line))
                } else {
                    row(h - fromTop, width: line)
                }
            }
        case .modular:
            for edge in trackEdges(length: w, count: 6, margin: 24, gutter: 12) { column(edge) }
            for edge in trackEdges(length: h, count: 4, margin: 24, gutter: 12) { row(edge) }
        case .goldenRatio:
            let fraction = (sqrt(5.0) - 1) / 2
            for t in [1 - fraction, fraction] { column(w * t) }
            for t in [1 - fraction, fraction] { row(h * t) }
        case .aspectFrames:
            for ratio: CGFloat in [1, 16 / 9] {
                let height = min(h, w / ratio)
                frame(width: height * ratio, height: height)
            }
        case .safeAreas:
            for fraction: CGFloat in [0.8, 0.9] { frame(width: w * fraction, height: h * fraction) }
        case .triangles, .isometric, .goldenSpiral:
            geometry.path = compositionPath(in: bounds, pattern: pattern)
        }
        return geometry
    }

    /// Keep a usable track when fixed margins and gutters won't fit in a preview.
    private static func trackEdges(length: CGFloat, count: Int, margin: CGFloat, gutter: CGFloat) -> [CGFloat] {
        let fixed = 2 * margin + CGFloat(count - 1) * gutter
        let factor = fixed > 0 ? min(1, max(0, length - CGFloat(count)) / fixed) : 1
        let inset = margin * factor, gap = gutter * factor
        let track = (length - fixed * factor) / CGFloat(count)
        var edges = [inset]
        for i in 0..<count {
            let end = i == count - 1 ? length - inset : inset + CGFloat(i) * (track + gap) + track
            edges.append(end)
            if gap > 0 && i < count - 1 { edges.append(end + gap) }
        }
        return edges
    }

    private static func compositionPath(in bounds: CGRect, pattern: GridPattern) -> CGPath {
        let path = CGMutablePath()
        let w = bounds.width, h = bounds.height
        func segment(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            path.move(to: CGPoint(x: x1, y: y1))
            path.addLine(to: CGPoint(x: x2, y: y2))
        }
        switch pattern {
        case .triangles:
            segment(0, 0, w, h)
            let t = w * w / (w * w + h * h)
            segment(w, 0, t * w, t * h)
            segment(0, h, (1 - t) * w, (1 - t) * h)
        case .isometric:
            // Three families, 60 degrees apart, intersect at the display center.
            let dx: CGFloat = 32
            let slope = 1 / sqrt(3.0)
            let dy = 2 * dx * slope
            let n = Int(ceil(w / (2 * dx)))
            for i in -n...n {
                let x = w / 2 + CGFloat(i) * dx
                segment(x, 0, x, h)
            }
            let m = Int(ceil((h + w * slope) / (2 * dy)))
            for i in -m...m {
                let y = h / 2 + CGFloat(i) * dy
                for direction: CGFloat in [-1, 1] {
                    let rise = direction * w * slope / 2
                    segment(0, y - rise, w, y + rise)
                }
            }
        case .goldenSpiral:
            // Quarter-circle arcs in successive squares of a golden rectangle.
            // Fit the rectangle uniformly so the arcs remain circular on every display.
            let phi = (1 + sqrt(5.0)) / 2
            var remainder = CGRect(x: 0, y: 0, width: phi, height: 1)
            for i in 0..<12 {
                let r = min(remainder.width, remainder.height)
                let center: CGPoint
                let angle: CGFloat
                switch i % 4 {
                case 0:
                    center = CGPoint(x: remainder.minX + r, y: remainder.minY)
                    angle = .pi
                    remainder.origin.x += r
                    remainder.size.width -= r
                case 1:
                    center = CGPoint(x: remainder.minX, y: remainder.maxY - r)
                    angle = .pi / 2
                    remainder.size.height -= r
                case 2:
                    center = CGPoint(x: remainder.maxX - r, y: remainder.maxY)
                    angle = 0
                    remainder.size.width -= r
                default:
                    center = CGPoint(x: remainder.maxX, y: remainder.minY + r)
                    angle = -.pi / 2
                    remainder.origin.y += r
                    remainder.size.height -= r
                }
                path.addArc(center: center, radius: r, startAngle: angle, endAngle: angle - .pi / 2, clockwise: true)
            }
            let portrait = h > w
            let side = min(min(w, h), max(w, h) / phi)
            var fit: CGAffineTransform
            if portrait {
                fit = CGAffineTransform(a: 0, b: side, c: -side, d: 0,
                                        tx: bounds.midX + side / 2, ty: bounds.midY - side * phi / 2)
            } else {
                fit = CGAffineTransform(a: side, b: 0, c: 0, d: side,
                                        tx: bounds.midX - side * phi / 2, ty: bounds.midY - side / 2)
            }
            return path.copy(using: &fit)!
        default: break
        }
        var translation = CGAffineTransform(translationX: bounds.minX, y: bounds.minY)
        return path.copy(using: &translation)!
    }

    static func lineRects(in bounds: CGRect, scale: CGFloat, pattern: GridPattern, weight: Double) -> [CGRect] {
        geometry(in: bounds, scale: scale, pattern: pattern, weight: weight).rects
    }

    static func draw(in context: CGContext, bounds: CGRect, scale: CGFloat, pattern: GridPattern, style: GridStyle) {
        guard style.isValid, style.opacity > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: bounds)
        let guide = geometry(in: bounds, scale: scale, pattern: pattern, weight: style.weight)
        let color = CGColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: style.opacity)
        guide.draw(in: context, color: color)
    }
}
