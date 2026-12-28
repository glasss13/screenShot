import AppKit
import Vision

typealias P = CGPoint
typealias R = CGRect
typealias C = NSColor
let defaults = UserDefaults.standard

extension CGPoint {
    static func + (a: P, b: P) -> P { P(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: P, b: P) -> P { P(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: P, b: CGFloat) -> P { P(x: a.x * b, y: a.y * b) }
    var length: CGFloat { hypot(x, y) }
}
extension CGRect {
    init(_ a: P, _ b: P) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
    var center: P { P(x: midX, y: midY) }
    var end: P { P(x: maxX, y: maxY) }
    func pad(_ n: CGFloat) -> R { insetBy(dx: -n, dy: -n) }
    func moved(_ p: P) -> R { offsetBy(dx: p.x, dy: p.y) }
    var handles: [P] {
        [
            origin, P(x: midX, y: minY), P(x: maxX, y: minY), P(x: maxX, y: midY), end, P(x: midX, y: maxY),
            P(x: minX, y: maxY), P(x: minX, y: midY),
        ]
    }
    func resized(_ i: Int, by delta: P) -> R {
        var a = handles[i]
        var b = handles[(i + 4) % 8]
        if i == 1 || i == 5 {
            a.x = minX
            b.x = maxX
        } else {
            a.x += delta.x
        }
        if i == 3 || i == 7 {
            a.y = minY
            b.y = maxY
        } else {
            a.y += delta.y
        }
        return R(a, b)
    }
    var dimensions: String { "\(Int(width.rounded()))×\(Int(height.rounded()))pt" }
}
extension NSColor {
    convenience init(hex: Int, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    var rgb: Int {
        let c = usingColorSpace(.sRGB) ?? .black
        let v = [c.redComponent, c.greenComponent, c.blueComponent].map {
            Int((max(0, min(1, $0)) * 255).rounded())
        }
        return v[0] << 16 | v[1] << 8 | v[2]
    }
    var hex: String { String(format: "#%06X", rgb) }
    var luminance: CGFloat {
        let c = usingColorSpace(.sRGB) ?? .black
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return linear(c.redComponent) * 0.2126 + linear(c.greenComponent) * 0.7152 + linear(c.blueComponent)
            * 0.0722
    }
}
enum Tool: String, Codable, CaseIterable {
    case select, arrow, text, ruler, rectangle, freehand, magnifier, blur, highlighter, spotlight, counter,
        oval, line, image
    var key: String {
        ["v", "a", "t", "", "r", "d", "m", "b", "h", "s", "c", "o", "l", ""][
            Self.allCases.firstIndex(of: self)!]
    }
    var label: String {
        switch self {
        case .select: return "Crop/Select"
        case .blur: return "Blur/Erase"
        case .image: return "Paste Image"
        case .freehand: return "Freehand Drawing"
        default: return rawValue.capitalized
        }
    }
    var directional: Bool { self == .arrow || self == .line || self == .ruler }
}
struct Mark: Codable {
    var tool: Tool
    var a: P
    var b: P
    var color: Int = 0xFF1004
    var size: CGFloat = 3
    var style: Int = 0
    var text = ""
    var points: [P] = []
    var picture: String?
    var turns: Int?
    var opacity: CGFloat?
    var smoothing: Int?
    var textBadge: Bool?

    var textFont: NSFont {
        let weight: NSFont.Weight = style == 1 ? .bold : .medium
        if textBadge == true { return .monospacedDigitSystemFont(ofSize: size * 10, weight: weight) }
        return .systemFont(ofSize: max(10, size * 10), weight: weight)
    }

    mutating func fitText() {
        let badge = textBadge == true
        let font = badge ? textFont : NSFont.boldSystemFont(ofSize: max(10, size * 10))
        let measured = (text as NSString).size(withAttributes: [.font: font])
        b = a + P(x: ceil(measured.width) + (badge ? 16 : 5), y: ceil(measured.height) + (badge ? 8 : 4))
    }

    static func timestamp(_ date: Date, in bounds: R) -> Mark {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .current
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var mark = Mark(
            tool: .text, a: .zero, b: .zero, color: 0xFFFFFF, size: 1.6,
            text: format.string(from: date), textBadge: true)
        mark.fitText()
        // Scale the whole badge, including padding, without extending the exported image.
        let margin = min(12, bounds.width / 20, bounds.height / 10)
        let available = bounds.pad(-margin)
        let scale = min(1, available.width / mark.rect.width, available.height / mark.rect.height)
        let dimensions = mark.rect.end * scale
        mark.size *= scale
        mark.b = available.end
        mark.a = mark.b - dimensions
        return mark
    }
    var rect: R { R(a, b) }
    var bend: P? { points.first }
    mutating func translate(_ p: P) {
        a = a + p
        b = b + p
        points = points.map { $0 + p }
    }
    mutating func resize(to r: R) {
        let old = rect
        func map(_ p: P) -> P {
            P(
                x: r.minX + (p.x - old.minX) * r.width / max(old.width, 0.001),
                y: r.minY + (p.y - old.minY) * r.height / max(old.height, 0.001))
        }
        points = points.map(map)
        a = r.origin
        b = r.end
    }
    func hit(_ p: P, tolerance t: CGFloat) -> Bool {
        if tool.directional || tool == .freehand {
            let path = strokePath
            return path.cgPath.copy(
                strokingWithWidth: max(2 * t, 4 * size), lineCap: .round, lineJoin: .round, miterLimit: 4
            ).contains(p)
        }
        return rect.pad(t).contains(p)
    }
    var smoothPoints: [P] {
        guard let smoothing, smoothing > 0, points.count > 2 else { return points }
        var result = points
        for _ in 0..<smoothing {
            var last = result[0]
            for i in 1..<(result.count - 1) {
                let original = result[i]
                result[i] = (last + original * 2 + result[i + 1]) * 0.25
                last = original
            }
        }
        return result
    }
    var strokePath: NSBezierPath {
        let path = NSBezierPath()
        if tool == .freehand, let first = points.first {
            path.move(to: first)
            for pt in smoothPoints.dropFirst() { path.line(to: pt) }
        } else {
            path.move(to: a)
            if let c = bend {
                path.curve(to: b, controlPoint1: a + (c - a) * (2 / 3), controlPoint2: b + (c - b) * (2 / 3))
            } else {
                path.line(to: b)
            }
        }
        return path
    }
}
struct Frame: Codable {
    var base: String
    var crop: R
    var marks: [Mark] = []
}
struct History: Codable {
    var id = UUID().uuidString
    var frame: Frame
    var past: [Frame] = []
    var future: [Frame] = []
    mutating func checkpoint() {
        past.append(frame)
        if past.count > 60 { past.removeFirst() }
        future = []
    }
    mutating func undo(_ redo: Bool = false) {
        if redo {
            if let f = future.popLast() {
                past.append(frame)
                frame = f
            }
        } else if let f = past.popLast() {
            future.append(frame)
            frame = f
        }
    }
    var assets: Set<String> {
        var result = Set<String>()
        for f in past + [frame] + future {
            result.insert(f.base)
            result.formUnion(f.marks.compactMap(\.picture))
        }
        return result
    }
}
final class Bitmap {
    let image: CGImage
    let scale: CGFloat
    let ns: NSImage
    // Decode into a known color space. NSBitmapImageRep.colorAt returns calibrated
    // RGB for some tagged P3 files, even when the source profile is still P3.
    lazy var pixels: CGContext? = {
        guard
            let ctx = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: R(x: 0, y: 0, width: image.width, height: image.height))
        return ctx
    }()
    private var textBoxes: [R]?
    func textRegions() -> [R] {
        if let textBoxes { return textBoxes }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.recognitionLanguages = ["en-US"]
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let boxes = (request.results ?? []).map { observation -> R in
            let b = observation.boundingBox
            return R(
                x: b.minX * bounds.width, y: (1 - b.maxY) * bounds.height, width: b.width * bounds.width,
                height: b.height * bounds.height)
        }
        textBoxes = boxes
        return boxes
    }
    var bounds: R { R(origin: .zero, size: ns.size) }
    init(_ image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
        ns = NSImage(
            cgImage: image,
            size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
    }
    func sample(_ p: P) -> C {
        guard bounds.contains(p) else { return .black }
        guard let pixels, let ptr = pixels.data else { return .black }
        let px = ptr.advanced(by: Int(p.y * scale) * pixels.bytesPerRow + Int(p.x * scale) * 4)
            .assumingMemoryBound(to: UInt8.self)
        let alpha = CGFloat(px[3])
        if alpha == 0 { return .clear }
        return C(
            srgbRed: CGFloat(px[0]) / alpha, green: CGFloat(px[1]) / alpha, blue: CGFloat(px[2]) / alpha,
            alpha: alpha / 255)
    }
    func region(_ r: R) -> CGImage? {
        image.cropping(to: r.intersection(bounds).applying(.init(scaleX: scale, y: scale)).integral)
    }
    func draw(in r: R) {
        ns.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    func encoded(_ format: NSBitmapImageRep.FileType = .png) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = ns.size
        return rep.representation(using: format, properties: [.compressionFactor: 0.91])
    }
    var autoFormat: NSBitmapImageRep.FileType {
        if [.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo),
            hasTransparentSamples
        {
            return .png
        }
        var colors = Set<Int>()
        for j in 0..<32 {
            for i in 0..<32 {
                colors.insert(
                    sample(P(x: bounds.width * CGFloat(i) / 32, y: bounds.height * CGFloat(j) / 32)).rgb)
            }
        }
        return colors.count > 240 ? .jpeg : .png
    }
    private var hasTransparentSamples: Bool {
        for j in 0..<8 {
            for i in 0..<8 {
                if sample(P(x: bounds.width * CGFloat(i) / 8, y: bounds.height * CGFloat(j) / 8)).alphaComponent
                    < 1
                {
                    return true
                }
            }
        }
        return false
    }
    static func read(_ url: URL, displayScale: CGFloat? = nil) -> Bitmap? {
        guard let data = try? Data(contentsOf: url), let src = CGImageSourceCreateWithData(data as CFData, nil),
            let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
        let dpi = props?[kCGImagePropertyDPIWidth as String] as? Double ?? 72
        return Bitmap(cg, scale: displayScale ?? (dpi > 130 ? 2 : 1))
    }
    static func render(_ r: R, scale: CGFloat, paint: () -> Void) -> Bitmap? {
        let w = Int(ceil(r.width * scale))
        let h = Int(ceil(r.height * scale))
        guard w > 0, h > 0, w <= 120000, h <= 120000, w * h <= 160_000_000,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        guard let image = ctx.makeImage() else { return nil }
        return Bitmap(image, scale: scale)
    }
}

extension Bitmap {
    func contrast(in area: R) -> CGFloat {
        let r = area.intersection(bounds)
        guard !r.isEmpty else { return 1 }
        var light: CGFloat = 0
        var dark: CGFloat = 1
        for y in stride(from: r.minY, to: r.maxY, by: max(1, r.height / 32)) {
            for x in stride(from: r.minX, to: r.maxX, by: max(1, r.width / 64)) {
                let lum = sample(P(x: x, y: y)).luminance
                light = max(light, lum)
                dark = min(dark, lum)
            }
        }
        return (light + 0.05) / (dark + 0.05)
    }
}
