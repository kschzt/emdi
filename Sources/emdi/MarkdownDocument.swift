import AppKit
import EmdiCore

/// Watches an ordinary Markdown file; explicit comment revisions are saved in place.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    private(set) var text = ""
    private let revisions = UndoManager()
    @objc func undoRevision(_ sender: Any?) { revisions.undo() }
    @objc func redoRevision(_ sender: Any?) { revisions.redo() }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoRevision(_:)): return revisions.canUndo
        case #selector(redoRevision(_:)): return revisions.canRedo
        default: return super.validateMenuItem(menuItem)
        }
    }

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

    @discardableResult
    func replacePassage(expected: String, range: NSRange, with replacement: String, highlight: String) throws -> PassageRevision {
        try writePassage(highlight: highlight) { disk in
            guard disk.utf8.elementsEqual(expected.utf8) else { return nil }
            return PassageRevision(snapshot: disk, range: range, replacement: replacement)
        }
    }

    func undoPassage(_ revision: PassageRevision) throws {
        _ = try writePassage(highlight: "") { revision.inverse(in: $0) }
    }

    /// Check, map, and write against the same coordinated version of the file.
    private func writePassage(highlight: String, make: (String) -> PassageRevision?) throws -> PassageRevision {
        guard let url = fileURL else { throw CocoaError(.fileNoSuchFile) }
        let coordinator = NSFileCoordinator(filePresenter: self)
        var coordinationError: NSError?
        var writeError: Error?
        var applied: PassageRevision?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            do {
                let bytes = try Data(contentsOf: target)
                guard let disk = String(data: bytes, encoding: .utf8), bytes.elementsEqual(disk.utf8),
                      let revision = make(disk) else {
                    throw NSError(domain: "emdi", code: 1, userInfo: [NSLocalizedDescriptionKey:
                        "The passage could not be verified against the file on disk. Nothing was written."])
                }
                // A plain atomic Data.write drops Finder tags and other xattrs. Replace
                // the contents while retaining the original document's macOS metadata.
                let file = target.resolvingSymlinksInPath(), fm = FileManager.default
                guard fm.isWritableFile(atPath: file.path) else { throw CocoaError(.fileWriteNoPermission) }
                let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
                defer { try? fm.removeItem(at: staging) }
                let replacement = staging.appendingPathComponent("revision.md")
                try Data(revision.revised.utf8).write(to: replacement)
                _ = try fm.replaceItemAt(file, withItemAt: replacement)
                applied = revision
            } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError as NSError? { throw error }
        guard let applied else { throw CocoaError(.fileWriteUnknown) }
        text = applied.revised
        revisions.registerUndo(withTarget: self) { doc in
            do { try doc.undoPassage(applied) }
            catch { NSApp.presentError(error) }
        }
        revisions.setActionName("Comment Revision")
        windowControllers.forEach { ($0 as? ViewerWindowController)?.update(highlight: highlight) }
        return applied
    }

    private func reloadFromDisk() {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        let new = String(decoding: data, as: UTF8.self)
        guard !new.utf8.elementsEqual(text.utf8) else { return }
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
