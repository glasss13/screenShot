import AppKit
import ScreenCaptureKit

@MainActor final class RegionView: NSView {
    unowned let capture: Capture
    let bitmap: Bitmap, screen: NSScreen
    let scene: SelectionLayers
    private static let hiddenCursor = NSCursor(
        image: NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }, hotSpot: .zero)
    // Preserve keyboard nudges and fine adjustments through the next hardware event.
    private var offset = P.zero
    var pointer: P = .zero
    var down: P?
    var zoomed = false
    var lens = false
    var rect: R? { down.map { R($0, pointer).integral.intersection(bounds) } }
    init(_ capture: Capture, _ screen: NSScreen, _ b: Bitmap) {
        self.capture = capture
        self.screen = screen
        bitmap = b
        let frame = R(origin: .zero, size: screen.frame.size)
        scene = SelectionLayers(frame, bitmap: b, scale: screen.backingScaleFactor)
        super.init(frame: frame)
        wantsLayer = true
        scene.install(in: layer!)
        addTrackingArea(
            NSTrackingArea(
                rect: bounds, options: [.mouseEnteredAndExited, .activeAlways],
                owner: self, userInfo: nil))
        let mouse = NSEvent.mouseLocation
        pointer = P(x: mouse.x - screen.frame.minX, y: screen.frame.maxY - mouse.y)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: Self.hiddenCursor) }

    private func refresh() {
        var target: R?
        if capture.pickingWindow, let w = capture.target(at: pointer, on: screen) {
            target = w.frame.offsetBy(
                dx: -screen.frame.minX, dy: screen.frame.maxY - (NSScreen.screens.first?.frame.maxY ?? 0))
        }
        scene.update(
            pointer: pointer, selection: rect, zoomed: zoomed, magnify: lens,
            pickingWindow: capture.pickingWindow, target: target)
    }

    private func clamp(_ p: P) -> P {
        P(x: max(0, min(bounds.width, p.x)), y: max(0, min(bounds.height, p.y)))
    }

    private func move(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        var next = point + offset
        if event.modifierFlags.contains(.command) || zoomed {
            let factor: CGFloat = zoomed ? 0.1 : 0.2
            next = pointer + P(x: event.deltaX, y: event.deltaY) * factor
            offset = clamp(next) - point
        }
        if let down, event.modifierFlags.contains(.shift) {
            let delta = clamp(square(down, next)) - down
            let side = min(abs(delta.x), abs(delta.y))
            next = down + P(x: delta.x < 0 ? -side : side, y: delta.y < 0 ? -side : side)
        }
        pointer = clamp(next)
        refresh()
    }
    override func mouseEntered(with event: NSEvent) {
        guard down == nil else { return }
        window?.makeKey()
        offset = .zero
        pointer = convert(event.locationInWindow, from: nil)
        refresh()
    }
    override func mouseExited(with event: NSEvent) {
        guard down == nil else { return }
        pointer = P(x: -1, y: -1)
        refresh()
    }
    override func mouseMoved(with event: NSEvent) { move(event) }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        pointer = clamp(convert(event.locationInWindow, from: nil) + offset)
        if capture.pickingWindow {
            if let w = capture.target(at: pointer, on: screen) { capture.window(w) }
            return
        }
        down = pointer
        refresh()
    }
    override func mouseDragged(with event: NSEvent) { move(event) }
    override func mouseUp(with event: NSEvent) {
        guard down != nil else { return }
        move(event)
        let selection = rect
        down = nil
        if let selection, selection.width >= 2, selection.height >= 2 {
            capture.accept(selection, on: screen, bitmap: bitmap)
        } else {
            refresh()
        }
    }
    override func rightMouseDown(with event: NSEvent) { capture.cancel() }
    override func keyDown(with event: NSEvent) {
        let k = event.charactersIgnoringModifiers?.lowercased()
        if event.keyCode == 53 {
            capture.cancel()
            return
        }
        if event.keyCode == 49 {
            capture.pickingWindow.toggle()
            refresh()
            return
        }
        if k == "l" {
            if !event.isARepeat {
                lens.toggle()
                refresh()
            }
            return
        }
        if k == "z" {
            zoomed = true
            refresh()
            return
        }
        if event.keyCode == 36, let r = rect, !r.isEmpty {
            down = nil
            capture.accept(r, on: screen, bitmap: bitmap)
            return
        }
        let keys: [UInt16: P] = [
            123: P(x: -1, y: 0), 124: P(x: 1, y: 0), 125: P(x: 0, y: 1), 126: P(x: 0, y: -1), 0: P(x: -1, y: 0),
            2: P(x: 1, y: 0), 13: P(x: 0, y: -1), 1: P(x: 0, y: 1),
        ]
        if let d = keys[event.keyCode] {
            let next = clamp(pointer + d)
            offset = offset + (next - pointer)
            pointer = next
            refresh()
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.charactersIgnoringModifiers?.lowercased() == "z" {
            zoomed = false
            refresh()
        }
    }
}
final class Overlay: InstantWindow {
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 || (event.keyCode == 13 && event.modifierFlags.contains(.command)) {
            (contentView as? RegionView)?.capture.cancel()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension NSScreen {
    var number: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
    }
}

// A system prompt can return before the user finishes in System Settings.
// Always recheck access, but never stack an app alert on the system prompt.
struct CapturePermission {
    enum Result { case allowed, requested, needsSettings }
    private var requested = false

