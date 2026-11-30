import AppKit

/// The three widgets, by the DefinitionId the daemon knows them as.
enum WidgetKind: String, CaseIterable {
    case dhcp, traffic, firewall

    var definitionId: String {
        switch self {
        case .dhcp: "DhcpLeases_Widget"
        case .traffic: "Traffic_Widget"
        case .firewall: "Firewall_Widget"
        }
    }

    /// The page's path on the daemon, for demo data (normally /widget redirects to it).
    var pagePath: String {
        switch self {
        case .dhcp: "/DhcpLeases/Web/index.html"
        case .traffic: "/Traffic/Web/index.html"
        case .firewall: "/Firewall/Web/index.html"
        }
    }

    var title: String {
        switch self {
        case .dhcp: "DHCP Leases"
        case .traffic: "Traffic"
        case .firewall: "Firewall"
        }
    }

    var symbol: String {
        switch self {
        case .dhcp: "desktopcomputer"
        case .traffic: "chart.xyaxis.line"
        case .firewall: "shield.lefthalf.filled"
        }
    }

    var image: NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    }
}

/// Desktop widget sizes, the same canvases as the Windows Widget Board.
enum WidgetSize: String, CaseIterable {
    case small, medium, large

    static let width: CGFloat = 302

    var height: CGFloat {
        switch self {
        case .small: 148
        case .medium: 306
        case .large: 464
        }
    }

    var title: String { rawValue.capitalized }
}
