import AppKit
import WayfinderCore

/// In-window progress for a long copy, duplicate, or move. The rest of the
/// window stays usable; Cancel stops the waiter even if the volume is stalled.
final class FileOperationProgressView: NSView {
    var onCancel: (() -> Void)?

    private let statusLabel = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.96).cgColor

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setAccessibilityIdentifier("fileOperation.status")

        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.controlSize = .small
        progress.setAccessibilityIdentifier("fileOperation.progress")

        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        cancelButton.setAccessibilityIdentifier("fileOperation.cancel")

        let stack = NSStackView(views: [statusLabel, progress, cancelButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            progress.widthAnchor.constraint(greaterThanOrEqualToConstant: 120)
        ])
        setAccessibilityIdentifier("fileOperation.banner")
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show(_ snapshot: FileOperationProgress) {
        isHidden = false
        statusLabel.stringValue = snapshot.statusText
        if snapshot.totalBytes > 0 || snapshot.totalItems > 0 {
            progress.isIndeterminate = false
            progress.doubleValue = snapshot.fractionCompleted
        } else {
            progress.isIndeterminate = true
            progress.startAnimation(nil)
        }
    }

    func hide() {
        progress.stopAnimation(nil)
        isHidden = true
        statusLabel.stringValue = ""
        progress.doubleValue = 0
    }

    @objc private func cancelClicked() {
        onCancel?()
    }
}
