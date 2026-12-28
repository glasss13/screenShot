import AppKit

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.appearance = NSAppearance(named: .darkAqua)
application.run()
