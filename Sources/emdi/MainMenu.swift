import AppKit

enum MainMenu {
    private static let recents = RecentsMenu()

    private static let agents = AgentMenu()

    static func build() -> NSMenu {
        let main = NSMenu()

        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let host = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            host.submenu = m
            main.addItem(host)
            return m
        }
        func item(_ title: String, _ action: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: Selector(action), keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }

        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Open Recent")
        recent.submenu!.delegate = recents

        _ = submenu("emdi", [
            item("About emdi", "orderFrontStandardAboutPanel:"),
            .separator(),
            item("Hide emdi", "hide:", "h"),
            item("Hide Others", "hideOtherApplications:", "h", [.command, .option]),
            item("Show All", "unhideAllApplications:"),
            .separator(),
            item("Quit emdi", "terminate:", "q"),
        ])
        _ = submenu("File", [
            item("Open…", "openDocument:", "o"),
            recent,
            item("Show in Finder", "showInFinder:", "r", [.command, .shift]),
            .separator(),
            item("Close", "performClose:", "w"),
            .separator(),
            item("Print…", "printDocument:", "p"),
        ])
        _ = submenu("Edit", [
            agents.item(),
            item("Comment on Selection…", "commentOnSelection:", "m", [.command, .shift]),
            item("Undo Revision", "undoRevision:", "z"),
            item("Redo Revision", "redoRevision:", "z", [.command, .shift]),
            .separator(),
            item("Cut", "cut:", "x"),
            item("Paste", "paste:", "v"),
            item("Copy", "copy:", "c"),
            item("Select All", "selectAll:", "a"),
            .separator(),
            item("Find…", "showFindBar:", "f"),
            item("Find Next", "findNextMatch:", "g"),
            item("Find Previous", "findPreviousMatch:", "g", [.command, .shift]),
        ])
        _ = submenu("View", [
            item("Reload", "reload:", "r"),
            .separator(),
            item("Actual Size", "zoomReset:", "0"),
            item("Zoom In", "zoomIn:", "="),
            item("Zoom Out", "zoomOut:", "-"),
            .separator(),
            item("Enter Full Screen", "toggleFullScreen:", "f", [.command, .control]),
        ])
        let window = submenu("Window", [
            item("Minimize", "performMiniaturize:", "m"),
            item("Zoom", "performZoom:"),
        ])
        NSApp.windowsMenu = window
        return main
    }
}

/// File ▸ Open Recent, rebuilt from NSDocumentController's list each time it opens.
final class RecentsMenu: NSObject, NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs
        let names = urls.map(\.lastPathComponent)
        for url in urls {
            // Disambiguate same-named files (README.md…) with their folder.
            let dupe = names.filter { $0 == url.lastPathComponent }.count > 1
            let title = dupe ? "\(url.lastPathComponent) — \(url.deletingLastPathComponent().lastPathComponent)"
                             : url.lastPathComponent
            let item = NSMenuItem(title: title, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.toolTip = url.path
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        let clear = NSMenuItem(title: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        clear.target = NSDocumentController.shared
        clear.isEnabled = !urls.isEmpty
        menu.autoenablesItems = false
        menu.addItem(clear)
    }

    @objc private func open(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
    }
}

extension Notification.Name {
    static let commentAgentChanged = Notification.Name("emdi.commentAgentChanged")
}

private final class AgentMenu: NSObject {
    func item() -> NSMenuItem {
        let parent = NSMenuItem(title: "Comment Agent", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for (agent, title) in [(CommentAgent.off, "Off"), (.claude, "Claude Code"), (.codex, "Codex"), (.script, "Custom Script…")] {
            let item = menu.addItem(withTitle: title, action: #selector(selectAgent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = agent.rawValue
            item.state = agent == CommentAgent.selected ? .on : .off
        }
        parent.submenu = menu
        return parent
    }

    @objc private func selectAgent(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let agent = CommentAgent(rawValue: raw) else { return }
        if agent == .script {
            let chooser = NSOpenPanel()
            chooser.message = "Choose an executable you trust. It receives the file path, selected passage, context and comment."
            guard chooser.runModal() == .OK, let url = chooser.url else { return }
            guard FileManager.default.isExecutableFile(atPath: url.path) else { NSSound.beep(); return }
            UserDefaults.standard.set(url.path, forKey: "CommentScript")
        }
        CommentAgent.selected = agent
        sender.menu?.items.forEach { $0.state = $0 === sender ? .on : .off }
        NotificationCenter.default.post(name: .commentAgentChanged, object: nil)
    }
}
