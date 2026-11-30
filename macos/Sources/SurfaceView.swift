import AppKit

/// Solid background behind a (transparent) widget page, in the surface colors the pages are designed
/// for. The system materials let too much of what is behind through to read the small text.
final class SurfaceView: NSView {
    private static let color = NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(srgbRed: dark ? 0x27 / 255 : 0xF3 / 255, green: dark ? 0x27 / 255 : 0xF3 / 255,
                       blue: dark ? 0x27 / 255 : 0xF3 / 255, alpha: 1)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    // Runs again when the appearance changes.
    override func updateLayer() {
        layer?.backgroundColor = Self.color.cgColor
    }
}
