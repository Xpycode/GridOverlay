import CoreGraphics
import Foundation

// Assemble the same frames, masks and local rectangles used by the overlay.
@main
struct OverlayCheck {
    @MainActor
    static func main() {
        let screen = CGRect(x: -641, y: 37, width: 641, height: 480)
        let patterns: [GridPattern] = [.center, .thirds, .squares, .divisions(rows: 64, columns: 64),
            .spacing, .baseline(step: 2, offset: 1), .columns(count: 12, margin: 16, gutter: 8),
            .modular, .goldenRatio, .goldenSpiral, .triangles, .isometric, .aspectFrames, .safeAreas]
        for scale: CGFloat in [1, 2] {
            for pattern in patterns {
                for weight in [0.5, 1, 8] {
                    compare(screen: screen, scale: scale, pattern: pattern, weight: weight)
                }
            }
        }
        checkGeometry()
        checkCompositionPaths()
        checkPackedBaselines()
        checkLargeDisplay()
        checkCanvasSwitches()
        checkPickerExclusion()
        print("Overlay checks passed (composited bitmaps, canvas redraws, guide dimensions, pointer openings, 6K panel counts and picker exclusion results).")
    }

    @MainActor
    static func checkPickerExclusion() {
        var exclusion = GuidePickerExclusion()
        var calls: [CGWindowID] = []
        var succeeds = true
        let setter: (CGWindowID, CFString, CFBoolean) -> Bool = { id, key, value in
            precondition(key as String == "IgnoreForScreencaptureWindowSelection")
            precondition(CFBooleanGetValue(value))
            calls.append(id)
            return succeeds
        }

        for invalidNumber in [-1, 0, Int(UInt32.max) + 1] {
            precondition(!exclusion.apply(to: invalidNumber, using: setter))
        }
        precondition(calls.isEmpty)

        precondition(!exclusion.apply(to: 42, using: nil))
        precondition(exclusion.apply(to: 42, using: setter))
        precondition(exclusion.apply(to: 42, using: setter))
        precondition(calls == [42], "A valid window ID needs one successful request")

        succeeds = false
        precondition(!exclusion.apply(to: 83, using: setter))
        succeeds = true
        precondition(exclusion.apply(to: 83, using: setter))
        precondition(exclusion.apply(to: 83, using: setter))
        precondition(calls == [42, 83, 83], "A replacement window ID needs a retry after failure")

        precondition(!exclusion.apply(to: 0, using: setter))
        precondition(!exclusion.apply(to: 83, using: nil), "An invalidated ID must be confirmed again")
    }

