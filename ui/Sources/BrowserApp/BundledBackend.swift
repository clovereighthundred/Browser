import Foundation

@MainActor
final class BundledBackend {
    private typealias Endpoint = (URL, String?)

    private enum StartupError: LocalizedError {
        case missingHelper
        case unexpectedExit
        case timeout

        var errorDescription: String? {
            switch self {
            case .missingHelper: "The backend helper is missing from Browser.app. Reinstall the app."
            case .unexpectedExit: "The backend stopped before it was ready."
            case .timeout: "The backend took too long to start."
            }
        }
    }

    private var process: Process?
    private var parentConnection: FileHandle?
    private var endpoint: Endpoint?
    private var startup: Task<Endpoint, Error>?

    func connection() async throws -> (URL, String?) {
        let bundle = Bundle.main
        if bundle.bundleURL.pathExtension != "app" {
            return (URL(string: "http://127.0.0.1:8000")!, nil)
        }
        if let endpoint, process?.isRunning == true { return endpoint }
        if let startup { return try await startup.value }
        closeConnection()

        let attempt = Task { try await launch(in: bundle) }
        startup = attempt
        defer { startup = nil }
        let endpoint = try await attempt.value
        self.endpoint = endpoint
        return endpoint
    }

    func stop() {
        startup?.cancel()
        closeConnection()
    }

    private func launch(in bundle: Bundle) async throws -> Endpoint {
        let helper = bundle.bundleURL.appending(path: "Contents/Helpers/BrowserBackend.app/Contents/MacOS/BrowserBackend")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw StartupError.missingHelper }

        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let directory = support.appending(component: bundle.bundleIdentifier ?? "com.clovereighthundred.browser")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])

        let input = Pipe()
        let output = Pipe()
        let child = Process()
        child.executableURL = helper
        child.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["BROWSER_HISTORY_DB"] = directory.appending(component: "history.sqlite3").path
        child.environment = environment
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.standardError

        let token = UUID().uuidString + UUID().uuidString
        try child.run()
        process = child
        parentConnection = input.fileHandleForWriting

        do {
            try input.fileHandleForWriting.write(contentsOf: Data("\(token)\n".utf8))
            let port = try await waitUntilReady(output.fileHandleForReading)
            guard child.isRunning, let url = URL(string: "http://127.0.0.1:\(port)") else {
                throw StartupError.unexpectedExit
            }
            return (url, token)
        } catch {
            closeConnection()
            if child.isRunning { child.terminate() }
            throw error
        }
    }

    private func waitUntilReady(_ output: FileHandle) async throws -> UInt16 {
        try await withThrowingTaskGroup(of: UInt16.self) { tasks in
            tasks.addTask {
                for try await line in output.bytes.lines {
                    if let port = UInt16(line), port > 0 { return port }
                    throw StartupError.unexpectedExit
                }
                throw StartupError.unexpectedExit
            }
            tasks.addTask {
                try await Task.sleep(for: .seconds(10))
                throw StartupError.timeout
            }
            defer { tasks.cancelAll() }
            do {
                guard let port = try await tasks.next() else { throw StartupError.unexpectedExit }
                return port
            } catch {
                // Unblock the pipe reader even if the helper never reached its startup loop.
                if let process, process.isRunning { process.terminate() }
                throw error
            }
        }
    }

    private func closeConnection() {
        try? parentConnection?.close()
        parentConnection = nil
        process = nil
        endpoint = nil
    }
}
