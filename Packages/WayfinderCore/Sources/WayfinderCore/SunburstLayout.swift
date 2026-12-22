import Foundation

/// A node drawn as one sunburst wedge, or the center circle.
///
/// Angles are radians. `0` is the top of the circle and values increase clockwise,
/// through a full turn of `2π`. `depth` `0` is the center. Outer rings start at `1`.
public struct SunburstNode: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var url: URL
    public var allocatedSize: Int64
    public var itemCount: Int
    public var fractionOfRoot: Double
    public var isDirectory: Bool
    public var isSymbolicLink: Bool
    public var isOther: Bool
    public var unreadable: Bool
    public var groupedNames: [String]

    public init(
        id: String,
        name: String,
        url: URL,
        allocatedSize: Int64,
        itemCount: Int,
        fractionOfRoot: Double,
        isDirectory: Bool,
        isSymbolicLink: Bool = false,
        isOther: Bool = false,
        unreadable: Bool = false,
        groupedNames: [String] = []
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.allocatedSize = allocatedSize
        self.itemCount = itemCount
        self.fractionOfRoot = fractionOfRoot
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.isOther = isOther
        self.unreadable = unreadable
        self.groupedNames = groupedNames
    }
}

public struct SunburstArc: Equatable, Sendable, Identifiable {
    public var id: String { node.id }
    public var startAngle: Double
    public var endAngle: Double
    public var depth: Int
    public var node: SunburstNode

    public init(startAngle: Double, endAngle: Double, depth: Int, node: SunburstNode) {
        self.startAngle = startAngle
        self.endAngle = endAngle
        self.depth = depth
        self.node = node
    }

    public var span: Double { endAngle - startAngle }
}

/// Normalized polar geometry for a disk-usage tree.
///
/// `centerRadius`, `ringThickness`, and `outerRadius` are in the same units, with
/// the chart fitting inside a circle of radius `outerRadius`. Hit testing uses
/// those units directly so the view and the tests share one model.
public struct SunburstLayout: Equatable, Sendable {
    public var center: SunburstArc
    public var arcs: [SunburstArc]
    public var maxDepth: Int
    public var resolvedDepth: Int
    public var centerRadius: Double
    public var ringThickness: Double
    public var outerRadius: Double
    public var minimumAngle: Double

    /// Geometry-preserving initializer used while a chart animates between two layouts.
    public init(
        center: SunburstArc,
        arcs: [SunburstArc],
        maxDepth: Int,
        resolvedDepth: Int,
        centerRadius: Double,
        ringThickness: Double,
        outerRadius: Double,
        minimumAngle: Double
    ) {
        self.center = center
        self.arcs = arcs
        self.maxDepth = maxDepth
        self.resolvedDepth = resolvedDepth
        self.centerRadius = centerRadius
        self.ringThickness = ringThickness
        self.outerRadius = outerRadius
        self.minimumAngle = minimumAngle
    }

    public init(
        root: DiskUsageNode,
        maxDepth: Int = 6,
        minimumAngle: Double = 2 * Double.pi / 180,
        centerRadius: Double = 0.22,
        outerRadius: Double = 1
    ) {
        let cappedDepth = max(1, maxDepth)
        let treeDepth = Self.treeDepth(root, limit: cappedDepth)
        let resolved = max(treeDepth, 0)
        let thickness: Double
        if resolved > 0 {
            thickness = max(0, outerRadius - centerRadius) / Double(resolved)
        } else {
            thickness = max(0, outerRadius - centerRadius)
        }
        self.maxDepth = cappedDepth
        self.resolvedDepth = resolved
        self.centerRadius = centerRadius
        self.ringThickness = thickness
        self.outerRadius = outerRadius
        self.minimumAngle = minimumAngle
        let rootSize = max(root.allocatedSize, 0)
        self.center = SunburstArc(
            startAngle: 0,
            endAngle: 2 * Double.pi,
            depth: 0,
            node: Self.makeNode(from: root, fraction: rootSize > 0 ? 1 : 0)
        )
        var built: [SunburstArc] = []
        Self.layout(
            children: root.children,
            parentID: root.id,
            parentURL: root.url,
            depth: 1,
            startAngle: 0,
            endAngle: 2 * Double.pi,
            rootSize: rootSize,
            maxDepth: cappedDepth,
            minimumAngle: minimumAngle,
            into: &built
        )
        self.arcs = built
    }

    public static func normalizeAngle(_ angle: Double) -> Double {
        let turn = Double.pi * 2
        guard angle.isFinite else { return 0 }
        var value = angle.truncatingRemainder(dividingBy: turn)
        if value < 0 { value += turn }
        return value
    }

    /// Returns the center arc when `radius` falls inside the center circle,
    /// the ring arc under `(angle, radius)`, or nil outside the chart.
    public func hitTest(angle: Double, radius: Double) -> SunburstArc? {
        guard radius.isFinite, angle.isFinite, radius >= 0 else { return nil }
        if radius <= centerRadius { return center }
        guard resolvedDepth > 0, ringThickness > 0, radius <= outerRadius + 1e-9 else { return nil }
        let depth = Int((radius - centerRadius) / ringThickness) + 1
        guard depth >= 1, depth <= resolvedDepth else { return nil }
        let theta = Self.normalizeAngle(angle)
        let level = arcs.filter { $0.depth == depth }.sorted { $0.startAngle < $1.startAngle }
        for (index, arc) in level.enumerated() {
            let isLast = index == level.count - 1
            if theta >= arc.startAngle && (theta < arc.endAngle || (isLast && theta <= arc.endAngle + 1e-8)) {
                return arc
            }
        }
        return nil
    }