    static func checkCanvasSwitches() {
        let bounds = CGRect(x: 0, y: 0, width: 641, height: 480)
        let style = GridStyle.standard
        let color = CGColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: style.opacity)
        for scale: CGFloat in [1, 2] {
            func bitmap() -> CGContext {
                let context = CGContext(data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale),
                                        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.scaleBy(x: scale, y: scale)
                return context
            }
            let canvas = bitmap()
            let patterns: [GridPattern] = [.spacing, .center, .isometric, .baseline(step: 8, offset: 0), .thirds, .spacing]
            for pattern in patterns {
                let next = GridRenderer.geometry(in: bounds, scale: scale, pattern: pattern, weight: style.weight)
                next.redraw(in: canvas, dirtyRect: bounds, color: color)
                let reference = bitmap()
                GridRenderer.draw(in: reference, bounds: bounds, scale: scale, pattern: pattern, style: style)
                canvas.flush()
                reference.flush()
                precondition(memcmp(canvas.data!, reference.data!, canvas.height * canvas.bytesPerRow) == 0,
                             "Switching left stale or missing pixels for \(pattern) at \(scale)×")
            }
        }
    }

    static func checkGeometry() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 160)
        for scale: CGFloat in [1, 2] {
            func lines(_ pattern: GridPattern) -> [CGRect] {
                GridRenderer.lineRects(in: bounds, scale: scale, pattern: pattern, weight: 1)
            }
            let spacing = lines(.spacing).filter { $0.height == bounds.height }
            precondition(spacing.prefix(8).map(\.width) == [1, 1, 1, 2, 1, 1, 1, 2])
            let columns = lines(.columns(count: 3, margin: 30, gutter: 15))
            let positions = [30, 100, 115, 185, 200, 270].map(CGFloat.init(integerLiteral:))
            precondition(zip(columns, positions).allSatisfy { abs($0.midX - $1) <= 0.5 / scale } && columns.count == 6)
            let edges = lines(.columns(count: 1, margin: 0, gutter: 0))
            precondition(edges.count == 2 && edges[0].minX == 0 && edges[1].maxX == bounds.maxX)
            let baseline = lines(.baseline(step: 12, offset: 3))
            precondition(baseline.allSatisfy { $0.width == 300 } && abs(baseline[0].midY - 157) <= 0.5 / scale)
            precondition(baseline[0].minY - baseline[1].minY == 12)
            precondition(lines(.baseline(step: 8, offset: 0))[0].maxY == bounds.maxY)
            precondition(lines(.baseline(step: 8, offset: 200)).isEmpty)
            precondition(lines(.goldenRatio).count == 4 && abs(lines(.goldenRatio)[0].midX - 114.59) <= 0.6)
            precondition(lines(.modular).count == 20)
            precondition(lines(.safeAreas).contains { $0.minX == 30 && $0.minY == 16 && $0.height == 128 })
            precondition(lines(.aspectFrames).contains { $0.minX == 70 && $0.minY == 0 && $0.height == 160 })
            precondition(GuideSurface(geometry: GridRenderer.geometry(in: bounds, scale: scale, pattern: .safeAreas, weight: 1),
                                      screen: bounds, scale: scale).strips.count == 8)
            for pattern: GridPattern in [.modular, .columns(count: 64, margin: 256, gutter: 256), .aspectFrames, .safeAreas] {
                let tiny = CGRect(x: 4, y: 8, width: 3, height: 2)
                let rects = GridRenderer.lineRects(in: tiny, scale: scale, pattern: pattern, weight: 8)
                precondition(!rects.isEmpty && rects.allSatisfy { tiny.contains($0) })
            }
        }
    }

    static func checkCompositionPaths() {
        let phi = (1 + sqrt(5.0)) / 2
        for size in [CGSize(width: 800, height: 210), CGSize(width: 190, height: 501)] {
            let bounds = CGRect(origin: CGPoint(x: 8, y: 7), size: size)
            let spiral = GridRenderer.geometry(in: bounds, scale: 2, pattern: .goldenSpiral, weight: 1).path!
            let box = spiral.boundingBoxOfPath
            let portrait = size.height > size.width
            let ratio = portrait ? box.height / box.width : box.width / box.height
            precondition(abs(ratio - phi) < 0.0001)
            precondition(abs(box.midX - bounds.midX) < 0.0001 && abs(box.midY - bounds.midY) < 0.0001)
            var start: CGPoint?
            spiral.applyWithBlock { element in
                if start == nil && element.pointee.type == .moveToPoint { start = element.pointee.points[0] }
            }
            precondition(abs(start!.x - (portrait ? box.maxX : box.minX)) < 0.0001)
            precondition(abs(start!.y - box.minY) < 0.0001)
            precondition(box.insetBy(dx: box.width / 5, dy: box.height / 5).contains(spiral.currentPoint))

            let triangles = GridRenderer.geometry(in: bounds, scale: 2, pattern: .triangles, weight: 1).path!
            var previous = CGPoint.zero
            var directions: [CGVector] = []
            triangles.applyWithBlock { element in
                let point = element.pointee.points[0]
                if element.pointee.type == .addLineToPoint {
                    directions.append(CGVector(dx: point.x - previous.x, dy: point.y - previous.y))
                }
                previous = point
            }
            precondition(directions.count == 3)
            for perpendicular in directions.suffix(2) {
                precondition(abs(directions[0].dx * perpendicular.dx + directions[0].dy * perpendicular.dy) < 0.0001)
            }
        }
    }

    static func checkPackedBaselines() {
        let bounds = CGRect(x: 0, y: 0, width: 320, height: 900)
        for scale: CGFloat in [1, 2] {
            for weight in [0.5, 1, 1.5, 8] {
                for offset in [0, 1] {
                    let guide = GridRenderer.geometry(in: bounds, scale: scale,
                                                      pattern: .baseline(step: 2, offset: offset), weight: weight)
                    let surface = GuideSurface(geometry: guide, screen: bounds, scale: scale)
                    let mask = surface.mask!
                    // Sample the top as well as an interior patch to catch
                    // edge-clamping that accidentally joins the first two strokes.
                    for point in [CGPoint(x: 73, y: 899), CGPoint(x: 73, y: 364)] {
                        let patch = mask.patch(near: point)
                        let frames = mask.frames(around: patch)
                        for y in stride(from: Int(patch.minY), to: Int(patch.maxY) - 1, by: 2) {
                            let covered = [y, y + 1].map { row in
                                let cell = CGRect(x: point.x, y: CGFloat(row), width: 1, height: 1)
                                return frames.contains { !$0.intersection(cell).isEmpty }
                            }
                            precondition(covered.filter { $0 }.count == 1, "Packed baseline lost its picker opening")
                        }
                    }
                }
            }
        }
    }

    static func checkLargeDisplay() {
        let screen = CGRect(x: 0, y: 0, width: 3008, height: 1692)
        for pattern: GridPattern in [.spacing, .baseline(step: 4, offset: 2), .isometric, .goldenSpiral] {
            let guide = GridRenderer.geometry(in: screen, scale: 2, pattern: pattern, weight: 1)
            let surface = GuideSurface(geometry: guide, screen: screen, scale: 2)
            let mask = surface.mask!
            for point in [CGPoint(x: 11, y: 11), CGPoint(x: 1531, y: 1019), CGPoint(x: 3003, y: 1683)] {
                let patch = mask.patch(near: point)
                let frames = mask.frames(around: patch)
                precondition(frames.count <= 128 && !frames.contains(screen))
                let hasOpening = (Int(patch.minX)..<Int(patch.maxX)).contains { x in
                    (Int(patch.minY)..<Int(patch.maxY)).contains { y in
                        !frames.contains { $0.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) }
                    }
                }
                precondition(hasOpening, "Pointer patch covered at \(point), \(pattern)")
                if pattern == .spacing {
                    precondition(!frames.contains { $0.contains(point) })
                }
            }
        }
    }

    static func compare(screen: CGRect, scale: CGFloat, pattern: GridPattern, weight: Double) {
        let bounds = CGRect(origin: .zero, size: screen.size)
        let style = GridStyle(red: 0.24, green: 0.63, blue: 1, opacity: 0.5, weight: weight)
        let width = Int(screen.width * scale), height = Int(screen.height * scale)
        let color = CGColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: style.opacity)
        func bitmap() -> CGContext {
            let context = CGContext(data: nil, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.scaleBy(x: scale, y: scale)
            return context
        }
        let reference = bitmap()
        GridRenderer.draw(in: reference, bounds: bounds, scale: scale, pattern: pattern, style: style)
        let assembled = bitmap()
        let geometry = GridRenderer.geometry(in: bounds, scale: scale, pattern: pattern, weight: weight)
        let surface = GuideSurface(geometry: geometry, screen: screen, scale: scale)
        let patch = surface.mask?.patch(near: CGPoint(x: 205, y: 248)) ?? .null
        assembled.setShouldAntialias(false)
        assembled.interpolationQuality = .none
        assembled.setFillColor(color)
        let strips = surface.strips(around: patch)
        precondition(Set(strips.map { $0.frame }).count == strips.count)
        for strip in strips {
            precondition(strip.frame == strip.frame.integral && screen.contains(strip.frame))
            let localBounds = CGRect(origin: .zero, size: strip.frame.size)
            precondition(strip.segments.allSatisfy(localBounds.contains))
            assembled.saveGState()
            let local = strip.frame.offsetBy(dx: -screen.minX, dy: -screen.minY)
            assembled.translateBy(x: local.minX, y: local.minY)
            if let mask = surface.mask {
                assembled.clip(to: localBounds, mask: mask.slice(in: local)!)
                assembled.fill(localBounds)
            } else {
                assembled.fill(strip.segments)
            }
            assembled.restoreGState()
        }
        assembled.flush()
        reference.flush()
        let count = width * height * 4
        if memcmp(assembled.data!, reference.data!, count) != 0 {
            // Coverage goes through an 8-bit grayscale image before applying
            // the style, introducing one extra rounding on antialiased pixels.
            let a = assembled.data!.assumingMemoryBound(to: UInt8.self)
            let b = reference.data!.assumingMemoryBound(to: UInt8.self)
            for i in 0..<count where abs(Int(a[i]) - Int(b[i])) > (geometry.path == nil ? 0 : 1) {
                preconditionFailure("Mismatch at byte \(i): \(a[i]) vs \(b[i]), \(scale)×, \(weight) pt, \(pattern)")
            }
        }
    }
}
