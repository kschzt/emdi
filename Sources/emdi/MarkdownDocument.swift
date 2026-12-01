import AppKit

/// Read-only document: holds the file text and watches the file for changes.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    private(set) var text = ""
    private var watcher: DispatchSourceFileSystemObject?

    override class var autosavesInPlace: Bool { false }
    override func makeWindowControllers() { addWindowController(ViewerWindowController()) }

    override func read(from data: Data, ofType typeName: String) throws {
        text = String(decoding: data, as: UTF8.self)
    }

    override func showWindows() {
        super.showWindows()
        watch()
    }

    override func close() {
        watcher?.cancel()
        watcher = nil
        super.close()
    }

    @objc func reload(_ sender: Any?) { reloadFromDisk() }

    @objc func showInFinder(_ sender: Any?) {
        if let url = fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private func reloadFromDisk() {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        let new = String(decoding: data, as: UTF8.self)
        guard new != text else { return }
        text = new
        windowControllers.forEach { ($0 as? ViewerWindowController)?.update() }
    }

    /// Editors often save atomically (write temp + rename), which replaces the inode,
    /// so on delete/rename we re-arm the watcher on the new file.
    private func watch() {
        watcher?.cancel()
        guard let path = fileURL?.path else { return }
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            if src.data.contains(.delete) || src.data.contains(.rename) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.watch()
                    self.reloadFromDisk()
                }
            } else {
                self.reloadFromDisk()
            }
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        watcher = src
    }
}
