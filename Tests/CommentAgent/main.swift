// Standalone runner test (macOS, no provider calls):
// out=$(mktemp -d) && swiftc -parse-as-library Tests/CommentAgent/main.swift Sources/emdi/CommentAgent.swift -o "$out/test" && "$out/test"
import Foundation

@main struct CommentAgentTests {
    @MainActor static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("handler")
        UserDefaults.standard.setVolatileDomain(["CommentScript": script.path], forName: UserDefaults.argumentDomain)
        var launched = false
        func run() async throws -> String {
            launched = false
            return try await CommentAgent.script.run(path: "/demo.md", selection: "slow", context: "slow release", comment: "why?") { launched = true }
        }
        func install(_ body: String) throws {
            try ("#!/bin/sh\n" + body).write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        }
        do { _ = try await run(); fatalError("Missing handler succeeded") } catch { precondition(!launched) }
        try install("exit 69\n")
        do { _ = try await run(); fatalError("Offline handler succeeded") } catch is CommentNotSent { precondition(launched) }
        try install("exit 1\n")
        do { _ = try await run(); fatalError("Failed handler succeeded") } catch { precondition(launched && !(error is CommentNotSent)) }
        try install("/bin/cat\n")
        let reply = try await run()
        let payload = try JSONDecoder().decode([String:String].self, from: Data(reply.utf8))
        precondition(launched && payload == ["path":"/demo.md", "selection":"slow", "context":"slow release", "comment":"why?"])
        print("CommentAgent delivery tests passed")
    }
}
