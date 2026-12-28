import AppKit

struct ToolbarLayout: Equatable {
    static let exports = ["copy", "save", "pin", "drag"]
    private(set) var order = Tool.allCases
    var hidden = Set<String>()
    var visibleTools: [Tool] { order.filter { !hidden.contains($0.rawValue) } }

    init() {}
    init(preferences: UserDefaults) {
        let saved = preferences.stringArray(forKey: "toolbarOrder") ?? []
        var seen = Set<Tool>()
        order = (saved.compactMap(Tool.init(rawValue:)) + Tool.allCases).filter { seen.insert($0).inserted }
        hidden = Set(preferences.stringArray(forKey: "toolbarHidden") ?? [])
    }

    func save(to preferences: UserDefaults) {
        preferences.set(order.map(\.rawValue), forKey: "toolbarOrder")
        preferences.set(hidden.sorted(), forKey: "toolbarHidden")
    }

    mutating func move(_ tool: Tool, to index: Int) {
        guard order.indices.contains(index), let from = order.firstIndex(of: tool), index != from else {
            return
        }
        order.remove(at: from)
        order.insert(tool, at: index)
    }

    mutating func setVisible(_ visible: Bool, id: String) {
        if visible { hidden.remove(id) } else { hidden.insert(id) }
    }
}

extension App {
    func toolbarSettings(in pane: Pane) {
        pane.text("Drawing tools", 32, 106, 230, 13, true)
        pane.text(
            "Drag to reorder. Uncheck to hide a tool.", 32, 126, 375, 12, false, .left, .secondaryLabelColor)
        let list = ToolbarList(app: self, frame: R(x: 32, y: 153, width: 456, height: ToolbarList.height))
        pane.addSubview(list)
        let y = list.frame.maxY + 18
        pane.text("Export buttons", 32, y, 220, 13, true)
        var exports: [NSButton] = []
        for (i, id) in ToolbarLayout.exports.enumerated() {
            let b = NSButton(
                checkboxWithTitle: ["Copy", "Save", "Pin", "Drag file"][i], target: self,
                action: #selector(exportVisibility(_:)))
            b.identifier = NSUserInterfaceItemIdentifier(id)
            b.frame = R(x: 32 + i * 113, y: Int(y) + 23, width: 110, height: 24)
            b.state = toolbar.hidden.contains(id) ? .off : .on
            pane.addSubview(b)
            exports.append(b)
        }
        pane.button("Restore Defaults", R(x: 347, y: 100, width: 144, height: 30)) { [weak self] in
            self?.toolbar = ToolbarLayout()
            list.refresh()
            for button in exports { button.state = .on }
        }
    }

    @objc private func exportVisibility(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        toolbar.setVisible(sender.state == .on, id: id)
    }
}

// Keep the same controls while rows move, so keyboard focus and drag tracking survive a reorder.
final class ToolbarList: NSView {
    private static let rowHeight: CGFloat = 28
    static var height: CGFloat { rowHeight * CGFloat(Tool.allCases.count) }
    private weak var app: App?
    private var rows = [Tool: (check: NSButton, up: NSButton, down: NSButton)]()
    private var dragging: Tool?
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(app: App, frame: R) {
        self.app = app
        super.init(frame: frame)
        for (index, tool) in Tool.allCases.enumerated() {
            let check = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            check.setAccessibilityLabel(tool.label)
            func arrow(_ direction: String) -> NSButton {
                let name = "Move \(tool.label) \(direction)"
                let button = NSButton(
                    image: NSImage(systemSymbolName: "chevron." + direction, accessibilityDescription: name)!,
                    target: self, action: #selector(moveTool(_:)))
                button.isBordered = false
                button.toolTip = name
                button.setAccessibilityLabel(name)
                return button
            }
            let up = arrow("up")
            let down = arrow("down")
            for button in [check, up, down] {
                button.tag = index
                addSubview(button)
            }
            rows[tool] = (check, up, down)
        }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        guard let app else { return }
        for (index, tool) in app.toolbar.order.enumerated() {
            guard let row = rows[tool] else { continue }
            let y = CGFloat(index) * Self.rowHeight
            row.check.frame = R(x: 10, y: y + 3, width: 19, height: 22)
            row.check.state = app.toolbar.hidden.contains(tool.rawValue) ? .off : .on
            row.up.frame = R(x: bounds.width - 64, y: y + 2, width: 26, height: 24)
            row.down.frame = R(x: bounds.width - 34, y: y + 2, width: 26, height: 24)
            row.up.isEnabled = index > 0
            row.down.isEnabled = index < rows.count - 1
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: R) {
        guard let app else { return }
        box(bounds, C.black.withAlphaComponent(0.14), 8)
        for (i, tool) in app.toolbar.order.enumerated() {
            let y = (CGFloat(i) + 0.5) * Self.rowHeight
            if dragging == tool {
                box(
                    R(x: 0, y: y - Self.rowHeight / 2, width: bounds.width, height: Self.rowHeight),
                    C.controlAccentColor.withAlphaComponent(0.28), 5)
            }
            let tint = app.toolbar.hidden.contains(tool.rawValue) ? C.tertiaryLabelColor : C.labelColor
            for x: CGFloat in [42, 46] {
                for dy: CGFloat in [-4, 0, 4] { dot(P(x: x, y: y + dy), 0.9, .tertiaryLabelColor) }
            }
            icon(tool.rawValue, P(x: 71, y: y), tint)
            label(tool.label, P(x: 94, y: y - 8), .systemFont(ofSize: 13), tint)
            let key = tool == .image ? "⌘V" : tool.key.uppercased()
            label(
                key, P(x: bounds.width - 94, y: y), .systemFont(ofSize: 12), .secondaryLabelColor, center: true)
        }
    }

    @objc private func toggle(_ sender: NSButton) {
        app?.toolbar.setVisible(sender.state == .on, id: Tool.allCases[sender.tag].rawValue)
        needsDisplay = true
    }
    @objc private func moveTool(_ sender: NSButton) {
        guard let app else { return }
        let tool = Tool.allCases[sender.tag]
        guard let i = app.toolbar.order.firstIndex(of: tool) else { return }
        app.toolbar.move(tool, to: i + (sender === rows[tool]?.up ? -1 : 1))
        refresh()
    }
    private func row(at event: NSEvent) -> Int {
        let y = convert(event.locationInWindow, from: nil).y
        return min(rows.count - 1, max(0, Int(y / Self.rowHeight)))
    }
    override func resetCursorRects() {
        addCursorRect(R(x: 32, y: 0, width: bounds.width - 100, height: bounds.height), cursor: .openHand)
    }
    override func mouseDown(with event: NSEvent) {
        guard let app else { return }
        dragging = app.toolbar.order[row(at: event)]
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let app else { return }
        let index = row(at: event)
        guard let dragging, app.toolbar.order[index] != dragging else { return }
        app.toolbar.move(dragging, to: index)
        refresh()
    }
    override func mouseUp(with event: NSEvent) {
        dragging = nil
        needsDisplay = true
    }
}
