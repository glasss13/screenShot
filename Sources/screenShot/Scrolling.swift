import AppKit

// Match a sparse grid of luminance samples in successive viewport images.
// Ignore the top and bottom margins to reduce interference from sticky UI.
struct Stitcher {
    static func rows(_ image: Bitmap) -> [[Int]] {
        guard let ctx = image.pixels, let data = ctx.data else { return [] }
        let width = ctx.width
        return (0..<ctx.height).map { y in
            let row = data.advanced(by: y * ctx.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            return (1...32).map { i in
                let x = (i * width / 33) * 4
                let sum = Int(row[x]) + 2 * Int(row[x + 1]) + Int(row[x + 2])
                return sum / 4
            }
        }
    }
    static func shift(_ old: [[Int]], _ new: [[Int]]) -> Int {
        let h = old.count
        guard h == new.count, h > 20 else { return 0 }
        var best = Double.infinity
        var result = 0
        var zero = 0.0
        for d in 0...h * 2 / 3 {
            var sum = 0
            var n = 0
            for y in stride(from: h / 10, to: h - d - h / 10, by: max(1, (h - d) / 60)) {
                let a = old[y + d]
                let b = new[y]
                for x in a.indices {
                    sum += min(48, abs(a[x] - b[x]))
                    n += 1
                }
            }
            let err = Double(sum) / Double(max(1, n))
            if d == 0 {
                zero = err
                if err < 0.04 { return 0 }
            }
            if err < best {
                best = err
                result = d
            }
        }
        return best < zero * 0.82 && best < 14 ? result : 0
    }
    static func combine(_ parts: [(Bitmap, Int)], up: Bool) -> Bitmap? {
        guard let first = parts.first else { return nil }
        let scale = first.0.scale
        let height = parts.reduce(0) { $0 + $1.1 }
        let rect = R(x: 0, y: 0, width: first.0.bounds.width, height: CGFloat(height) / scale)
        return Bitmap.render(rect, scale: scale) {
            var y: CGFloat = 0
            for (img, delta) in parts {
                let h = CGFloat(delta) / scale
                let offset = up ? rect.height - y - h : y + h - img.bounds.height
                // Retain the first header and the final footer. Place the seam
                // in the moving body, away from fixed navigation bars.
                saved {
                    if y > 0 {
                        let margin = min(img.bounds.height * 0.12, (img.bounds.height - h) / 2)
                        let cut = up ? offset + img.bounds.height - margin : offset + margin
                        let clip =
                            up
                            ? R(x: 0, y: 0, width: rect.width, height: cut)
                            : R(x: 0, y: cut, width: rect.width, height: rect.height - cut)
                        NSBezierPath(rect: clip).addClip()
                    }
                    img.draw(in: img.bounds.moved(P(x: 0, y: offset)))
                }
                y += h
            }
        }
    }
}
extension Capture {
    func scroll(_ screen: NSScreen, _ rect: R, _ first: Bitmap) {
        let up = mode == .up
        NSApp.deactivate()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .scrollWheel]) {
            [weak self] e in
            if e.type == .scrollWheel && e.cgEvent?.getIntegerValueField(.eventSourceUserData) == 51273 {
                return
            }
            self?.job?.cancel()
        }
        job = Task { @MainActor in
            var parts = [(first, first.image.height)]
            var height = first.image.height
            var rows = Stitcher.rows(first)
            do {
                try await Task.sleep(for: .milliseconds(240))
                let limit = max(first.image.height, defaults.integer(forKey: "heightLimit"))
                let amount = Int32(max(4, min(280, rect.height * 0.4)))
                while height < limit && !Task.isCancelled {
                    guard
                        let event = CGEvent(
                            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                            wheel1: up ? amount : -amount, wheel2: 0, wheel3: 0)
                    else { break }
                    event.location = P(
                        x: screen.frame.minX + rect.midX,
                        y: (NSScreen.screens.first?.frame.maxY ?? 0) - screen.frame.maxY + rect.midY)
                    event.setIntegerValueField(.eventSourceUserData, value: 51273)
                    event.post(tap: .cghidEventTap)
                    try await Task.sleep(for: .milliseconds(480 - defaults.integer(forKey: "speed") * 80))
                    let shot = try await snapshot(screen, rect: rect)
                    let next = Stitcher.rows(shot)
                    let delta = up ? Stitcher.shift(next, rows) : Stitcher.shift(rows, next)
                    guard delta > 0 else { break }
                    let d = min(delta, limit - height)
                    parts.append((shot, d))
                    rows = next
                    height += d
                    if height * first.image.width > 110_000_000 { break }
                }
            } catch is CancellationError {} catch {
                fail(error)
                return
            }
            if let result = Stitcher.combine(parts, up: up) {
                finish(result)
                if parts.count == 1 { app?.editor?.toast("No scrolling detected") }
            } else {
                fail(Failure.empty)
            }
        }
    }
}
