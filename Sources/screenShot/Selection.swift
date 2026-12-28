import AppKit

// Only the small tracking layers move during a drag. The original pixels also
// back the two magnifiers and are the sole source of the eventual crop.
@MainActor final class SelectionLayers {
    let backdrop = CALayer()
    let horizontal = CALayer(), vertical = CALayer()
    let shades = (0..<4).map { _ in CALayer() }
    let inside = CALayer(), outside = CALayer()
    let cursor = CALayer(), highlight = CALayer()
    let lens = CALayer(), detail = CALayer()
    private let bounds: R
    private let cross: CGImage?
    private let camera: CGImage?

    init(_ bounds: R, bitmap: Bitmap, scale: CGFloat) {
        self.bounds = bounds
        let icon = R(x: 0, y: 0, width: 23, height: 23)
        cross =
            Bitmap.render(icon, scale: scale) {
                let outline = C.white.withAlphaComponent(0.8)
                box(R(x: 0, y: 10, width: 23, height: 3), outline)
                box(R(x: 10, y: 0, width: 3, height: 10), outline)
                box(R(x: 10, y: 13, width: 3, height: 10), outline)
                box(R(x: 1, y: 11, width: 21, height: 1), .black)
                box(R(x: 11, y: 1, width: 1, height: 21), .black)
            }?.image
        camera =
            Bitmap.render(icon, scale: scale) {
                box(R(x: 7, y: 3, width: 9, height: 6), .white, 3)
                box(R(x: 0, y: 5, width: 23, height: 16), .white, 3)
                box(R(x: 8, y: 4, width: 7, height: 6), .black, 2)
                box(R(x: 1, y: 6, width: 21, height: 14), .black, 2)
                dot(P(x: 11.5, y: 13), 5, .white)
                dot(P(x: 11.5, y: 13), 3.5, .black)
                dot(P(x: 18, y: 8), 1, .white)
            }?.image
        cursor.bounds = icon
        backdrop.frame = bounds
        for image in [backdrop, detail] {
            image.contents = bitmap.image
            image.contentsScale = bitmap.scale
            image.magnificationFilter = .nearest
        }
        for shade in shades { shade.backgroundColor = C.black.withAlphaComponent(0.5).cgColor }
        inside.borderWidth = 1
        inside.borderColor = C.white.withAlphaComponent(0.4).cgColor
        outside.borderWidth = 1
        outside.borderColor = C.black.withAlphaComponent(0.2).cgColor
        highlight.backgroundColor = C(hex: 0x88B9E4, alpha: 0.5).cgColor
        for guide in [horizontal, vertical] {
            let across = guide === horizontal
            let length = across ? bounds.width : bounds.height
            guide.bounds = R(x: 0, y: 0, width: across ? length : 1, height: across ? 1 : length)
            guide.contents =
                Bitmap.render(guide.bounds, scale: scale) {
                    for i in stride(from: CGFloat(0), to: length, by: 3) {
                        let dark = Int(i) % 6 == 0
                        let color = dark ? C.black.withAlphaComponent(0.4) : C.white.withAlphaComponent(0.5)
                        color.setFill()
                        R(x: across ? i : 0, y: across ? 0 : i, width: across ? 2 : 1, height: across ? 1 : 2)
                            .fill()
                    }
                }?.image
        }
        lens.bounds = R(x: 0, y: 0, width: 156, height: 156)
        lens.cornerRadius = 8
        lens.masksToBounds = true
        lens.backgroundColor = C.black.cgColor
        lens.borderWidth = 2
        lens.borderColor = C.black.cgColor
        lens.addSublayer(detail)
        let reticle = CALayer()
        reticle.frame = lens.bounds
        reticle.contents =
            Bitmap.render(lens.bounds, scale: scale) {
                let ink = C.black.withAlphaComponent(0.3)
                ink.setFill()
                let cross = NSBezierPath(rect: R(x: 74, y: 0, width: 8, height: 156))
                cross.appendRect(R(x: 0, y: 74, width: 156, height: 8))
                cross.fill()
                box(lens.bounds.pad(-2.5), C.white.withAlphaComponent(0.45), 6, stroke: 1)
            }?.image
        lens.addSublayer(reticle)
    }

    func install(in root: CALayer) {
        for layer in [backdrop] + shades + [outside, inside, highlight, horizontal, vertical, lens, cursor] {
            root.addSublayer(layer)
        }
    }

    func update(pointer p: P, selection: R?, zoomed: Bool, magnify: Bool, pickingWindow: Bool, target: R?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let active = bounds.contains(p) || selection != nil
        let dragging = selection?.isEmpty == false
        let guides = active && !dragging && !pickingWindow
        horizontal.isHidden = !guides
        vertical.isHidden = !guides
        if guides {
            horizontal.frame.origin = P(x: 0, y: p.y - 1)
            vertical.frame.origin = P(x: p.x - 1, y: 0)
        }
        cursor.isHidden = !active
        cursor.contents = pickingWindow ? camera : cross
        // The pointer sits just outside the selected corner while dragging.
        if let selection, dragging {
            cursor.frame.origin = p - P(x: p.x > selection.midX ? 11 : 12, y: p.y > selection.midY ? 11 : 13)
        } else {
            cursor.frame.origin = p - P(x: 12, y: 12)
        }
        highlight.isHidden = target == nil
        if let target { highlight.frame = target }

        backdrop.contentsRect =
            zoomed
            ? R(x: 0.9 * p.x / bounds.width, y: 0.9 * p.y / bounds.height, width: 0.1, height: 0.1)
            : R(x: 0, y: 0, width: 1, height: 1)
        for shade in shades { shade.isHidden = !dragging }
        inside.isHidden = !dragging
        outside.isHidden = !dragging
        if let selection, dragging {
            let r = zoomed ? R(p + (selection.origin - p) * 10, p + (selection.end - p) * 10) : selection
            let clipped = r.intersection(bounds)
            shades[0].frame = R(.zero, P(x: bounds.width, y: clipped.minY))
            shades[1].frame = R(P(x: 0, y: clipped.maxY), bounds.end)
            shades[2].frame = R(P(x: 0, y: clipped.minY), P(x: clipped.minX, y: clipped.maxY))
            shades[3].frame = R(P(x: clipped.maxX, y: clipped.minY), P(x: bounds.width, y: clipped.maxY))
            inside.frame = r
            outside.frame = r.pad(1)
        }
        lens.isHidden = !active || !magnify || zoomed || pickingWindow
        if !lens.isHidden {
            lens.frame.origin = P(
                x: p.x >= 167 ? p.x - 167 : p.x + 11,
                y: p.y + 166 <= bounds.height ? p.y + 10 : p.y - 166)
            let origin = lens.bounds.center - cursor.frame.center * 8
            detail.frame = R(origin: origin, size: CGSize(width: bounds.width * 8, height: bounds.height * 8))
        }
    }
}
