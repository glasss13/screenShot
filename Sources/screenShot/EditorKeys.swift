import AppKit

extension Editor {
    func resetModifiers() {
        space = false
        spaceStart = nil
        quickZoom = false
        zoomBox = nil
        measureKey = nil
        floatingRule = nil
        needsDisplay = true
    }

    func fitImage() { fit(doc.extent) }
    func zoomToSelection() { if let selection { fit(selection) } }
    func fit(_ rect: R) {
        guard !rect.isEmpty else { return }
        zoom = max(0.01, min(64, min((canvas.width - 24) / rect.width, (canvas.height - 24) / rect.height)))
        pan = (frameRect.center - rect.center) * zoom
        needsDisplay = true
    }
    func zoomCorner(_ end: Bool) {
        guard let selection else { return }
        zoom = max(4, zoom)
        pan = (frameRect.center - (end ? selection.end : selection.origin)) * zoom
        needsDisplay = true
    }

    @objc func drawCommand(_ item: NSMenuItem) { handleLetter(item.keyEquivalent) }
    func handleLetter(_ key: String) {
        if key == "q" || key == "w" {
            zoomCorner(key == "w")
            return
        }
        if let selection {
            switch key {
            case "a":
                self.selection = doc.base.trimmed(selection)
                needsDisplay = true
                return
            case "c":
                let color = doc.base.averageColor(in: selection)
                app.put(color.hex)
                toast(color.hex + " copied")
                return
            case "b":
                insert(Mark(tool: .blur, a: selection.origin, b: selection.end, size: thickness))
                return
            default: break
            }
        }
        if let tool = Tool.allCases.first(where: { !key.isEmpty && $0.key == key }) { choose(tool) }
    }
    func duplicate(_ source: Mark? = nil) {
        guard var m = source ?? mark else { return }
        m.translate(m.rect.intersects(frameRect) ? P(x: 12, y: 12) : frameRect.center - m.rect.center)
        insert(m)
    }
    @discardableResult func copyAnnotation() -> Bool {
        guard let m = mark else { return false }
        let bounds = m.tool == .arrow ? m.strokePath.bounds : m.rect
        let box = bounds.pad(max(2, m.size * 6)).integral
        guard
            let bitmap = Bitmap.render(
                box, scale: doc.base.scale, paint: { m.draw(base: doc.base, assets: doc.assets) }),
            let png = bitmap.encoded()
        else { return false }
        app.pasteboard.clearContents()
        guard app.pasteboard.setData(png, forType: .png) else { return false }
        app.copiedMark = (app.pasteboard.changeCount, m, m.picture.flatMap { doc.assets[$0] })
        return true
    }
    func changeMark(_ action: (inout Mark) -> Void) {
        guard let i = selected, var m = mark else { return }
        action(&m)
        doc.history.checkpoint()
        doc.frame.marks[i] = m
        tool = m.tool
        persist()
    }

