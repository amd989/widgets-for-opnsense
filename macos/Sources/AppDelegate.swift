import AppKit
import ServiceManagement

/// Widgets for OPNsense on macOS: a menu bar item whose popover shows the widgets, and optional
/// desktop widgets. Both show the pages served by the bundled opnsense-widgetsd.
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let daemon = DaemonController()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var popoverController: PopoverController!
    private var desktopWindows: [WidgetKind: DesktopWidgetWindow] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()
        daemon.start()

        popoverController = PopoverController(port: daemon.port) { [weak self] kind in
            self?.pageMenuItems(for: kind) ?? []
        }
        popover.contentViewController = popoverController
        popover.behavior = .transient
        popover.animates = true
        // Lets the solid background reach under the arrow too.
        if #available(macOS 14.0, *) { popover.hasFullSizeContent = true }
        popover.delegate = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "network", accessibilityDescription: "Widgets for OPNsense")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Widgets for OPNsense"
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        for kind in WidgetKind.allCases where UserDefaults.standard.bool(forKey: shownKey(kind)) {
            setOnDesktop(kind, true)
        }

        // Nothing else shows that the app started, so the first time open the popover.
        if !UserDefaults.standard.bool(forKey: "launchedBefore") {
            UserDefaults.standard.set(true, forKey: "launchedBefore")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showPopover() }
        }
    }

    /// Opening the app again (Finder, Spotlight) shows the popover.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return false
    }

    /// Never on screen (the app has no Dock icon), but without an Edit menu the editing shortcuts,
    /// such as pasting an API key, don't reach the pages.
    private static func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let app = NSMenu()
        app.addItem(withTitle: "Quit Widgets for OPNsense", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let main = NSMenu()
        for submenu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }

    func applicationWillTerminate(_ notification: Notification) {
        daemon.stop()
    }

    // MARK: Status item

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverWillShow(_ notification: Notification) {
        popoverController.popoverWillShow()
    }

    func popoverDidClose(_ notification: Notification) {
        popoverController.popoverDidClose()
    }

    private func showMenu() {
        let menu = NSMenu()

        for kind in WidgetKind.allCases {
            let item = ClosureMenuItem(title: kind.title) { [weak self] in
                self?.popoverController.show(kind)
                self?.showPopover()
            }
            item.image = kind.image
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let desktop = NSMenuItem(title: "Show on Desktop", action: nil, keyEquivalent: "")
        let desktopMenu = NSMenu()
        for kind in WidgetKind.allCases {
            let shown = desktopWindows[kind]?.isVisible == true
            let item = ClosureMenuItem(title: kind.title) { [weak self] in self?.setOnDesktop(kind, !shown) }
            item.state = shown ? .on : .off
            desktopMenu.addItem(item)
        }
        desktop.submenu = desktopMenu
        menu.addItem(desktop)

        menu.addItem(ClosureMenuItem(title: "OPNsense Connection…") { [weak self] in self?.openSettings() })
        let demo = ClosureMenuItem(title: "Show Demo Data") { [weak self] in self?.setDemo(!WidgetWebView.demo) }
        demo.state = WidgetWebView.demo ? .on : .off
        menu.addItem(demo)
        menu.addItem(.separator())

        let login = ClosureMenuItem(title: "Open at Login") { [weak self] in self?.toggleOpenAtLogin() }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(ClosureMenuItem(title: "Show Service Log") { [weak self] in
            guard let self else { return }
            NSWorkspace.shared.open(self.daemon.logURL)
        })
        menu.addItem(ClosureMenuItem(title: "About Widgets for OPNsense") {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Quit Widgets for OPNsense", keyEquivalent: "q") {
            NSApp.terminate(nil)
        })

        // Show the menu for this click only, then go back to the popover on left click.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: Actions

    private func pageMenuItems(for kind: WidgetKind) -> [NSMenuItem] {
        let shown = desktopWindows[kind]?.isVisible == true
        return [
            ClosureMenuItem(title: "Refresh") { [weak self] in self?.popoverController.currentPage.reload() },
            ClosureMenuItem(title: "OPNsense Connection…") { [weak self] in self?.openSettings() },
            .separator(),
            ClosureMenuItem(title: shown ? "Remove from Desktop" : "Show on Desktop") { [weak self] in
                self?.setOnDesktop(kind, !shown)
            }
        ]
    }

    private func setDemo(_ on: Bool) {
        WidgetWebView.demo = on
        desktopWindows.values.forEach { $0.reloadIfShown() }
        if popover.isShown { popoverController.currentPage.reload() } else if on { showPopover() }
    }

    private func openSettings() {
        if WidgetWebView.demo { setDemo(false) }
        showPopover()
        popoverController.currentPage.openSettings()
    }

    private func shownKey(_ kind: WidgetKind) -> String { "desktop.\(kind.rawValue).shown" }

    private func setOnDesktop(_ kind: WidgetKind, _ show: Bool) {
        UserDefaults.standard.set(show, forKey: shownKey(kind))
        if show {
            let window = desktopWindows[kind] ?? DesktopWidgetWindow(
                kind: kind, port: daemon.port,
                onOpenSettings: { [weak self] in self?.openSettings() },
                onClose: { [weak self] in self?.setOnDesktop(kind, false) })
            desktopWindows[kind] = window
            window.showWidget()
        } else {
            desktopWindows[kind]?.hideWidget()
        }
    }

    private func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not change Open at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nYou can add the app in System Settings > General > Login Items instead."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
