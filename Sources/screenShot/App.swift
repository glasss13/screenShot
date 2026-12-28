import AppKit
import Vision

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "screenShot"

    let shelf: Shelf
    let pasteboard: NSPasteboard
    private let exportDirectory: URL?
    let preferences: UserDefaults
    var toolbar: ToolbarLayout {
        didSet {
            toolbar.save(to: preferences)
            editor?.toolbar = toolbar
        }
    }
    var autoTimestamp: Bool {
        get { preferences.bool(forKey: "autoTimestamp") }
        set { preferences.set(newValue, forKey: "autoTimestamp") }
    }
    init(
        shelf: Shelf = Shelf(), pasteboard: NSPasteboard = .general, exportDirectory: URL? = nil,
        preferences: UserDefaults = .standard
    ) {
        self.preferences = preferences
        toolbar = ToolbarLayout(preferences: preferences)
        self.pasteboard = pasteboard
        self.exportDirectory = exportDirectory
        self.shelf = shelf
        super.init()
        // A pending activation can finish after a quick copy has already dismissed the editor.
        for event in [
            NSWindow.willCloseNotification, NSApplication.didBecomeActiveNotification,
            NSApplication.didUnhideNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(visibilityChanged(_:)), name: event, object: nil)
        }
    }
    var copiedMark: (change: Int, mark: Mark, asset: Bitmap?)?
    var editor: Editor?
    var window: NSWindow?
    var pins = [NSWindow]()
    var index = -1
    var settings: NSWindow?
    var welcome: NSWindow?
    var capture = Capture()
    var hotkeys = Hotkeys()
    var saveFolder: URL {
        exportDirectory
            ?? URL(
                fileURLWithPath: defaults.string(forKey: "folder")
                    ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0].path)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["speed": 2, "heightLimit": 20000])
        setupMenus()
        hotkeys.install(self)
        if let path = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("/") }),
            let img = Bitmap.read(URL(fileURLWithPath: path), displayScale: NSScreen.main?.backingScaleFactor)
        {
            show(Document(img))
        } else if editor == nil {
            intro()
        }
    }
    func application(_ sender: NSApplication, open urls: [URL]) {
        if let f = urls.first, let img = Bitmap.read(f, displayScale: NSScreen.main?.backingScaleFactor) {
            show(Document(img))
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopen()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        editor?.finishTyping()
        shelf.flush()
    }
    func show(_ d: Document, at n: Int = 0) {
        editor?.finishTyping()
        welcome?.orderOut(nil)
        settings?.orderOut(nil)
        if window == nil {
            let w = InstantWindow(
                contentRect: R(x: 0, y: 0, width: 836, height: d.frame.crop.height <= 400 ? 470 : 530),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered,
                defer: false)
            w.title = App.name
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 720, height: 360)
            w.isMovableByWindowBackground = false
            for i in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                w.standardWindowButton(i)?.isHidden = true
            }
            if let screen = NSScreen.main {
                let f = screen.frame
                w.setFrameOrigin(P(x: round(f.midX - w.frame.width / 2), y: round(f.midY - w.frame.height / 2)))
            } else {
                w.center()
            }
            w.delegate = self
            w.acceptsMouseMovedEvents = true
            window = w
        }
        if let w = window, w.frame.width == 836 && (w.frame.height == 470 || w.frame.height == 530) {
            let h: CGFloat = d.frame.crop.height <= 400 ? 470 : 530
            w.setFrame(R(x: w.frame.minX, y: w.frame.midY - h / 2, width: 836, height: h), display: false)
        }
        let e = Editor(self, d)
        editor = e
        window!.contentView = e
        e.resetZoom()
        index = n
        if !shelf.ids.contains(d.history.id) { shelf.persist(d) }
        reopen()
    }
    @objc private func visibilityChanged(_ notification: Notification) { hideIfIdle() }

    // AltTab2 lists windowless apps unless they're hidden. Wait for AppKit to finish
    // closing the window, or for a replacement editor to open in the same turn.
    func hideIfIdle() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.capture.running, !NSApp.isHidden, NSApp.modalWindow == nil else { return }
            let hasWindow = NSApp.windows.contains {
                $0.isMiniaturized || ($0.isVisible && $0.canBecomeMain)
            }
            if !hasWindow { NSApp.hide(nil) }
        }
    }

    private func dismissEditor() {
        window?.orderOut(nil)
        hideIfIdle()
    }

    func windowDidBecomeKey(_ notification: Notification) { editor?.needsDisplay = true }
    func windowDidResignKey(_ notification: Notification) {
        editor?.resetModifiers()
        editor?.needsDisplay = true
    }
    func reopen() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(editor)
            editor?.needsDisplay = true
        } else if let d = shelf.load(0) {
            show(d)
        } else {
            intro()
        }
    }
    func restore(_ n: Int) { if let d = shelf.load(n) { show(d, at: n) } }
    func output() -> Bitmap? {
        editor?.finishTyping()
        return editor?.doc.render(editor?.selection)
    }
    func put(_ s: String) {
        let pb = pasteboard
        pb.clearContents()
        pb.setString(s, forType: .string)
    }
    func copyImage() {
        guard let b = output(), let png = b.encoded() else { return }
        let pb = pasteboard
        pb.clearContents()
        pb.setData(png, forType: .png)
        dismissEditor()
    }
    func fileName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        let date = Date()
        let t = Int(date.timeIntervalSince1970 * 10) % 1_679_616
        return "SCR-" + formatter.string(from: date) + "-" + String(("0000" + String(t, radix: 36)).suffix(4))
    }
    func save(as ask: Bool = false) {
        guard let b = output() else { return }
        var fmt = b.autoFormat
        var url = saveFolder.appendingPathComponent(fileName()).appendingPathExtension(
            fmt == .png ? "png" : "jpeg")
        if ask {
            let panel = NSSavePanel()
            panel.animationBehavior = .none
            panel.directoryURL = saveFolder
            panel.nameFieldStringValue = url.lastPathComponent
            panel.allowedContentTypes = [.png, .jpeg]
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
            fmt = url.pathExtension.lowercased() == "png" ? .png : .jpeg
        } else {
            var i = 1
            let first = url
            while FileManager.default.fileExists(atPath: url.path) {
                url = saveFolder.appendingPathComponent(
                    first.deletingPathExtension().lastPathComponent + "-\(i)"
                ).appendingPathExtension(first.pathExtension)
                i += 1
            }
        }
        do {
            guard let data = b.encoded(fmt) else { return }
            try data.write(to: url, options: ask ? .atomic : .withoutOverwriting)
            dismissEditor()
        } catch { alert("Couldn’t save image", error.localizedDescription) }
    }
    func temporaryImage() -> URL? {
        guard let b = output(), let data = b.encoded() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName() + ".png")
        do {
            try data.write(to: url, options: .withoutOverwriting)
            return url
        } catch { return nil }
    }
    func pin() {
        guard let b = output() else { return }
        let factor = min(1, 700 / b.bounds.width, 500 / b.bounds.height)
        let panel = InstantPanel(
            contentRect: R(x: 0, y: 0, width: b.bounds.width * factor, height: b.bounds.height * factor),
            styleMask: [.titled, .resizable, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.aspectRatio = b.bounds.size
        let v = PinImage(image: b.ns)
        v.imageScaling = .scaleProportionallyUpOrDown
        panel.contentView = v
        panel.center()
        panel.orderFrontRegardless()
        pins.removeAll { !$0.isVisible }
        pins.append(panel)
        dismissEditor()
    }
    func alert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.window.animationBehavior = .none
        a.messageText = title
        a.informativeText = message
        a.runModal()
    }
    func read(_ pb: NSPasteboard) -> Bitmap? {
        if let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            as? [URL], let url = files.first,
            let b = Bitmap.read(url, displayScale: NSScreen.main?.backingScaleFactor)
        {
            return b
        }
        guard let im = NSImage(pasteboard: pb),
            let cg = im.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        return Bitmap(cg, scale: CGFloat(cg.width) / max(im.size.width, 1) > 1.5 ? 2 : 1)
    }
    func load(_ pb: NSPasteboard) {
        if let b = read(pb) {
            show(Document(b))
        } else {
            alert("No image found", "Copy an image or a screenshot first.")
        }
    }
    func pasteOverlay() {
        if let e = editor, let copiedMark, copiedMark.change == pasteboard.changeCount {
            var m = copiedMark.mark
            if let asset = copiedMark.asset { m.picture = e.doc.add(asset) }
            e.duplicate(m)
            return
        }
        guard let e = editor, let b = read(pasteboard) else {
            editor?.toast("No image on clipboard")
            return
        }
        let id = e.doc.add(b)
        let center = e.frameRect.center
        let half =
            b.bounds.end
            * (min(1, e.frameRect.width / b.bounds.width, e.frameRect.height / b.bounds.height) / 2)
        e.insert(Mark(tool: .image, a: center - half, b: center + half, picture: id))
    }
    func printImage() {
        guard let bitmap = output() else { return }
        let view = NSImageView(frame: bitmap.bounds)
        view.image = bitmap.ns
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.run()
    }
    func open() {
        let p = NSOpenPanel()
        p.animationBehavior = .none
        p.allowedContentTypes = [.image]
        if p.runModal() == .OK, let f = p.url,
            let b = Bitmap.read(f, displayScale: NSScreen.main?.backingScaleFactor)
        {
            show(Document(b))
        }
    }
    func ocr(_ b: Bitmap? = nil) {
        guard let image = b ?? output() else { return }
        editor?.toast("Recognizing text…")
        DispatchQueue.global(qos: .userInitiated).async {
            let text = TextRecognition.read(image.image)
            DispatchQueue.main.async {
                if !text.isEmpty { self.put(text) }
                let s = text.isEmpty ? "No text or QR code found" : "Text copied to the clipboard"
                if self.window?.isVisible == true { self.editor?.toast(s) } else { self.notify(s) }
            }
        }
    }
}

enum TextRecognition {
    static func read(_ image: CGImage) -> String {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = ["en-US"]
        let qr = VNDetectBarcodesRequest()
        qr.symbologies = [.qr]
        try? handler.perform([text, qr])
        let codes = qr.results?.compactMap(\.payloadStringValue) ?? []
        if !codes.isEmpty { return codes.joined(separator: "\n") }
        return text.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    }
}

final class PinImage: NSImageView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.close() } else { window?.performDrag(with: event) }
    }
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        for (title, action) in [("Copy Image", #selector(copyPin)), ("Close", #selector(closePin))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc func copyPin() {
        guard let image else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }
    @objc func closePin() { window?.close() }
}
