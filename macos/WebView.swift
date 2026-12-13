import AppKit
import UniformTypeIdentifiers
import WebKit

extension AppDelegate: WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
    func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "vndb")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.underPageBackgroundColor = window.backgroundColor
        return view
    }

    private func local(_ url: URL?) -> Bool {
        guard let url, let base = service.baseURL else { return false }
        return url.scheme == base.scheme && url.host == base.host && url.port == base.port
            && url.user == nil && url.password == nil && url.path == "/"
    }

    private func openExternal(_ url: URL) {
        guard let scheme = url.scheme, ["https", "http"].contains(scheme), let host = url.host,
              !host.isEmpty, host != "127.0.0.1", url.user == nil, url.password == nil else { return }
        NSWorkspace.shared.open(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if local(url), action.targetFrame?.isMainFrame == true {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated { openExternal(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        displayPage()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { fail(error.localizedDescription) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, local(message.frameInfo.request.url),
              let body = message.body as? [String: Any], let type = body["type"] as? String else {
            replyHandler(nil, "无效的桌面请求")
            return
        }
        switch type {
        case "setTitle":
            if let title = body["title"] as? String { window.title = String(title.prefix(180)) }
        case "hideToTray":
            hideToMenuBar()
        case "closeWindow":
            window.performClose(nil)
        case "openExternal":
            if let string = body["url"] as? String, let url = URL(string: string) { openExternal(url) }
        case "settingsChanged":
            if let values = body["settings"] as? [String: Any] {
                closeAction = values["closeAction"] as? String ?? "ask"
                let light = values["theme"] as? String == "light"
                window.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
                webView.underPageBackgroundColor = light ? .white : window.backgroundColor
            }
        case "saveText":
            guard let name = body["filename"] as? String, let text = body["text"] as? String,
                  name.range(of: #"^vndb-[a-z0-9.-]+\.(json|csv)$"#, options: .regularExpression) != nil,
                  window.attachedSheet == nil else {
                replyHandler(nil, "无法打开保存面板")
                return
            }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name
            panel.allowedContentTypes = [name.hasSuffix(".csv") ? .commaSeparatedText : .json]
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { replyHandler(false, nil); return }
                do {
                    try text.write(to: url, atomically: true, encoding: .utf8)
                    replyHandler(true, nil)
                } catch { replyHandler(nil, error.localizedDescription) }
            }
            return
        default:
            replyHandler(false, nil)
            return
        }
        replyHandler(true, nil)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard frame.isMainFrame, local(frame.request.url) else { completionHandler(nil); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = !parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection && !parameters.allowsDirectories
        if panel.canChooseFiles { panel.allowedContentTypes = [.json] }
        panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard frame.isMainFrame, local(frame.request.url) else { completionHandler(false); return }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "确认")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
}
