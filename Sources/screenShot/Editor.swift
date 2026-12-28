import AppKit

final class Editor: NSView, NSTextFieldDelegate, NSDraggingSource {
    unowned let app: App
    // AppKit may still draw a closing window after its controller is gone.
    var toolbar: ToolbarLayout {
        didSet {
            hover = nil
            toolTip = nil
            needsDisplay = true
        }
    }
    var doc: Document
    var zoom: CGFloat = 0.5, pan = P.zero
    var tool: Tool = .select
    var selected: Int?
    var selection: R?
    var color = 0xFF1004, thickness: CGFloat = 3, styles: [Tool: Int] = [.rectangle: 1, .oval: 1]
    var sample: C = .white
    var pointer = P(x: -1, y: -1)
    var hover: String?
    var buttons: [(R, String)] = []
    var handles: [P] = []
    var anchor = P.zero, start = P.zero
    var gesture = "", handle = 0
    var initial: Mark?
    var initialRect = R.zero
    var space = false
    var quickZoom = false
    var zoomBox: R?
    var floatingRule: Mark?
    var measureKey: UInt16?
    var sensitivity = 3
    var spaceStart: P?
    var field: NSTextField?
    var typing: P?
    var editing: Int?
    var prompt: String?
    var promptTimer: Timer?
    var popup = R.zero
    var tracker: NSTrackingArea?
    var sliderX: CGFloat = 0
    var lightHover = false
    var canvas: R { R(x: 0, y: 52, width: bounds.width, height: bounds.height - 52) }
    var origin: P {
        let center = doc.frame.crop.center
        return P(
            x: round(canvas.midX - center.x * zoom + pan.x), y: round(canvas.midY - center.y * zoom + pan.y))
    }
    var mark: Mark? {
        if let i = selected, doc.frame.marks.indices.contains(i) { return doc.frame.marks[i] }
        return nil
    }
    var frameRect: R { doc.frame.crop }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init(_ app: App, _ doc: Document) {
        self.app = app
        toolbar = app.toolbar
        self.doc = doc
        super.init(frame: R(x: 0, y: 0, width: 836, height: 530))
        autoresizingMask = [.width, .height]
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        if let tracker { removeTrackingArea(tracker) }
        tracker = NSTrackingArea(
            rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
            owner: self)
        addTrackingArea(tracker!)
        super.updateTrackingAreas()
    }
    func view(_ p: P) -> P { origin + p * zoom }
    func point(_ p: P) -> P { (p - origin) * (1 / zoom) }
    func view(_ r: R) -> R { R(view(r.origin), view(r.end)) }
    func pos(_ e: NSEvent) -> P { convert(e.locationInWindow, from: nil) }
    func resetZoom() {
        pan = .zero
        let fit = min((canvas.width - 20) / frameRect.width, (canvas.height - 20) / frameRect.height)
        if frameRect.width <= canvas.width && frameRect.height < canvas.height * 0.9 {
            zoom = 1
        } else if frameRect.height <= canvas.height * 2 && frameRect.width <= canvas.width * 2
            && (fit > 0.8 || fit < 0.6)
        {
            zoom = 0.5
        } else {
            zoom = max(0.01, min(1, fit))
        }
        needsDisplay = true
    }
    func setZoom(_ value: CGFloat, around p: P? = nil) {
        let focus = p ?? canvas.center
        let local = point(focus)
        zoom = min(64, max(0.01, value))
        pan = pan + (focus - view(local))
        needsDisplay = true
    }
    func choose(_ t: Tool) {
        finishTyping()
        selection = nil
        selected = nil
        tool = t
        handles = []
        floatingRule = nil
        measureKey = nil
        gesture = ""
        needsDisplay = true
        window?.makeFirstResponder(self)
    }
    func persist() {
        app.shelf.persist(doc)
        needsDisplay = true
    }
    func undo(_ redo: Bool = false) {
        choose(.select)
        doc.history.undo(redo)
        persist()
    }
    func crop() {
        guard let selection, selection.width > 0, selection.height > 0 else { return }
        doc.history.checkpoint()
        doc.frame.crop = selection
        self.selection = nil
        selected = nil
        pan = .zero
        persist()
    }
    func toast(_ s: String) {
        prompt = s
        needsDisplay = true
        promptTimer?.invalidate()
        promptTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            self?.prompt = nil
            self?.needsDisplay = true
        }
    }
    override func draw(_ dirtyRect: R) {
        C(patternImage: Editor.checker).setFill()
        canvas.fill()

        saved {
            NSBezierPath(rect: canvas).addClip()
            saved {
                let t = NSAffineTransform()
                t.translateX(by: origin.x, yBy: origin.y)
                t.scale(by: zoom)
                t.concat()
                NSGraphicsContext.current?.imageInterpolation = zoom > 1 ? .none : .high
                doc.paint(excluding: editing)
                floatingRule?.draw(base: doc.base, assets: doc.assets)
            }
            if let zoomBox {
                box(zoomBox, C.systemBlue.withAlphaComponent(0.18))
                box(zoomBox, .systemBlue, stroke: 1)
            }
            handles = []
            if let r = selection {
                let v = view(r)
                let mask = NSBezierPath(rect: canvas)
                mask.appendRect(v)
                mask.windingRule = .evenOdd
                C.black.withAlphaComponent(0.25).setFill()
                mask.fill()
                box(v.pad(0.5), C.black.withAlphaComponent(0.73), stroke: 1)
                handles = v.handles
                badge(r.dimensions, P(x: v.midX, y: v.maxY + 15))
                label("Hit Enter to crop", P(x: v.midX, y: v.maxY + 34), .systemFont(ofSize: 11), center: true)
                let contrast = doc.base.contrast(in: r)
                badge(String(format: "W: %.1f", contrast), P(x: v.midX, y: v.minY - 14))
            } else if let m = mark {
                if m.tool.directional {
                    let u = (m.b - m.a) * (7 / max((m.b - m.a).length, 1))
                    handles = [
                        view(m.a) - u, view((m.b + m.a) * 0.25 + (m.bend ?? m.rect.center) * 0.5),
                        view(m.b) + u,
                    ]
                } else {
                    handles = view(m.rect).pad(7).handles
                }
                for h in handles {
                    let r = R(x: h.x - 4, y: h.y - 4, width: 8, height: 8)
                    saved {
                        let s = NSShadow()
                        s.shadowBlurRadius = 7
                        s.shadowOffset = CGSize(width: 0, height: -2)
                        s.shadowColor = C.black.withAlphaComponent(0.25)
                        s.set()
                        box(r, .white, 2)
                    }
                    box(r.pad(0.25), C.black.withAlphaComponent(0.45), 2, stroke: 0.65)
                }
            }
        }
        buttons = []
        drawBar()
        popup = .zero
        if let m = mark { drawProperties(m) }
        if let prompt { badge(prompt, P(x: bounds.midX, y: bounds.maxY - 36), size: 14) }
    }
    static let checker = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { r in
        box(r, C(hex: 0x383838))
        box(R(x: 0, y: 0, width: 8, height: 8), C(hex: 0x424242))
        box(R(x: 8, y: 8, width: 8, height: 8), C(hex: 0x424242))
        return true
    }
    func badge(_ s: String, _ p: P, size: CGFloat = 11) {
        let f = NSFont.systemFont(ofSize: size, weight: .regular)
        let w = (s as NSString).size(withAttributes: [.font: f]).width + 12
        box(
            R(x: p.x - w / 2, y: p.y - size / 2 - 4, width: w, height: size + 8), C(hex: 0x141b1e, alpha: 0.55),
            3)
        label(s, p, f, center: true)
    }
    private static let nameFont = NSFont.monospacedSystemFont(ofSize: 19, weight: .medium)
    private static let nameWidth =
        ceil((App.name as NSString).size(withAttributes: [.font: nameFont]).width) + 14

    func drawBar() {
        let w = bounds.width
        let active = window?.isKeyWindow ?? true
        box(R(x: 0, y: 0, width: w, height: 52), C(hex: 0x23282b))
        box(R(x: 0, y: 51, width: w, height: 1), C.black.withAlphaComponent(0.1))
        let traffic = ["close", "mini", "zoomWindow"]
        for i in 0..<3 {
            let center = P(x: 26 + 23 * CGFloat(i), y: 26)
            dot(center, 7, active && i != 1 ? C(hex: i == 0 ? 0xff5f57 : 0x28c840) : C(hex: 0x484d50))
            if lightHover && i != 1 {
                label(i == 0 ? "×" : "+", center, .systemFont(ofSize: 12, weight: .bold), .black, center: true)
            }
            if i != 1 { buttons.append((R(x: center.x - 9, y: 17, width: 18, height: 18), traffic[i])) }
        }
        let offset = w >= 850 + Self.nameWidth ? Self.nameWidth : 0
        if offset > 0 {
            label(App.name, P(x: 95, y: 14), Self.nameFont, C(hex: 0xff7753))
        }
        let fg = C.white.withAlphaComponent(active ? 0.9 : 0.35)
        func divider(_ x: CGFloat, _ h: CGFloat = 14) {
            box(R(x: x, y: 26 - h / 2, width: 1, height: h), C.white.withAlphaComponent(0.16))
        }
        func button(_ id: String, _ x: CGFloat, _ on: Bool = false, _ width: CGFloat = 30) {
            let r = R(x: x - width / 2, y: 13, width: width, height: 26)
            buttons.append((r, id))
            if on || hover == id { box(r, C.white.withAlphaComponent(on ? 0.10 : 0.07), 5) }
            icon(id, P(x: x, y: 26), fg)
        }
        let exports = ToolbarLayout.exports.filter { $0 != "drag" && !toolbar.hidden.contains($0) }
        var next = 111 + offset
        for (index, name) in exports.enumerated() {
            if index > 0 { divider(next - 16) }
            button(name, next)
            next += 31
        }
        let right = w - 252
        if selection != nil {
            let x = next - (exports.isEmpty ? 14 : 8)
            let r = R(x: x, y: 13.5, width: 48, height: 25)
            box(r, hover == "crop" ? .gray : C(hex: 0x3d4245), 4, stroke: 1)
            buttons.append((r, "crop"))
            label("Crop", r.center, .systemFont(ofSize: 13), .lightGray, center: true)
            for (i, name) in ["cropCopy", "fitSelection", "ocr", "measure", "erase", "clear"].enumerated() {
                button(name, x + 72 + CGFloat(i) * 30.8)
            }
        } else {
            if !toolbar.hidden.contains("drag") {
                button("drag", next + 15, false, 48)
                next += 70
            }
            let list = toolbar.visibleTools
            let count = max(0, min(list.count, Int((right - next - 48) / 32)))
            for (i, item) in list.prefix(count).enumerated() {
                button(item.rawValue, next + CGFloat(i) * 32, tool == item)
            }
            let mx = next + CGFloat(count) * 32
            if list.dropFirst(count).contains(tool) {
                button(tool.rawValue, mx, true)
                buttons[buttons.count - 1].1 = "more"
            } else {
                button("more", mx)
            }
        }
        let size = selection ?? frameRect
        for (x, t, b) in [
            (right + 17, sample.hex, "Tab to copy"),
            (right + 102, size.dimensions, selection == nil ? "Image size" : "Selection size"),
            (right + 202, "\(Int(round(zoom*100)))%", "Zoom"),
        ] {
            label(
                t, P(x: x, y: 12), .systemFont(ofSize: 11.25, weight: .medium), C.white.withAlphaComponent(0.8))
            label(b, P(x: x, y: 26), .systemFont(ofSize: 11.25), C.white.withAlphaComponent(0.65))
        }
        dot(P(x: right, y: 26), 9, sample)
        divider(right + 90, 26)
        divider(right + 189, 26)
        buttons.append((R(x: right - 15, y: 0, width: 103, height: 52), "color"))
        buttons.append((R(x: right + 190, y: 0, width: 62, height: 52), "zoom"))
    }
    func drawProperties(_ m: Mark) {
        let blur = m.tool == .blur
        let options: [String]
        switch m.tool {
        case .arrow: options = ["⇨", "➜", "→", "↔"]
        case .rectangle, .oval: options = ["▢", "□", "▨", "■"]
        case .blur: options = ["Blur", "Blur Text", "Erase", "Erase Text"]
        case .text: options = ["Aa", "B"]
        case .magnifier: options = ["○", "□"]
        default: options = []
        }
        let width: CGFloat = blur ? 437 : (m.tool == .arrow ? 350 : 211 + CGFloat(options.count) * 25)
        let x = bounds.width - width - 5
        popup = R(x: x, y: 57, width: width, height: 46)
        box(popup, C(hex: 0x37393b), 4)
        box(popup, C(hex: 0x555759), 4, stroke: 1)
        let back = R(x: x + 11, y: 65, width: 30, height: 30)
        buttons.append((back, "back"))
        icon("back", back.center, .lightGray)
        if m.tool == .image {
            label("Image overlay", P(x: x + 52, y: 71), .systemFont(ofSize: 13))
            return
        }
        if !blur && m.tool != .spotlight {
            let well = R(x: x + 52, y: 71, width: 18, height: 18)
            box(well, C(hex: m.color), 6)
            buttons.append((well.pad(5), "swatch"))
        }
        sliderX = x + (blur ? 56 : 89)
        let slider = R(x: sliderX, y: 68, width: 92, height: 24)
        buttons.append((slider, "slider"))
        let path = NSBezierPath()
        path.move(to: P(x: slider.minX, y: 79))
        path.line(to: P(x: slider.maxX, y: 74))
        path.line(to: P(x: slider.maxX, y: 86))
        path.line(to: P(x: slider.minX, y: 81))
        path.close()
        C.gray.withAlphaComponent(0.6).setStroke()
        path.stroke()
        box(R(x: sliderX + 92 * m.size / 10 - 10, y: 72, width: 20, height: 16), C(hex: 0xe2e2e2), 8)
        var left = slider.maxX + 19
        for (i, s) in options.enumerated() {
            let w: CGFloat = blur ? [44, 76, 55, 83][i] : 25
            let r = R(x: left, y: 68, width: w, height: 24)
            if i == 0 {
                box(
                    R(x: left, y: 68, width: blur ? 258 : CGFloat(options.count) * 25, height: 24),
                    C(hex: 0x48494b), 6)
            }
            if i == m.style {
                box(r, C(hex: 0x0a84ff), 5)
            } else if i > 0 && i - 1 != m.style {
                box(R(x: left, y: 74, width: 1, height: 12), C.white.withAlphaComponent(0.15))
            }
            label(s, r.center, .systemFont(ofSize: blur ? 13 : 15), center: true)
            buttons.append((r, "style\(i)"))
            left += w
        }
        if m.tool == .arrow {
            label("⇅", P(x: left + 25, y: 80), .systemFont(ofSize: 16), .lightGray, center: true)
            buttons.append((R(x: left + 9, y: 65, width: 32, height: 30), "reverse"))
        }
    }
}
