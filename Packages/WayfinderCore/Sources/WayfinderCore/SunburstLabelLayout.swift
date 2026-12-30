import Foundation

/// Measured size of a candidate sunburst label, in the same units as the chart.
public struct SunburstLabelMetrics: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// An axis-aligned label box placed inside one wedge.
public struct SunburstPlacedLabel: Equatable, Sendable {
    public var arcID: String
    public var text: String
    public var fontSize: Double
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(
        arcID: String,
        text: String,
        fontSize: Double,
        x: Double,
        y: Double,
        width: Double,
        height: Double
    ) {
        self.arcID = arcID
        self.text = text
        self.fontSize = fontSize
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public var corners: [(x: Double, y: Double)] {
        [(minX, minY), (maxX, minY), (minX, maxY), (maxX, maxY)]
    }
}

/// Places wedge labels only when the measured box fits inside the drawn wedge.
public enum SunburstLabelLayout {
    public static let minimumTruncatedCharacters = 6
    public static let ringInset = 1.2
    public static let boxPadding = 1.5

    public static func drawnBounds(
        for arc: SunburstArc,
        layout: SunburstLayout,
        chartRadius: Double
    ) -> (start: Double, end: Double, inner: Double, outer: Double)? {
        guard arc.depth > 0, chartRadius > 0, layout.ringThickness > 0 else { return nil }
        let innerNorm = layout.centerRadius + layout.ringThickness * Double(arc.depth - 1)
        let outerNorm = innerNorm + layout.ringThickness
        let inner = innerNorm * chartRadius + ringInset
        let outer = outerNorm * chartRadius - ringInset
        guard outer > inner else { return nil }
        let span = arc.endAngle - arc.startAngle
        if span >= (2 * Double.pi) - 0.001 {
            return (0, 2 * Double.pi, inner, outer)
        }
        let gap = min(0.012, span * 0.08)
        let start = arc.startAngle + gap
        let end = arc.endAngle - gap
        guard end > start else { return nil }
        return (start, end, inner, outer)
    }

    public static func placeAll(
        layout: SunburstLayout,
        chartRadius: Double,
        centerX: Double,
        centerY: Double,
        measure: (String, Double) -> SunburstLabelMetrics
    ) -> [SunburstPlacedLabel] {
        let ordered = layout.arcs
            .filter { $0.depth > 0 }
            .sorted { lhs, rhs in
                if lhs.span != rhs.span { return lhs.span > rhs.span }
                if lhs.depth != rhs.depth { return lhs.depth < rhs.depth }
                return lhs.node.name < rhs.node.name
            }
        var placed: [SunburstPlacedLabel] = []
        for arc in ordered {
            if let label = place(
                arc: arc,
                layout: layout,
                chartRadius: chartRadius,
                centerX: centerX,
                centerY: centerY,
                occupied: placed,
                measure: measure
            ) {
                placed.append(label)
            }
        }
        return placed
    }

    public static func place(
        arc: SunburstArc,
        layout: SunburstLayout,
        chartRadius: Double,
        centerX: Double,
        centerY: Double,
        occupied: [SunburstPlacedLabel],
        measure: (String, Double) -> SunburstLabelMetrics
    ) -> SunburstPlacedLabel? {
        guard let bounds = drawnBounds(for: arc, layout: layout, chartRadius: chartRadius) else {
            return nil
        }
        let thickness = bounds.outer - bounds.inner
        let midRadius = (bounds.inner + bounds.outer) / 2
        let arcWidth = (bounds.end - bounds.start) * midRadius
        guard thickness >= 16, arcWidth >= 28, !arc.node.name.isEmpty else { return nil }

        let fontSizes: [Double] = thickness >= 28 && arcWidth >= 72 ? [11, 10] : [10]
        for fontSize in fontSizes {
            if let label = place(
                name: arc.node.name,
                arcID: arc.id,
                fontSize: fontSize,
                bounds: bounds,
                centerX: centerX,
                centerY: centerY,
                occupied: occupied,
                measure: measure
            ) {
                return label
            }
        }
        return nil
    }

    public static func boxFits(
        _ label: SunburstPlacedLabel,
        start: Double,
        end: Double,
        inner: Double,
        outer: Double,
        centerX: Double,
        centerY: Double
    ) -> Bool {
        let samples = samplePoints(label)
        for point in samples {
            if !contains(
                x: point.x,
                y: point.y,
                start: start,
                end: end,
                inner: inner + boxPadding,
                outer: outer - boxPadding,
                centerX: centerX,
                centerY: centerY
            ) {
                return false
            }
        }
        let closest = closestRadius(of: label, centerX: centerX, centerY: centerY)
        let farthest = farthestRadius(of: label, centerX: centerX, centerY: centerY)
        return closest >= inner + boxPadding && farthest <= outer - boxPadding
    }

