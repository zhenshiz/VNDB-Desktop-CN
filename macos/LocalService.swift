import Foundation

/// The bridge owns a single loopback server. Its stdin is also the host's lifetime signal.
@MainActor
final class LocalService {
    private let bridge = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var stopping = false
    private var onStopped: (() -> Void)?
    private var password = ""
    private(set) var baseURL: URL?
    private(set) var dataDirectory: URL!
    var onFailure: ((String) -> Void)?

    func start(ready: @escaping (URL, HTTPCookie) -> Void) throws {
        let fm = FileManager.default
        let env = ProcessInfo.processInfo.environment
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                 appropriateFor: nil, create: true)
        let caches = try fm.url(for: .cachesDirectory, in: .userDomainMask,
                                appropriateFor: nil, create: true)
        dataDirectory = env["VNDB_DATA_DIR"].map { URL(fileURLWithPath: $0) }
            ?? support.appendingPathComponent("VNDB Desktop CN/user-data/data")
        let media = env["VNDB_MEDIA_CACHE_DIR"].map { URL(fileURLWithPath: $0) }
            ?? caches.appendingPathComponent("VNDB Desktop CN/media-cache")
        for folder in [dataDirectory!, media] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }

        let service = Bundle.main.resourceURL!.appendingPathComponent("service-v5")
        bridge.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/node")
        bridge.arguments = [service.appendingPathComponent("bridge.cjs").path]
        bridge.currentDirectoryURL = service
        bridge.standardInput = input
        bridge.standardOutput = output
        bridge.standardError = FileHandle.nullDevice
        password = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        var childEnv = env.filter {
            ["HOME", "TMPDIR", "LANG", "HTTPS_PROXY", "HTTP_PROXY", "https_proxy", "http_proxy",
             "NO_PROXY", "no_proxy", "VNDB_PROXY", "AI_PROXY"].contains($0.key)
        }
        childEnv["VNDB_DATA_DIR"] = dataDirectory.path
        childEnv["VNDB_MEDIA_CACHE_DIR"] = media.path
        childEnv["VNDB_MACOS_BUNDLE"] = "1"
        childEnv["SITE_PASSWORD"] = password
        bridge.environment = childEnv
        bridge.terminationHandler = { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async {
                if self.stopping { self.onStopped?() }
                else { self.onFailure?("本地服务意外退出，请重新打开应用。") }
            }
        }
        try bridge.run()
        let reader = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async {
            var bytes = Data()
            while !bytes.contains(10) && bytes.count < 4096 {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                bytes.append(chunk)
            }
            let line = bytes.prefix { $0 != 10 }
            DispatchQueue.main.async { [weak self] in
                self?.handshake(line, ready: ready)
            }
        }
    }

    private func handshake(_ line: Data, ready: @escaping (URL, HTTPCookie) -> Void) {
        guard !stopping else { return }
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              message["type"] as? String == "ready", let port = message["port"] as? Int,
              (1...65535).contains(port), let url = URL(string: "http://127.0.0.1:\(port)/") else {
            onFailure?("未收到本地服务的启动信息，请检查应用包是否完整。")
            return
        }
        baseURL = url
        Task {
            do {
                let cookie = try await login(at: url)
                if !stopping { ready(url, cookie) }
            } catch {
                if !stopping { onFailure?("无法建立本地会话，请重新打开应用。") }
            }
        }
    }

    // Keep login separate from web content, WebKit history and the system cookie store.
    private func login(at url: URL) async throws -> HTTPCookie {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url.appendingPathComponent("api/session/login"), timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["password": password])
        let (_, response) = try await session.data(for: request, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let header = http.value(forHTTPHeaderField: "Set-Cookie"),
              let cookie = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: url)
                .first(where: { $0.name == "vndb_session" && $0.isHTTPOnly && $0.domain == url.host }) else {
            throw URLError(.userAuthenticationRequired)
        }
        return cookie
    }

    func stop(completion: @escaping () -> Void) {
        stopping = true
        guard bridge.isRunning else { completion(); return }
        onStopped = completion
        // An EOF triggers the bridge's graceful shutdown, including on a host crash.
        try? input.fileHandleForWriting.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.bridge.isRunning else { return }
            self.bridge.terminate()
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
