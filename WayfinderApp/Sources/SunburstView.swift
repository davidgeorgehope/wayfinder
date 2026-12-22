import AppKit
import Quartz
import WayfinderCore

/// Retina sunburst drawn with Core Graphics. Hover, clicks, and context menus
/// stay in AppKit so they track the pointer and participate in the responder chain.
final class SunburstView: NSView, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    var onOpenFolder: ((URL) -> Void)?
    var onGoUp: (() -> Void)?
    var onReveal: ((URL, Bool) -> Void)?
    var onQuickLook: ((URL) -> Void)?
    var onCopyPath: ((URL) -> Void)?
    var onTrash: ((URL) -> Void)?
    var onHover: ((SunburstNode?) -> Void)?

    private(set) var hoveredNode: SunburstNode?
    private(set) var rootNode: SunburstNode?
    private var chart: SunburstLayout?
    private var snapshotRoot: URL?
    var homeURL: URL?
    private var hoveredID: String?
    private var selectedID: String?
    private var quickLookURL: URL?
    private var segmentButtons: [SunburstSegmentControl] = []
    private let centerLabels = CenterSummaryView()
    private var displayLinkTimer: Timer?
    private var animation: SunburstAnimation?
    private var tracking: NSTrackingArea?

    var hasChart: Bool { chart != nil }
    var centerTitleForAccessibility: NSTextField { centerLabels.titleField }
    var segmentControls: [NSView] { segmentButtons }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addSubview(centerLabels)
        centerLabels.onUp = { [weak self] in self?.onGoUp?() }
        centerLabels.onMenu = { [weak self] in self?.menu(forCenter: ()) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        displayLinkTimer?.invalidate()
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func isShowing(_ url: URL) -> Bool {
        guard let snapshotRoot else { return false }
        return snapshotRoot.representsSameLocation(as: url)
    }

    func show(snapshot: DiskUsageSnapshot, transition: SunburstTransition) {
        let next = SunburstLayout(root: snapshot.root)
        let previous = chart
        snapshotRoot = snapshot.root.url
        rootNode = next.center.node
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduced || previous == nil || transition == .instant {
            commit(next)
            return
        }
        switch transition {
        case .instant:
            commit(next)
        case .progressive:
            if previous?.center.node.url.representsSameLocation(as: next.center.node.url) == true {
                commit(next)
            } else {
                startFade(from: previous, to: next, scaleFrom: 0.96)
            }
        case .jump:
            startFade(from: previous, to: next, scaleFrom: 0.96)
        case .ascend:
            startFade(from: previous, to: next, scaleFrom: 0.9)
        case .drill(let url):
            if let arc = previous?.arcs.first(where: { $0.node.url.representsSameLocation(as: url) && $0.node.isDirectory }) {
                startZoom(into: arc, from: previous!, to: next)
            } else {
                startFade(from: previous, to: next, scaleFrom: 1.04)
            }
        case .rescan:
            startMorph(from: previous!, to: next)
        }
    }

    func quickLookTarget() -> URL? {
        if let quickLookURL { return quickLookURL }
        if let hovered = hoveredNode, !hovered.isOther { return hovered.url }
        return rootNode?.url
    }

    func prepareQuickLook(_ url: URL) {
        quickLookURL = url
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        setHover(nil)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let arc = arc(at: point) else { return }
        activate(arc, clickCount: event.clickCount)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let arc = arc(at: point) else { return nil }
        selectedID = arc.node.id
        needsDisplay = true
        return contextMenu(for: arc.node)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSColor.controlBackgroundColor.setFill()
        dirtyRect.fill()
        guard let chart else { return }
        let radius = chartRadius
        guard radius > 8 else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let frame = animation?.frame(layout: chart) ?? SunburstFrame(layout: chart, opacity: 1, scale: 1)
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: frame.scale, y: frame.scale)
        context.translateBy(x: -center.x, y: -center.y)
        context.setAlpha(frame.opacity)
        for arc in frame.layout.arcs where arc.depth > 0 {
            let hovered = arc.node.id == hoveredID
            drawArc(arc, layout: frame.layout, center: center, radius: radius, hovered: hovered, in: context)
        }
        drawCenter(center: center, radius: radius * CGFloat(frame.layout.centerRadius), in: context)
        context.restoreGState()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        quickLookTarget() == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard let url = quickLookTarget() else { return nil }
        return PreviewFile(url: url)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        quickLookTarget() != nil
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    private var chartRadius: CGFloat {
        max(0, min(bounds.width, bounds.height) / 2 - 18)
    }

    private func commit(_ next: SunburstLayout) {
        animation = nil
        displayLinkTimer?.invalidate()
        chart = next
        rootNode = next.center.node
        centerLabels.apply(next.center.node, title: centerTitle(for: next.center.node))
        rebuildSegmentButtons()
        needsDisplay = true
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func startFade(from previous: SunburstLayout?, to next: SunburstLayout, scaleFrom: CGFloat) {
        guard let previous else {
            commit(next)
            return
        }
        animation = .fade(FadeAnimation(from: previous, to: next, scaleFrom: scaleFrom, progress: 0))
        startTimer()
    }

    private func startZoom(into arc: SunburstArc, from previous: SunburstLayout, to next: SunburstLayout) {
        animation = .zoom(ZoomAnimation(
            source: previous,
            destination: next,
            startAngle: arc.startAngle,
            span: max(arc.span, 0.0001),
            innerRadius: previous.centerRadius + previous.ringThickness * Double(max(0, arc.depth - 1)),
            progress: 0
        ))
        startTimer()
    }

    private func startMorph(from previous: SunburstLayout, to next: SunburstLayout) {
        animation = .morph(MorphAnimation(from: previous, to: next, progress: 0))
        startTimer()
    }

    private func startTimer() {
        displayLinkTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        displayLinkTimer = timer
        needsDisplay = true
    }

    private func tick() {
        guard var animation else { return }
        animation.advance(by: 1.0 / 60.0)
        if animation.isFinished, let layout = animation.destination {
            commit(layout)
            onHover?(hoveredNode)
            return
        }
        self.animation = animation
        needsDisplay = true
    }

    private func arc(at point: CGPoint) -> SunburstArc? {
        guard let chart, chartRadius > 0 else { return nil }
        let dx = point.x - bounds.midX
        let dy = point.y - bounds.midY
        let angle = SunburstLayout.normalizeAngle(atan2(Double(dx), Double(dy)))
        let radius = Double(hypot(dx, dy) / chartRadius)
        return chart.hitTest(angle: angle, radius: radius)
    }

    private func updateHover(at point: CGPoint) {
        setHover(arc(at: point)?.node)
    }

    private func setHover(_ node: SunburstNode?) {
        let identifier = node?.id
        if identifier == hoveredID { return }
        hoveredID = identifier
        hoveredNode = node
        needsDisplay = true
        onHover?(node)
        if node?.isDirectory == true && node?.isOther != true {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func activate(_ arc: SunburstArc, clickCount: Int) {
        selectedID = arc.node.id
        quickLookURL = arc.node.isOther ? nil : arc.node.url
        needsDisplay = true
        if arc.depth == 0 {
            onGoUp?()
            return
        }
        if arc.node.isOther { return }
        if arc.node.isDirectory && !arc.node.isSymbolicLink {
            onOpenFolder?(arc.node.url)
            return
        }
        if clickCount >= 2 {
            onQuickLook?(arc.node.url)
        }
    }

    private func menu(forCenter: Void) -> NSMenu? {
        guard let node = rootNode else { return nil }
        return contextMenu(for: node, center: true)
    }

    private func contextMenu(for node: SunburstNode, center: Bool = false) -> NSMenu {
        let menu = NSMenu()
        let reveal = menu.addItem(withTitle: "Reveal in File List", action: #selector(revealClicked(_:)), keyEquivalent: "")
        reveal.target = self
        reveal.representedObject = SunburstMenuPayload(url: node.url, selectItem: !node.isOther && !center, center: center)
        let look = menu.addItem(withTitle: "Quick Look", action: #selector(quickLookClicked(_:)), keyEquivalent: "")
        look.target = self
        look.representedObject = node.url
        look.isEnabled = !node.isOther
        let copy = menu.addItem(withTitle: "Copy Path", action: #selector(copyPathClicked(_:)), keyEquivalent: "")
        copy.target = self
        copy.representedObject = node.url
        menu.addItem(.separator())
        let trash = menu.addItem(withTitle: "Move to Trash", action: #selector(trashClicked(_:)), keyEquivalent: "")
        trash.target = self
        trash.representedObject = node.url
        trash.isEnabled = !node.isOther
        return menu
    }

    private func drawArc(
        _ arc: SunburstArc,
        layout: SunburstLayout,
        center: CGPoint,
        radius: CGFloat,
        hovered: Bool,
        in context: CGContext
    ) {
        let innerNorm = layout.centerRadius + layout.ringThickness * Double(arc.depth - 1)
        let outerNorm = innerNorm + layout.ringThickness
        var inner = CGFloat(innerNorm) * radius + 1.2
        var outer = CGFloat(outerNorm) * radius - 1.2
        if hovered {
            inner -= 1
            outer += 1.5
        }
        guard outer > inner else { return }
        let color = SunburstPalette.color(for: arc.node, hovered: hovered, dark: isDark)
        let path = CGMutablePath()
        let span = arc.endAngle - arc.startAngle
        if span >= (2 * Double.pi) - 0.001 {
            path.addEllipse(in: ellipse(center: center, radius: outer))
            path.addEllipse(in: ellipse(center: center, radius: inner))
            context.addPath(path)
            context.setFillColor(color.cgColor)
            context.fillPath(using: .evenOdd)
            if hovered || arc.node.id == selectedID {
                context.addEllipse(in: ellipse(center: center, radius: outer))
                context.setStrokeColor(strokeColor.cgColor)
                context.setLineWidth(hovered ? 2 : 1)
                context.strokePath()
            }
            drawWedgeLabel(arc.node.name, startAngle: 0, endAngle: 2 * Double.pi, inner: inner, outer: outer, center: center, fill: color)
            return
        }
        let gap = min(0.012, span * 0.08)
        let start = arc.startAngle + gap
        let end = arc.endAngle - gap
        guard end > start else { return }
        path.addArc(center: center, radius: inner, startAngle: cgAngle(start), endAngle: cgAngle(end), clockwise: true)
        path.addArc(center: center, radius: outer, startAngle: cgAngle(end), endAngle: cgAngle(start), clockwise: false)
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(color.cgColor)
        context.fillPath()
        if hovered || arc.node.id == selectedID {
            context.addPath(path)
            context.setStrokeColor(strokeColor.cgColor)
            context.setLineWidth(hovered ? 2 : 1)
            context.strokePath()
        }
        drawWedgeLabel(arc.node.name, startAngle: start, endAngle: end, inner: inner, outer: outer, center: center, fill: color)
    }

    private func drawCenter(center: CGPoint, radius: CGFloat, in context: CGContext) {
        let rect = ellipse(center: center, radius: radius)
        let fill = isDark ? NSColor(calibratedWhite: 0.16, alpha: 1) : NSColor(calibratedWhite: 0.97, alpha: 1)
        context.setFillColor(fill.cgColor)
        context.fillEllipse(in: rect)
        context.setStrokeColor(SunburstPalette.folderBase(dark: isDark).cgColor)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: rect)
    }

    private func ellipse(center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private func cgAngle(_ radians: Double) -> CGFloat {
        CGFloat(Double.pi / 2 - radians)
    }

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private var strokeColor: NSColor {
        isDark ? NSColor.white.withAlphaComponent(0.92) : NSColor.black.withAlphaComponent(0.55)
    }

    private func centerTitle(for node: SunburstNode) -> String {
        if let homeURL, node.url.representsSameLocation(as: homeURL) {
            return "Home"
        }
        return node.name
    }

    /// Places a high-contrast name in wedges wide and deep enough to read.
    /// Thin rings and narrow slices stay unlabeled so the chart stays clear.
    private func drawWedgeLabel(
        _ name: String,
        startAngle: Double,
        endAngle: Double,
        inner: CGFloat,
        outer: CGFloat,
        center: CGPoint,
        fill: NSColor
    ) {
        let span = endAngle - startAngle
        let thickness = outer - inner
        let midRadius = (inner + outer) / 2
        let arcWidth = CGFloat(span) * midRadius
        guard thickness >= 18, arcWidth >= 44, !name.isEmpty else { return }

        let fontSize: CGFloat = thickness >= 28 && arcWidth >= 72 ? 11 : 10
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let maxWidth = min(arcWidth - 10, max(36, arcWidth * 0.82))
        guard let label = fittedLabel(name, font: font, maxWidth: maxWidth) else { return }

        let colors = wedgeLabelColors(on: fill)
        let shadow = NSShadow()
        shadow.shadowColor = colors.shadow
        shadow.shadowBlurRadius = 1.5
        shadow.shadowOffset = .zero
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: colors.text,
            .shadow: shadow
        ]
        let size = (label as NSString).size(withAttributes: attributes)
        guard size.width <= maxWidth + 0.5, size.height <= thickness - 4 else { return }

        let midAngle = (startAngle + endAngle) / 2
        let point = CGPoint(
            x: center.x + CGFloat(sin(midAngle)) * midRadius,
            y: center.y + CGFloat(cos(midAngle)) * midRadius
        )
        let rect = NSRect(
            x: point.x - size.width / 2,
            y: point.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        (label as NSString).draw(in: rect, withAttributes: attributes)
    }

    private func fittedLabel(_ text: String, font: NSFont, maxWidth: CGFloat) -> String? {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        if (text as NSString).size(withAttributes: attributes).width <= maxWidth {
            return text
        }
        var stem = text
        while stem.count > 1 {
            stem.removeLast()
            let candidate = stem.trimmingCharacters(in: .whitespaces) + "…"
            if (candidate as NSString).size(withAttributes: attributes).width <= maxWidth {
                return candidate
            }
        }
        return nil
    }

    private func wedgeLabelColors(on fill: NSColor) -> (text: NSColor, shadow: NSColor) {
        let converted = fill.usingColorSpace(.sRGB)
        let luminance: CGFloat
        if let converted {
            luminance = 0.2126 * converted.redComponent + 0.7152 * converted.greenComponent + 0.0722 * converted.blueComponent
        } else {
            luminance = 0
        }
        if luminance > 0.62 {
            return (NSColor.black.withAlphaComponent(0.88), NSColor.white.withAlphaComponent(0.55))
        }
        return (NSColor.white, NSColor.black.withAlphaComponent(0.45))
    }

    override func layout() {
        super.layout()
        let radius = chartRadius * CGFloat(chart?.centerRadius ?? 0.22)
        let side = max(44, radius * 2 - 12)
        centerLabels.frame = NSRect(
            x: bounds.midX - side / 2,
            y: bounds.midY - side / 2,
            width: side,
            height: side
        )
        positionSegmentButtons()
    }

    private func rebuildSegmentButtons() {
        for button in segmentButtons { button.removeFromSuperview() }
        segmentButtons.removeAll()
        guard let chart else { return }
        let level = chart.arcs.filter { $0.depth == 1 && $0.span > 0.18 }.prefix(24)
        for arc in level {
            let button = SunburstSegmentControl()
            button.setAccessibilityIdentifier("sunburst.segment.\(arc.node.name)")
            button.setAccessibilityLabel(arc.node.name)
            button.toolTip = arc.node.name
            button.onPress = { [weak self] in self?.activate(arc, clickCount: 1) }
            button.onMenu = { [weak self] in self?.contextMenu(for: arc.node) }
            addSubview(button)
            segmentButtons.append(button)
        }
        needsLayout = true
    }

    private func positionSegmentButtons() {
        guard let chart, chartRadius > 0 else { return }
        let level = chart.arcs.filter { $0.depth == 1 && $0.span > 0.18 }
        for (button, arc) in zip(segmentButtons, level) {
            let angle = (arc.startAngle + arc.endAngle) / 2
            let normalized = chart.centerRadius + chart.ringThickness * 0.5
            let point = CGPoint(
                x: bounds.midX + CGFloat(sin(angle) * normalized) * chartRadius,
                y: bounds.midY + CGFloat(cos(angle) * normalized) * chartRadius
            )
            let side: CGFloat = 36
            button.frame = NSRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        }
    }

    @objc private func revealClicked(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? SunburstMenuPayload else { return }
        if payload.center, let root = rootNode?.url {
            onReveal?(root, true)
            return
        }
        onReveal?(payload.url, payload.selectItem)
    }

    @objc private func quickLookClicked(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        prepareQuickLook(url)
        onQuickLook?(url)
    }

    @objc private func copyPathClicked(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        onCopyPath?(url)
    }

    @objc private func trashClicked(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        onTrash?(url)
    }
}

private struct SunburstMenuPayload {
    var url: URL
    var selectItem: Bool
    var center: Bool
}

private enum SunburstAnimation {
    case fade(FadeAnimation)
    case zoom(ZoomAnimation)
    case morph(MorphAnimation)

    var isFinished: Bool {
        switch self {
        case .fade(let value): return value.progress >= 1
        case .zoom(let value): return value.progress >= 1
        case .morph(let value): return value.progress >= 1
        }
    }

    var destination: SunburstLayout? {
        switch self {
        case .fade(let value): return value.to
        case .zoom(let value): return value.destination
        case .morph(let value): return value.to
        }
    }

    mutating func advance(by delta: Double) {
        switch self {
        case .fade(var value):
            value.progress = min(1, value.progress + delta / 0.22)
            self = .fade(value)
        case .zoom(var value):
            value.progress = min(1, value.progress + delta / 0.34)
            self = .zoom(value)
        case .morph(var value):
            value.progress = min(1, value.progress + delta / 0.45)
            self = .morph(value)
        }
    }

    func frame(layout: SunburstLayout) -> SunburstFrame {
        switch self {
        case .fade(let value):
            let eased = ease(value.progress)
            let scale = value.scaleFrom + (1 - value.scaleFrom) * CGFloat(eased)
            return SunburstFrame(layout: value.progress < 0.55 ? value.from : value.to, opacity: value.progress < 0.45 ? 1 - eased : eased, scale: scale)
        case .zoom(let value):
            return SunburstFrame(layout: value.progress < 0.92 ? value.source : value.destination, opacity: 1, scale: 1, zoom: value)
        case .morph(let value):
            return SunburstFrame(layout: value.interpolated(), opacity: 1, scale: 1)
        }
    }
}

private struct FadeAnimation {
    var from: SunburstLayout
    var to: SunburstLayout
    var scaleFrom: CGFloat
    var progress: Double
}

private struct ZoomAnimation {
    var source: SunburstLayout
    var destination: SunburstLayout
    var startAngle: Double
    var span: Double
    var innerRadius: Double
    var progress: Double
}

private struct MorphAnimation {
    var from: SunburstLayout
    var to: SunburstLayout
    var progress: Double

    func interpolated() -> SunburstLayout {
        let eased = ease(progress)
        let fromArcs = Dictionary(uniqueKeysWithValues: from.arcs.map { ($0.node.id, $0) })
        let arriving = to.arcs.map { arc in
            if let previous = fromArcs[arc.node.id] {
                return SunburstArc(
                    startAngle: previous.startAngle + (arc.startAngle - previous.startAngle) * eased,
                    endAngle: previous.endAngle + (arc.endAngle - previous.endAngle) * eased,
                    depth: arc.depth,
                    node: arc.node
                )
            }
            let grown = arc.startAngle + (arc.endAngle - arc.startAngle) * eased
            return SunburstArc(startAngle: arc.startAngle, endAngle: grown, depth: arc.depth, node: arc.node)
        }
        let destinationIDs = Set(to.arcs.map(\.node.id))
        let leaving = from.arcs.filter { !destinationIDs.contains($0.node.id) }.map { arc in
            let end = arc.startAngle + (arc.endAngle - arc.startAngle) * (1 - eased)
            return SunburstArc(startAngle: arc.startAngle, endAngle: end, depth: arc.depth, node: arc.node)
        }
        return SunburstLayout(
            center: to.center,
            arcs: arriving + leaving,
            maxDepth: to.maxDepth,
            resolvedDepth: to.resolvedDepth,
            centerRadius: to.centerRadius,
            ringThickness: to.ringThickness,
            outerRadius: to.outerRadius,
            minimumAngle: to.minimumAngle
        )
    }
}

private struct SunburstFrame {
    var layout: SunburstLayout
    var opacity: CGFloat
    var scale: CGFloat
    var zoom: ZoomAnimation?

    init(layout: SunburstLayout, opacity: CGFloat, scale: CGFloat, zoom: ZoomAnimation? = nil) {
        self.layout = layout
        self.opacity = opacity
        self.scale = scale
        self.zoom = zoom
        if let zoom {
            self.layout = zoom.transformed()
        }
    }
}

private extension ZoomAnimation {
    func transformed() -> SunburstLayout {
        let eased = ease(progress)
        func remap(_ angle: Double) -> Double {
            let focused = (angle - startAngle) / span * (2 * Double.pi)
            return angle + (focused - angle) * eased
        }
        let arcs = source.arcs.map { arc in
            SunburstArc(startAngle: remap(arc.startAngle), endAngle: remap(arc.endAngle), depth: arc.depth, node: arc.node)
        }
        return SunburstLayout(
            center: source.center,
            arcs: arcs,
            maxDepth: source.maxDepth,
            resolvedDepth: source.resolvedDepth,
            centerRadius: source.centerRadius,
            ringThickness: source.ringThickness,
            outerRadius: source.outerRadius,
            minimumAngle: source.minimumAngle
        )
    }
}

private func ease(_ t: Double) -> Double {
    let clamped = min(1, max(0, t))
    return clamped < 0.5 ? 2 * clamped * clamped : 1 - pow(-2 * clamped + 2, 2) / 2
}

private enum SunburstPalette {
    static func folderBase(dark: Bool) -> NSColor {
        NSColor(calibratedHue: 200 / 360, saturation: dark ? 0.45 : 0.55, brightness: dark ? 0.75 : 0.72, alpha: 1)
    }

    static func color(for node: SunburstNode, hovered: Bool, dark: Bool) -> NSColor {
        if node.isOther {
            return dark ? NSColor(calibratedWhite: 0.42, alpha: 1) : NSColor(calibratedWhite: 0.72, alpha: 1)
        }
        var hasher = Hasher()
        hasher.combine(node.id)
        let jitter = CGFloat(abs(hasher.finalize()) % 16)
        let hue = (node.isDirectory ? (198 + jitter) : (24 + jitter * 0.45)) / 360
        let saturation: CGFloat = dark ? 0.5 : 0.62
        var brightness: CGFloat = dark ? 0.62 : 0.84
        if node.isDirectory { brightness += dark ? 0.06 : 0 }
        if hovered { brightness = min(1, brightness + 0.16) }
        return NSColor(calibratedHue: hue, saturation: saturation, brightness: brightness, alpha: 1)
    }
}

private final class CenterSummaryView: NSView {
    let titleField = NSTextField(labelWithString: "")
    let detailField = NSTextField(labelWithString: "")
    var onUp: (() -> Void)?
    var onMenu: (() -> NSMenu?)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleField.alignment = .center
        titleField.font = .systemFont(ofSize: 13, weight: .semibold)
        titleField.lineBreakMode = .byWordWrapping
        titleField.maximumNumberOfLines = 2
        titleField.cell?.wraps = true
        titleField.cell?.isScrollable = false
        titleField.cell?.truncatesLastVisibleLine = true
        titleField.setAccessibilityIdentifier("sunburst.center")
        detailField.alignment = .center
        detailField.font = .systemFont(ofSize: 11)
        detailField.textColor = .secondaryLabelColor
        detailField.lineBreakMode = .byTruncatingTail
        detailField.maximumNumberOfLines = 2
        detailField.setAccessibilityIdentifier("sunburst.summary")
        for label in [titleField, detailField] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -8),
            detailField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            detailField.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            detailField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 2)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private var pendingTitle = ""

    func apply(_ node: SunburstNode, title: String) {
        pendingTitle = title
        titleField.stringValue = title
        titleField.setAccessibilityValue(title)
        titleField.setAccessibilityLabel(title)
        detailField.stringValue = "\(DiskUsageFormatting.size(node.allocatedSize))\n\(DiskUsageFormatting.items(node.itemCount))"
        fitTitle()
    }

    override func layout() {
        super.layout()
        fitTitle()
    }

    private func fitTitle() {
        let title = pendingTitle.isEmpty ? titleField.stringValue : pendingTitle
        guard !title.isEmpty else { return }
        let width = max(24, bounds.width - 12)
        titleField.preferredMaxLayoutWidth = width
        var size: CGFloat = 13
        while size >= 9 {
            let font = NSFont.systemFont(ofSize: size, weight: .semibold)
            titleField.font = font
            let rect = (title as NSString).boundingRect(
                with: NSSize(width: width, height: 36),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            )
            if rect.height <= 32, rect.width <= width + 1 {
                break
            }
            size -= 0.5
        }
        titleField.stringValue = title
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        onUp?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?()
    }
}

private final class SunburstSegmentControl: NSView {
    var onPress: (() -> Void)?
    var onMenu: (() -> NSMenu?)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.button)
        setAccessibilityElement(true)
    }

    override func isAccessibilityElement() -> Bool { true }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onPress?() }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }
    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

private final class PreviewFile: NSObject, QLPreviewItem {
    let url: URL
    init(url: URL) { self.url = url }
    var previewItemURL: URL? { url }
    var previewItemTitle: String? { url.lastPathComponent }
}

