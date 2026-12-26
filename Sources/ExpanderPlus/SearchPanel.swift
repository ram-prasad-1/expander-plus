import AppKit
import ExpanderCore

enum Choice {
    case item(SearchItem)
    case text(String)
}

enum Theme {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }

    static let background = dynamic(0xF5EEDF, 0x1C1C1E)
    static let fieldFill = dynamic(0xFFFAF0, 0x111112)
    static let text = dynamic(0x403A30, 0xF2F2F2)
    static let dim = dynamic(0x766E5F, 0x8D8D92)
    static let selection = dynamic(0xD9E4F1, 0x36567C)
    static let accent = dynamic(0x3F6EA5, 0x4A7DB8)
    static let border = dynamic(0xD8CDB6, 0x3A3A3D)

    static let rowFont = NSFont.systemFont(ofSize: 14)
    static let badgeFont = NSFont.boldSystemFont(ofSize: 14)
    static let hintFont = NSFont.systemFont(ofSize: 13)
    static let previewFont = NSFont.systemFont(ofSize: 12.5)
    static let paneFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
}

final class KeyPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyHandler?(event) == true { return }
        super.sendEvent(event)
    }
}

private final class BackgroundView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        Theme.border.setStroke()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        path.lineWidth = 1
        path.stroke()
    }
}

private final class FieldBox: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        Theme.fieldFill.setFill()
        path.fill()
        Theme.accent.setStroke()
        path.lineWidth = 2
        path.stroke()
    }
}

private final class PaneView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        Theme.border.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}

