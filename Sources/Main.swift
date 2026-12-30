import SwiftUI
import AppKit

@main
struct AchaMic {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = Delegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = Model()
    var window: NSWindow!
    var item: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let appMenu = NSMenu()
        let main = NSMenu()
        let entry = main.addItem(withTitle: "Acha Mic", action: nil, keyEquivalent: "")
        entry.submenu = appMenu
        appMenu.addItem(withTitle: "显示主窗口", action: #selector(show), keyEquivalent: "0").target = self
        appMenu.addItem(withTitle: "提示音开关", action: #selector(toggleChimes), keyEquivalent: "m").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 Acha Mic", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = NSMenu(title: "编辑")
        main.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        for (title, action, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main

        window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 590, height: 324),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Acha Mic"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.toolbar = NSToolbar(identifier: "AchaMicToolbar")
        window.toolbarStyle = .unifiedCompact
        window.toolbar?.showsBaselineSeparator = false
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Home(m: model) { [weak window] showingGuide in
            window?.appearance = showingGuide ? nil : NSAppearance(named: .darkAqua)
            window?.backgroundColor = showingGuide ? .windowBackgroundColor : NSColor(canvas)
        })
        window.center()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = NSMenu()
        item.menu?.delegate = self
        model.onStatus = { [weak self] in self?.status() }
        status()
        show()
    }

    func status() {
        item.button?.image = NSImage(systemSymbolName: model.running ? "waveform.circle.fill" : "waveform", accessibilityDescription: "Acha Mic")
        item.button?.title = model.running ? " " + model.status : ""
        item.button?.toolTip = "Acha Mic · " + model.status
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: "Acha Mic · " + model.status, action: #selector(show), keyEquivalent: "").target = self
        if model.running || model.input != nil || model.engine == .external {
            menu.addItem(withTitle: model.running ? "暂停麦控" : "开启麦控", action: #selector(startStop), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        let chimeItem = menu.addItem(withTitle: model.chimes ? "关闭提示音" : "开启提示音", action: #selector(toggleChimes), keyEquivalent: "")
        chimeItem.target = self
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func toggleChimes() {
        model.chimes.toggle()
    }

    @objc func startStop() {
        if model.delivering { return }
        if model.running { model.stop() } else { model.start() }
    }

    @objc func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}
