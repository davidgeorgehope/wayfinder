import AppKit

final class GrantAccessView: NSView {
    var onGrant: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "Grant Folder Access…", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let mark = CompassMarkView()
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.maximumNumberOfLines = 2
        titleLabel.setAccessibilityIdentifier("grant.title")
        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.maximumNumberOfLines = 4
        messageLabel.setAccessibilityIdentifier("grant.message")

        button.bezelStyle = .rounded
        button.controlSize = .large
        button.font = .systemFont(ofSize: 13, weight: .semibold)
        button.target = self
        button.action = #selector(grantClicked)
        button.setAccessibilityIdentifier("grant.access")
        button.setAccessibilityLabel("Grant Folder Access…")

        let stack = NSStackView(views: [mark, titleLabel, messageLabel, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(14, after: mark)
        messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
        setAccessibilityIdentifier("grant.view")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func configure(title: String, message: String, buttonTitle: String = "Grant Folder Access…") {
        titleLabel.stringValue = title
        messageLabel.stringValue = message
        button.title = buttonTitle
        button.setAccessibilityLabel(buttonTitle)
    }

    @objc private func grantClicked() {
        onGrant?()
    }
}
