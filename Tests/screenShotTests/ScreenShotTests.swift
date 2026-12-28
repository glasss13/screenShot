import AppKit
import ScreenCaptureKit

#if canImport(XCTest) && !STANDALONE
    import XCTest
    @testable import screenShot
#endif

final class ScreenShotTests: XCTestCase {
    func canvas(_ width: Int = 120, _ height: Int = 90, _ scale: CGFloat = 2) -> Bitmap {
        Bitmap.render(R(x: 0, y: 0, width: width, height: height), scale: scale) {
            box(R(x: 0, y: 0, width: width, height: height), .white)
            box(R(x: 0, y: 0, width: width / 2, height: height / 2), C(hex: 0xff0000))
            box(R(x: width / 2, y: height / 2, width: width / 2, height: height / 2), C(hex: 0x0000ff))
        }!
    }
    func testCapturePermission() {
        var permission = CapturePermission()
        var granted = false
        var prompts = 0
        func check() -> CapturePermission.Result {
            permission.check(preflight: { granted }) {
                prompts += 1
                return false
            }
        }
        XCTAssertEqual(check(), .requested)
        XCTAssertEqual(check(), .needsSettings)
        granted = true
        XCTAssertEqual(check(), .allowed)
        XCTAssertEqual(check(), .allowed)
        granted = false
        XCTAssertEqual(check(), .needsSettings)
        XCTAssertEqual(prompts, 1)
        var immediate = CapturePermission()
        XCTAssertEqual(immediate.check(preflight: { false }, request: { true }), .allowed)
    }

    func testRetinaCropAndColor() throws {
        let d = Document(canvas())
        XCTAssertEqual(d.base.sample(P(x: 10, y: 10)).hex, "#FF0000")
        XCTAssertEqual(d.base.sample(P(x: 99, y: 80)).hex, "#0000FF")
        let b = try XCTUnwrap(d.render(R(x: 54, y: 41, width: 30, height: 32)))
        XCTAssertEqual(b.image.width, 60)
        XCTAssertEqual(b.image.height, 64)
        XCTAssertEqual(b.sample(P(x: 1, y: 1)).hex, "#FF0000")
        XCTAssertEqual(b.sample(P(x: 20, y: 20)).hex, "#0000FF")
        XCTAssertEqual(b.autoFormat, .png)
        let cg = try XCTUnwrap(d.base.region(R(x: 80, y: 60, width: 10, height: 10)))
        XCTAssertEqual(Bitmap(cg, scale: 2).sample(.zero).hex, "#0000FF")
    }
    func testMarksAndUndo() throws {
        let d = Document(canvas())
        d.history.checkpoint()
        d.frame.marks.append(
            Mark(tool: .rectangle, a: P(x: 30, y: 25), b: P(x: 90, y: 65), color: 0x00ff00, style: 3))
        let output = try XCTUnwrap(d.render())
        XCTAssertEqual(output.sample(P(x: 40, y: 30)).hex, "#00FF00")
        XCTAssertEqual(d.base.sample(P(x: 40, y: 30)).hex, "#FF0000")
        d.history.undo()
        XCTAssertEqual(d.frame.marks.count, 0)
        d.history.undo(true)
        XCTAssertEqual(d.frame.marks.count, 1)
        d.rotate(1)
        XCTAssertEqual(d.frame.marks.count, 1)
        XCTAssertEqual(d.frame.marks[0].rect, R(x: 25, y: 30, width: 40, height: 60))
        XCTAssertEqual(d.base.image.width, 180)
        XCTAssertEqual(d.base.image.height, 240)
        XCTAssertEqual(d.base.sample(P(x: 84, y: 8)).hex, "#FF0000")
        d.history.undo()
        XCTAssertEqual(d.frame.marks.count, 1)
        d.frame.crop = R(x: 0, y: 0, width: 48, height: 40)
        XCTAssertEqual(d.render()?.image.width, 96)
        d.flatten()
        XCTAssertEqual(d.frame.marks.count, 0)
        XCTAssertEqual(d.base.sample(P(x: 41, y: 31)).hex, "#00FF00")
    }
    func testConcealAndExpand() throws {
        let d = Document(canvas())
        d.frame.marks = [Mark(tool: .blur, a: P(x: 20, y: 30), b: P(x: 110, y: 86), style: 2)]
        XCTAssertEqual(try XCTUnwrap(d.render()).sample(P(x: 90, y: 75)).hex, "#FF0000")
        d.frame.marks.append(Mark(tool: .rectangle, a: P(x: -20, y: -15), b: P(x: 10, y: 10), style: 3))
        XCTAssertEqual(d.extent, R(x: -20, y: -15, width: 140, height: 105))
        XCTAssertEqual(d.render()?.image.width, 280)
    }
    func testContrast() {
        let img = Bitmap.render(R(x: 0, y: 0, width: 10, height: 10), scale: 1) {
            box(R(x: 0, y: 0, width: 10, height: 10), .white)
            box(R(x: 0, y: 0, width: 5, height: 10), .black)
        }!
        XCTAssertEqual(img.contrast(in: img.bounds), 21, accuracy: 0.02)
    }
    func testHistoryEvictionAndRestore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf(folder: folder)
        var ids = [String]()
        for i in 0..<8 {
            let d = Document(canvas())
            ids.append(d.history.id)
            d.history.checkpoint()
            d.frame.marks.append(Mark(tool: .text, a: .zero, b: P(x: 30, y: 20), text: "\(i)"))
            shelf.persist(d)
        }
        shelf.flush()
        let restored = Shelf(folder: folder)
        XCTAssertEqual(restored.ids, Array(ids.suffix(6).reversed()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(ids[0]).path))
        let d = try XCTUnwrap(restored.load(0))
        XCTAssertEqual(d.base.scale, 2)
        XCTAssertEqual(d.frame.marks.first?.text, "7")
        d.history.undo()
        XCTAssertEqual(d.frame.marks.count, 0)
        XCTAssertEqual(d.base.sample(.zero).hex, "#FF0000")
    }
    func testStitching() throws {
        let b = Bitmap.render(R(x: 0, y: 0, width: 180, height: 430), scale: 1) {
            for y in 0..<430 {
                let v = (31 * y + y * y * 17) % 251
                box(R(x: 0, y: y, width: 180, height: 1), C(hex: 0x010101 * v))
            }
        }!
        let shots = [0, 65, 130].map { Bitmap(b.region(R(x: 0, y: $0, width: 180, height: 300))!, scale: 1) }
        let rows = shots.map(Stitcher.rows)
        XCTAssertEqual(Stitcher.shift(rows[0], rows[1]), 65)
        XCTAssertEqual(Stitcher.shift(rows[2], rows[2]), 0)
        for up in [false, true] {
            let list = up ? Array(shots.reversed()) : shots
            let result = try XCTUnwrap(
                Stitcher.combine([(list[0], 300), (list[1], 65), (list[2], 65)], up: up))
            XCTAssertEqual(result.image.height, 430)
            for y in 0..<430 {
                let p = P(x: 8, y: y)
                XCTAssertEqual(b.sample(p).hex, result.sample(p).hex)
            }
        }
    }
    func testOCR() throws {
        let b = Bitmap.render(R(x: 0, y: 0, width: 680, height: 150), scale: 2) {
            box(R(x: 0, y: 0, width: 680, height: 150), .white)
            label("Capture test", P(x: 35, y: 30), .boldSystemFont(ofSize: 62), .black)
        }!
        XCTAssertTrue(TextRecognition.read(b.image).lowercased().contains("capture test"))
    }
    func testQR() throws {
        let code = CIFilter(name: "CIQRCodeGenerator")!
        code.setValue("sample-qr-1829".data(using: .utf8), forKey: "inputMessage")
        let qr = code.outputImage!.transformed(by: .init(scaleX: 12, y: 12))
        let image = CIContext().createCGImage(qr, from: qr.extent)!
        let b = Bitmap.render(R(x: 0, y: 0, width: 420, height: 420), scale: 1) {
            box(R(x: 0, y: 0, width: 420, height: 420), .white)
            Bitmap(image, scale: 1).draw(in: R(x: 30, y: 30, width: 360, height: 360))
        }!
        XCTAssertEqual(TextRecognition.read(b.image), "sample-qr-1829")
    }
    @MainActor func testCaptureTestWindow() async throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw XCTSkip("Screen Recording access unavailable for test runner")
        }
        _ = NSApplication.shared
        let w = NSWindow(
            contentRect: R(x: 80, y: 120, width: 260, height: 120), styleMask: .borderless, backing: .buffered,
            defer: false)
        w.backgroundColor = C(hex: 0x23cc61)
        w.isReleasedWhenClosed = false
        w.orderFrontRegardless()
        defer { w.close() }
        try await Task.sleep(for: .milliseconds(120))
        let list = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let target = try XCTUnwrap(list.windows.first { $0.windowID == w.windowNumber })
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let cfg = SCStreamConfiguration()
        cfg.width = 260
        cfg.height = 120
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        let shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        let b = Bitmap(shot, scale: 1)
        XCTAssertGreaterThan(b.sample(b.bounds.center).greenComponent, 0.6)
        XCTAssertLessThan(b.sample(b.bounds.center).redComponent, 0.35)
    }
}

