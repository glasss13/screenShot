import AppKit

func box(_ r: R, _ color: C, _ radius: CGFloat = 0, stroke: CGFloat = 0) {
    let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    color.set()
    if stroke > 0 {
        p.lineWidth = stroke
        p.stroke()
    } else {
        p.fill()
    }
}
func line(_ a: P, _ b: P, _ color: C, _ width: CGFloat = 1) {
    let p = NSBezierPath()
    p.move(to: a)
    p.line(to: b)
    p.lineWidth = width
    p.lineCapStyle = .round
    color.setStroke()
    p.stroke()
}
func dot(_ p: P, _ radius: CGFloat, _ color: C) {
    color.setFill()
    NSBezierPath(ovalIn: R(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius)).fill()
}
func label(_ text: String, _ p: P, _ font: NSFont, _ color: C = .white, center: Bool = false) {
    let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let size = (text as NSString).size(withAttributes: attr)
    (text as NSString).draw(
        at: center ? P(x: p.x - size.width / 2, y: p.y - size.height / 2) : p, withAttributes: attr)
}
func saved(_ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

extension Mark {
    func draw(base: Bitmap, assets: [String: Bitmap]) {
        let c = C(hex: color)
        var r = rect
        if let turns, turns != 0, tool == .image || tool == .text || tool == .counter {
            let transform = NSAffineTransform()
            transform.translateX(by: r.midX, yBy: r.midY)
            transform.rotate(byDegrees: CGFloat(turns * 90))
            transform.translateX(by: -r.midX, yBy: -r.midY)
            transform.concat()
            if abs(turns) % 2 == 1 {
                r = R(x: r.midX - r.height / 2, y: r.midY - r.width / 2, width: r.height, height: r.width)
            }
        }
        c.set()
        switch tool {
        case .select: break
        case .arrow, .line, .ruler, .freehand:
            let p = strokePath
            p.lineWidth = tool == .arrow ? size * 2 : size
            p.lineJoinStyle = .round
            p.lineCapStyle = .round
            if tool == .freehand && style == 1 {
                let smooth = smoothPoints
                for (a, b) in zip(smooth, smooth.dropFirst()) {
                    line(a, b, c, size * min(2, max(0.5, 10 / max(1, (b - a).length))))
                }
            } else if tool == .arrow && style == 0 && bend == nil {
                let dir = (b - a) * (1 / max(1, (b - a).length))
                let side = P(x: -dir.y, y: dir.x)
                let end = b - dir * min(size * 14, (b - a).length * 0.55)
                let shape = NSBezierPath()
                shape.move(to: a + side * size)
                shape.line(to: end + side * (size * 3.1))
                shape.line(to: end + side * (size * 6.2))
                shape.line(to: b)
                shape.line(to: end - side * (size * 6.2))
                shape.line(to: end - side * (size * 3.1))
                shape.line(to: a - side * size)
                shape.close()
                shape.fill()
            } else {
                p.stroke()
            }
            func head(_ pt: P, _ from: P) {
                let u = (from - pt) * (1 / max(1, (from - pt).length))
                let n = P(x: -u.y, y: u.x)
                let q = NSBezierPath()
                q.lineWidth = size * 2
                q.lineCapStyle = .round
                q.lineJoinStyle = .round
                q.move(to: pt + u * (7 * size) + n * (4 * size))
                q.line(to: pt)
                q.line(to: pt + u * (7 * size) - n * (4 * size))
                q.stroke()
            }
            if tool == .arrow && (style != 0 || bend != nil) {
                head(b, bend ?? a)
                if style == 3 { head(a, bend ?? b) }
            }
            if tool == .ruler {
                let v = (b - a) * (1 / max(1, (b - a).length))
                let n = P(x: -v.y * 9, y: v.x * 9)
                line(a - n, a + n, c, size)
                line(b - n, b + n, c, size)
                let txt = "\(Int((b-a).length.rounded())) pt"
                let w = CGFloat(txt.count * 11 + 18)
                box(R(x: r.midX - w / 2, y: r.midY - 14, width: w, height: 28), c, 5)
                label(txt, r.center, .systemFont(ofSize: 18, weight: .semibold), center: true)
            }
        case .rectangle, .oval:
            let p =
                tool == .oval
                ? NSBezierPath(ovalIn: r)
                : NSBezierPath(roundedRect: r, xRadius: style == 0 ? 6 : 0, yRadius: style == 0 ? 6 : 0)
            p.lineWidth = size
            if style == 3 {
                p.fill()
            } else if style == 2 {
                saved {
                    p.addClip()
                    for i in stride(from: r.minX - r.height, through: r.maxX, by: max(5, size * 3)) {
                        line(P(x: i, y: r.maxY), P(x: i + r.height, y: r.minY), c, size)
                    }
                }
                p.stroke()
            } else {
                p.stroke()
            }
        case .text:
            if textBadge == true {
                let background: C = c.luminance > 0.18 ? .black : .white
                box(r, background.withAlphaComponent(0.72), min(6, r.height / 4))
                NSBezierPath(rect: r).addClip()
                label(text, r.center, textFont, c, center: true)
            } else {
                (text as NSString).draw(in: r, withAttributes: [.font: textFont, .foregroundColor: c])
            }
        case .counter:
            let radius = min(r.width, r.height) / 2
            dot(r.center, radius + 2, .white)
            dot(r.center, radius, c)
            label(text, r.center, .systemFont(ofSize: radius * 1.18, weight: .bold), center: true)
        case .highlighter:
            box(r, c.withAlphaComponent(0.44), style == 0 ? 2 : min(r.width, r.height) / 2)
        case .spotlight:
            let path = NSBezierPath(rect: base.bounds)
            path.append(NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6))
            path.windingRule = .evenOdd
            C.black.withAlphaComponent(opacity ?? min(0.9, 0.32 + size * 0.07)).setFill()
            path.fill()
        case .magnifier:
            let lens = style == 0 ? NSBezierPath(ovalIn: r) : NSBezierPath(rect: r)
            let factor = 1 + size / 3
            saved {
                lens.addClip()
                base.draw(
                    in: R(
                        x: r.midX * (1 - factor), y: r.midY * (1 - factor), width: base.bounds.width * factor,
                        height: base.bounds.height * factor))
            }
            c.setStroke()
            lens.lineWidth = 3
            lens.stroke()
        case .blur:
            conceal(base)
        case .image:
            if let id = picture {
                assets[id]?.ns.draw(
                    in: r, from: .zero, operation: .sourceOver, fraction: opacity ?? 1, respectFlipped: true,
                    hints: nil)
            }
        }
    }

    private func conceal(_ base: Bitmap) {
        let area = rect.intersection(base.bounds)
        guard !area.isEmpty else { return }
        let bg = base.sample(area.origin)
        if style == 2 {
            box(area, bg)
            return
        }
        let block = max(2, size * 3.6)
        // Downsample each cell using a box filter before nearest-neighbor enlargement.
        // Sampling just the center pixel produces hard black blocks over text.
        guard let source = base.region(area) else { return }
        let width = max(1, Int((area.width / block).rounded()))
        let height = max(1, Int((area.height / block).rounded()))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        context.interpolationQuality = .high
        context.draw(source, in: R(x: 0, y: 0, width: width, height: height))
        guard let small = context.makeImage() else { return }
        saved {
            if style == 1 || style == 3 {
                let lines = base.textRegions()
                let path = NSBezierPath()
                for line in lines where line.intersects(area) {
                    path.appendRect(line.pad(2).intersection(area))
                }
                if path.isEmpty { return }
                path.addClip()
            }
            if style == 3 {
                box(area, bg)
                return
            }
            NSGraphicsContext.current?.imageInterpolation = .none
            Bitmap(small, scale: 1).draw(in: area)
        }
    }
}

