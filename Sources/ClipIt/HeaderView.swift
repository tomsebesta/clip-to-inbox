import AppKit

/// First line of the menu: the claw icon and the app name. A view, not a plain disabled
/// item, so the icon isn't dimmed and the line doesn't highlight: it isn't clickable.
/// The icon is a template image tinted with the label color, so it follows light and dark mode.
enum HeaderView {
    static func make(name: String) -> NSView {
        let icon = NSImageView(image: Icon.idle)
        icon.contentTintColor = .labelColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: name)
        label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 26))
        view.addSubview(icon)
        view.addSubview(label)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -14),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        view.setAccessibilityLabel(name)
        return view
    }
}
