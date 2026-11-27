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
        daemon.start()

        popoverController = PopoverController(port: daemon.port) { [weak self] kind in
            self?.pageMenuItems(for: kind) ?? []
        }
        popover.contentViewController = popoverController
        popover.behavior = .transient
        popover.animates = true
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
        menu.addItem(.separator())

        let login = ClosureMenuItem(title: "Open at Login") { [weak self] in self?.toggleOpenAtLogin() }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(ClosureMenuItem(title: "Show Service Log") { [weak self] in
            guard let self else { return }
            NSWorkspace.shared.open(self.daemon.logURL)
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

    private func openSettings() {
        showPopover()
        popoverController.currentPage.openSettings()
    }

    private func shownKey(_ kind: WidgetKind) -> String { "desktop.\(kind.rawValue).shown" }

    private func setOnDesktop(_ kind: WidgetKind, _ show: Bool) {
        UserDefaults.standard.set(show, forKey: shownKey(kind))
        if show {
            let window = desktopWindows[kind] ?? DesktopWidgetWindow(kind: kind, port: daemon.port) { [weak self] in
                self?.setOnDesktop(kind, false)
            }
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
