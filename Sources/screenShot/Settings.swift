import AppKit

final class Pane: NSView {
    override var isFlipped: Bool { true }
    var handlers = [() -> Void]()
    override init(frame: R) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = C(hex: 0x242729).cgColor
    }
    required init?(coder: NSCoder) { fatalError() }
    @discardableResult func text(
        _ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: CGFloat = 13, _ bold: Bool = false,
        _ align: NSTextAlignment = .left, _ tint: C = .labelColor
    ) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        l.textColor = tint
        l.alignment = align
        l.frame = R(
            x: x, y: y, width: w, height: ceil(l.sizeThatFits(NSSize(width: w, height: 1000)).height) + 2)
        addSubview(l)
        return l
    }
    func block(_ r: R, _ color: C, _ radius: CGFloat = 0) {
        let v = NSView(frame: r)
        v.wantsLayer = true
        v.layer?.backgroundColor = color.cgColor
        v.layer?.cornerRadius = radius
        addSubview(v)
    }
    @discardableResult func button(_ s: String, _ r: R, action: @escaping () -> Void) -> NSButton {
        let b = NSButton(title: s, target: self, action: #selector(click(_:)))
        b.frame = r
        b.tag = handlers.count
        handlers.append(action)
        addSubview(b)
        return b
    }
    @objc func click(_ b: NSControl) { handlers[b.tag]() }
    func row(_ title: String, _ value: String, _ y: CGFloat) {
        text(title, 25, y, 227, 13, false, .right)
        text(value, 271, y, 229, 13, false, .left, .secondaryLabelColor)
    }
    func divider(_ y: CGFloat) {
        block(R(x: 32, y: y, width: bounds.width - 64, height: 1), C.white.withAlphaComponent(0.1))
    }
}
extension App {
    func intro() {
        if let welcome {
            welcome.makeKeyAndOrderFront(nil)
            return
        }
        let conflict = !hotkeys.unavailable.isEmpty
        let size = R(x: 0, y: 0, width: 398, height: conflict ? 343 : 297)
        let w = InstantWindow(
            contentRect: size, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered,
            defer: false)
        w.title = App.name
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        let p = Pane(frame: size)
        p.text(App.name, 0, 17, 398, 24, true, .center, C(hex: 0xff7856)).font = .monospacedSystemFont(
            ofSize: 22, weight: .medium)
        for (i, c) in Command.allCases.prefix(4).enumerated() {
            let y: CGFloat = 66 + CGFloat(i) * 40
            let b = p.button("  " + c.rawValue, R(x: 35, y: y, width: 328, height: 36)) { [weak self] in
                self?.run(c)
            }
            b.isBordered = false
            b.contentTintColor = .labelColor
            b.alignment = .left
            b.image = NSImage(systemSymbolName: c.symbol, accessibilityDescription: nil)
            b.imagePosition = .imageLeading
            b.font = .systemFont(ofSize: 14)
            p.text(c.keys, 259, y + 10, 98, 13, false, .right, .secondaryLabelColor)
        }
        if conflict {
            p.text(
                "Some shortcuts are in use. Quit the other screenshot app, then retry in Settings → Hotkeys.",
                26, 232, 346, 12, false, .center, .secondaryLabelColor)
        }
        p.divider(size.height - 61)
        _ = p.button("Open Image…", R(x: 21, y: size.height - 46, width: 115, height: 26)) { [weak self] in
            self?.open()
        }
        _ = p.button("From Clipboard", R(x: 140, y: size.height - 46, width: 125, height: 26)) { [weak self] in
            if let self { self.load(self.pasteboard) }
        }
        _ = p.button("Settings…", R(x: 269, y: size.height - 46, width: 110, height: 26)) { [weak self] in
            self?.showSettings()
        }
        w.contentView = p
        welcome = w
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
    func notify(_ message: String) {
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        let w = InstantPanel(
            contentRect: R(x: f.midX - 180, y: f.maxY - 90, width: 360, height: 56),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.level = .floating
        w.hidesOnDeactivate = false
        w.canHide = false
        let p = Pane(frame: R(x: 0, y: 0, width: 360, height: 56))
        p.layer?.cornerRadius = 16
        p.layer?.backgroundColor = C(hex: 0x515354).cgColor
        p.text("S", 10, 13, 35, 20, true, .center)
        p.text(message, 53, 19, 295, 14, true)
        w.contentView = p
        w.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { w.orderOut(nil) }
    }
    func showSettings(_ page: Int = 0) {
        let height: CGFloat = [490, 365, 256, 305, ToolbarList.height + 242][page]
        let r = R(x: 0, y: 0, width: 520, height: height)
        let w =
            settings
            ?? InstantWindow(
                contentRect: r, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered,
                defer: false)
        w.title = "Settings"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        let p = Pane(frame: r)
        p.text("Settings", 170, 7, 180, 13, true, .center, .secondaryLabelColor)
        p.block(R(x: 0, y: 87, width: 520, height: 1), .separatorColor)
        for (i, t) in ["General", "Hotkeys", "Save", "Advanced", "Toolbar"].enumerated() {
            let x: CGFloat = 100 + CGFloat(i) * 64
            if i == page {
                p.block(R(x: x + 3, y: 32, width: 58, height: 49), C.white.withAlphaComponent(0.045), 8)
            }
            let b = p.button(t, R(x: x, y: 32, width: 64, height: 49)) { [weak self] in self?.showSettings(i) }
            b.font = .systemFont(ofSize: 11)
            b.isBordered = false
            b.image = NSImage(
                systemSymbolName: [
                    "hexagon", "keyboard", "externaldrive", "slider.vertical.3",
                    "rectangle.topthird.inset.filled",
                ][i],
                accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 19, weight: .light))
            b.imagePosition = .imageAbove
            b.contentTintColor = i == page ? .systemBlue : .secondaryLabelColor
        }
        switch page {
        case 0:
            p.text("Window Screenshot Background", 24, 110, 225, 13, false, .right)
            let demo = R(x: 270, y: 104, width: 84, height: 58)
            for i in 0..<12 {
                for j in 0..<8 {
                    p.block(
                        R(x: demo.minX + CGFloat(i * 7), y: demo.minY + CGFloat(j * 7), width: 7, height: 7),
                        C(hex: (i + j) % 2 == 0 ? 0x414141 : 0x343434))
                }
            }
            p.block(R(x: 287, y: 118, width: 65, height: 40), C(hex: 0x515354), 5)
            for i in 0..<3 {
                p.block(
                    R(x: 292 + i * 8, y: 123, width: 4, height: 4),
                    [.systemRed, .systemYellow, .systemGreen][i], 2)
            }
            p.text("Transparent", 251, 167, 122, 12, false, .center)
            p.divider(197)
            p.text("Scrolling screenshot max height", 20, 217, 232, 13, false, .right)
            let height = NSTextField(frame: R(x: 270, y: 211, width: 86, height: 25))
            height.alignment = .right
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.minimum = 100
            formatter.maximum = 400000
            height.formatter = formatter
            height.integerValue = defaults.integer(forKey: "heightLimit")
            height.target = self
            height.action = #selector(heightChanged(_:))
            p.addSubview(height)
            p.text("px", 365, 216, 38)
            p.text("Scrolling screenshot speed", 20, 249, 232, 13, false, .right)
            let speed = NSSlider(
                value: defaults.double(forKey: "speed"), minValue: 0, maxValue: 3, target: self,
                action: #selector(speedChanged(_:)))
            speed.frame = R(x: 270, y: 244, width: 191, height: 25)
            speed.numberOfTickMarks = 4
            speed.allowsTickMarkValuesOnly = true
            p.addSubview(speed)
            p.divider(284)
            p.row("Area selector", "Advanced", 303)
            p.text(
                "Freezes the screen. Hold Z to zoom, use arrows to nudge and ⌘ for precise movement.", 270, 325,
                218, 12, false, .left, .secondaryLabelColor)
            p.divider(388)
            p.row("After screenshot", "Show editor", 407)
            let stamp = NSButton(
                checkboxWithTitle: "Add date and time to new captures", target: self,
                action: #selector(timestampChanged(_:)))
            stamp.state = autoTimestamp ? .on : .off
            stamp.frame = R(x: 133, y: 442, width: 320, height: 25)
            p.addSubview(stamp)
        case 1:
            p.text("Global keyboard shortcuts", 36, 110, 450, 14, true)
            for (i, c) in [Command.screen, .area, .ocr].enumerated() {
                let y: CGFloat = 149 + CGFloat(i * 40)
                p.text(c.rawValue, 20, y, 214, 13, false, .right)
                p.block(R(x: 252, y: y - 4, width: 107, height: 25), C.black.withAlphaComponent(0.22), 12)
                p.text(c.keys, 252, y, 107, 13, false, .center)
                p.text(
                    hotkeys.unavailable.contains(c) ? "In use" : "Active", 376, y, 100, 12, false, .left,
                    .secondaryLabelColor)
            }
            p.divider(268)
            p.text(
                "If a shortcut is in use, quit the app that owns it and retry.", 35, 286, 310, 12, false, .left,
                .secondaryLabelColor)
            _ = p.button("Retry", R(x: 360, y: 285, width: 115, height: 28)) { [weak self] in
                self?.hotkeys.refresh()
                self?.showSettings(1)
            }
        case 2:
            p.text("Screenshots folder", 22, 115, 230, 13, false, .right)
            let b = p.button(saveFolder.path, R(x: 264, y: 108, width: 226, height: 30)) { [weak self] in
                let d = NSOpenPanel()
                d.animationBehavior = .none
                d.canChooseDirectories = true
                d.canChooseFiles = false
                d.canCreateDirectories = true
                if d.runModal() == .OK, let url = d.url {
                    defaults.set(url.path, forKey: "folder")
                    self?.showSettings(2)
                }
            }
            b.lineBreakMode = .byTruncatingMiddle
            p.row("Save format", "Auto (PNG/Jpeg)", 155)
            p.row("Retina screenshots", "Original resolution", 193)
        case 4: toolbarSettings(in: p)
        default:
            p.row("Primary OCR language", "English+", 115)
            p.row("OCR line breaks", "Preserve", 150)
            p.row("Action when hiding with Esc", "Copy Image", 185)
            p.row("Confirmation style", "Custom Notification", 220)
            p.row("Screenshot history", "6 recent captures with undo", 255)
        }
        let old = w.frame
        w.contentView = p
        w.initialFirstResponder = p
        w.makeFirstResponder(nil)
        let bottom = max(old.maxY - r.height, w.screen?.visibleFrame.minY ?? old.maxY - r.height)
        w.setFrame(R(x: old.minX, y: bottom, width: r.width, height: r.height), display: true)
        if settings == nil { w.center() }
        settings = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
    @objc func timestampChanged(_ sender: NSButton) { autoTimestamp = sender.state == .on }
    @objc func speedChanged(_ sender: NSSlider) { defaults.set(sender.integerValue, forKey: "speed") }
    @objc func heightChanged(_ sender: NSTextField) {
        defaults.set(min(400000, max(100, sender.integerValue)), forKey: "heightLimit")
    }
}
