import AppKit

@MainActor
final class MainWindowController: NSWindowController {
    convenience init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 780),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered,
                         defer: false)
        w.title = "ListenMate"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.backgroundColor = Palette.bg
        w.appearance = NSAppearance(named: .darkAqua)
        w.level = AppState.shared.alwaysOnTop ? .floating : .normal
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.minSize = NSSize(width: 440, height: 640)
        w.isReleasedWhenClosed = false

        let vc = MainViewController()
        w.contentViewController = vc
        w.setContentSize(NSSize(width: 460, height: 780))
        w.center()
        w.setFrameAutosaveName("ListenMateMainWindow")

        self.init(window: w)
    }
}
