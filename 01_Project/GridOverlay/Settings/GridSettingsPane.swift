import AppKit

@MainActor
final class GridSettingsPane: NSView {
    private let store: GridStore
    private let picker = NSPopUpButton()
    private let preview = GridPreview()
    private lazy var favorite = NSButton(checkboxWithTitle: "Include in Next Grid", target: self,
                                         action: #selector(changeFavorite))
    private let count = GridIntegerControl(title: "Column count", range: 1...64)
    private let margin = GridIntegerControl(title: "Side margins (pt)", range: 0...256)
    private let gutter = GridIntegerControl(title: "Gutter width (pt)", range: 0...256)
    private let step = GridIntegerControl(title: "Baseline step (pt)", range: 2...256)
    private let offset = GridIntegerControl(title: "Offset from top (pt)", range: 0...512)
    private lazy var columnControls = NSStackView(views: [count, margin, gutter])
    private lazy var baselineControls = NSStackView(views: [step, offset])
    private lazy var editButton = NSButton(title: "Edit…", target: self, action: #selector(editLayout))
    private lazy var deleteButton = NSButton(title: "Delete…", target: self, action: #selector(deleteLayout))
    private var displayedPresets: [GridPreset] = []
    private var editor: LayoutEditor?

    init(store: GridStore) {
        self.store = store
        super.init(frame: .zero)
        picker.target = self
        picker.action = #selector(selectLayout)
        picker.setAccessibilityLabel("Grid layout")
        picker.widthAnchor.constraint(equalToConstant: 272).isActive = true
        (picker.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail

        let addButton = NSButton(title: "New Layout…", target: self, action: #selector(newLayout))
        let actions = NSStackView(views: [addButton, editButton, deleteButton])
        actions.spacing = 8
        let form = NSGridView(views: [
            [NSTextField(labelWithString: "Layout"), picker],
            [NSGridCell.emptyContentView, favorite],
            [NSGridCell.emptyContentView, actions]
        ])
        form.xPlacement = .leading
        form.yPlacement = .center
        form.rowSpacing = 10
        form.columnSpacing = 12

        for control in [count, margin, gutter] {
            control.onChange = { [weak self] in self?.changeColumns() }
        }
        for control in [step, offset] {
            control.onChange = { [weak self] in self?.changeBaseline() }
        }
        columnControls.spacing = 20
        baselineControls.spacing = 20
        let column = settingsColumn(in: self, views: [form, columnControls, baselineControls, preview])
        column.detachesHiddenViews = true
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalTo: column.widthAnchor),
            preview.heightAnchor.constraint(equalToConstant: 150)
        ])
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    func refresh() {
        let presets = store.presets
        if presets != displayedPresets {
            picker.removeAllItems()
            let firstCustomID = presets.first(where: { $0.isCustom })?.id
            for preset in presets {
                if preset.id == firstCustomID {
                    picker.menu?.addItem(.separator())
                }
                let item = NSMenuItem(title: preset.name, action: nil, keyEquivalent: "")
                item.representedObject = preset.id
                picker.menu?.addItem(item)
            }
            displayedPresets = presets
        }
        let selected = store.selectedPreset
        picker.selectItem(at: picker.indexOfItem(withRepresentedObject: selected.id))
        favorite.state = store.isFavorite(id: selected.id) ? .on : .off
        if case let .columns(count, margin, gutter) = selected.pattern {
            self.count.value = count
            self.margin.value = margin
            self.gutter.value = gutter
            columnControls.isHidden = false
        } else {
            columnControls.isHidden = true
        }
        if case let .baseline(step, offset) = selected.pattern {
            self.step.value = step
            self.offset.value = offset
            baselineControls.isHidden = false
        } else {
            baselineControls.isHidden = true
        }
        editButton.isEnabled = selected.isCustom
        deleteButton.isEnabled = selected.isCustom
        preview.update(pattern: selected.pattern, style: store.style, description: selected.name)
        editor?.refreshPreview()
    }

    @objc private func selectLayout() {
        guard let id = picker.selectedItem?.representedObject as? String else { return }
        apply { try store.select(id: id) }
    }

    @objc private func changeFavorite() {
        apply { try store.setFavorite(id: store.selectedPreset.id, included: favorite.state == .on) }
    }

    private func changeColumns() {
        guard case .columns = store.selectedPreset.pattern else { return }
        apply { try store.setColumns(count: count.value, margin: margin.value, gutter: gutter.value) }
    }

    private func changeBaseline() {
        guard case .baseline = store.selectedPreset.pattern else { return }
        apply { try store.setBaseline(step: step.value, offset: offset.value) }
    }

    private func apply(_ edit: () throws -> Void) {
        do { try edit() }
        catch {
            refresh()
            window?.presentError(error)
        }
    }

    @objc private func newLayout() { showEditor(preset: nil) }
    @objc private func editLayout() { showEditor(preset: store.selectedPreset) }

    private func showEditor(preset: GridPreset?) {
        guard let window, editor == nil else { return }
        let editor = LayoutEditor(store: store, preset: preset)
        self.editor = editor
        window.beginSheet(editor.panel) { [weak self] _ in self?.editor = nil }
    }

    @objc private func deleteLayout() {
        guard let window else { return }
        let selected = store.selectedPreset
        guard selected.isCustom else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(selected.name)”?"
        alert.informativeText = "This custom layout will be removed from your saved grids."
        let delete = alert.addButton(withTitle: "Delete")
        delete.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            do { try self.store.deleteCustom(id: selected.id) }
            catch { self.window?.presentError(error) }
        }
    }
}

@MainActor
private final class GridIntegerControl: NSStackView {
    private let field = NSTextField()
    private let stepper = NSStepper()
    var onChange: (() -> Void)?

    var value: Int {
        get { stepper.integerValue }
        set {
            stepper.integerValue = newValue
            if field.integerValue != newValue { field.integerValue = newValue }
        }
    }

    init(title: String, range: ClosedRange<Int>) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 4
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.allowsFloats = false
        formatter.minimum = NSNumber(value: range.lowerBound)
        formatter.maximum = NSNumber(value: range.upperBound)
        field.formatter = formatter
        field.integerValue = range.lowerBound
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 54).isActive = true
        field.cell?.sendsActionOnEndEditing = true
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        stepper.valueWraps = false
        stepper.integerValue = range.lowerBound
        for control in [field as NSControl, stepper] {
            control.target = self
            control.action = #selector(changed(_:))
            control.setAccessibilityLabel(title)
            control.toolTip = "\(title), \(range.lowerBound)–\(range.upperBound)"
        }
        let inputs = NSStackView(views: [field, stepper])
        inputs.spacing = 2
        addArrangedSubview(NSTextField(labelWithString: title))
        addArrangedSubview(inputs)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func changed(_ sender: NSControl) {
        value = sender.integerValue
        field.integerValue = value
        onChange?()
    }
}

@MainActor
private final class LayoutEditor: NSObject, NSTextFieldDelegate {
    let panel: NSPanel
    private let store: GridStore
    private let presetID: String?
    private let nameField = NSTextField()
    private let rowsField = NSTextField()
    private let columnsField = NSTextField()
    private let preview = GridPreview()
    private let message = NSTextField(wrappingLabelWithString: "")