extension ScreenShotTests {
    @MainActor func testEditorFlow() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let preferences = UserDefaults(suiteName: folder.lastPathComponent)!
        let app = App(shelf: Shelf(folder: folder), preferences: preferences)
        defer {
            preferences.removePersistentDomain(forName: folder.lastPathComponent)
            app.window?.close()
            app.shelf.flush()
            try? FileManager.default.removeItem(at: folder)
        }
        let b = canvas(860, 512)
        app.capture.app = app
        let screen = try XCTUnwrap(NSScreen.main)
        app.capture.accept(b.bounds, on: screen, bitmap: b)
        let e = try XCTUnwrap(app.editor)
        XCTAssertEqual(e.zoom, 0.5)
        XCTAssertEqual(e.view(b.bounds), R(x: 203, y: 163, width: 430, height: 256))
        XCTAssertEqual(e.point(P(x: 245, y: 182)), P(x: 84, y: 38))
        e.selection = R(x: 84, y: 38, width: 548, height: 308)
        e.crop()
        XCTAssertEqual(app.output()?.image.width, 1096)
        XCTAssertEqual(app.output()?.image.height, 616)
        e.undo()
        XCTAssertEqual(e.frameRect, b.bounds)
        e.insert(Mark(tool: .arrow, a: P(x: 80, y: 90), b: P(x: 410, y: 200)))
        e.insert(Mark(tool: .rectangle, a: P(x: 300, y: 120), b: P(x: 400, y: 200)))
        e.undo()
        app.show(Document(canvas()))
        app.restore(1)
        XCTAssertEqual(app.editor?.doc.frame.marks.count, 1)
        app.editor?.undo(true)
        XCTAssertEqual(app.editor?.doc.frame.marks.count, 2)
        XCTAssertEqual(app.capture.last?.1, b.bounds)
    }
}
