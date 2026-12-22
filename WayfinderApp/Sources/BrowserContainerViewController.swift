import AppKit

enum BrowserViewMode: Equatable {
    case list
    case disk
}

/// Hosts the file list and the disk-space sunburst in the same split-view pane.
final class BrowserContainerViewController: NSViewController {
    let fileList: FileListViewController
    let sunburst: SunburstViewController

    init(fileList: FileListViewController, sunburst: SunburstViewController) {
        self.fileList = fileList
        self.sunburst = sunburst
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func loadView() {
        let root = NSView()
        view = root
        addChild(fileList)
        addChild(sunburst)
        for child in [fileList, sunburst] {
            child.view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(child.view)
            NSLayoutConstraint.activate([
                child.view.topAnchor.constraint(equalTo: root.topAnchor),
                child.view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                child.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                child.view.trailingAnchor.constraint(equalTo: root.trailingAnchor)
            ])
        }
        sunburst.view.isHidden = true
    }

    func show(_ mode: BrowserViewMode) {
        let disk = mode == .disk
        sunburst.view.isHidden = !disk
        fileList.view.isHidden = disk
    }
}
