import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let board = NSPasteboard.general
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let info = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let watch = NSMenuItem(title: "Highlight Code Copied from RStudio", action: #selector(toggleWatching), keyEquivalent: "")
    private let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let sizes = NSMenu()
    private lazy var styleWindow = StyleWindow(styleURL: Self.styleURL)
    private var lastChange = NSPasteboard.general.changeCount
    private var lastApp: NSRunningApplication?
    private var watching = true
    private var status = "Waiting for code from RStudio"

    static let styleURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("R Highlighter/style.json")
    static var bundledStyleURL: URL? { Bundle.main.url(forResource: "style", withExtension: "json") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installStyleIfMissing()
        updateOldStyle()
        NSApp.mainMenu = Self.keyboardMenu()

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(info)
        menu.addItem(.separator())
        menu.addItem(watch)
        menu.addItem(NSMenuItem(title: "Highlight Clipboard Now", action: #selector(highlightNow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Make Clipboard Plain Text", action: #selector(makePlain), keyEquivalent: ""))
        menu.addItem(.separator())
        let sizeItem = NSMenuItem(title: "Text Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)
        menu.addItem(NSMenuItem(title: "Edit Colors…", action: #selector(editColors), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open Settings File", action: #selector(openSettingsFile), keyEquivalent: ""))
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit R Highlighter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        for item in menu.items where item.action != nil && item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        statusItem.menu = menu
        showIcon()

        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.checkClipboard() }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
    }

    func applicationWillTerminate(_ notification: Notification) { styleWindow.saveNow() }

    /// Never visible in a menu bar app, but it makes Command-W close the colors window.
    private static func keyboardMenu() -> NSMenu {
        let window = NSMenu()
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let item = NSMenuItem()
        item.submenu = window
        let menu = NSMenu()
        menu.addItem(item)
        return menu
    }

    // MARK: Watching the clipboard

    private func checkClipboard() {
        let previousApp = lastApp
        let currentApp = NSWorkspace.shared.frontmostApplication
        lastApp = currentApp
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        // The app in front a moment ago counts too, in case of a quick switch to Keynote after copying.
        // The clipboard's content is only read when RStudio is one of the two.
        guard watching, isRStudio(currentApp) || isRStudio(previousApp) else { return }
        run(onlyIfCode: true)
    }

    private func isRStudio(_ app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        return app.bundleIdentifier?.lowercased().contains("rstudio") == true || app.localizedName == "RStudio"
    }

    private func run(onlyIfCode: Bool) {
        do {
            let style = try CodeStyle.load(from: Self.styleURL)
            switch Clipboard.style(board, with: style, onlyIfCode: onlyIfCode) {
            case .styled: status = "Last copy: highlighted"
            case .notCode: status = "Last copy: left plain, it doesn't look like code"
            case .nothingToDo: status = "Last copy: nothing to highlight"
            }
        } catch {
            status = "Problem in style.json: \(error.localizedDescription)"
        }
        lastChange = board.changeCount
        showIcon()
    }

    // MARK: Menu

    func menuWillOpen(_ menu: NSMenu) {
        info.title = watching ? status : "Paused"
        watch.state = watching ? .on : .off
        fillSizeMenu()
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func showIcon() {
        let failed = status.hasPrefix("Problem")
        let name = failed ? "exclamationmark.triangle" : "chevron.left.forwardslash.chevron.right"
        statusItem.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "R Highlighter")
        statusItem.button?.appearsDisabled = !watching
    }

    @objc private func toggleWatching() {
        watching.toggle()
        lastChange = board.changeCount
        showIcon()
    }

    @objc private func highlightNow() { run(onlyIfCode: false) }

    @objc private func makePlain() {
        Clipboard.makePlain(board)
        lastChange = board.changeCount
        status = "Clipboard is plain text"
        showIcon()
    }

    /// Lists the sizes from style.json, plus the current size if it isn't one of them.
    private func fillSizeMenu() {
        sizes.removeAllItems()
        guard let style = try? CodeStyle.load(from: Self.styleURL) else { return }
        for size in Set((style.sizes ?? []) + [style.size]).sorted() {
            let item = NSMenuItem(title: "\(CodeStyle.number(size)) pt", action: #selector(chooseSize(_:)), keyEquivalent: "")
            item.representedObject = size
            item.target = self
            item.state = size == style.size ? .on : .off
            sizes.addItem(item)
        }
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let size = sender.representedObject as? Double else { return }
        do {
            styleWindow.saveNow()
            var style = try CodeStyle.load(from: Self.styleURL)
            style.size = size
            try style.save(to: Self.styleURL)
            styleWindow.reload()
            status = "Text size is \(CodeStyle.number(size)) pt from the next copy"
        } catch {
            status = "Problem in style.json: \(error.localizedDescription)"
        }
        showIcon()
    }

    @objc private func editColors() {
        installStyleIfMissing()
        do {
            try styleWindow.show()
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "The settings file has a problem"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "Open Settings File")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { openSettingsFile() }
        }
    }

    @objc private func openSettingsFile() {
        installStyleIfMissing()
        let editor = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([Self.styleURL], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    private func updateOldStyle() {
        guard let bundled = Self.bundledStyleURL, let defaults = try? CodeStyle.load(from: bundled),
              let current = try? CodeStyle.load(from: Self.styleURL) else { return }
        let updated = current.updated(from: defaults)
        guard updated != current else { return }
        do {
            try updated.save(to: Self.styleURL)
        } catch {
            status = "Problem updating style.json: \(error.localizedDescription)"
        }
    }

    private func installStyleIfMissing() {
        let files = FileManager.default
        guard !files.fileExists(atPath: Self.styleURL.path), let bundled = Self.bundledStyleURL else { return }
        do {
            try files.createDirectory(at: Self.styleURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: bundled, to: Self.styleURL)
        } catch {
            status = "Problem creating style.json: \(error.localizedDescription)"
        }
    }
}
