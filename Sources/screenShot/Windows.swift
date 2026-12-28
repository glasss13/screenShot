import AppKit

// Suppress AppKit's default window transitions without touching macOS preferences.
class InstantWindow: NSWindow {
    override init(
        contentRect: NSRect, styleMask style: StyleMask, backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        animationBehavior = .none
    }
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0 }
    override func setFrame(_ frameRect: NSRect, display flag: Bool, animate animateFlag: Bool) {
        super.setFrame(frameRect, display: flag, animate: false)
    }
}

final class InstantPanel: NSPanel {
    override init(
        contentRect: NSRect, styleMask style: StyleMask, backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        animationBehavior = .none
    }
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0 }
    override func setFrame(_ frameRect: NSRect, display flag: Bool, animate animateFlag: Bool) {
        super.setFrame(frameRect, display: flag, animate: false)
    }
}
