import AppKit

/// Runs opnsense-widgetsd (bundled in Contents/MacOS) while the app runs. When something already
/// answers on the port (a daemon started by hand, or a previous one still shutting down) the app
/// uses that instead. The daemon gets the app's pid and stops by itself when the app is gone.
final class DaemonController {
    static let defaultPort = 47820

    let port: Int
    let logURL: URL

    private var process: Process?
    private var stopping = false
    private static let maxLogBytes: UInt64 = 2 * 1024 * 1024

    init() {
        // defaults write md.alejandro.opnsense-widgets port -int 47821 if 47820 is taken.
        let configured = UserDefaults.standard.integer(forKey: "port")
        port = configured > 0 ? configured : Self.defaultPort
        logURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Widgets for OPNsense/opnsense-widgetsd.log")
    }

    func start() {
        guard !stopping, process == nil else { return }
        checkHealth { [weak self] running in
            guard let self, !self.stopping, self.process == nil else { return }
            if running {
                // Someone else's daemon (or an old one shutting down): take over when it goes away.
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.start() }
            } else {
                self.spawn()
            }
        }
    }

    /// Terminates the daemon (SIGTERM, Kestrel shuts down cleanly) and waits briefly for it.
    func stop() {
        stopping = true
        guard let process, process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(3)
        while process.isRunning && Date() < deadline {
            usleep(50_000)
        }
    }

    private func checkHealth(_ completion: @escaping (Bool) -> Void) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/health")!)
        request.timeoutInterval = 1
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200 && data.map { String(decoding: $0, as: UTF8.self) } == "ok"
            DispatchQueue.main.async { completion(ok) }
        }.resume()
    }

    /// The universal (App Store) build carries a daemon per architecture: a .NET single-file
    /// program can't be a fat binary. A local build has just opnsense-widgetsd.
    private static var executable: URL? {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        return Bundle.main.url(forAuxiliaryExecutable: "opnsense-widgetsd-\(arch)")
            ?? Bundle.main.url(forAuxiliaryExecutable: "opnsense-widgetsd")
    }

    /// In the App Sandbox (the App Store build).
    private static let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    private func spawn() {
        guard let executable = Self.executable else {
            NSLog("opnsense-widgetsd is missing from the app bundle")
            return
        }

        let process = Process()
        process.executableURL = executable
        var environment = ProcessInfo.processInfo.environment
        environment["OPNSENSE_WIDGETS_PORT"] = String(port)
        environment["OPNSENSE_WIDGETS_PARENT_PID"] = String(getpid())
        if Self.isSandboxed, let bundleId = Bundle.main.bundleIdentifier {
            environment["OPNSENSE_WIDGETS_KEYCHAIN_SERVICE"] = bundleId
        }
        process.environment = environment

        if let log = openLog() {
            process.standardOutput = log
            process.standardError = log
        }

        process.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async { self?.exited(finished) }
        }

        do {
            try process.run()
            self.process = process
        } catch {
            NSLog("Could not start opnsense-widgetsd: \(error)")
            scheduleRestart()
        }
    }

    private func exited(_ finished: Process) {
        guard finished === process else { return }
        process = nil
        if !stopping {
            NSLog("opnsense-widgetsd exited (\(finished.terminationStatus)); restarting")
            scheduleRestart()
        }
    }

    private func scheduleRestart() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.start() }
    }

    /// Appends to the log, starting it over once it passes 2 MB.
    private func openLog() -> FileHandle? {
        let manager = FileManager.default
        try? manager.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let size = (try? manager.attributesOfItem(atPath: logURL.path)[.size] as? UInt64) ?? 0
        if size > Self.maxLogBytes || !manager.fileExists(atPath: logURL.path) {
            manager.createFile(atPath: logURL.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: logURL) else { return nil }
        handle.seekToEndOfFile()
        return handle
    }
}
