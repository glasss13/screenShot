import AppKit

extension Editor {
    func hint(_ id: String?) -> String? {
        guard let id else { return nil }
        if let tool = Tool(rawValue: id) {
            return tool.label + (tool.key.isEmpty ? "" : " (" + tool.key.uppercased() + ")")
        }
        return [
            "copy": "Copy Image (⇧⌘C)", "save": "Save Image (⌘S)", "pin": "Pin to Screen",
            "drag": "Drag image as a file", "color": "Copy color (Tab)", "zoom": "Toggle 100% zoom",
            "more": "More tools", "back": "Deselect", "swatch": "Color", "cropCopy": "Copy selection",
            "ocr": "Recognize Text/QR (⌘O)", "measure": "Measure selection width", "erase": "Erase selection",
            "clear": "Clear selection", "fitSelection": "Zoom to selection", "reverse": "Reverse arrow",
            "slider": "Size",
        ][id]
    }
    override func mouseMoved(with event: NSEvent) {
        let p = pos(event)
        pointer = p
        updateRule()
        let previous = hover
        lightHover = p.x < 86 && p.y < 44
        hover = buttons.first(where: { $0.0.contains(p) })?.1
        if hover != previous { toolTip = hint(hover) }
        let local = point(p)
        if canvas.contains(p) { sample = frameRect.contains(local) ? doc.base.sample(local) : .black }
        if p.y < 52 || popup.contains(p) {
            NSCursor.arrow.set()
        } else if space {
            NSCursor.openHand.set()
        } else if handles.contains(where: { ($0 - p).length <= 7 }) {
            NSCursor.crosshair.set()
        } else if tool == .text {
            NSCursor.iBeam.set()
        } else {
            NSCursor.crosshair.set()
        }
        needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) {
        hover = nil
        toolTip = nil
        lightHover = false
        needsDisplay = true
        NSCursor.arrow.set()
    }
    func action(_ name: String, _ event: NSEvent) {
        if let t = Tool(rawValue: name) {
            if t == .image { app.pasteOverlay() } else { choose(t) }
            return
        }
        switch name {
        case "close": window?.performClose(nil)
        case "zoomWindow": window?.zoom(nil)
        case "copy", "cropCopy": app.copyImage()
        case "save": app.save()
        case "pin": app.pin()
        case "drag": dragFile(event)
        case "color": copyColor()
        case "zoom":
            if zoom == 1 { resetZoom() } else { setZoom(1) }
        case "more": showTools()
        case "back", "clear": choose(.select)
        case "crop": crop()
        case "fitSelection": zoomToSelection()
        case "ocr": app.ocr()
        case "measure":
            if let r = selection { insert(Mark(tool: .ruler, a: r.origin, b: P(x: r.maxX, y: r.minY))) }
        case "erase": erase()
        case "reverse":
            if let i = selected, let m = mark {
                doc.history.checkpoint()
                doc.frame.marks[i].a = m.b
                doc.frame.marks[i].b = m.a
                persist()
            }
        case "swatch":
            let panel = NSColorPanel.shared
            panel.animationBehavior = .none
            panel.color = C(hex: mark?.color ?? color)
            panel.setTarget(self)
            panel.setAction(#selector(colorChanged))
            panel.orderFront(nil)
            doc.history.checkpoint()
        case "slider":
            doc.history.checkpoint()
            gesture = "slider"
            slide(pos(event).x)
        default:
            if name.hasPrefix("style"), let i = selected, let s = Int(name.dropFirst(5)), let m = mark {
                doc.history.checkpoint()
                doc.frame.marks[i].style = s
                styles[m.tool] = s
                persist()
            }
        }
        needsDisplay = true
    }
    @objc func colorChanged(_ sender: NSColorPanel) {
        color = sender.color.rgb
        if let i = selected {
            doc.frame.marks[i].color = color
            persist()
        }
    }
    func slide(_ x: CGFloat) {
        thickness = max(0.5, min(10, (x - sliderX) / 9.2))
        if let i = selected {
            if doc.frame.marks[i].tool == .spotlight { doc.frame.marks[i].opacity = nil }
            doc.frame.marks[i].size = thickness
            let m = doc.frame.marks[i]
            if m.tool == .text {
                doc.frame.marks[i].fitText()
            } else if m.tool == .counter {
                let delta = P(x: thickness * 8, y: thickness * 8)
                doc.frame.marks[i].a = m.rect.center - delta
                doc.frame.marks[i].b = m.rect.center + delta
            }
        }
        needsDisplay = true
    }
    func showTools() {
        let menu = NSMenu()
        for t in toolbar.visibleTools where !buttons.contains(where: { $0.1 == t.rawValue }) {
            let item = NSMenuItem(
                title: t.label, action: #selector(toolClicked), keyEquivalent: t == Tool.image ? "v" : t.key)
            item.keyEquivalentModifierMask = t == Tool.image ? .command : []
            item.target = self
            item.representedObject = t.rawValue
            let img = NSImage(size: NSSize(width: 20, height: 20), flipped: true) { r in
                icon(t.rawValue, r.center, .white)
                return true
            }
            img.isTemplate = true
            item.image = img
            menu.addItem(item)
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(app.item("Customize Toolbar…", "customizeToolbar"))
        menu.popUp(
            positioning: nil,
            at: P(x: (buttons.first(where: { $0.1 == "more" })?.0.midX ?? pointer.x) - 26, y: 47), in: self)
    }
    @objc func toolClicked(_ item: NSMenuItem) {
        guard let t = Tool(rawValue: item.representedObject as? String ?? "") else { return }
        if t == .image { app.pasteOverlay() } else { choose(t) }
    }
    func insert(_ m: Mark) {
        doc.history.checkpoint()
        doc.frame.marks.append(m)
        selected = doc.frame.marks.count - 1
        tool = m.tool
        selection = nil
        persist()
    }
    func erase() {
        if let r = selection {
            insert(Mark(tool: .blur, a: r.origin, b: r.end, style: 2))
        } else if let i = selected {
            doc.history.checkpoint()
            doc.frame.marks.remove(at: i)
            choose(.select)
            persist()
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        start = pos(event)
        anchor = pan
        gesture = "pan"
    }
    override func rightMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
    override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }
    override func mouseDown(with event: NSEvent) {
        let p = pos(event)
        finishTyping()
        window?.makeFirstResponder(self)
        gesture = ""
        start = p
        anchor = point(p)
        initial = nil
        if let hit = buttons.first(where: { $0.0.contains(p) }) {
            action(hit.1, event)
            return
        }
        if p.y < 52 {
            window?.performDrag(with: event)
            return
        }
        if popup.contains(p) { return }
        if quickZoom {
            gesture = "quickZoom"
            return
        }
        if let rule = floatingRule {
            floatingRule = nil
            measureKey = nil
            insert(rule)
            return
        }
        if space || event.buttonNumber == 2 {
            gesture = "pan"
            anchor = pan
            return
        }
        if let i = handles.firstIndex(where: { ($0 - p).length <= 7 }) {
            handle = i
            if let m = mark {
                initial = m
                gesture = "resize"
            } else if let r = selection {
                initialRect = r
                gesture = "cropResize"
            }
            return
        }
        if let r = selection, r.contains(anchor) {
            initialRect = r
            gesture = "cropMove"
            return
        }
        selection = nil
        if let i = doc.frame.marks.lastIndex(where: { $0.hit(anchor, tolerance: 5 / zoom) }),
            tool == .select || selected != nil
        {
            let m = doc.frame.marks[i]
            selected = i
            tool = m.tool
            initial = m
            gesture = "move"
            if event.modifierFlags.contains(.option) {
                insert(m)
                gesture = "moving"
                return
            }
            if event.clickCount == 2 && m.tool == .text {
                gesture = ""
                beginText(m.a, i)
            }
            needsDisplay = true
            return
        }
        selected = nil
        needsDisplay = true
        if tool == .image { tool = .select }
        if tool == .select {
            guard frameRect.contains(anchor) else { return }
            if event.modifierFlags.contains(.command) {
                findEdges(horizontal: true, vertical: true)
                return
            }
            gesture = "crop"
            return
        }
        if tool == .text {
            beginText(anchor, nil)
            return
        }
        var m = Mark(
            tool: tool, a: anchor, b: anchor, color: tool == .highlighter ? 0xffdb14 : color, size: thickness,
            style: styles[tool] ?? 0)
        if tool == .counter {
            m.text = String(doc.frame.marks.filter { $0.tool == .counter }.count + 1)
            m.a = anchor - P(x: 24, y: 24)
            m.b = anchor + P(x: 24, y: 24)
            insert(m)
            return
        }
        if tool == .freehand { m.points = [anchor] }
        initial = m
        gesture = "draw"
    }
    override func mouseDragged(with event: NSEvent) {
        let p = pos(event)
        if space && ["drawing", "crop", "draw"].contains(gesture) {
            let delta = (p - (spaceStart ?? pointer)) * (1 / zoom)
            spaceStart = p
            start = start + delta * zoom
            anchor = anchor + delta
            if gesture == "crop" {
                selection = selection?.moved(delta).intersection(frameRect)
                if selection?.isEmpty == true { selection = nil }
            } else if let i = selected {
                doc.frame.marks[i].translate(delta)
                initial?.translate(delta)
            }
            needsDisplay = true
            return
        }
        pointer = p
        let dp = p - start
        let delta = dp * (1 / zoom)
        var q = anchor + delta
        let shift = event.modifierFlags.contains(.shift)
        defer { needsDisplay = true }
        switch gesture {
        case "quickZoom": zoomBox = R(start, p)
        case "pan": pan = anchor + dp
        case "slider": slide(p.x)
        case "crop":
            if shift { q = square(anchor, q) }
            let r = R(anchor, q).integral.intersection(frameRect)
            if !r.isEmpty { selection = event.modifierFlags.contains(.option) ? doc.base.trimmed(r) : r }
        case "cropResize", "cropMove":
            let offset = P(
                x: max(frameRect.minX - initialRect.minX, min(delta.x, frameRect.maxX - initialRect.maxX)),
                y: max(frameRect.minY - initialRect.minY, min(delta.y, frameRect.maxY - initialRect.maxY)))
            let r = (gesture == "cropMove" ? initialRect.moved(offset) : initialRect.resized(handle, by: delta))
                .integral.intersection(frameRect)
            if !r.isEmpty { selection = r }
        case "move", "resize", "draw", "moving", "resizing", "drawing":
            guard var m = initial else { return }
            if gesture == "draw" || gesture == "move" || gesture == "resize" {
                doc.history.checkpoint()
                if gesture == "draw" {
                    doc.frame.marks.append(m)
                    selected = doc.frame.marks.count - 1
                    gesture = "drawing"
                } else {
                    gesture = gesture == "move" ? "moving" : "resizing"
                }
            }
            guard let i = selected else { return }
            if gesture == "moving" {
                m.translate(delta)
                if !event.modifierFlags.contains(.option) { snap(&m, at: i) }
            } else if gesture == "resizing" {
                if m.tool.directional {
                    if handle == 0 {
                        m.a = m.a + delta
                    } else if handle == 2 {
                        m.b = m.b + delta
                    } else {
                        m.points = [q * 2 - m.rect.center]
                    }
                } else {
                    m.resize(to: m.rect.resized(handle, by: delta))
                }
            } else {
                if m.tool == .freehand {
                    m.points.append(q)
                    m.a = P(x: min(m.a.x, q.x), y: min(m.a.y, q.y))
                    m.b = P(x: max(m.b.x, q.x), y: max(m.b.y, q.y))
                    initial = m
                } else {
                    if m.tool.directional && (shift || m.tool == .ruler) {
                        if abs(delta.x) > abs(delta.y) { q.y = anchor.y } else { q.x = anchor.x }
                    } else if shift || m.tool == .magnifier {
                        q = square(anchor, q)
                    }
                    m.b = q
                    if m.tool == .arrow && event.modifierFlags.contains(.command) {
                        m.b = m.a
                        m.a = q
                    }
                }
            }
            doc.frame.marks[i] = m
        default: break
        }
    }
    func snap(_ mark: inout Mark, at index: Int) {
        let r = mark.rect
        var dx = 4 / zoom
        var dy = 4 / zoom
        let targets = doc.frame.marks.enumerated().compactMap { i, other in
            i != index && other.tool == mark.tool ? other.rect : nil
        }
        for t in targets {
            for distance in [t.minX - r.minX, t.maxX - r.maxX, t.midX - r.midX] where abs(distance) < abs(dx) {
                dx = distance
            }
            for distance in [t.minY - r.minY, t.maxY - r.maxY, t.midY - r.midY] where abs(distance) < abs(dy) {
                dy = distance
            }
        }
        mark.translate(P(x: abs(dx) < 4 / zoom ? dx : 0, y: abs(dy) < 4 / zoom ? dy : 0))
    }
    override func mouseUp(with event: NSEvent) {
        if gesture == "quickZoom" {
            if let r = zoomBox, r.width > 3, r.height > 3 {
                fit(R(point(r.origin), point(r.end)))
            } else {
                setZoom(zoom * 2, around: start)
            }
            zoomBox = nil
        }
        if ["drawing", "resizing", "moving", "slider"].contains(gesture) { persist() }
        gesture = ""
        initial = nil
        needsDisplay = true
    }
    func beginText(_ p: P, _ index: Int?) {
        let m = index.map { doc.frame.marks[$0] }
        let v = view(p)
        let f = NSTextField(
            frame: R(
                x: v.x - 3, y: v.y - 2, width: max(160, bounds.width - v.x),
                height: max(32, zoom * (m?.size ?? thickness) * 14)))
        f.isBordered = false
        f.drawsBackground = false
        f.font = .systemFont(ofSize: (m?.size ?? thickness) * 10 * zoom, weight: .medium)
        if let m, m.textBadge == true {
            f.drawsBackground = true
            f.backgroundColor = C(hex: m.color).luminance > 0.18 ? .black : .white
        }
        f.textColor = C(hex: m?.color ?? color)
        f.stringValue = m?.text ?? ""
        f.delegate = self
        f.focusRingType = .none
        field = f
        typing = p
        editing = index
        addSubview(f)
        window?.makeFirstResponder(f)
    }
    func controlTextDidEndEditing(_ obj: Notification) { finishTyping() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            field?.stringValue = ""
            finishTyping()
            return true
        }
        if selector == #selector(NSResponder.insertNewline(_:)) {
            finishTyping()
            return true
        }
        return false
    }
    func finishTyping() {
        guard let f = field, let p = typing else { return }
        let index = editing
        field = nil
        typing = nil
        editing = nil
        f.delegate = nil
        f.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
        guard !f.stringValue.isEmpty else { return }
        var m =
            index.map { doc.frame.marks[$0] } ?? Mark(tool: .text, a: p, b: p, color: color, size: thickness)
        m.text = f.stringValue
        m.fitText()
        if let i = index {
            doc.history.checkpoint()
            doc.frame.marks[i] = m
            persist()
        } else {
            insert(m)
        }
    }
    override func scrollWheel(with event: NSEvent) {
        if measureKey != nil {
            sensitivity = min(80, max(0, sensitivity + (event.scrollingDeltaY > 0 ? 1 : -1)))
            updateRule()
            return
        }
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
            pan = pan + P(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
            needsDisplay = true
        } else {
            setZoom(zoom * pow(1.15, max(-3, min(3, event.scrollingDeltaY))), around: pos(event))
        }
    }
    override func magnify(with event: NSEvent) { setZoom(zoom * (1 + event.magnification), around: pos(event)) }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            space = false
            spaceStart = nil
            NSCursor.arrow.set()
        }
        if event.keyCode == 6 {
            quickZoom = false
            NSCursor.arrow.set()
        }
        if event.keyCode == measureKey {
            measureKey = nil
            floatingRule = nil
            needsDisplay = true
        }
    }
    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let flags = event.modifierFlags
        if handleModified(event) { return }
        if flags.contains(.command) || flags.contains(.control) {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 53:
            if selected != nil || selection != nil || tool != .select || floatingRule != nil || quickZoom {
                resetModifiers()
                choose(.select)
            } else {
                app.copyImage()
            }
        case 36, 76: crop()
        case 49:
            space = true
            NSCursor.openHand.set()
        case 48: copyColor(darkest: flags.contains(.shift))
        case 51, 117: erase()
        case 123...126:
            moveSelection(event.keyCode, large: flags.contains(.shift), resize: flags.contains(.option))
        case 30, 33:
            guard let r = selection else { return }
            let step: CGFloat = flags.contains(.shift) ? 10 : 1
            let delta = event.keyCode == 33 ? -step : step
            if r.width + 2 * delta > 0 && r.height + 2 * delta > 0 {
                selection = r.pad(delta).intersection(frameRect)
                needsDisplay = true
            }
        default:
            if let n = Int(key), n > 0, mark?.tool == .spotlight || mark?.tool == .image {
                changeMark { $0.opacity = CGFloat(n) / 10 }
            } else if key == "1" || key == "2" {
                startRule(event.keyCode)
            } else if key == "z" {
                quickZoom = true
                NSCursor.crosshair.set()
            } else if key == "+" || key == "=" {
                setZoom(zoom * 1.25)
            } else if key == "-" || key == "_" {
                setZoom(zoom / 1.25)
            } else if key == "q" || key == "w"
                || Tool.allCases.contains(where: { !key.isEmpty && $0.key == key })
            {
                handleLetter(key)
            } else {
                super.keyDown(with: event)
            }
        }
    }
    func copyColor(darkest: Bool = false) {
        var c = sample
        if darkest {
            let p = point(pointer)
            for x in -10..<10 {
                for y in -10..<10 {
                    let q = p + P(x: x, y: y)
                    if frameRect.contains(q) {
                        let s = doc.base.sample(q)
                        if s.luminance < c.luminance { c = s }
                    }
                }
            }
        }
        app.put(c.hex)
        toast(c.hex + " copied")
    }
    func findEdges(horizontal: Bool, vertical: Bool) {
        guard frameRect.contains(anchor) else { return }
        let color = doc.base.sample(anchor).rgb
        func edge(_ dx: CGFloat, _ dy: CGFloat) -> P {
            let d = P(x: dx, y: dy)
            var p = anchor
            while frameRect.contains(p + d) && doc.base.sample(p + d).rgb == color { p = p + d }
            return p
        }
        let a = horizontal ? edge(-1, 0) : anchor
        let b = horizontal ? edge(1, 0) : anchor
        let c = vertical ? edge(0, -1) : anchor
        let d = vertical ? edge(0, 1) : anchor
        selection = R(x: a.x, y: c.y, width: b.x - a.x + 1, height: d.y - c.y + 1)
        needsDisplay = true
    }
    func dragFile(_ event: NSEvent) {
        guard let file = app.temporaryImage() else { return }
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(R(x: 190, y: 6, width: 64, height: 40), contents: doc.base.ns)
        beginDraggingSession(with: [item], event: event, source: self)
            .animatesToStartingPositionsOnCancelOrFail = false
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    { .copy }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        app.load(sender.draggingPasteboard)
        return true
    }
}
func square(_ a: P, _ b: P) -> P {
    let d = b - a
    let l = max(abs(d.x), abs(d.y))
    return a + P(x: d.x < 0 ? -l : l, y: d.y < 0 ? -l : l)
}
