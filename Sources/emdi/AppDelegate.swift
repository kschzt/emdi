import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ note: Notification) {
        // `emdi.app/Contents/MacOS/emdi --set-default` registers emdi as the .md handler.
        if CommandLine.arguments.contains("--set-default") {
            setAsDefault()
            exit(0)
        }
        NSApp.mainMenu = MainMenu.build()
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // Launched without a file (e.g. from Dock): show the open panel, like Preview.
        DispatchQueue.main.async {
            if NSDocumentController.shared.documents.isEmpty {
                NSDocumentController.shared.openDocument(nil)
            }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func setAsDefault() {
        let sem = DispatchSemaphore(value: 0)
        var failed = false
        for id in ["net.daringfireball.markdown", "public.markdown"] {
            guard let type = UTType(id) else { continue }
            NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { err in
                if let err { failed = true; FileHandle.standardError.write("\(id): \(err.localizedDescription)\n".data(using: .utf8)!) }
                sem.signal()
            }
            sem.wait()
        }
        print(failed ? "emdi: could not set default for all types" : "emdi is now the default Markdown viewer")
    }
}
