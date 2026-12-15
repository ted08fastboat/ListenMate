import AppKit

// 命令行自检（命中参数会直接 exit）
runCLIIfNeeded()

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.appearance = NSAppearance(named: .darkAqua)

    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
