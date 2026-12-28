import AppKit
import Carbon

enum Command: String, CaseIterable {
    case screen = "Capture Screen"
    case area = "Capture Area"
    case scroll = "Scrolling Capture"
    case ocr = "Recognize Text/QR"
    case repeatArea = "Repeat Area Capture"
    case active = "Capture Active Window"
    case window = "Capture Any Window"
    case up = "Scrolling Capture (Up)"
    case delay = "Delayed Screenshot (3s)"
    case clipboard = "Load From Clipboard"
    var shortcut: (String, UInt32, UInt32)? {
        switch self {
        case .screen: return ("1", 18, UInt32(cmdKey | shiftKey))
        case .area: return ("4", 21, UInt32(cmdKey | shiftKey))
        case .ocr: return ("o", 31, UInt32(cmdKey | controlKey | optionKey))
        default: return nil
        }
    }
    var keys: String {
        switch self {
        case .screen: return "⇧⌘1"
        case .area: return "⇧⌘4"
        case .ocr: return "⌃⌥⌘O"
        default: return ""
        }
    }
    var symbol: String {
        switch self {
        case .screen: return "display"
        case .area: return "rectangle.dashed"
        case .scroll: return "chevron.down.2"
        case .ocr: return "text.viewfinder"
        case .repeatArea: return "arrow.clockwise"
        case .active, .window: return "macwindow"
        case .up: return "chevron.up.2"
        case .delay: return "timer"
        case .clipboard: return "doc.on.clipboard"
        }
    }
}

final class Hotkeys {
    private static let conflictingAppID = "cc.ffitch.shottr"
    var refs = [EventHotKeyRef]()
    var unavailable = Set<Command>()
    var handler: EventHandlerRef?
    var observers = [NSObjectProtocol]()
    private var dispatch: ((Command) -> Void)?
    deinit {
        if let handler { RemoveEventHandler(handler) }
        for ref in refs { UnregisterEventHotKey(ref) }
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
    func installHandler(_ dispatch: @escaping (Command) -> Void) {
        self.dispatch = dispatch
        var event = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, e, context in
                guard let context, let e else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                GetEventParameter(
                    e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout.size(ofValue: id), nil, &id)
                guard id.signature == 0x5332_3232, Int(id.id) < Command.allCases.count else {
                    return OSStatus(eventNotHandledErr)
                }
                let keys = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
                keys.dispatch?(Command.allCases[Int(id.id)])
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func install(_ app: App) {
        installHandler { [weak app] command in app?.run(command) }
        let center = NSWorkspace.shared.notificationCenter
        for note in [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
        ] {
            observers.append(
                center.addObserver(forName: note, object: nil, queue: .main) { [weak self] notification in
                    guard
                        let other = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                            as? NSRunningApplication, other.bundleIdentifier == Hotkeys.conflictingAppID
                    else { return }
                    self?.refresh()
                })
        }
        refresh()
    }
    func refresh() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        unavailable = []
        // Carbon broadcasts nonexclusive registrations to every owner.
        // Yield to Shottr while it is running to avoid triggering two captures.
        if !NSRunningApplication.runningApplications(withBundleIdentifier: Hotkeys.conflictingAppID).isEmpty {
            unavailable = Set(Command.allCases.filter { $0.shortcut != nil })
            return
        }
        for (i, c) in Command.allCases.enumerated() {
            guard let (_, key, mods) = c.shortcut else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5332_3232, id: UInt32(i))
            if RegisterEventHotKey(
                key, mods, id, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref) == noErr,
                let ref
            {
                refs.append(ref)
            } else {
                unavailable.insert(c)
            }
        }
    }
}

