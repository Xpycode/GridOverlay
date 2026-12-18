import AppKit

@MainActor
final class CycleIndicator {
    private let panel = GuidePanel(frame: .zero)
    private let name = NSTextField(labelWithString: "")
    private let counter = NSTextField(labelWithString: "")
    private let stack: NSStackView
    private var dismissal: Task<Void, Never>?

    init() {
        name.font = .systemFont(ofSize: 15, weight: .semibold)
        name.textColor = .white
        name.maximumNumberOfLines = 1
        name.lineBreakMode = .byTruncatingTail
        counter.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        counter.textColor = NSColor(white: 0.88, alpha: 1)
        counter.setContentCompressionResistancePriority(.required, for: .horizontal)

        stack = NSStackView(views: [name, counter])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.setVisibilityPriority(.mustHold, for: name)
        stack.setVisibilityPriority(.mustHold, for: counter)
        stack.spacing = 7
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        stack.wantsLayer = true
        stack.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.94).cgColor
        stack.layer?.cornerRadius = 9
        panel.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        panel.contentView = stack
    }

    func show(_ selection: GridCycleSelection, on screen: NSScreen) {
        dismissal?.cancel()
        name.stringValue = selection.name
        counter.stringValue = "·  \(selection.position)/\(selection.total)"

        let visible = screen.visibleFrame
        let insets = stack.edgeInsets
        let width = min(visible.width - 24, ceil(name.intrinsicContentSize.width + counter.intrinsicContentSize.width
                                                 + stack.spacing + insets.left + insets.right))
        let height = ceil(max(name.intrinsicContentSize.height, counter.intrinsicContentSize.height)
                          + insets.top + insets.bottom)
        let centerX = min(max(screen.frame.midX, visible.minX + width / 2), visible.maxX - width / 2)
        let top = min(visible.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        let frame = CGRect(x: (centerX - width / 2).rounded(), y: top - height - 12,
                           width: width, height: height)
        panel.setFrame(frame, display: true)
        panel.present()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.panel.orderOut(nil)
        }
    }

    func dismiss() {
        dismissal?.cancel()
        dismissal = nil
        panel.orderOut(nil)
    }
}
