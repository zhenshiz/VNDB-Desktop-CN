import AppKit
import WebKit

extension AppDelegate {
    func installMenus() {
        let bar = NSMenu()
        NSApp.mainMenu = bar
        func menu(_ title: String) -> NSMenu {
            let submenu = NSMenu(title: title)
            bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
            return submenu
        }
        func command(_ parent: NSMenu, _ title: String, _ key: String, _ name: String) {
            let item = parent.addItem(withTitle: title, action: #selector(sendCommand(_:)), keyEquivalent: key)
            item.target = self
            item.representedObject = name
        }

        let app = menu("VNDB Desktop CN")
        app.addItem(withTitle: "关于 VNDB 视觉小说典藏馆", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        command(app, "偏好设置…", ",", "settings")
        app.addItem(withTitle: "在访达中显示档案目录", action: #selector(revealData), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 VNDB", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "隐藏其他应用", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h").keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "退出 VNDB", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = menu("文件")
        command(file, "新建标签页", "t", "newTab")
        command(file, "关闭标签页", "w", "closeTab")
        file.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "W")
        file.addItem(.separator())
        command(file, "整套备份与迁移…", "", "transfer")

        let edit = menu("编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        command(edit, "搜索作品", "k", "search")

        let view = menu("显示")
        command(view, "后退", "[", "back")
        command(view, "前进", "]", "forward")
        command(view, "刷新当前标签页", "r", "reload")
        view.addItem(.separator())
        command(view, "切换侧栏", "s", "sidebar")
        view.items.last?.keyEquivalentModifierMask = [.command, .control]
        view.addItem(withTitle: "进入全屏幕", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]

        let windowMenu = menu("窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "显示典藏馆", action: #selector(showWindow), keyEquivalent: "").target = self
        NSApp.windowsMenu = windowMenu
    }

    @objc private func revealData() {
        if let url = service.dataDirectory { NSWorkspace.shared.open(url) }
    }

    @objc private func sendCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String, window.attachedSheet == nil else { return }
        if !window.isVisible || window.isMiniaturized { showWindow() }
        webView.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('vndb-command', { detail: command }))",
                                    arguments: ["command": command], in: nil, in: .page, completionHandler: nil)
    }
}