extension App {
    func item(_ title: String, _ cmd: String, _ key: String = "", _ icon: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(command(_:)), keyEquivalent: key)
        i.target = self
        i.representedObject = cmd
        if !key.isEmpty && key == key.uppercased() && key != key.lowercased() {
            i.keyEquivalentModifierMask = [.command, .shift]
        }
        if let icon { i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        return i
    }
    func group(_ name: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        let m = NSMenu(title: name)
        items.forEach { m.addItem($0) }
        parent.submenu = m
        return parent
    }
    func captureItem(_ c: Command) -> NSMenuItem {
        let i = item(c.rawValue, c.rawValue, "", c.symbol)
        if let (k, _, _) = c.shortcut {
            i.keyEquivalent = k
            i.keyEquivalentModifierMask = c == .ocr ? [.command, .control, .option] : [.command, .shift]
        }
        return i
    }
    private func modified(_ title: String, _ cmd: String, _ key: String, _ flags: NSEvent.ModifierFlags)
        -> NSMenuItem
    {
        let entry = item(title, cmd, key)
        entry.keyEquivalentModifierMask = flags
        return entry
    }
    private func textCommand(
        _ title: String, _ selector: Selector, _ key: String, _ flags: NSEvent.ModifierFlags = .command,
        tag: Int = 0
    ) -> NSMenuItem {
        let command = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        command.keyEquivalentModifierMask = flags
        command.tag = tag
        return command
    }
    private func findMenu() -> NSMenuItem {
        let action = #selector(NSTextView.performFindPanelAction(_:))
        return group(
            "Find",
            [
                textCommand("Find…", action, "f", tag: 1),
                textCommand("Find and Replace…", action, "f", [.command, .option], tag: 12),
                textCommand("Find Next", action, String(UnicodeScalar(NSF3FunctionKey)!), [], tag: 2),
                textCommand("Find Previous", action, "g", [.command, .shift], tag: 3),
                textCommand("Use Selection for Find", action, "", tag: 7),
                textCommand("Jump to Selection", #selector(NSTextView.centerSelectionInVisibleArea(_:)), "j"),
            ])
    }
    func setupMenus() {
        let main = NSMenu()
        main.addItem(
            group(
                App.name,
                [
                    item("About \(App.name)", "about"), item("Settings…", "settings", ","), .separator(),
                    item("Hide \(App.name)", "hide", "h"),
                    modified("Hide Others", "others", "h", [.command, .option]), item("Show All", "showAll"),
                    item("Quit \(App.name)", "quit", "q"),
                ]))
        main.addItem(
            group(
                "File",
                [
                    item("Copy Image", "copy", "C"), item("Save Image", "save", "s"),
                    item("Save Image As…", "as", "S"), item("Pin to Screen", "pin", "p"),
                    item("Print…", "print", "P"), .separator(),
                    item("Open File…", "open", "O"), item("Open From Clipboard", "clipboard", "V"),
                    .separator(), item("Close", "close", "w"),
                    modified("Close All", "closeAll", "w", [.option, .command]),
                ]))
        main.addItem(
            group(
                "Edit",
                [
                    item("Undo", "undo", "z"), item("Redo", "redo", "Z"), .separator(),
                    item("Cut", "cut", "x"), item("Copy", "copyText", "c"), item("Paste", "paste", "v"),
                    item("Select All", "all", "a"),
                    textCommand(
                        "Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v",
                        [.command, .option, .shift]),
                    item("Duplicate", "duplicate", "d"), findMenu(),
                    group(
                        "Spelling and Grammar",
                        [
                            textCommand(
                                "Show Spelling and Grammar", #selector(NSTextView.showGuessPanel(_:)), ":"),
                            textCommand("Check Document Now", #selector(NSTextView.checkSpelling(_:)), ";"),
                        ]),
                    item("Recognize Text/QR", "ocr", "o"), .separator(), item("Reset Crop", "reset"),
                    item("Rotate Clockwise", "right"), item("Rotate Counterclockwise", "left"),
                    item("Rasterize Image", "flatten", "R"),
                ]))
        main.addItem(group("Capture", Command.allCases.map(captureItem)))
        let tools = Tool.allCases.filter { !$0.key.isEmpty }.map { tool in
            NSMenuItem(title: tool.label, action: #selector(Editor.drawCommand(_:)), keyEquivalent: tool.key)
        }
        for entry in tools { entry.keyEquivalentModifierMask = [] }
        main.addItem(group("Draw", tools))
        main.addItem(
            group(
                "View",
                [
                    item("Zoom In", "plus", "+"), item("Zoom Out", "minus", "-"),
                    item("Zoom to Fit", "fit", "1"), item("Zoom to 100%", "actual", "0"),
                    item("Zoom to Selection", "fitSelection", "2"),
                    textCommand("Selection Top Left", #selector(Editor.drawCommand(_:)), "q", []),
                    textCommand("Selection Bottom Right", #selector(Editor.drawCommand(_:)), "w", []),
                    .separator(),
                    item("Restore Previous Pic", "prev", "["), item("Go to Next Pic", "next", "]"),
                    .separator(), item("Customize Toolbar…", "customizeToolbar"),
                ]))
        NSApp.mainMenu = main
    }
    @objc func command(_ sender: NSMenuItem) {
        guard let cmd = sender.representedObject as? String else { return }
        if !capture.overlays.isEmpty {
            if cmd == "quit" { NSApp.terminate(nil) } else { capture.cancel() }
            return
        }
        if let c = Command(rawValue: cmd) {
            run(c)
            return
        }
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            switch cmd {
            case "cut":
                text.cut(nil)
                return
            case "copyText":
                text.copy(nil)
                return
            case "paste":
                text.paste(nil)
                return
            case "all":
                text.selectAll(nil)
                return
            case "undo":
                text.undoManager?.undo()
                return
            case "redo":
                text.undoManager?.redo()
                return
            default: break
            }
        }
        switch cmd {
        case "about": NSApp.orderFrontStandardAboutPanel(nil)
        case "settings": showSettings()
        case "customizeToolbar": showSettings(4)
        case "quit": NSApp.terminate(nil)
        case "hide": NSApp.hide(nil)
        case "others": NSApp.hideOtherApplications(nil)
        case "showAll": NSApp.unhideAllApplications(nil)
        case "print": printImage()
        case "closeAll": for w in [window, welcome, settings].compactMap({ $0 }) + pins { w.close() }
        case "fitSelection": editor?.zoomToSelection()
        case "duplicate": editor?.duplicate()
        case "close": NSApp.keyWindow?.performClose(nil)
        case "open": open()
        case "clipboard": load(pasteboard)
        case "prev": restore(index + 1)
        case "next": restore(index - 1)
        case "save", "as": save(as: cmd == "as")
        case "copy": copyImage()
        case "pin": pin()
        case "ocr": ocr()
        case "paste": if window?.isVisible == true { pasteOverlay() } else { load(pasteboard) }
        case "copyText", "cut":
            guard let editor else { return }
            if editor.mark != nil {
                if editor.copyAnnotation() && cmd == "cut" { editor.erase() }
            } else if editor.selection != nil, let data = output()?.encoded() {
                pasteboard.clearContents()
                if pasteboard.setData(data, forType: .png) && cmd == "cut" { editor.erase() }
            } else if cmd == "copyText" {
                copyImage()
            }
        case "all":
            editor?.choose(.select)
            editor?.selection = editor?.frameRect
        case "undo", "redo": editor?.undo(cmd == "redo")
        case "plus", "minus": if let e = editor { e.setZoom(e.zoom * (cmd == "plus" ? 1.25 : 0.8)) }
        case "fit": editor?.fitImage()
        case "actual": editor?.setZoom(1)
        case "reset":
            if let e = editor {
                e.choose(.select)
                e.doc.history.checkpoint()
                e.doc.frame.crop = e.doc.base.bounds
                e.resetZoom()
                e.persist()
            }
        case "right", "left", "flatten":
            if let e = editor {
                e.choose(.select)
                if cmd == "flatten" { e.doc.flatten() } else { e.doc.rotate(cmd == "right" ? 1 : -1) }
                e.resetZoom()
                e.persist()
            }
        default: break
        }
    }
    func run(_ c: Command) {
        if c == .clipboard {
            load(pasteboard)
            return
        }
        capture.start(c, app: self)
    }
}