    // Command combinations are routed as key equivalents by AppKit before keyDown.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        if handleModified(event) { return true }
        if event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
            let key = event.charactersIgnoringModifiers?.lowercased(),
            key == "q" || key == "w" || Tool.allCases.contains(where: { !key.isEmpty && $0.key == key })
        {
            handleLetter(key)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    func handleModified(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        let code = event.keyCode
        if flags.contains(.command) && !flags.contains(.option) && !flags.contains(.control) {
            if (123...126).contains(code), selection != nil || selected != nil {
                moveSelection(code, large: flags.contains(.shift), resize: true)
                return true
            }
            if code == 36 || code == 76 {
                switch mark?.tool {
                case .ruler:
                    changeMark {
                        $0.tool = .arrow
                        $0.style = 3
                    }
                case .freehand, .highlighter: changeMark { $0.style = ($0.style + 1) % 2 }
                default: return false
                }
                return true
            }
            if ["=", "+"].contains(event.charactersIgnoringModifiers ?? "") {
                setZoom(zoom * 1.25)
                return true
            }
        }
        if flags.contains(.option) && !flags.contains(.command) {
            if mark?.tool == .freehand && (code == 125 || code == 126) {
                changeMark { $0.smoothing = min(8, max(0, ($0.smoothing ?? 0) + (code == 126 ? 1 : -1))) }
                return true
            }
            if code == 1 || code == 2 {
                startRule(code)
                return true
            }
        }
        return false
    }
    func moveSelection(_ code: UInt16, large: Bool, resize: Bool) {
        let d =
            [P(x: -1, y: 0), P(x: 1, y: 0), P(x: 0, y: 1), P(x: 0, y: -1)][Int(code) - 123] * (large ? 10 : 1)
        if selected != nil {
            changeMark { m in
                if !resize {
                    m.translate(d)
                } else if m.tool.directional {
                    m.b = m.b + d
                } else {
                    m.resize(to: m.rect.resized(4, by: d))
                }
            }
        } else if let r = selection {
            if resize {
                selection = R(
                    x: r.minX, y: r.minY, width: max(1, min(frameRect.maxX - r.minX, r.width + d.x)),
                    height: max(1, min(frameRect.maxY - r.minY, r.height + d.y)))
            } else {
                let dx = max(frameRect.minX - r.minX, min(d.x, frameRect.maxX - r.maxX))
                let dy = max(frameRect.minY - r.minY, min(d.y, frameRect.maxY - r.maxY))
                selection = r.offsetBy(dx: dx, dy: dy)
            }
            needsDisplay = true
        } else {
            startRule(code)
        }
    }

    func startRule(_ code: UInt16) {
        measureKey = code
        updateRule()
    }
    func updateRule() {
        guard let code = measureKey else { return }
        let p = point(pointer)
        defer { needsDisplay = true }
        guard frameRect.contains(p) else {
            floatingRule = nil
            return
        }
        let vertical = [1, 19, 125, 126].contains(code)
        let guide = code == 1 || code == 2
        let r =
            guide
            ? frameRect : doc.base.span(at: p, within: frameRect, vertical: vertical, tolerance: sensitivity)
        let a = vertical ? P(x: p.x, y: r.minY) : P(x: r.minX, y: p.y)
        let b = vertical ? P(x: p.x, y: r.maxY) : P(x: r.maxX, y: p.y)
        floatingRule = Mark(tool: guide ? .line : .ruler, a: a, b: b, color: color, size: guide ? 1 : 2)
    }
}

extension Bitmap {
    func averageColor(in rect: R) -> C {
        let r = rect.intersection(bounds).applying(.init(scaleX: scale, y: scale)).integral
        guard !r.isEmpty, let pixels, let raw = pixels.data else { return .clear }
        var red = 0
        var green = 0
        var blue = 0
        var alpha = 0
        for y in Int(r.minY)..<Int(r.maxY) {
            let row = raw.advanced(by: y * pixels.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in Int(r.minX)..<Int(r.maxX) {
                red += Int(row[x * 4])
                green += Int(row[x * 4 + 1])
                blue += Int(row[x * 4 + 2])
                alpha += Int(row[x * 4 + 3])
            }
        }
        let weight = CGFloat(max(1, alpha))
        return C(
            srgbRed: CGFloat(red) / weight, green: CGFloat(green) / weight, blue: CGFloat(blue) / weight,
            alpha: 1)
    }

    // Treat nearly identical pixels as a single run so antialiasing and noise
    // don't turn an apparently flat gap into a succession of one-pixel rulers.
    func span(at point: P, within bounds: R, vertical: Bool, tolerance: Int) -> R {
        let p = P(x: floor(point.x), y: floor(point.y))
        guard let pixels, let raw = pixels.data else { return R(origin: p, size: CGSize(width: 1, height: 1)) }
        let step = vertical ? P(x: 0, y: 1) : P(x: 1, y: 0)
        func bytes(_ q: P) -> UnsafeMutablePointer<UInt8> {
            raw.advanced(by: Int(q.y * scale) * pixels.bytesPerRow + Int(q.x * scale) * 4).assumingMemoryBound(
                to: UInt8.self)
        }
        let target = bytes(p)
        func end(_ dir: P) -> P {
            var q = p
            while bounds.contains(q + dir) {
                let test = bytes(q + dir)
                if (0..<4).contains(where: { abs(Int(test[$0]) - Int(target[$0])) > tolerance }) { break }
                q = q + dir
            }
            return q
        }
        return R(end(step * -1), end(step) + P(x: 1, y: 1))
    }

    // Remove the surrounding uniform margin from a rough crop.
    func trimmed(_ rect: R) -> R {
        let r = rect.intersection(bounds).integral
        guard !r.isEmpty, let pixels, let raw = pixels.data else { return rect }
        let x0 = Int(r.minX)
        let y0 = Int(r.minY)
        let x1 = Int(r.maxX)
        let y1 = Int(r.maxY)
        func color(_ x: Int, _ y: Int) -> Int {
            let bytes = raw.advanced(
                by: Int(CGFloat(y) * scale) * pixels.bytesPerRow + Int(CGFloat(x) * scale) * 4
            ).assumingMemoryBound(to: UInt8.self)
            return (Int(bytes[0]) << 16) | (Int(bytes[1]) << 8) | Int(bytes[2])
        }
        let corners = [color(x0, y0), color(x1 - 1, y0), color(x0, y1 - 1), color(x1 - 1, y1 - 1)]
        guard let bg = corners.first(where: { v in corners.filter { $0 == v }.count >= 3 }) else { return rect }
        var left = x1
        var top = y1
        var right = x0
        var bottom = y0
        for y in y0..<y1 {
            for x in x0..<x1 where color(x, y) != bg {
                left = min(left, x)
                right = max(right, x + 1)
                top = min(top, y)
                bottom = max(bottom, y + 1)
            }
        }
        guard right > left && bottom > top else { return rect }
        return R(x: left, y: top, width: right - left, height: bottom - top)
    }
}
