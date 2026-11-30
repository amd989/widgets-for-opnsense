import AppKit

/// The menu bar popover: a tab per widget, each a page from the daemon. Only the visible tab is
/// loaded, and only while the popover is open, like the Widget Board polling only while it is open.
final class PopoverController: NSViewController {
    static let pageSize = NSSize(width: 320, height: 470)

    private let pages: [WidgetKind: WidgetWebView]
    private let tabs = NSSegmentedControl()
    private let container = NSView()
    private(set) var current: WidgetKind
    private var isShown = false

    init(port: Int, menuItems: @escaping (WidgetKind) -> [NSMenuItem]) {
        var pages: [WidgetKind: WidgetWebView] = [:]
        for kind in WidgetKind.allCases {
            let page = WidgetWebView(kind: kind, instanceId: "mac-menu-\(kind.rawValue)", port: port)
            page.menuItems = { menuItems(kind) }
            pages[kind] = page
        }
        self.pages = pages
        current = WidgetKind(rawValue: UserDefaults.standard.string(forKey: "popover.tab") ?? "") ?? .dhcp
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = SurfaceView(frame: NSRect(origin: .zero, size: NSSize(
            width: Self.pageSize.width, height: Self.pageSize.height + 40)))

        tabs.segmentCount = WidgetKind.allCases.count
        tabs.trackingMode = .selectOne
        tabs.segmentStyle = .automatic
        for (index, kind) in WidgetKind.allCases.enumerated() {
            tabs.setLabel(kind.title, forSegment: index)
            tabs.setImage(kind.image, forSegment: index)
            tabs.setImageScaling(.scaleProportionallyDown, forSegment: index)
        }
        tabs.target = self
        tabs.action = #selector(tabChanged)
        tabs.selectedSegment = WidgetKind.allCases.firstIndex(of: current) ?? 0

        for view in [tabs, container] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 10),
            tabs.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            container.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 2),
            container.leadingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor),
            container.widthAnchor.constraint(equalToConstant: Self.pageSize.width),
            container.heightAnchor.constraint(equalToConstant: Self.pageSize.height)
        ])

        view = root
        attach(current)
    }

    var currentPage: WidgetWebView { pages[current]! }

    func show(_ kind: WidgetKind) {
        guard kind != current else { return }
        _ = view
        currentPage.unload()
        currentPage.removeFromSuperview()
        current = kind
        UserDefaults.standard.set(kind.rawValue, forKey: "popover.tab")
        tabs.selectedSegment = WidgetKind.allCases.firstIndex(of: kind) ?? 0
        attach(kind)
        if isShown { currentPage.load() }
    }

    func popoverWillShow() {
        isShown = true
        currentPage.load()
    }

    func popoverDidClose() {
        isShown = false
        currentPage.unload()
    }

    @objc private func tabChanged() {
        let kinds = WidgetKind.allCases
        if kinds.indices.contains(tabs.selectedSegment) { show(kinds[tabs.selectedSegment]) }
    }

    private func attach(_ kind: WidgetKind) {
        let page = pages[kind]!
        page.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(page)
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            page.topAnchor.constraint(equalTo: container.topAnchor),
            page.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