    public static func boxesOverlap(_ lhs: SunburstPlacedLabel, _ rhs: SunburstPlacedLabel, padding: Double = 2) -> Bool {
        lhs.minX < rhs.maxX + padding
            && lhs.maxX + padding > rhs.minX
            && lhs.minY < rhs.maxY + padding
            && lhs.maxY + padding > rhs.minY
    }

    private static func place(
        name: String,
        arcID: String,
        fontSize: Double,
        bounds: (start: Double, end: Double, inner: Double, outer: Double),
        centerX: Double,
        centerY: Double,
        occupied: [SunburstPlacedLabel],
        measure: (String, Double) -> SunburstLabelMetrics
    ) -> SunburstPlacedLabel? {
        let candidates = labelCandidates(for: name, fontSize: fontSize, measure: measure)
        for text in candidates {
            let metrics = measure(text, fontSize)
            guard metrics.width > 0, metrics.height > 0, metrics.height <= (bounds.outer - bounds.inner) - 4 else {
                continue
            }
            if let box = fittedBox(
                text: text,
                arcID: arcID,
                fontSize: fontSize,
                metrics: metrics,
                bounds: bounds,
                centerX: centerX,
                centerY: centerY,
                occupied: occupied
            ) {
                return box
            }
        }
        return nil
    }

    private static func labelCandidates(
        for name: String,
        fontSize: Double,
        measure: (String, Double) -> SunburstLabelMetrics
    ) -> [String] {
        var candidates = [name]
        guard name.count > minimumTruncatedCharacters else { return candidates }
        var length = name.count - 1
        while length >= minimumTruncatedCharacters {
            let stem = String(name.prefix(length)).trimmingCharacters(in: .whitespaces)
            if stem.count >= minimumTruncatedCharacters {
                let truncated = stem + "…"
                if !candidates.contains(truncated) {
                    candidates.append(truncated)
                }
            }
            length -= 1
        }
        _ = (fontSize, measure)
        return candidates
    }

    private static func fittedBox(
        text: String,
        arcID: String,
        fontSize: Double,
        metrics: SunburstLabelMetrics,
        bounds: (start: Double, end: Double, inner: Double, outer: Double),
        centerX: Double,
        centerY: Double,
        occupied: [SunburstPlacedLabel]
    ) -> SunburstPlacedLabel? {
        let midAngle = (bounds.start + bounds.end) / 2
        let midRadius = (bounds.inner + bounds.outer) / 2
        let thickness = bounds.outer - bounds.inner
        let span = bounds.end - bounds.start
        let radialShifts = [0.0, -0.12, 0.12, -0.22, 0.22]
        let angularShifts = [0.0, -0.10, 0.10, -0.18, 0.18]
        for radial in radialShifts {
            for angular in angularShifts {
                let radius = midRadius + radial * thickness
                let angle = midAngle + angular * span
                let anchorX = centerX + sin(angle) * radius
                let anchorY = centerY + cos(angle) * radius
                let label = SunburstPlacedLabel(
                    arcID: arcID,
                    text: text,
                    fontSize: fontSize,
                    x: anchorX - metrics.width / 2,
                    y: anchorY - metrics.height / 2,
                    width: metrics.width,
                    height: metrics.height
                )
                guard boxFits(
                    label,
                    start: bounds.start,
                    end: bounds.end,
                    inner: bounds.inner,
                    outer: bounds.outer,
                    centerX: centerX,
                    centerY: centerY
                ) else { continue }
                if occupied.contains(where: { boxesOverlap(label, $0) }) { continue }
                return label
            }
        }
        return nil
    }

    private static func contains(
        x: Double,
        y: Double,
        start: Double,
        end: Double,
        inner: Double,
        outer: Double,
        centerX: Double,
        centerY: Double
    ) -> Bool {
        let dx = x - centerX
        let dy = y - centerY
        let radius = hypot(dx, dy)
        guard radius >= inner, radius <= outer else { return false }
        if end - start >= (2 * Double.pi) - 0.001 { return true }
        let angle = SunburstLayout.normalizeAngle(atan2(dx, dy))
        if end >= (2 * Double.pi) - 1e-9, angle <= 1e-7 { return true }
        return angle + 1e-7 >= start && angle - 1e-7 <= end
    }

    private static func samplePoints(_ label: SunburstPlacedLabel) -> [(x: Double, y: Double)] {
        var points = label.corners
        let xs = [label.minX, (label.minX + label.maxX) / 2, label.maxX]
        let ys = [label.minY, (label.minY + label.maxY) / 2, label.maxY]
        for x in xs {
            for y in ys {
                points.append((x, y))
            }
        }
        return points
    }

    private static func closestRadius(of label: SunburstPlacedLabel, centerX: Double, centerY: Double) -> Double {
        let x = min(max(centerX, label.minX), label.maxX)
        let y = min(max(centerY, label.minY), label.maxY)
        return hypot(x - centerX, y - centerY)
    }

    private static func farthestRadius(of label: SunburstPlacedLabel, centerX: Double, centerY: Double) -> Double {
        label.corners.map { hypot($0.x - centerX, $0.y - centerY) }.max() ?? 0
    }
}