    mutating func check(preflight: () -> Bool, request: () -> Bool) -> Result {
        if preflight() { return .allowed }
        guard !requested else { return .needsSettings }
        requested = true
        return request() ? .allowed : .requested
    }
}

final class Capture {
    private var recording = CapturePermission()
    private var accessibility = CapturePermission()
    weak var app: App?
    private var capturedAt: Date?
    var mode = Command.area
    var overlays = [NSWindow]()
    var pickingWindow = false
    var windows = [SCWindow]()
    var filters = [CGDirectDisplayID: SCContentFilter]()
    var last: (CGDirectDisplayID, R)?
    var job: Task<Void, Never>?
    var monitor: Any?
    var running = false
    var returnEditor = false
    var returnIntro = false

    func start(_ c: Command, app: App) {
        guard !running else { return }
        self.app = app
        switch recording.check(preflight: CGPreflightScreenCaptureAccess, request: CGRequestScreenCaptureAccess)
        {
        case .allowed: break
        case .requested: return
        case .needsSettings:
            showPermissionSettings(screen: true)
            return
        }
        if c == .scroll || c == .up {
            let result = accessibility.check(preflight: AXIsProcessTrusted) {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
            switch result {
            case .allowed: break
            case .requested: return
            case .needsSettings:
                showPermissionSettings(screen: false)
                return
            }
        }
        running = true
        mode = c
        pickingWindow = c == .window
        returnEditor = app.window?.isVisible == true
        returnIntro = app.welcome?.isVisible == true
        let canCaptureDirectly =
            (c == .area || c == .ocr) && !returnEditor && !returnIntro
            && app.settings?.isVisible != true && !app.pins.contains(where: { $0.isVisible })
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        app.window?.orderOut(nil)
        app.welcome?.orderOut(nil)
        app.settings?.orderOut(nil)
        job = Task { @MainActor in
            do {
                if c == .delay { try await Task.sleep(for: .seconds(3)) }
                capturedAt = Date()
                let screens = NSScreen.screens
                // The display snapshot and Space's list of window targets are independent.
                // Use the filtered path when our own windows might be in the frame.
                async let direct = directSnapshot(
                    canCaptureDirectly && screens.count == 1 ? screens.first : nil)
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false, onScreenWindowsOnly: true)
                try Task.checkCancellation()
                windows = content.windows.filter {
                    $0.windowLayer == 0 && $0.frame.width > 16 && $0.frame.height > 16
                        && $0.owningApplication?.processID != getpid()
                }
                filters.removeAll()
                for display in content.displays {
                    filters[display.displayID] = SCContentFilter(
                        display: display,
                        excludingApplications: content.applications.filter { $0.processID == getpid() },
                        exceptingWindows: [])
                }
                if c == .active,
                    let target = windows.first(where: { $0.owningApplication?.processID == front })
                        ?? windows.first
                {
                    window(target)
                    return
                }
                guard
                    let mouse = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                        ?? screens.first
                else { throw Failure.noScreen }
                if c == .screen || c == .delay {
                    let image = try await snapshot(mouse)
                    try Task.checkCancellation()
                    finish(image)
                    return
                }
                if c == .repeatArea {
                    guard let (number, r) = last, let screen = screens.first(where: { $0.number == number })
                    else { throw Failure.noArea }
                    let image = try await snapshot(screen, rect: r)
                    try Task.checkCancellation()
                    finish(image)
                    return
                }
                let shots: [(NSScreen, Bitmap)]
                if let image = await direct {
                    shots = [(mouse, image)]
                } else {
                    shots = try await withThrowingTaskGroup(of: (Int, Bitmap).self) { group in
                        for (index, screen) in screens.enumerated() where filters[screen.number] != nil {
                            group.addTask { @MainActor [self] in (index, try await snapshot(screen)) }
                        }
                        var results = [(NSScreen, Bitmap)]()
                        for try await (index, image) in group { results.append((screens[index], image)) }
                        return results
                    }
                }
                try Task.checkCancellation()
                if shots.isEmpty { throw Failure.noScreen }
                if NSApp.isHidden { NSApp.unhideWithoutActivation() }
                NSApp.activate(ignoringOtherApps: true)
                for (screen, b) in shots {
                    let w = Overlay(
                        contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
                    w.level = .screenSaver
                    w.isReleasedWhenClosed = false
                    w.acceptsMouseMovedEvents = true
                    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                    let v = RegionView(self, screen, b)
                    w.contentView = v
                    overlays.append(w)
                    w.orderFrontRegardless()
                    w.makeFirstResponder(v)
                    if screen == mouse { w.makeKey() }
                }
            } catch { if !Task.isCancelled { fail(error) } }
        }
    }
    private func showPermissionSettings(screen: Bool) {
        guard NSApp.modalWindow == nil else { return }
        let pane = screen ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        let name = screen ? "Screen & System Audio Recording" : "Accessibility"
        let alert = NSAlert()
        alert.window.animationBehavior = .none
        alert.messageText =
            screen ? "\(App.name) can’t capture the screen" : "\(App.name) can’t scroll other windows"
        alert.informativeText =
            "Enable \(App.name) under Privacy & Security → \(name), then quit and reopen \(App.name). If it’s already enabled, remove the old \(App.name) entry and add this app again."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")
        {
            NSWorkspace.shared.open(url)
        }
    }

    enum Failure: LocalizedError {
        case noScreen, noArea, empty
        var errorDescription: String? {
            switch self {
            case .noScreen: return "No available display."
            case .noArea: return "Use Capture Area once before repeating it."
            case .empty: return "Unable to capture the selected region."
            }
        }
    }
    @MainActor private func directSnapshot(_ screen: NSScreen?) async -> Bitmap? {
        guard #available(macOS 15.2, *), let screen,
            let image = try? await SCScreenshotManager.captureImage(in: screen.frame),
            image.width == Int(screen.frame.width * screen.backingScaleFactor),
            image.height == Int(screen.frame.height * screen.backingScaleFactor)
        else { return nil }
        return Bitmap(image, scale: screen.backingScaleFactor)
    }

    @MainActor func snapshot(_ screen: NSScreen, rect: R? = nil) async throws -> Bitmap {
        guard let filter = filters[screen.number] else { throw Failure.noScreen }
        let config = SCStreamConfiguration()
        let r = rect ?? R(origin: .zero, size: screen.frame.size)
        config.sourceRect = r
        config.showsCursor = false
        config.width = Int(r.width * screen.backingScaleFactor)
        config.height = Int(r.height * screen.backingScaleFactor)
        return Bitmap(
            try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
            scale: screen.backingScaleFactor)
    }
    func target(at p: P, on screen: NSScreen) -> SCWindow? {
        let global = P(
            x: screen.frame.minX + p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - screen.frame.maxY + p.y)
        return windows.first { $0.frame.contains(global) }
    }
    func window(_ target: SCWindow) {
        clearOverlays()
        job = Task { @MainActor in
            do {
                capturedAt = Date()
                let f = SCContentFilter(desktopIndependentWindow: target)
                let cfg = SCStreamConfiguration()
                let scale = CGFloat(f.pointPixelScale)
                cfg.width = Int(target.frame.width * scale)
                cfg.height = Int(target.frame.height * scale)
                cfg.showsCursor = false
                cfg.ignoreShadowsSingleWindow = false
                cfg.backgroundColor = C.clear.cgColor
                let img = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: cfg)
                try Task.checkCancellation()
                finish(Bitmap(img, scale: scale))
            } catch { if !Task.isCancelled { fail(error) } }
        }
    }
    func accept(_ r: R, on screen: NSScreen, bitmap: Bitmap) {
        clearOverlays()
        guard let cg = bitmap.region(r) else {
            fail(Failure.empty)
            return
        }
        let part = Bitmap(cg, scale: bitmap.scale)
        if mode == .scroll || mode == .up {
            scroll(screen, r, part)
            return
        }
        if mode == .area || mode == .window { last = (screen.number, r) }
        finish(part)
    }
    func clearOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
    }
    func releaseCapture() {
        clearOverlays()
        running = false
        app?.hideIfIdle()
        capturedAt = nil
        windows = []
        filters = [:]
        job = nil
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
    func cancel() {
        job?.cancel()
        releaseCapture()
        if returnEditor { app?.reopen() } else if returnIntro { app?.intro() }
    }
    func fail(_ error: Error) {
        cancel()
        app?.alert("Can’t take a screenshot", error.localizedDescription)
    }
    func finish(_ b: Bitmap) {
        let date = capturedAt ?? Date()
        releaseCapture()
        if mode == .ocr {
            if returnEditor { app?.reopen() }
            app?.ocr(b)
        } else {
            let document = Document(b)
            if app?.autoTimestamp == true {
                document.history.checkpoint()
                document.frame.marks.append(.timestamp(date, in: b.bounds))
            }
            app?.show(document)
        }
    }
}