final class Document {
    var history: History
    var assets: [String: Bitmap]
    var frame: Frame {
        get { history.frame }
        set { history.frame = newValue }
    }
    var base: Bitmap { assets[frame.base]! }
    init(_ bitmap: Bitmap) {
        let id = UUID().uuidString
        history = History(frame: Frame(base: id, crop: bitmap.bounds))
        assets = [id: bitmap]
    }
    init(history: History, assets: [String: Bitmap]) {
        self.history = history
        self.assets = assets
    }
    func add(_ b: Bitmap) -> String {
        let id = UUID().uuidString
        assets[id] = b
        return id
    }
    var extent: R {
        // Cropping masks even objects which cross the new edge. Reset Crop
        // can still recover them, since their editable geometry is untouched.
        guard frame.crop == base.bounds else { return frame.crop }
        return frame.marks.reduce(frame.crop) { partial, mark in
            let extra = mark.textBadge == true ? 0 : (mark.tool.directional ? mark.size * 6 : mark.size / 2)
            let rect = mark.tool == .arrow && mark.bend != nil ? mark.strokePath.bounds : mark.rect
            return partial.union(
                mark.style == 3 && (mark.tool == .rectangle || mark.tool == .oval) ? rect : rect.pad(extra))
        }.integral
    }
    func paint(excluding: Int? = nil) {
        saved {
            NSBezierPath(rect: frame.crop).addClip()
            base.draw(in: base.bounds)
        }
        saved {
            if frame.crop != base.bounds { NSBezierPath(rect: frame.crop).addClip() }
            for (i, m) in frame.marks.enumerated() where i != excluding {
                saved { m.draw(base: base, assets: assets) }
            }
        }
    }
    func render(_ selection: R? = nil) -> Bitmap? {
        Bitmap.render(selection ?? extent, scale: base.scale) { paint() }
    }
    func rotate(_ direction: Int) {
        let src = base.bounds
        let target = R(x: 0, y: 0, width: src.height, height: src.width)
        let transform = NSAffineTransform()
        transform.translateX(by: target.midX, yBy: target.midY)
        transform.rotate(byDegrees: direction > 0 ? 90 : -90)
        transform.translateX(by: -src.midX, yBy: -src.midY)
        guard
            let image = Bitmap.render(
                target, scale: base.scale,
                paint: {
                    transform.concat()
                    base.draw(in: src)
                })
        else { return }
        func rotated(_ p: P) -> P {
            direction > 0 ? P(x: src.height - p.y, y: p.x) : P(x: p.y, y: src.width - p.x)
        }
        history.checkpoint()
        let marks = frame.marks.map { item -> Mark in
            var m = item
            m.a = rotated(item.a)
            m.b = rotated(item.b)
            m.points = item.points.map(rotated)
            m.turns = ((item.turns ?? 0) + direction) % 4
            return m
        }
        frame = Frame(
            base: add(image), crop: R(rotated(frame.crop.origin), rotated(frame.crop.end)), marks: marks)
    }
    func flatten(_ selection: R? = nil) {
        let src = selection ?? extent
        let size = src.size
        let target = R(origin: .zero, size: size)
        guard
            let b = Bitmap.render(
                target, scale: base.scale,
                paint: {
                    let t = NSAffineTransform()
                    t.translateX(by: target.midX, yBy: target.midY)
                    t.translateX(by: -src.midX, yBy: -src.midY)
                    t.concat()
                    paint()
                })
        else { return }
        history.checkpoint()
        frame = Frame(base: add(b), crop: target)
    }
}