private final class PreviewTextView: NSTextView {
    // Copies plain text only, without the padding characters the renderer adds around inline code.
    override func copy(_ sender: Any?) {
        let range = selectedRange()
        guard range.length > 0 else { return }
        let text = (string as NSString).substring(with: range).replacingOccurrences(of: "\u{202F}", with: "")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private final class RowView: NSTableRowView {
    override var isSelected: Bool {
        didSet { needsDisplay = true }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isSelected else { return }
        Theme.selection.setFill()
        bounds.fill()
    }
}

private final class RowCell: NSView {
    static let textX: CGFloat = 24
    static let textWidth: CGFloat = 430
    static let rightInset: CGFloat = 44

    static let previewGap: CGFloat = 3
    static let previewLines = 3

    private let title = NSTextField(wrappingLabelWithString: "")
    private let preview = NSTextField(wrappingLabelWithString: "")
    private let badge = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "")
    private let previewButton = NSButton()
    private let onToggle: () -> Void
    private let titleHeight: CGFloat
    private let previewHeight: CGFloat

    static func contentHeight(title: CGFloat, preview: CGFloat) -> CGFloat {
        title + (preview > 0 ? preview + previewGap : 0)
    }

    init(item: SearchItem, hintText: String, titleHeight: CGFloat, previewHeight: CGFloat, onToggle: @escaping () -> Void) {
        self.onToggle = onToggle
        self.titleHeight = titleHeight
        self.previewHeight = previewHeight
        super.init(frame: .zero)
        preview.stringValue = item.preview
        preview.font = Theme.previewFont
        preview.textColor = Theme.dim
        preview.isSelectable = false
        preview.maximumNumberOfLines = RowCell.previewLines
        preview.cell?.truncatesLastVisibleLine = true
        preview.isHidden = previewHeight == 0
        title.stringValue = item.title
        title.font = Theme.rowFont
        title.textColor = Theme.text
        title.isSelectable = false
        title.maximumNumberOfLines = 2
        title.cell?.truncatesLastVisibleLine = true
        badge.stringValue = item.badge
        badge.font = Theme.badgeFont
        badge.lineBreakMode = .byTruncatingHead
        badge.textColor = Theme.text
        hint.stringValue = hintText
        hint.font = Theme.hintFont
        hint.textColor = Theme.dim
        previewButton.isBordered = false
        previewButton.imagePosition = .imageOnly
        previewButton.contentTintColor = Theme.dim
        previewButton.refusesFirstResponder = true
        previewButton.toolTip = "Preview (Tab)"
        previewButton.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Preview")?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        previewButton.target = self
        previewButton.action = #selector(toggle)
        for view in [title, preview, badge, hint, previewButton] { addSubview(view) }
    }

    @objc private func toggle() {
        onToggle()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let bottom = (bounds.height - RowCell.contentHeight(title: titleHeight, preview: previewHeight)) / 2
        preview.frame = NSRect(x: RowCell.textX, y: bottom, width: RowCell.textWidth, height: previewHeight)
        title.frame = NSRect(
            x: RowCell.textX,
            y: bottom + (previewHeight > 0 ? previewHeight + RowCell.previewGap : 0),
            width: RowCell.textWidth,
            height: titleHeight
        )
        previewButton.frame = NSRect(x: bounds.width - 36, y: (bounds.height - 22) / 2, width: 22, height: 22)
        var right = bounds.width - RowCell.rightInset
        for label in [hint, badge] where !label.stringValue.isEmpty {
            label.sizeToFit()
            var size = label.frame.size
            size.width = min(size.width, 150)
            label.frame = NSRect(x: right - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            right -= size.width + 6
        }
    }
}

final class SearchPanelController: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private static let width: CGFloat = 660
    private static let headerHeight: CGFloat = 64
    private static let maxListHeight: CGFloat = 400
    private static let maxPaneHeight: CGFloat = 460
    private static let footerHeight: CGFloat = 26
    private static let digitKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    private static let editActions: [UInt16: Selector] = [
        9: #selector(NSText.paste(_:)), 8: #selector(NSText.copy(_:)),
        7: #selector(NSText.cut(_:)), 0: #selector(NSText.selectAll(_:)),
    ]

    var onChoose: ((Choice) -> Void)?
    var fullText: ((SearchItem) -> String)?

    private let panel: KeyPanel
    private let pane = PaneView()
    private let paneScroll = NSScrollView()
    private let paneText = PreviewTextView(usingTextLayoutManager: false)
    private let footer = PaneView()
    private let footerLabel = NSTextField(labelWithString: "")
    private let footerTitle = NSTextField(labelWithString: "")
    private var paneOpen = false
    private var remembered: (id: String, scrollY: CGFloat)?
    private var closing = false
    private let root = BackgroundView()
    private let fieldBox = FieldBox()
    private let field = NSTextField()
    private let icon = NSImageView()
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: "No matches. Press ⌘↩ to insert the typed text.")
    private var index = SearchIndex(config: LoadedConfig(root: URL(fileURLWithPath: "/")))
    private var results: [SearchItem] = []
    private var titleHeights: [CGFloat] = []
    private var previewHeights: [CGFloat] = []
    private var top: CGFloat = 0

    var isVisible: Bool { panel.isVisible }

