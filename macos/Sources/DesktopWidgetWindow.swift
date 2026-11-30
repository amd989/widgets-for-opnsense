import AppKit

/// A widget on the desktop: a borderless window just above the desktop icons and below every app
/// window, on all Spaces. Drag it by its top edge; right-click for size and close. The page stays
/// connected (and polling) while the window is shown, like a Plasma desktop widget.
final class DesktopWidgetWindow: NSWindow {
    let kind: WidgetKind
    private let page: WidgetWebView
    private var onClose: () -> Void = {}
    private var onOpenSettings: () -> Void = {}

    private var sizeKey: String { "desktop.\(kind.rawValue).size" }

    private(set) var widgetSize: WidgetSize {
        get { WidgetSize(rawValue: UserDefaults.standard.string(forKey: sizeKey) ?? "") ?? .medium }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: sizeKey) }
    }

    init(kind: WidgetKind, port: Int, onOpenSettings: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.kind = kind
        page = WidgetWebView(kind: kind, instanceId: "mac-desktop-\(kind.rawValue)", port: port)
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        self.onClose = onClose
        self.onOpenSettings = onOpenSettings

        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        background.layer?.masksToBounds = true
        contentView = background

        let handle = DragHandle()
        handle.menuItems = { [weak self] in self?.menuItems() ?? [] }
        page.menuItems = { [weak self] in self?.menuItems() ?? [] }
        for view in [page, handle] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            page.topAnchor.constraint(equalTo: background.topAnchor),
            page.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            // The page leaves 12 px empty at the top (host=mac); that strip moves the window.
            handle.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            handle.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            handle.topAnchor.constraint(equalTo: background.topAnchor),
            handle.heightAnchor.constraint(equalToConstant: 12)
        ])

        setContentSize(NSSize(width: WidgetSize.width, height: widgetSize.height))
        if !setFrameUsingName(frameName) { placeNew() }
        setFrameAutosaveName(frameName)
        // A saved frame may be from another size; keep the top edge where it was.
        resize(to: widgetSize)
    }

    private var frameName: String { "desktop.\(kind.rawValue)" }

    override var canBecomeKey: Bool { true }

    /// The app has no Dock icon, so bring it forward on click; otherwise the settings fields get no keys.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        super.sendEvent(event)
    }

    func showWidget() {
        orderFront(nil)
        page.load()
    }

    func hideWidget() {
        page.unload()
        orderOut(nil)
    }

    /// Loads the page again if it is on screen (demo data turned on or off).
    func reloadIfShown() {
        if page.isActive { page.reload() }
    }

    private func resize(to size: WidgetSize) {
        widgetSize = size
        var frame = self.frame
        let top = frame.maxY
        frame.size = NSSize(width: WidgetSize.width, height: size.height)
        frame.origin.y = top - size.height
        setFrame(frame, display: true)
    }

    /// Top right of the main screen, below the menu bar, cascading so new widgets don't overlap.
    private func placeNew() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let index = CGFloat(WidgetKind.allCases.firstIndex(of: kind) ?? 0)
        let x = screen.maxX - WidgetSize.width - 24 - index * (WidgetSize.width + 16)
        setFrameTopLeftPoint(NSPoint(x: max(screen.minX + 24, x), y: screen.maxY - 24))
    }

    private func menuItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for size in WidgetSize.allCases {
            let item = ClosureMenuItem(title: size.title) { [weak self] in self?.resize(to: size) }
            item.state = size == widgetSize ? .on : .off
            items.append(item)
        }
        items.append(.separator())
        items.append(ClosureMenuItem(title: "Refresh") { [weak self] in self?.page.reload() })
        items.append(ClosureMenuItem(title: "OPNsense Connection…") { [weak self] in self?.onOpenSettings() })
        items.append(.separator())
        items.append(ClosureMenuItem(title: "Remove from Desktop") { [weak self] in self?.onClose() })
        return items
    }
}

/// Transparent strip that drags the window and opens the widget menu.
private final class DragHandle: NSView {
    var menuItems: () -> [NSMenuItem] = { [] }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menuItems().forEach(menu.addItem)
        return menu
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