final class Shelf {
    let folder: URL
    var ids: [String]
    private let queue = DispatchQueue(label: "screenShot.history", qos: .utility)
    init(
        folder: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? App.name)
            .appendingPathComponent("History")
    ) {
        self.folder = folder
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        ids =
            (try? JSONDecoder().decode(
                [String].self, from: Data(contentsOf: folder.appendingPathComponent("index.json")))) ?? []
        ids = ids.filter { UUID(uuidString: $0) != nil }
    }
    func persist(_ doc: Document) {
        let h = doc.history
        if !ids.contains(h.id) { ids.insert(h.id, at: 0) }
        let expired = Array(ids.dropFirst(6))
        ids = Array(ids.prefix(6))
        let keep = h.assets
        doc.assets = doc.assets.filter { keep.contains($0.key) }
        let captures = doc.assets.mapValues { ($0.image, $0.scale) }
        queue.async { [folder, ids] in
            do {
                let fm = FileManager.default
                let dir = folder.appendingPathComponent(h.id)
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                for (id, (image, scale)) in captures {
                    let url = dir.appendingPathComponent(id + ".png")
                    if !fm.fileExists(atPath: url.path) {
                        let target = CGImageDestinationCreateWithURL(
                            url as CFURL, "public.png" as CFString, 1, nil)
                        guard let target else { return }
                        CGImageDestinationAddImage(
                            target, image,
                            [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale]
                                as CFDictionary)
                        guard CGImageDestinationFinalize(target) else {
                            try? fm.removeItem(at: url)
                            return
                        }
                    }
                }
                try JSONEncoder().encode(h).write(
                    to: dir.appendingPathComponent("edits.json"), options: .atomic)
                try JSONEncoder().encode(ids).write(
                    to: folder.appendingPathComponent("index.json"), options: .atomic)
                for file in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                where file.pathExtension == "png"
                    && !keep.contains(file.deletingPathExtension().lastPathComponent)
                { try? fm.removeItem(at: file) }
                for id in expired { try? fm.removeItem(at: folder.appendingPathComponent(id)) }
            } catch { NSLog("History write failed: %@", error.localizedDescription) }
        }
    }
    func flush() { queue.sync {} }
    func load(_ index: Int) -> Document? {
        guard ids.indices.contains(index) else { return nil }
        flush()
        let dir = folder.appendingPathComponent(ids[index])
        guard
            let h = try? JSONDecoder().decode(
                History.self, from: Data(contentsOf: dir.appendingPathComponent("edits.json"))),
            h.id == ids[index]
        else { return nil }
        var assets = [String: Bitmap]()
        for id in h.assets {
            guard UUID(uuidString: id) != nil, let img = Bitmap.read(dir.appendingPathComponent(id + ".png"))
            else { return nil }
            assets[id] = img
        }
        return Document(history: h, assets: assets)
    }
}
