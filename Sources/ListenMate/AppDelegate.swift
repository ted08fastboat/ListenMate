import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let wc = MainWindowController()
        mainWindowController = wc
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        HotKeyManager.shared.register()
        Log.write("app launched: \(Bundle.main.bundlePath)")
        Log.write("screen permission at launch: \(AppState.shared.permissionGranted)")

        // 自动化自检钩子（仅环境变量触发，正常使用不会生效）
        let env = ProcessInfo.processInfo.environment
        if env["LM_AUTOSTART"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                AppState.shared.startListening()
            }
        }
        if let delayText = env["LM_AUTOANSWER"], let delay = Double(delayText) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                AppState.shared.debugCaptureFullScreen()
            }
        }
        if let delayText = env["LM_AUTOSELECT"], let delay = Double(delayText) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                AppState.shared.captureAndAnswer()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: - 菜单

    private func buildMenu() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 ListenMate",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 ListenMate", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 ListenMate", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // 编辑菜单（复制 / 粘贴 / 全选）
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        // 窗口菜单
        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        // 听力菜单
        let listenItem = NSMenuItem()
        mainMenu.addItem(listenItem)
        let listenMenu = NSMenu(title: "听力")

        let toggleItem = NSMenuItem(title: "开始 / 停止旁听", action: #selector(toggleListening), keyEquivalent: "l")
        toggleItem.keyEquivalentModifierMask = [.command, .option]
        toggleItem.target = self
        listenMenu.addItem(toggleItem)

        let captureItem = NSMenuItem(title: "截图答题", action: #selector(captureQuestion), keyEquivalent: "a")
        captureItem.keyEquivalentModifierMask = [.command, .option]
        captureItem.target = self
        listenMenu.addItem(captureItem)

        let translateItem = NSMenuItem(title: "AI 翻译原文", action: #selector(translateText), keyEquivalent: "t")
        translateItem.keyEquivalentModifierMask = [.command, .option]
        translateItem.target = self
        listenMenu.addItem(translateItem)

        listenItem.submenu = listenMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func toggleListening() {
        AppState.shared.toggleListening()
    }

    @objc private func captureQuestion() {
        NotificationCenter.default.post(name: .captureQuestion, object: nil)
    }

    @objc private func translateText() {
        AppState.shared.translateTranscript()
    }
}
