import AppKit

@MainActor
final class AppearanceSettingsPane: NSView {
    private let store: GridStore
    private let well = NSColorWell()
    private let weight = NSSlider()
    private let opacity = NSSlider()
    private let weightValue = NSTextField(labelWithString: "")
    private let opacityValue = NSTextField(labelWithString: "")
    private let preview = GridPreview()

    init(store: GridStore) {
        self.store = store
        super.init(frame: .zero)
        well.supportsAlpha = false
        well.target = self
        well.action = #selector(changeColor)
        well.setAccessibilityLabel("Line color")
        well.widthAnchor.constraint(equalToConstant: 54).isActive = true
        well.heightAnchor.constraint(equalToConstant: 25).isActive = true

        weight.minValue = 0.5
        weight.maxValue = 8
        opacity.minValue = 0
        opacity.maxValue = 100
        for (slider, title) in [(weight, "Line weight"), (opacity, "Opacity")] {
            slider.target = self
            slider.action = #selector(changeSlider(_:))
            slider.isContinuous = true
            slider.widthAnchor.constraint(equalToConstant: 206).isActive = true
            slider.setAccessibilityLabel(title)
        }
        for label in [weightValue, opacityValue] {
            label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
        let form = NSGridView(views: [
            [NSTextField(labelWithString: "Line color"), well, NSGridCell.emptyContentView],
            [NSTextField(labelWithString: "Line weight"), weight, weightValue],
            [NSTextField(labelWithString: "Opacity"), opacity, opacityValue]
        ])
        form.rowSpacing = 10
        form.columnSpacing = 12
        form.column(at: 0).xPlacement = .trailing
        form.xPlacement = .leading
        form.yPlacement = .center
        let column = settingsColumn(in: self, views: [form, preview])
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalTo: column.widthAnchor),
            preview.heightAnchor.constraint(equalToConstant: 116)
        ])
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    func refresh() {
        let style = store.style
        let color = NSColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: 1)
        if well.color != color { well.color = color }
        weight.doubleValue = style.weight
        opacity.doubleValue = style.opacity * 100
        weightValue.stringValue = "\(style.weight.formatted(.number.precision(.fractionLength(0...2)))) pt"
        opacityValue.stringValue = style.opacity.formatted(.percent.precision(.fractionLength(0)))
        weight.setAccessibilityValueDescription(weightValue.stringValue)
        opacity.setAccessibilityValueDescription(opacityValue.stringValue)
        preview.update(pattern: store.selectedPreset.pattern, style: style, description: store.selectedPreset.name)
    }

    func showColorPicker() {
        well.activate(true)
        NSColorPanel.shared.makeKeyAndOrderFront(nil)
    }

    func dismissColorPanel() {
        guard well.isActive else { return }
        well.deactivate()
        NSColorPanel.shared.orderOut(nil)
    }

    @objc private func changeColor() {
        guard let color = well.color.usingColorSpace(.sRGB) else {
            refresh()
            return
        }
        var style = store.style
        style.red = color.redComponent
        style.green = color.greenComponent
        style.blue = color.blueComponent
        apply(style)
    }

    @objc private func changeSlider(_ sender: NSSlider) {
        var style = store.style
        if sender === weight {
            style.weight = (weight.doubleValue * 2).rounded() / 2
            weight.doubleValue = style.weight
        } else {
            style.opacity = opacity.doubleValue.rounded() / 100
            opacity.doubleValue = style.opacity * 100
        }
        apply(style)
    }

    private func apply(_ style: GridStyle) {
        do { try store.setStyle(style) }
        catch {
            refresh()
            window?.presentError(error)
        }
    }
}
