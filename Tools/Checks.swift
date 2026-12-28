// Standalone entry point for Apple's Command Line Tools, which omit XCTest.
import AppKit

class XCTestCase {}
struct XCTSkip: Error {
    let reason: String
    init(_ s: String) { reason = s }
}
enum Failure: Error { case empty }
func XCTUnwrap<T>(_ value: T?, line: Int = #line) throws -> T {
    guard let value else {
        Checks.fail("Expected a non-nil value", line)
        throw Failure.empty
    }
    return value
}
func XCTAssertTrue(_ value: Bool, line: Int = #line) { if !value { Checks.fail("Expected true", line) } }
func XCTAssertFalse(_ value: Bool, line: Int = #line) { if value { Checks.fail("Expected false", line) } }
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, line: Int = #line) {
    if a != b { Checks.fail("\(a) != \(b)", line) }
}
func XCTAssertEqual(_ a: CGFloat, _ b: CGFloat, accuracy: CGFloat, line: Int = #line) {
    if abs(a - b) > accuracy { Checks.fail("Outside tolerance", line) }
}
func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T, line: Int = #line) {
    if a <= b { Checks.fail("\(a) <= \(b)", line) }
}
func XCTAssertLessThan<T: Comparable>(_ a: T, _ b: T, line: Int = #line) {
    if a >= b { Checks.fail("\(a) >= \(b)", line) }
}
@main enum Checks {
    static var failed = 0
    static func fail(_ reason: String, _ line: Int) {
        failed += 1
        if failed < 90 { print("Line \(line): \(reason)") }
    }
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            do {
                try await runChecks()
                exit(0)
            } catch {
                print(error)
                exit(1)
            }
        }
        app.run()
    }
    @MainActor static func runChecks() async throws {
        setbuf(stdout, nil)
        let suite = ScreenShotTests()
        let cases: [(String, () throws -> Void)] = [
            ("Permission request, retry, grant and revocation", suite.testCapturePermission),
            ("Retina crops and color", suite.testRetinaCropAndColor),
            ("Annotation undo and rotation", suite.testMarksAndUndo),
            ("Concealment and canvas expansion", suite.testConcealAndExpand),
            ("Contrast", suite.testContrast),
            ("Six-item history", suite.testHistoryEvictionAndRestore),
            ("Stitch in both directions", suite.testStitching),
            ("OCR", suite.testOCR), ("QR", suite.testQR),
        ]
        for (name, run) in cases {
            let old = failed
            try run()
            print(failed == old ? "PASS" : "FAIL", name)
        }
        let workflows: [(String, @MainActor () throws -> Void)] = [
            ("Toolbar order, visibility, resizing and reset", suite.testToolbarCustomization),
            ("Automatic timestamp, editing, undo and persistence", suite.testTimestampCaptures),
            ("Carbon global hotkey dispatch", suite.testGlobalEventDispatch),
            ("Global bindings, menu shortcuts and drawing keys", suite.testBindings),
            ("Zoom, selection, crop and undo keys", suite.testZoomAndSelectionKeys),
            ("Context keys, color copying, rulers and modifiers", suite.testContextKeys),
            ("Annotation clipboard, export, pin and history keys", suite.testClipboardAndOutputKeys),
            ("Tool gestures, quick zoom, guides and pan", suite.testToolGestures),
            ("Selection tracking, shading, and release", suite.testSelectionTracking),
            ("Capture keyboard controls and instant windows", suite.testCaptureKeysAndWindows),
        ]
        for (name, run) in workflows {
            let old = failed
            do { try run() } catch {
                print(error)
                failed += 1
            }
            print(failed == old ? "PASS" : "FAIL", name)
        }
        let visibilityBefore = failed
        try await suite.testSwitcherVisibility()
        print(visibilityBefore == failed ? "PASS" : "FAIL", "Switcher visibility on close, export and capture")
        let ocrBefore = failed
        try await suite.testOCRShortcut()
        print(ocrBefore == failed ? "PASS" : "FAIL", "Selection-only OCR through Command-O")
        let before = failed
        try suite.testEditorFlow()
        print(before == failed ? "PASS" : "FAIL", "Area → editor → crop → undo → history → redo")
        do {
            let old = failed
            try await suite.testCaptureTestWindow()
            print(failed == old ? "PASS" : "FAIL", "ScreenCaptureKit window")
        } catch let skip as XCTSkip { print("SKIP", skip.reason) } catch {
            print("FAIL capture", error)
            failed += 1
        }
        if failed > 0 {
            print("\(failed) failures")
            exit(1)
        }
    }
}
