import AppKit

func icon(_ name: String, _ p: P, _ c: C) {
    func path(_ a: [CGFloat], _ fill: Bool = false) {
        let q = NSBezierPath()
        q.lineWidth = 1.2
        q.lineCapStyle = .round
        q.lineJoinStyle = .round
        for i in stride(from: 0, to: a.count, by: 2) {
            let v = p + P(x: a[i], y: a[i + 1])
            if i == 0 { q.move(to: v) } else { q.line(to: v) }
        }
        c.set()
        if fill { q.fill() } else { q.stroke() }
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat = 1.4) {
        box(R(x: p.x + x, y: p.y + y, width: w, height: h), c, radius, stroke: 1.15)
    }
    func file() {
        path([-4, 7, -4, -7, 0, -7, 5, -2, 5, 7, -4, 7])
        path([0, -7, 0, -2, 5, -2])
    }
    switch name {
    case "select":
        path([-8, -7, -6, 5, -3, 2, -1, 6, 1, 5, -1, 1, 3, 1], true)
        path([3, 4, 8, 4])
        path([5.5, 1.5, 5.5, 6.5])
        dot(p + P(x: 4, y: 6), 0.6, c)
    case "copy":
        file()
        path([-6, -4, -7, -4, -7, 7, -2, 7])
    case "save":
        path([-7, 7, -7, -4, -4, -7, 7, -7, 7, 7, -7, 7])
        rect(-4, 1, 8, 6, 0.5)
        path([-3, -4, 4, -4])
    case "pin":
        path([0, -8, 6, -4, 3, -2, 1, 4, -5, 0, -2, -2, 0, -8])
        path([-2, 2, -5, 8])
    case "drag":
        file()
        for x: CGFloat in [-14, -10, 11, 15] {
            for y: CGFloat in [-5, 0, 5] { dot(p + P(x: x, y: y), 1, c.withAlphaComponent(0.35)) }
        }
    case "arrow": path([-5, -5, -2, -7, 1, -2, 4, -4, 4, 7, -5, 1, -2, -1, -5, -5])
    case "text":
        label("T", p, .init(name: "Georgia-Bold", size: 15) ?? .boldSystemFont(ofSize: 15), c, center: true)
    case "ruler":
        path([-8, 6, -8, 0])
        path([8, 6, 8, 0])
        path([-8, 2, 8, 2])
        label("12", p + P(x: 0, y: -4), .systemFont(ofSize: 8, weight: .medium), c, center: true)
    case "rectangle": rect(-6.5, -6, 13, 12)
    case "freehand":
        path([-7, 7, -5, 2, 4, -7, 7, -4, -2, 5, -7, 7])
        path([2, -5, 5, -2])
    case "magnifier":
        rect(-7, -1, 8, 8, 4)
        rect(3, -7, 3.5, 3.5, 2)
        path([0, 0, 4, -4])
    case "more": for x: CGFloat in [-5, 0, 5] { dot(p + P(x: x, y: 0), 1.15, c) }
    case "back": path([2, -6, -3, 0, 2, 6])
    case "line": path([-7, 7, 7, -7])
    case "oval": rect(-7, -7, 14, 14, 7)
    default:
        let sf =
            [
                "cropCopy": "rectangle.on.rectangle", "fitSelection": "arrow.up.left.and.arrow.down.right",
                "ocr": "text.viewfinder", "measure": "ruler", "erase": "eraser", "clear": "xmark.circle",
                "blur": "drop", "highlighter": "highlighter", "counter": "1.circle",
                "spotlight": "circle.dashed", "image": "photo",
            ][name] ?? name
        if let img = NSImage(systemSymbolName: sf, accessibilityDescription: nil)?.withSymbolConfiguration(
            .init(pointSize: 14, weight: .regular).applying(.init(paletteColors: [c])))
        {
            img.draw(
                in: R(x: p.x - 8, y: p.y - 8, width: 16, height: 16), from: .zero, operation: .sourceOver,
                fraction: c.alphaComponent, respectFlipped: true, hints: nil)
        }
    }
}
