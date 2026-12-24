import AppKit

enum LocationStatusKind {
    case unresponsive
    case disconnected
    case cancelled
}

/// In-window recovery for a stalled share, a pulled disk, or a cancelled load.
/// Distinct from Finder's beachball: the rest of the window stays usable.
final class LocationStatusView: NSView {
    var onRetry: (() -> Void)?
    var onLeave: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let retryButton = NSButton(title: "Retry", target: nil, action: nil)
    private let leaveButton = NSButton(title: "Leave This Location", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let mark = CompassMarkView()
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.maximumNumberOfLines = 2
        titleLabel.setAccessibilityIdentifier("location.status.title")
        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.maximumNumberOfLines = 4
        messageLabel.setAccessibilityIdentifier("location.status.message")

        retryButton.bezelStyle = .rounded
        retryButton.controlSize = .large
        retryButton.target = self
        retryButton.action = #selector(retryClicked)
        retryButton.setAccessibilityIdentifier("location.retry")

        leaveButton.bezelStyle = .rounded
        leaveButton.target = self
        leaveButton.action = #selector(leaveClicked)
        leaveButton.setAccessibilityIdentifier("location.leave")

        let buttons = NSStackView(views: [retryButton, leaveButton])
        buttons.orientation = .horizontal
        buttons.spacing = 10

        let stack = NSStackView(views: [mark, titleLabel, messageLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(14, after: mark)
        messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 440).isActive = true
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
        setAccessibilityIdentifier("location.status")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func configure(kind: LocationStatusKind, locationName: String) {
        switch kind {
        case .unresponsive:
            titleLabel.stringValue = "This location is not responding"
            messageLabel.stringValue = "“\(locationName)” stopped answering. Other windows and tabs stay usable. Retry, or leave this location and come back later."
            leaveButton.title = "Leave This Location"
        case .disconnected:
            titleLabel.stringValue = "This disk was disconnected"
            messageLabel.stringValue = "Wayfinder will reopen “\(locationName)” if that folder is still there when the disk or share returns."
            leaveButton.title = "Leave This Location"
        case .cancelled:
            titleLabel.stringValue = "Loading cancelled"
            messageLabel.stringValue = "Stopped reading “\(locationName)”. Retry to load it again, or leave this location."
            leaveButton.title = "Leave This Location"
        }
        retryButton.setAccessibilityLabel("Retry")
        leaveButton.setAccessibilityLabel(leaveButton.title)
    }

    @objc private func retryClicked() { onRetry?() }
    @objc private func leaveClicked() { onLeave?() }
}
