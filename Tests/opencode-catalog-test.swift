import Foundation

@main
@MainActor
struct OpenCodeCatalogTests {
    static func main() async throws {
        let scratch = FileManager.default.temporaryDirectory
            .appending(path: "tinycast-opencode-catalog-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let executable = scratch.appending(path: "opencode")
        try FileManager.default.copyItem(
            at: URL(filePath: "Tests/ai-fixtures/opencode-server-stub.js"), to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let report = scratch.appending(path: "report.txt")

        func variables(_ mode: String) -> [String: String] {
            ["TC_OPENCODE_STUB_MODE": mode, "TC_OPENCODE_STUB_REPORT": report.path]
        }

        func status(_ mode: String) async -> InstalledAIStatus {
            let manager = InstalledAIManager(supportDirectory: scratch)
            let launch = InstalledAILaunch(commandPath: executable.path, environment: variables(mode))
            manager.launchSettings = { _ in launch }
            await manager.refresh(kind: .openCode).value
            return manager.status(for: .openCode)
        }

        func models(_ mode: String, timeout: Duration) async throws -> [InstalledAIModel] {
            try await OpenCodeCatalogService.models(
                executable: executable, workspace: scratch,
                environment: ExecutableLocator.environment(running: executable, adding: variables(mode)),
                timeout: timeout)
        }

        func waitForReport(_ expected: String) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while ContinuousClock.now < deadline {
                if (try? String(contentsOf: report, encoding: .utf8)) == expected { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw Failure("Expected server report: \(expected)")
        }

        let ready = await status("ready")
        try require(ready.phase == .ready, "The server reports ready once its plugins have loaded")
        try require(ready.models.map(\.id) == ["zai/glm-4.6"], "The plugin model appears in the catalog")
        try require(ready.version == "2.4.3", "The installed version is retained")
        try await waitForReport("stopped")

        let signedOut = await status("signedOut")
        try require(signedOut.phase == .signInRequired, "An empty initialized catalog requires sign-in")
        let exited = await status("exits")
        guard case .failed = exited.phase else { throw Failure("Expected startup to fail") }

        do {
            _ = try await models("stuck", timeout: .seconds(1))
            throw Failure("Expected plugin discovery to time out")
        } catch let error as URLError where error.code == .timedOut {
            try await waitForReport("stopped")
        }

        try FileManager.default.removeItem(at: report)
        let read = Task { try await models("stuck", timeout: .seconds(30)) }
        defer { read.cancel() }
        try await waitForReport("polled")
        read.cancel()
        switch await read.result {
        case .success: throw Failure("Expected cancellation to stop the read")
        case .failure: break
        }
        try await waitForReport("stopped")
        print("OpenCode catalog tests passed")
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(message) }
    }

    private struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}