    private static func treeDepth(_ node: DiskUsageNode, limit: Int) -> Int {
        guard limit > 0 else { return 0 }
        let nested = node.children.map { treeDepth($0, limit: limit - 1) }.max() ?? 0
        if node.children.isEmpty { return 0 }
        return 1 + nested
    }

    private static func layout(
        children: [DiskUsageNode],
        parentID: String,
        parentURL: URL,
        depth: Int,
        startAngle: Double,
        endAngle: Double,
        rootSize: Int64,
        maxDepth: Int,
        minimumAngle: Double,
        into arcs: inout [SunburstArc]
    ) {
        guard depth <= maxDepth else { return }
        let span = endAngle - startAngle
        guard span > 1e-12 else { return }
        let pool = displayChildren(children)
        guard !pool.isEmpty else { return }
        let total = pool.reduce(Int64(0)) { $0 + max($1.allocatedSize, 0) }
        var slices: [(node: DiskUsageNode?, angle: Double, other: [DiskUsageNode])] = []
        if total <= 0 {
            let share = span / Double(pool.count)
            for child in pool {
                slices.append((child, share, []))
            }
        } else {
            var normal: [(DiskUsageNode, Double)] = []
            var tiny: [(DiskUsageNode, Double)] = []
            let ordered = pool.sorted { lhs, rhs in
                if lhs.allocatedSize != rhs.allocatedSize { return lhs.allocatedSize > rhs.allocatedSize }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            for child in ordered {
                let angle = span * (Double(max(child.allocatedSize, 0)) / Double(total))
                if minimumAngle > 0, angle < minimumAngle, ordered.count > 1 {
                    tiny.append((child, angle))
                } else {
                    normal.append((child, angle))
                }
            }
            if normal.isEmpty {
                for pair in tiny { slices.append((pair.0, pair.1, [])) }
            } else {
                for pair in normal { slices.append((pair.0, pair.1, [])) }
                if !tiny.isEmpty {
                    let angle = tiny.reduce(0) { $0 + $1.1 }
                    slices.append((nil, angle, tiny.map(\.0)))
                }
            }
        }

        var cursor = startAngle
        for (index, slice) in slices.enumerated() {
            let isLast = index == slices.count - 1
            let sliceEnd = isLast ? endAngle : min(endAngle, cursor + slice.angle)
            if let child = slice.node {
                let fraction = rootSize > 0 ? Double(max(child.allocatedSize, 0)) / Double(rootSize) : 0
                let arc = SunburstArc(
                    startAngle: cursor,
                    endAngle: sliceEnd,
                    depth: depth,
                    node: makeNode(from: child, fraction: fraction)
                )
                arcs.append(arc)
                if child.isDirectory && !child.isSymbolicLink {
                    layout(
                        children: child.children,
                        parentID: child.id,
                        parentURL: child.url,
                        depth: depth + 1,
                        startAngle: cursor,
                        endAngle: sliceEnd,
                        rootSize: rootSize,
                        maxDepth: maxDepth,
                        minimumAngle: minimumAngle,
                        into: &arcs
                    )
                }
            } else {
                let grouped = slice.other
                let size = grouped.reduce(Int64(0)) { $0 + max($1.allocatedSize, 0) }
                let items = grouped.reduce(0) { partial, node in
                    partial + (node.isDirectory && !node.isSymbolicLink ? node.itemCount + 1 : node.itemCount)
                }
                let fraction = rootSize > 0 ? Double(size) / Double(rootSize) : 0
                let other = SunburstNode(
                    id: parentID + "::other@\(depth)",
                    name: "Other",
                    url: parentURL,
                    allocatedSize: size,
                    itemCount: items,
                    fractionOfRoot: fraction,
                    isDirectory: false,
                    isOther: true,
                    groupedNames: grouped.map(\.name)
                )
                arcs.append(SunburstArc(startAngle: cursor, endAngle: sliceEnd, depth: depth, node: other))
            }
            cursor = sliceEnd
        }
    }

    private static func displayChildren(_ children: [DiskUsageNode]) -> [DiskUsageNode] {
        let positive = children.filter { $0.allocatedSize > 0 }
        return positive.isEmpty ? children : positive
    }

    private static func makeNode(from node: DiskUsageNode, fraction: Double) -> SunburstNode {
        SunburstNode(
            id: node.id,
            name: node.name.isEmpty ? node.url.path : node.name,
            url: node.url,
            allocatedSize: node.allocatedSize,
            itemCount: node.itemCount,
            fractionOfRoot: fraction,
            isDirectory: node.isDirectory && !node.isSymbolicLink,
            isSymbolicLink: node.isSymbolicLink,
            unreadable: node.unreadable
        )
    }
}
