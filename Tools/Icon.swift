import AppKit
import ImageIO

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, "com.apple.icns" as CFString, 7, nil)!
for n in [16, 32, 64, 128, 256, 512, 1024] {
    let ctx = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let path = NSBezierPath(
        roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 190, yRadius: 190)
    NSGradient(starting: .init(white: 0.31, alpha: 1), ending: .init(white: 0.095, alpha: 1))!.draw(
        in: path, angle: -90)
    let attr: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 690, weight: .bold), .foregroundColor: NSColor.white,
    ]
    let s = "S" as NSString
    s.draw(at: NSPoint(x: 512 - s.size(withAttributes: attr).width / 2, y: 116), withAttributes: attr)
    NSColor.systemOrange.setFill()
    NSBezierPath(ovalIn: NSRect(x: 735, y: 718, width: 115, height: 115)).fill()
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
}
if !CGImageDestinationFinalize(dest) { exit(1) }
