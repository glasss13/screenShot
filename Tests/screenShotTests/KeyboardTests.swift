import AppKit
import Carbon

#if canImport(XCTest) && !STANDALONE
    import XCTest
    @testable import screenShot
#endif

// Use a private pasteboard, a fresh cache, and isolated export destination.
// Send events into the test application's responder chain only.
@MainActor private final class KeyboardFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let clipboard = NSPasteboard.withUniqueName()
    let app: App
    let previous: NSMenu?
    var editor: Editor { app.editor! }
    var window: NSWindow { app.window! }
    init(_ bitmap: Bitmap) {
        _ = NSApplication.shared
        previous = NSApp.mainMenu
        app = App(
            shelf: Shelf(folder: directory.appendingPathComponent("history")), pasteboard: clipboard,
            exportDirectory: directory, preferences: UserDefaults(suiteName: directory.lastPathComponent)!)
        app.setupMenus()
        app.show(Document(bitmap))
        window.makeKey()
        window.makeFirstResponder(editor)
        window.displayIfNeeded()
    }
    func cleanup() {
        for w in [app.window, app.welcome, app.settings].compactMap({ $0 }) + app.pins { w.close() }
        NSApp.mainMenu = previous
        app.shelf.flush()
        app.preferences.removePersistentDomain(forName: directory.lastPathComponent)
        clipboard.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }
    func key(_ code: UInt16, _ key: String, _ modifiers: NSEvent.ModifierFlags = [], up: Bool = false)
        -> NSEvent
    {
        // Build a physical event so AppKit sees the shifted character and
        // modifier mask it would get from a real keyboard.
        let cg = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: !up)!
        cg.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
        return NSEvent(cgEvent: cg)!
    }
    func press(_ code: UInt16, _ key: String, _ flags: NSEvent.ModifierFlags = [], hold: Bool = false) {
        let e = self.key(code, key, flags)
        if !window.performKeyEquivalent(with: e) && NSApp.mainMenu?.performKeyEquivalent(with: e) != true {
            editor.keyDown(with: e)
        }
        if !hold { release(code, key, flags) }
    }
    func release(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) {
        editor.keyUp(with: key(code, text, flags, up: true))
    }
    func mouse(_ type: NSEvent.EventType, _ p: P, _ flags: NSEvent.ModifierFlags = []) {
        let loc = editor.convert(p, to: nil)
        let e = NSEvent.mouseEvent(
            with: type, location: loc, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        switch type {
        case .leftMouseDown: editor.mouseDown(with: e)
        case .leftMouseDragged: editor.mouseDragged(with: e)
        case .leftMouseUp: editor.mouseUp(with: e)
        default: editor.mouseMoved(with: e)
        }
    }
}