    init(store: GridStore, preset: GridPreset?) {
        self.store = store
        presetID = preset?.id
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 330),
                        styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        let title = preset == nil ? "New Layout" : "Edit Layout"
        panel.title = title
        panel.isReleasedWhenClosed = false
        let content = NSView()
        panel.contentView = content

        nameField.stringValue = preset?.name ?? ""
        nameField.placeholderString = "Layout name"
        let divisions: (rows: Int, columns: Int)
        if case let .divisions(rows, columns) = preset?.pattern {
            divisions = (rows, columns)
        } else {
            divisions = (3, 3)
        }
        rowsField.stringValue = String(divisions.rows)
        columnsField.stringValue = String(divisions.columns)
        for (field, label) in [(nameField, "Layout name"), (rowsField, "Rows"), (columnsField, "Columns")] {
            field.setAccessibilityLabel(label)
            field.delegate = self
        }
        nameField.widthAnchor.constraint(equalToConstant: 294).isActive = true
        for field in [rowsField, columnsField] {
            field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        }
        let dimensions = NSStackView(views: [rowsField, NSTextField(labelWithString: "Columns"), columnsField])
        dimensions.spacing = 10
        let form = NSGridView(views: [
            [NSTextField(labelWithString: "Name"), nameField],
            [NSTextField(labelWithString: "Rows"), dimensions]
        ])
        form.xPlacement = .leading
        form.column(at: 0).xPlacement = .trailing
        form.yPlacement = .center
        form.columnSpacing = 10
        form.rowSpacing = 10

        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        message.textColor = .systemRed
        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        message.maximumNumberOfLines = 0
        let column = settingsColumn(in: content, views: [heading, form, preview, message])
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1B}"
        let save = NSButton(title: "Save", target: self, action: #selector(save))
        save.keyEquivalent = "\r"
        let actions = NSStackView(views: [cancel, save])
        actions.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(actions)
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalTo: column.widthAnchor),
            preview.heightAnchor.constraint(equalToConstant: 84),
            message.widthAnchor.constraint(equalTo: column.widthAnchor),
            actions.topAnchor.constraint(greaterThanOrEqualTo: column.bottomAnchor, constant: 8),
            actions.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            actions.trailingAnchor.constraint(equalTo: column.trailingAnchor)
        ])
        panel.initialFirstResponder = nameField
        nameField.nextKeyView = rowsField
        rowsField.nextKeyView = columnsField
        columnsField.nextKeyView = cancel
        cancel.nextKeyView = save
        save.nextKeyView = nameField
        refreshPreview()
    }

    private var dimensions: (rows: Int, columns: Int)? {
        guard let rows = Int(rowsField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              let columns = Int(columnsField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              GridPattern.validDivisions(rows: rows, columns: columns) else { return nil }
        return (rows, columns)
    }

    func refreshPreview() {
        if let dimensions {
            preview.update(pattern: .divisions(rows: dimensions.rows, columns: dimensions.columns),
                           style: store.style, description: "\(dimensions.rows) rows, \(dimensions.columns) columns")
        }
        preview.alphaValue = dimensions == nil ? 0.3 : 1
    }

    func controlTextDidChange(_ notification: Notification) {
        message.stringValue = ""
        refreshPreview()
    }

    @objc private func cancel() {
        panel.sheetParent?.endSheet(panel, returnCode: .cancel)
    }

    @objc private func save() {
        do {
            guard let dimensions else { throw GridEditError.invalidDivisions }
            try store.saveCustom(id: presetID, name: nameField.stringValue, rows: dimensions.rows,
                                 columns: dimensions.columns)
            panel.sheetParent?.endSheet(panel, returnCode: .OK)
        } catch {
            message.stringValue = error.localizedDescription
            NSAccessibility.post(element: panel, notification: .announcementRequested,
                                 userInfo: [.announcement: message.stringValue,
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }
}