    override init() {
        panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: SearchPanelController.width, height: SearchPanelController.headerHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.isFloatingPanel = true
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.keyHandler = { [weak self] in self?.handleKey($0) ?? false }

        root.wantsLayer = true
        root.layer?.cornerRadius = 10
        root.layer?.masksToBounds = true
        panel.contentView = root

        icon.image = NSImage(systemSymbolName: "text.cursor", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 20, weight: .semibold))
        icon.contentTintColor = Theme.accent

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20)
        field.textColor = Theme.text
        field.placeholderString = "Search snippets and prompts"
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self

        let column = NSTableColumn(identifier: .init("item"))
        column.width = SearchPanelController.width
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)

        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        emptyLabel.font = Theme.hintFont
        emptyLabel.textColor = Theme.dim

        paneText.isEditable = false
        paneText.isSelectable = true
        paneText.drawsBackground = false
        paneText.textContainer?.replaceLayoutManager(MarkdownRenderer.LayoutManager())
        paneText.textContainerInset = NSSize(width: 19, height: 10)
        paneText.isVerticallyResizable = true
        paneText.isHorizontallyResizable = false
        paneText.autoresizingMask = [.width]
        paneText.textContainer?.widthTracksTextView = true
        paneText.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        paneScroll.documentView = paneText
        paneScroll.drawsBackground = false
        paneScroll.hasVerticalScroller = true
        paneScroll.autohidesScrollers = true
        pane.addSubview(paneScroll)

        footerLabel.font = .systemFont(ofSize: 11.5)
        footerLabel.textColor = Theme.dim
        footerLabel.alignment = .right
        footerTitle.font = .systemFont(ofSize: 11.5, weight: .medium)
        footerTitle.textColor = Theme.dim
        footerTitle.lineBreakMode = .byTruncatingTail
        footer.addSubview(footerLabel)
        footer.addSubview(footerTitle)

        fieldBox.addSubview(field)
        for view in [icon, fieldBox, scroll, emptyLabel, pane, footer] { root.addSubview(view) }
    }

    func setPreviewTheme(_ theme: ThemeMode) {
        switch theme {
        case .light: pane.appearance = NSAppearance(named: .aqua)
        case .dark: pane.appearance = NSAppearance(named: .darkAqua)
        case .system: pane.appearance = nil
        }
        pane.needsDisplay = true
    }

    func update(index: SearchIndex) {
        self.index = index
        if isVisible { refresh() }
    }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        field.stringValue = ""
        paneOpen = false
        defer { restoreRemembered() }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        top = visible.maxY - visible.height * 0.18
        panel.setFrameOrigin(NSPoint(x: visible.midX - SearchPanelController.width / 2, y: top))
        refresh()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    func hide(remember: Bool = true) {
        guard panel.isVisible, !closing else { return }
        closing = true
        defer { closing = false }
        if remember { rememberIfPreviewing() } else { remembered = nil }
        panel.orderOut(nil)
    }

    private func rememberIfPreviewing() {
        let row = table.selectedRow
        guard paneOpen, results.indices.contains(row) else {
            remembered = nil
            return
        }
        remembered = (results[row].id, paneScroll.contentView.bounds.origin.y)
        Log.write("preview remembered")
    }

    // Called after the list has been refreshed with an empty query.
    private func restoreRemembered() {
        guard let memory = remembered else { return }
        remembered = nil
        guard let row = results.firstIndex(where: { $0.id == memory.id }) else {
            Log.write("remembered preview item not found")
            return
        }
        paneOpen = true
        table.selectRowIndexes([row], byExtendingSelection: false)
        updatePane()
        if let container = paneText.textContainer { paneText.layoutManager?.ensureLayout(for: container) }
        paneText.sizeToFit()
        scrollPane(to: memory.scrollY)
        Log.write("preview restored")
    }

    func snapshot(query: String, dark: Bool, pane: Bool, reopen: Bool, to url: URL) {
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        field.stringValue = query
        paneOpen = pane
        refresh()
        if reopen {
            root.layoutSubtreeIfNeeded()
            scrollPane(lines: 12)
            rememberIfPreviewing()
            field.stringValue = ""
            paneOpen = false
            refresh()
            restoreRemembered()
        }
        root.layoutSubtreeIfNeeded()
        guard let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    private func refresh() {
        let query = field.stringValue
        results = index.search(query)
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: Theme.rowFont]
        titleHeights = results.map { item in
            let bounds = (item.title as NSString).boundingRect(
                with: NSSize(width: RowCell.textWidth - 6, height: 1000),
                options: [.usesLineFragmentOrigin],
                attributes: titleAttributes
            )
            return bounds.height > 22 ? 36 : 18
        }
        let previewLine = ceil(NSLayoutManager().defaultLineHeight(for: Theme.previewFont))
        previewHeights = results.map { item in
            guard !item.preview.isEmpty else { return 0 }
            let bounds = (item.preview as NSString).boundingRect(
                with: NSSize(width: RowCell.textWidth - 6, height: 1000),
                options: [.usesLineFragmentOrigin],
                attributes: [.font: Theme.previewFont]
            )
            let lines = min(CGFloat(RowCell.previewLines), max(1, (bounds.height / previewLine).rounded()))
            return lines * previewLine
        }
        table.reloadData()
        if !results.isEmpty {
            table.selectRowIndexes([0], byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        updatePane()
    }

    private func togglePane(row: Int? = nil) {
        if let row, row != table.selectedRow {
            paneOpen = true
            table.selectRowIndexes([row], byExtendingSelection: false)
        } else {
            paneOpen.toggle()
        }
        updatePane()
    }

    private func updatePane() {
        let row = table.selectedRow
        let showing = paneOpen && results.indices.contains(row)
        var content = NSAttributedString()
        if showing {
            let item = results[row]
            let text = fullText?(item) ?? item.title
            if case .prompt = item.kind {
                content = MarkdownRenderer.render(text)
            } else {
                content = MarkdownRenderer.plain(text)
            }
        }
        paneText.textStorage?.setAttributedString(content)
        paneText.setSelectedRange(NSRange(location: 0, length: 0))
        if !showing { focusField() }
        paneText.scroll(.zero)
        layout()
        if showing { table.scrollRowToVisible(row) }
    }

    private func focusField() {
        guard panel.firstResponder === paneText else { return }
        panel.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }

    private func copyWholePreview() -> Bool {
        let row = table.selectedRow
        let fieldSelection = field.currentEditor()?.selectedRange.length ?? 0
        guard paneOpen, results.indices.contains(row), paneText.selectedRange().length == 0, fieldSelection == 0 else {
            return false
        }
        let text = fullText?(results[row]) ?? results[row].title
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        footerLabel.stringValue = "Copied the whole text"
        return true
    }

    private func scrollPane(lines: CGFloat) {
        scrollPane(to: paneScroll.contentView.bounds.origin.y + lines * 15)
    }

    private func scrollPane(to offset: CGFloat) {
        let clip = paneScroll.contentView
        let limit = max(0, paneText.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: max(0, min(limit, offset))))
        paneScroll.reflectScrolledClipView(clip)
    }

    private func rowHeight(_ row: Int) -> CGFloat {
        RowCell.contentHeight(title: titleHeights[row], preview: previewHeights[row]) + 20
    }

    private func layout() {
        let width = SearchPanelController.width
        let header = SearchPanelController.headerHeight
        let showEmpty = results.isEmpty && !field.stringValue.isEmpty
        let showPane = paneOpen && results.indices.contains(table.selectedRow)
        let listHeight = showPane
            ? 0
            : min(results.indices.reduce(0) { $0 + rowHeight($1) }, SearchPanelController.maxListHeight)
        let emptyHeight: CGFloat = showEmpty ? 40 : 0

        var paneHeight: CGFloat = 0
        if showPane, let container = paneText.textContainer, let manager = paneText.layoutManager {
            paneText.frame.size.width = width - 2
            manager.ensureLayout(for: container)
            paneHeight = min(manager.usedRect(for: container).height + 21, SearchPanelController.maxPaneHeight)
        }
        let footerHeight: CGFloat = results.isEmpty ? 0 : SearchPanelController.footerHeight
        let height = header + listHeight + emptyHeight + paneHeight + footerHeight

        var frame = panel.frame
        frame.size = NSSize(width: width, height: height)
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)

        icon.frame = NSRect(x: 18, y: 17, width: 30, height: 30)
        fieldBox.frame = NSRect(x: 60, y: 9, width: width - 60 - 14, height: 46)
        field.frame = NSRect(x: 12, y: 10, width: fieldBox.frame.width - 24, height: 26)
        scroll.isHidden = showPane
        scroll.frame = NSRect(x: 1, y: header, width: width - 2, height: listHeight)
        emptyLabel.isHidden = !showEmpty
        emptyLabel.frame = NSRect(x: 24, y: header + 8, width: width - 48, height: 20)
        pane.isHidden = !showPane
        pane.frame = NSRect(x: 1, y: header + listHeight, width: width - 2, height: paneHeight)
        paneScroll.frame = NSRect(x: 0, y: 1, width: width - 2, height: max(0, paneHeight - 1))
        footer.isHidden = results.isEmpty
        footer.frame = NSRect(x: 1, y: header + listHeight + paneHeight, width: width - 2, height: footerHeight)
        footerLabel.stringValue = showPane
            ? "←→ previous / next  ·  ↑↓ scroll  ·  ⌘C copy  ·  Tab to hide"
            : "Tab to show preview"
        footerLabel.frame = NSRect(x: width - 2 - 24 - 350, y: 6, width: 350, height: 15)
        footerTitle.isHidden = !showPane
        if showPane {
            let item = results[table.selectedRow]
            footerTitle.stringValue = item.badge.isEmpty ? item.title : "\(item.badge)  ·  \(item.title)"
        }
        footerTitle.frame = NSRect(x: 24, y: 6, width: width - 2 - 48 - 360, height: 15)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 53: hide(); return true
        case 48 where modifiers.isEmpty: togglePane(); return true
        case 123 where paneOpen && modifiers.isEmpty: move(-1); return true
        case 124 where paneOpen && modifiers.isEmpty: move(1); return true
        case 125, 126:
            let down: CGFloat = event.keyCode == 125 ? 1 : -1
            if paneOpen { scrollPane(lines: down * 3) } else { move(Int(down)) }
            return true
        case 121, 116:
            let down: CGFloat = event.keyCode == 121 ? 1 : -1
            if paneOpen { scrollPane(lines: down * 20) } else { move(Int(down) * 8) }
            return true
        case 36, 76:
            if modifiers == .command { chooseText() } else { choose(row: table.selectedRow) }
            return true
        default: break
        }
        if modifiers == .option, let digit = SearchPanelController.digitKeys.firstIndex(of: event.keyCode) {
            choose(row: digit)
            return true
        }
        if modifiers == .control, event.keyCode == 45 || event.keyCode == 35 {
            move(event.keyCode == 45 ? 1 : -1)
            return true
        }
        if modifiers == .command, event.keyCode == 8, copyWholePreview() { return true }
        if modifiers == .command, let action = SearchPanelController.editActions[event.keyCode] {
            NSApp.sendAction(action, to: nil, from: self)
            return true
        }
        // Typing after selecting text in the preview goes back to the search field.
        if !modifiers.contains(.command), !modifiers.contains(.control) { focusField() }
        return false
    }

    private func move(_ delta: Int) {
        guard !results.isEmpty else { return }
        let row = max(0, min(results.count - 1, table.selectedRow + delta))
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func choose(row: Int) {
        guard results.indices.contains(row) else { return }
        let item = results[row]
        hide(remember: false)
        onChoose?(.item(item))
    }

    private func chooseText() {
        let text = field.stringValue
        guard !text.isEmpty else { return }
        hide(remember: false)
        onChoose?(.text(text))
    }

    @objc private func rowClicked() {
        choose(row: table.clickedRow)
    }

    func controlTextDidChange(_ notification: Notification) {
        refresh()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if paneOpen { updatePane() }
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        results.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rowHeight(row)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        RowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        RowCell(
            item: results[row],
            hintText: row < 9 ? "⌥\(row + 1)" : "",
            titleHeight: titleHeights[row],
            previewHeight: previewHeights[row],
            onToggle: { [weak self] in self?.togglePane(row: row) }
        )
    }
}