extension ScreenShotTests {
    @MainActor func testToolbarCustomization() throws {
        let t = KeyboardFixture(canvas())
        defer { t.cleanup() }
        let app = t.app
        @MainActor func renderEditor() throws {
            let editor = t.editor
            let rep = try XCTUnwrap(editor.bitmapImageRepForCachingDisplay(in: editor.bounds))
            editor.cacheDisplay(in: editor.bounds, to: rep)
        }
        try renderEditor()
        let original = t.editor.buttons.map { $0.1 }
        XCTAssertTrue(original.contains("save"))
        let view = try XCTUnwrap(NSApp.mainMenu?.item(withTitle: "View")?.submenu)
        let customize = try XCTUnwrap(view.item(withTitle: "Customize Toolbar…"))
        app.command(customize)
        let settings = try XCTUnwrap(app.settings)
        let pane = try XCTUnwrap(settings.contentView)
        let list = try XCTUnwrap(pane.subviews.compactMap { $0 as? ToolbarList }.first)
        let controls = pane.subviews.compactMap { $0 as? NSButton }
        let save = try XCTUnwrap(controls.first { $0.identifier?.rawValue == "save" })
        save.performClick(nil)
        let buttons = list.subviews.compactMap { $0 as? NSButton }
        let text = try XCTUnwrap(buttons.first { $0.accessibilityLabel() == Tool.text.label })
        text.performClick(nil)
        let up = try XCTUnwrap(buttons.first { $0.toolTip == "Move Arrow up" })
        up.performClick(nil)
        XCTAssertEqual(app.toolbar.order.first, .arrow)
        @MainActor func mouse(_ type: NSEvent.EventType, row: Int) -> NSEvent {
            let y = list.bounds.height * (CGFloat(row) + 0.5) / CGFloat(Tool.allCases.count)
            return NSEvent.mouseEvent(
                with: type, location: list.convert(P(x: 44, y: y), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: settings.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        list.mouseDown(with: mouse(.leftMouseDown, row: Tool.allCases.count - 1))
        list.mouseDragged(with: mouse(.leftMouseDragged, row: 0))
        list.mouseUp(with: mouse(.leftMouseUp, row: 0))
        XCTAssertEqual(app.toolbar.order.first, .image)
        XCTAssertEqual(ToolbarLayout(preferences: app.preferences), app.toolbar)
        for width: CGFloat in [720, 836, 1040, 1280] {
            t.window.setContentSize(NSSize(width: width, height: 470))
            try renderEditor()
            let ids = t.editor.buttons.map { $0.1 }
            XCTAssertFalse(ids.contains("save"))
            XCTAssertFalse(ids.contains("text"))
            XCTAssertEqual(Array(ids.compactMap(Tool.init(rawValue:)).prefix(2)), [.image, .arrow])
            XCTAssertTrue(ids.contains("more"))
            let tools = t.editor.buttons.filter { Tool(rawValue: $0.1) != nil || $0.1 == "more" }
            let color = try XCTUnwrap(t.editor.buttons.first { $0.1 == "color" })
            XCTAssertTrue(tools.allSatisfy { $0.0.maxX <= color.0.minX })
        }
        t.clipboard.clearContents()
        t.clipboard.writeObjects([canvas().ns])
        let paste = try XCTUnwrap(t.editor.buttons.first { $0.1 == "image" })
        t.mouse(.leftMouseDown, paste.0.center)
        XCTAssertEqual(t.editor.doc.frame.marks.first?.tool, .image)
        t.press(17, "t")
        XCTAssertEqual(t.editor.tool, .text)
        let reset = try XCTUnwrap(controls.first { $0.title == "Restore Defaults" })
        reset.performClick(nil)
        XCTAssertEqual(ToolbarLayout(preferences: app.preferences), ToolbarLayout())
        XCTAssertEqual(save.state, .on)
        XCTAssertEqual(text.state, .on)
    }

    @MainActor func testTimestampCaptures() throws {
        let t = KeyboardFixture(canvas())
        defer { t.cleanup() }
        let app = t.app
        app.capture.app = app
        XCTAssertFalse(app.autoTimestamp)
        let bitmap = canvas(600, 330)
        app.capture.finish(bitmap)
        XCTAssertTrue(t.editor.doc.frame.marks.isEmpty)
        app.autoTimestamp = true
        app.capture.finish(bitmap)
        let stamp = try XCTUnwrap(t.editor.doc.frame.marks.first)
        XCTAssertEqual(stamp.tool, .text)
        XCTAssertEqual(stamp.text.count, 19)
        XCTAssertTrue(bitmap.bounds.contains(stamp.rect))
        XCTAssertEqual(t.editor.doc.extent, bitmap.bounds)
        let output = try XCTUnwrap(app.output())
        XCTAssertEqual(output.image.width, bitmap.image.width)
        XCTAssertEqual(output.image.height, bitmap.image.height)
        XCTAssertFalse(output.sample(stamp.a + P(x: 7, y: 2)).hex == bitmap.sample(stamp.a + P(x: 7, y: 2)).hex)
        t.editor.undo()
        XCTAssertTrue(t.editor.doc.frame.marks.isEmpty)
        t.editor.undo(true)
        t.editor.beginText(stamp.a, 0)
        t.editor.field?.stringValue = "Changed"
        t.editor.finishTyping()
        app.show(Document(canvas()))
        XCTAssertTrue(t.editor.doc.frame.marks.isEmpty)
        app.restore(1)
        XCTAssertEqual(t.editor.doc.frame.marks.map(\.text), ["Changed"])
        t.editor.selected = 0
        t.editor.erase()
        XCTAssertTrue(t.editor.doc.frame.marks.isEmpty)
        t.editor.undo()
        XCTAssertEqual(t.editor.doc.frame.marks.first?.text, "Changed")
        for b in [canvas(80, 34), canvas(9, 7), canvas(412, 17)] {
            app.capture.finish(b)
            XCTAssertEqual(t.editor.doc.frame.marks.count, 1)
            XCTAssertEqual(t.editor.doc.extent, b.bounds)
        }
        app.showSettings()
        let toggle = try XCTUnwrap(
            app.settings?.contentView?.subviews.compactMap { $0 as? NSButton }
                .first { $0.title.contains("date and time") })
        toggle.performClick(nil)
        XCTAssertFalse(app.autoTimestamp)
        app.capture.finish(bitmap)
        XCTAssertTrue(t.editor.doc.frame.marks.isEmpty)
    }

    @MainActor func testGlobalEventDispatch() throws {
        // Exercise the Carbon handler without registering global hotkeys.
        var received: [Command] = []
        let keys = Hotkeys()
        keys.installHandler { received.append($0) }
        defer { withExtendedLifetime(keys) {} }
        for action in [Command.screen, .area, .ocr] {
            var event: EventRef?
            let created = CreateEvent(
                nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(), 0, &event)
            XCTAssertEqual(created, noErr)
            let ev = try XCTUnwrap(event)
            defer { ReleaseEvent(ev) }
            let index = try XCTUnwrap(Command.allCases.firstIndex(of: action))
            var hotkey = EventHotKeyID(signature: 0x5332_3232, id: UInt32(index))
            XCTAssertEqual(
                SetEventParameter(
                    ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    MemoryLayout<EventHotKeyID>.size, &hotkey), noErr)
            XCTAssertEqual(SendEventToEventTarget(ev, GetApplicationEventTarget()), noErr)
        }
        XCTAssertEqual(received, [.screen, .area, .ocr])
    }
    @MainActor func testBindings() throws {
        let t = KeyboardFixture(canvas())
        defer { t.cleanup() }
        let globals: [(Command, UInt32, UInt32)] = [(.screen, 18, 768), (.area, 21, 768), (.ocr, 31, 6400)]
        XCTAssertEqual(Command.allCases.compactMap(\.shortcut).count, globals.count)
        for (action, code, flags) in globals {
            let entry = try XCTUnwrap(action.shortcut)
            XCTAssertEqual(entry.1, code)
            XCTAssertEqual(entry.2, flags)
        }
        let menu = try XCTUnwrap(NSApp.mainMenu)
        XCTAssertEqual(t.window.title, "screenShot")
        let appMenu = try XCTUnwrap(menu.items.first?.submenu)
        for title in ["About screenShot", "Hide screenShot", "Quit screenShot"] {
            XCTAssertTrue(appMenu.item(withTitle: title) != nil)
        }
        let captureMenu = try XCTUnwrap(menu.item(withTitle: "Capture")?.submenu)
        XCTAssertEqual(captureMenu.items.map(\.title), Command.allCases.map(\.rawValue))
        let items = menu.items.flatMap { $0.submenu?.items ?? [] }
        let bindings: [(String, String, NSEvent.ModifierFlags)] = [
            ("copy", "c", [.command, .shift]), ("save", "s", .command), ("as", "s", [.command, .shift]),
            ("pin", "p", .command), ("print", "p", [.command, .shift]), ("open", "o", [.command, .shift]),
            ("clipboard", "v", [.command, .shift]), ("close", "w", .command),
            ("closeAll", "w", [.command, .option]),
            ("undo", "z", .command), ("redo", "z", [.command, .shift]), ("flatten", "r", [.command, .shift]),
            ("paste", "v", .command), ("copyText", "c", .command), ("cut", "x", .command),
            ("all", "a", .command),
            ("ocr", "o", .command), ("settings", ",", .command), ("duplicate", "d", .command),
            ("fit", "1", .command), ("actual", "0", .command), ("fitSelection", "2", .command),
            ("plus", "+", .command), ("minus", "-", .command), ("prev", "[", .command), ("next", "]", .command),
            ("Capture Screen", "1", [.command, .shift]), ("Capture Area", "4", [.command, .shift]),
            ("Recognize Text/QR", "o", [.command, .control, .option]),
        ]
        for (command, key, modifiers) in bindings {
            let item = try XCTUnwrap(items.first { ($0.representedObject as? String) == command })
            XCTAssertEqual(item.keyEquivalent.lowercased(), key)
            if !modifiers.contains(.shift) { XCTAssertEqual(item.keyEquivalent, key) }
            XCTAssertEqual(item.keyEquivalentModifierMask, modifiers)
        }
        let letters: [(UInt16, String, Tool)] = [
            (0, "a", .arrow), (17, "t", .text), (15, "r", .rectangle),
            (2, "d", .freehand), (46, "m", .magnifier), (4, "h", .highlighter), (11, "b", .blur),
            (1, "s", .spotlight), (8, "c", .counter), (31, "o", .oval), (37, "l", .line), (9, "v", .select),
        ]
        for (code, char, tool) in letters {
            t.press(code, char)
            XCTAssertEqual(t.editor.tool, tool)
        }
    }

    @MainActor func testZoomAndSelectionKeys() throws {
        let t = KeyboardFixture(canvas(860, 512))
        defer { t.cleanup() }
        let e = t.editor
        t.press(29, "0", .command)
        XCTAssertEqual(e.zoom, 1)
        t.press(18, "1", .command)
        XCTAssertLessThan(e.zoom, 1)
        XCTAssertTrue(e.canvas.contains(e.view(e.frameRect)))
        let base = e.zoom
        t.press(24, "+", [.command, .shift])
        XCTAssertGreaterThan(e.zoom, base)
        t.press(27, "-", .command)
        XCTAssertEqual(e.zoom, base, accuracy: 0.001)
        let initial = R(x: 100, y: 80, width: 150, height: 70)
        e.selection = initial
        t.press(124, "\u{f703}")
        t.press(125, "\u{f701}", .shift)
        XCTAssertEqual(e.selection, initial.offsetBy(dx: 1, dy: 10))
        t.press(124, "\u{f703}", .command)
        t.press(126, "\u{f700}", [.command, .shift])
        let resized = R(x: 101, y: 90, width: 151, height: 60)
        XCTAssertEqual(e.selection, resized)
        t.press(30, "}", .shift)
        XCTAssertEqual(e.selection, resized.pad(10))
        t.press(33, "[")
        XCTAssertEqual(e.selection, resized.pad(9))
        t.press(19, "2", .command)
        XCTAssertGreaterThan(e.zoom, 1)
        t.press(12, "q")
        XCTAssertLessThan((e.view(resized.pad(9).origin) - e.canvas.center).length, 1)
        t.press(13, "w")
        XCTAssertLessThan((e.view(resized.pad(9).end) - e.canvas.center).length, 1)
        t.press(36, "\r")
        XCTAssertEqual(e.frameRect, resized.pad(9))
        t.press(6, "z", .command)
        XCTAssertEqual(e.frameRect, e.doc.base.bounds)
        t.press(6, "Z", [.command, .shift])
        XCTAssertEqual(e.frameRect, resized.pad(9))
    }

    @MainActor func testContextKeys() throws {
        let image = Bitmap.render(R(x: 0, y: 0, width: 240, height: 180), scale: 2) {
            box(R(x: 0, y: 0, width: 240, height: 180), .white)
            box(R(x: 30, y: 30, width: 60, height: 50), .black)
        }!
        let t = KeyboardFixture(image)
        defer { t.cleanup() }
        let e = t.editor
        e.selection = R(x: 10, y: 10, width: 100, height: 100)
        t.press(0, "a")
        XCTAssertEqual(e.selection, R(x: 30, y: 30, width: 60, height: 50))
        t.press(8, "c")
        XCTAssertEqual(t.clipboard.string(forType: .string), "#000000")
        t.press(11, "b")
        XCTAssertEqual(e.mark?.tool, .blur)
        t.press(51, "\u{7f}")
        XCTAssertEqual(e.doc.frame.marks.count, 0)
        let p = e.view(P(x: 60, y: 25))
        t.mouse(.mouseMoved, p)
        t.press(48, "\t")
        XCTAssertEqual(t.clipboard.string(forType: .string), "#FFFFFF")
        t.press(48, "\t", .shift)
        XCTAssertEqual(t.clipboard.string(forType: .string), "#000000")
        t.mouse(.mouseMoved, e.view(P(x: 60, y: 45)))
        t.press(18, "1", hold: true)
        XCTAssertEqual(e.floatingRule?.rect.width, 60)
        t.mouse(.leftMouseDown, e.pointer)
        t.mouse(.leftMouseUp, e.pointer)
        t.release(18, "1")
        XCTAssertEqual(e.mark?.tool, .ruler)
        t.press(36, "\r", .command)
        XCTAssertEqual(e.mark?.tool, .arrow)
        XCTAssertEqual(e.mark?.style, 3)
        t.press(9, "v")
        t.press(19, "2", hold: true)
        XCTAssertEqual(e.floatingRule?.rect.height, 50)
        t.release(19, "2")
        XCTAssertTrue(e.floatingRule == nil)
        t.press(6, "z", hold: true)
        t.mouse(.leftMouseDown, p)
        t.mouse(.leftMouseUp, p)
        t.release(6, "z")
        XCTAssertEqual(e.zoom, 2)
        e.insert(Mark(tool: .spotlight, a: .zero, b: P(x: 90, y: 80)))
        t.press(23, "5")
        XCTAssertEqual(e.mark?.opacity, 0.5)
        e.insert(
            Mark(
                tool: .freehand, a: .zero, b: P(x: 20, y: 20),
                points: [.zero, P(x: 10, y: 16), P(x: 20, y: 20)]))
        t.press(126, "\u{f700}", .option)
        XCTAssertEqual(e.mark?.smoothing, 1)
        t.press(36, "\r", .command)
        XCTAssertEqual(e.mark?.style, 1)
        e.insert(Mark(tool: .highlighter, a: .zero, b: P(x: 80, y: 20)))
        t.press(36, "\r", .command)
        XCTAssertEqual(e.mark?.style, 1)
    }

    @MainActor func testSwitcherVisibility() async throws {
        let t = KeyboardFixture(canvas())
        defer {
            t.cleanup()
            NSApp.unhideWithoutActivation()
        }
        // Ordering and application hiding complete on separate AppKit run loop turns.
        @MainActor func expectHidden(_ hidden: Bool) async throws {
            try await Task.sleep(for: .milliseconds(60))
            for _ in 0..<30 where NSApp.isHidden != hidden {
                try await Task.sleep(for: .milliseconds(15))
            }
            XCTAssertEqual(NSApp.isHidden, hidden)
        }

        t.app.showSettings()
        t.window.close()
        try await expectHidden(false)
        XCTAssertTrue(t.app.settings?.isVisible == true)
        t.app.settings?.close()
        try await expectHidden(true)

        t.app.reopen()
        t.app.copyImage()
        try await expectHidden(true)

        t.app.reopen()
        t.app.save()
        t.app.reopen()
        try await expectHidden(false)
        XCTAssertTrue(t.window.isVisible)

        t.app.pin()
        try await expectHidden(true)
        XCTAssertTrue(t.app.pins.first?.isVisible == true)
        t.app.pins.first?.close()

        t.app.intro()
        t.app.welcome?.close()
        try await expectHidden(true)

        t.app.capture.app = t.app
        t.app.capture.running = true
        NSApp.unhideWithoutActivation()
        t.app.hideIfIdle()
        try await expectHidden(false)
        t.app.capture.cancel()
        try await expectHidden(true)
    }

    @MainActor func testClipboardAndOutputKeys() throws {
        let t = KeyboardFixture(canvas())
        defer { t.cleanup() }
        let e = t.editor
        e.insert(Mark(tool: .rectangle, a: P(x: 25, y: 25), b: P(x: 80, y: 80), style: 3))
        t.press(8, "c", .command)
        t.press(9, "v", .command)
        XCTAssertEqual(e.doc.frame.marks.count, 2)
        XCTAssertEqual(e.mark?.tool, .rectangle)
        t.press(2, "d", .command)
        XCTAssertEqual(e.doc.frame.marks.count, 3)
        t.press(7, "x", .command)
        XCTAssertEqual(e.doc.frame.marks.count, 2)
        t.press(15, "R", [.command, .shift])
        XCTAssertEqual(e.doc.frame.marks.count, 0)
        e.selection = R(x: 10, y: 20, width: 34, height: 16)
        t.press(8, "c", .command)
        let png = try XCTUnwrap(t.clipboard.data(forType: .png))
        XCTAssertEqual(NSBitmapImageRep(data: png)?.pixelsWide, 68)
        XCTAssertTrue(t.window.isVisible)
        t.press(53, "\u{1b}")
        XCTAssertTrue(e.selection == nil)
        t.press(53, "\u{1b}")
        XCTAssertFalse(t.window.isVisible)
        XCTAssertEqual(t.app.read(t.clipboard)?.image.width, 240)
        t.app.reopen()
        t.press(1, "s", .command)
        let files = try FileManager.default.contentsOfDirectory(
            at: t.directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.filter { $0.pathExtension == "png" }.count, 1)
        t.app.reopen()
        t.press(35, "p", .command)
        let panel = try XCTUnwrap(t.app.pins.first)
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.animationBehavior, NSWindow.AnimationBehavior.none)
        panel.close()
        t.app.reopen()
        t.press(8, "C", [.command, .shift])
        XCTAssertFalse(t.window.isVisible)
        t.app.reopen()
        t.press(9, "V", [.command, .shift])
        XCTAssertTrue(e !== t.editor)
        t.press(33, "[", .command)
        XCTAssertEqual(t.app.index, 1)
        t.press(30, "]", .command)
        XCTAssertEqual(t.app.index, 0)
    }

    @MainActor func testToolGestures() throws {
        let t = KeyboardFixture(canvas(400, 260))
        defer { t.cleanup() }
        let e = t.editor
        let a = e.view(P(x: 70, y: 90))
        let b = e.view(P(x: 180, y: 170))
        for tool in [
            Tool.arrow, .rectangle, .oval, .line, .highlighter, .magnifier, .spotlight, .freehand, .blur,
            .counter,
        ] {
            e.choose(tool)
            t.mouse(.leftMouseDown, a)
            if tool != .counter {
                t.mouse(.leftMouseDragged, b, tool == .arrow ? .command : [])
            }
            t.mouse(.leftMouseUp, b)
            XCTAssertEqual(e.mark?.tool, tool)
            XCTAssertEqual(e.doc.frame.marks.count, 1)
            if tool == .arrow { XCTAssertEqual(e.mark?.b, e.point(a)) }
            XCTAssertTrue(e.doc.render() != nil)
            t.press(6, "z", .command)
            XCTAssertEqual(e.doc.frame.marks.count, 0)
        }
        t.press(15, "r")
        t.mouse(.leftMouseDown, a)
        t.mouse(.leftMouseDragged, b)
        t.mouse(.leftMouseUp, b)
        let first = try XCTUnwrap(e.mark)
        let center = e.view(first.rect.center)
        t.mouse(.leftMouseDown, center, .option)
        t.mouse(.leftMouseDragged, center + P(x: 20, y: 15), .option)
        t.mouse(.leftMouseUp, center + P(x: 20, y: 15), .option)
        XCTAssertEqual(e.doc.frame.marks.count, 2)
        XCTAssertEqual(e.mark?.a, first.a + P(x: 20, y: 15))
        t.press(9, "v")
        t.press(6, "z", hold: true)
        t.mouse(.leftMouseDown, a)
        t.mouse(.leftMouseDragged, b)
        t.mouse(.leftMouseUp, b)
        t.release(6, "z")
        XCTAssertGreaterThan(e.zoom, 3)
        XCTAssertLessThan((e.view(first.rect.center) - e.canvas.center).length, 1)
        e.resetZoom()
        t.mouse(.mouseMoved, a)
        t.press(1, "s", .option, hold: true)
        XCTAssertEqual(e.floatingRule?.rect.height, e.frameRect.height)
        t.release(1, "s", .option)
        t.press(2, "d", .option, hold: true)
        XCTAssertEqual(e.floatingRule?.rect.width, e.frameRect.width)
        t.release(2, "d", .option)
        t.press(49, " ", hold: true)
        t.mouse(.leftMouseDown, a)
        t.mouse(.leftMouseDragged, b)
        t.mouse(.leftMouseUp, b)
        t.release(49, " ")
        XCTAssertEqual(e.pan, b - a)
    }

    @MainActor func testOCRShortcut() async throws {
        let image = Bitmap.render(R(x: 0, y: 0, width: 600, height: 240), scale: 2) {
            box(R(x: 0, y: 0, width: 600, height: 240), .white)
            label("Capture test", P(x: 32, y: 30), .boldSystemFont(ofSize: 52), .black)
            label("Outside crop", P(x: 32, y: 152), .boldSystemFont(ofSize: 52), .black)
        }!
        let t = KeyboardFixture(image)
        defer { t.cleanup() }
        t.editor.selection = R(x: 0, y: 0, width: 600, height: 120)
        t.press(31, "o", .command)
        for _ in 0..<100 {
            if t.clipboard.string(forType: .string) != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let text = try XCTUnwrap(t.clipboard.string(forType: .string)).lowercased()
        XCTAssertTrue(text.contains("capture test"))
        XCTAssertFalse(text.contains("outside"))
    }

    @MainActor func testSelectionTracking() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let capture = Capture()
        let overlay = Overlay(
            contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        let bitmap = canvas()
        let view = RegionView(capture, screen, bitmap)
        overlay.contentView = view
        let scene = view.scene
        @MainActor func event(
            _ type: NSEvent.EventType, _ x: Int, _ y: Int,
            _ flags: NSEvent.ModifierFlags = []
        ) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: view.convert(P(x: x, y: y), to: nil),
                modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: overlay.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseMoved(with: event(.mouseMoved, 40, 30))
        XCTAssertEqual(scene.horizontal.frame.minY, 29)
        XCTAssertEqual(scene.vertical.frame.minX, 39)
        XCTAssertFalse(scene.horizontal.isHidden || scene.vertical.isHidden)
        XCTAssertTrue(scene.shades.allSatisfy { $0.isHidden })
        XCTAssertTrue(scene.lens.isHidden)
        XCTAssertTrue(scene.backdrop.contents as AnyObject === bitmap.image)
        view.mouseDown(with: event(.leftMouseDown, 42, 34))
        view.mouseDragged(with: event(.leftMouseDragged, 74, 50, .shift))
        XCTAssertEqual(view.rect, R(x: 42, y: 34, width: 32, height: 32))
        view.mouseDragged(with: event(.leftMouseDragged, 102, 25, .shift))
        XCTAssertEqual(view.rect, R(x: 42, y: 0, width: 34, height: 34))
        view.mouseDragged(with: event(.leftMouseDragged, 15, 13))
        let r = R(x: 15, y: 13, width: 27, height: 21)
        XCTAssertEqual(scene.inside.frame, r)
        XCTAssertEqual(scene.outside.frame, r.pad(1))
        XCTAssertTrue(scene.horizontal.isHidden && scene.vertical.isHidden)
        var area = r.width * r.height
        for shade in scene.shades {
            XCTAssertFalse(shade.isHidden)
            XCTAssertTrue(shade.frame.intersection(r).isEmpty)
            XCTAssertEqual(shade.backgroundColor?.alpha ?? 0, 0.5, accuracy: 0.01)
            area += shade.frame.width * shade.frame.height
        }
        XCTAssertEqual(area, view.bounds.width * view.bounds.height)
        XCTAssertTrue(scene.backdrop.contents as AnyObject === bitmap.image)
        XCTAssertTrue(view.layer?.sublayers?.allSatisfy { $0.animationKeys()?.isEmpty != false } == true)
        // The release can arrive past the last coalesced drag event.
        view.mouseUp(with: event(.leftMouseUp, 12, 10))
        XCTAssertEqual(capture.last?.1, R(x: 12, y: 10, width: 30, height: 24))
    }

    @MainActor func testCaptureKeysAndWindows() throws {
        let t = KeyboardFixture(canvas())
        defer { t.cleanup() }
        let screen = try XCTUnwrap(NSScreen.main)
        let overlay = Overlay(
            contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        let v = RegionView(t.app.capture, screen, canvas())
        overlay.contentView = v
        v.pointer = P(x: 18, y: 18)
        for (code, ch) in [(UInt16(2), "d"), (UInt16(13), "w"), (UInt16(124), "\u{f703}")] {
            v.keyDown(with: t.key(code, ch))
        }
        XCTAssertEqual(v.pointer, P(x: 20, y: 17))
        v.keyDown(with: t.key(49, " "))
        XCTAssertTrue(t.app.capture.pickingWindow)
        v.keyDown(with: t.key(49, " "))
        XCTAssertFalse(t.app.capture.pickingWindow)
        v.keyDown(with: t.key(6, "z"))
        XCTAssertTrue(v.zoomed)
        XCTAssertEqual(v.scene.backdrop.contentsRect.width, 0.1)
        v.keyUp(with: t.key(6, "z", up: true))
        XCTAssertFalse(v.zoomed)
        XCTAssertEqual(v.scene.backdrop.contentsRect.width, 1)
        v.keyDown(with: t.key(37, "l"))
        XCTAssertTrue(v.lens)
        XCTAssertFalse(v.scene.lens.isHidden)
        XCTAssertTrue(v.bounds.contains(v.scene.lens.frame))
        v.keyDown(with: t.key(37, "l"))
        XCTAssertFalse(v.lens)
        t.press(43, ",", .command)
        let settings = try XCTUnwrap(t.app.settings)
        t.app.intro()
        let welcome = try XCTUnwrap(t.app.welcome)
        for w in [t.window, settings, welcome, overlay] {
            XCTAssertEqual(w.animationBehavior, NSWindow.AnimationBehavior.none)
            XCTAssertEqual(w.animationResizeTime(w.frame), 0)
        }
    }
}
