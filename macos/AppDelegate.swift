import AppKit
import WebKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let service = LocalService()
    private(set) var window: NSWindow!
    private(set) var webView: WKWebView!
    private var statusItem: NSStatusItem?
    private var quitting = false
    private var failed = false
    var closeAction = "ask"

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 850)
        let size = NSSize(width: min(1360, available.width * 0.92), height: min(900, available.height * 0.88))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "VNDB 视觉小说典藏馆"
        window.delegate = self
        window.contentMinSize = NSSize(width: 830, height: 540)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("VNDBMainWindow")
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.055, blue: 0.078, alpha: 1)
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])
        spinner.startAnimation(nil)

        webView = makeWebView()
        showWindow()
        service.onFailure = { [weak self] reason in self?.fail(reason) }
        do {
            try service.start { [weak self] url, cookie in
                guard let self else { return }
                self.webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) {
                    self.webView.load(URLRequest(url: url))
                }
            }
        } catch {
            fail("启动本地服务失败。\n\(error.localizedDescription)")
        }
    }

    func displayPage() {
        guard window.contentView !== webView else { return }
        window.contentView = webView
        window.makeFirstResponder(webView)
    }

    func fail(_ message: String) {
        guard !quitting, !failed else { return }
        failed = true
        showWindow()
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "VNDB 视觉小说典藏馆无法继续运行"
        alert.informativeText = message
        alert.addButton(withTitle: "退出")
        alert.runModal()
        NSApp.terminate(nil)
    }

    @objc func showWindow() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hideToMenuBar() {
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "book.closed.fill", accessibilityDescription: "VNDB")
            item.button?.toolTip = "VNDB 视觉小说典藏馆"
            let menu = NSMenu()
            menu.addItem(withTitle: "显示典藏馆", action: #selector(showWindow), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出 VNDB", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            statusItem = item
        }
        window.orderOut(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch closeAction {
        case "exit": NSApp.terminate(nil)
        case "taskbar": window.miniaturize(nil)
        case "tray": hideToMenuBar()
        default:
            let alert = NSAlert()
            alert.messageText = "关闭典藏馆窗口？"
            alert.informativeText = "隐藏后，可从菜单栏的书本图标或程序坞重新打开。你可以在偏好设置中更改关闭行为。"
            for label in ["隐藏到菜单栏", "最小化到程序坞", "退出", "取消"] {
                alert.addButton(withTitle: label)
            }
            alert.beginSheetModal(for: window) { [weak self] result in
                switch result {
                case .alertFirstButtonReturn: self?.hideToMenuBar()
                case .alertSecondButtonReturn: self?.window.miniaturize(nil)
                case .alertThirdButtonReturn: NSApp.terminate(nil)
                default: break
                }
            }
        }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        quitting = true
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "vndb", contentWorld: .page)
        service.stop { DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate: true) } }
        return .terminateLater
    }
}
