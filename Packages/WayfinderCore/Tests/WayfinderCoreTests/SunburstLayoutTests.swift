import XCTest
import WayfinderCore

final class SunburstLayoutTests: XCTestCase {
    func testArcAnglesMatchAllocatedSize() {
        let root = folder("root", size: 100, children: [
            file("big", size: 75),
            file("small", size: 25)
        ])
        let layout = SunburstLayout(root: root, maxDepth: 4, minimumAngle: 0)
        let arcs = layout.arcs.filter { $0.depth == 1 }
        XCTAssertEqual(arcs.count, 2)
        let big = try! XCTUnwrap(arcs.first { $0.node.name == "big" })
        let small = try! XCTUnwrap(arcs.first { $0.node.name == "small" })
        XCTAssertEqual(big.span, 0.75 * 2 * Double.pi, accuracy: 0.000_001)
        XCTAssertEqual(small.span, 0.25 * 2 * Double.pi, accuracy: 0.000_001)
        let covered = arcs.reduce(0) { $0 + $1.span }
        XCTAssertEqual(covered, 2 * Double.pi, accuracy: 0.000_001)
        XCTAssertEqual(big.node.fractionOfRoot, 0.75, accuracy: 0.000_001)
    }

    func testDepthCapOmitsDeeperRings() {
        let leaf = file("leaf", size: 10)
        let mid = folder("mid", size: 10, children: [leaf])
        let root = folder("root", size: 10, children: [mid])
        let layout = SunburstLayout(root: root, maxDepth: 1, minimumAngle: 0)
        XCTAssertTrue(layout.arcs.contains { $0.node.name == "mid" && $0.depth == 1 })
        XCTAssertFalse(layout.arcs.contains { $0.node.name == "leaf" })
        XCTAssertEqual(layout.resolvedDepth, 1)
    }

    func testTinyTailsGroupIntoOther() {
        let root = folder("root", size: 100, children: [
            file("big", size: 90),
            file("t1", size: 5),
            file("t2", size: 5)
        ])
        let layout = SunburstLayout(root: root, maxDepth: 3, minimumAngle: 0.10 * 2 * Double.pi)
        let top = layout.arcs.filter { $0.depth == 1 }
        XCTAssertEqual(top.count, 2)
        let other = try! XCTUnwrap(top.first { $0.node.isOther })
        XCTAssertEqual(other.node.allocatedSize, 10)
        XCTAssertEqual(other.node.itemCount, 2)
        XCTAssertEqual(Set(other.node.groupedNames), ["t1", "t2"])
        XCTAssertFalse(layout.arcs.contains { $0.node.name == "t1" })
        let covered = top.reduce(0) { $0 + $1.span }
        XCTAssertEqual(covered, 2 * Double.pi, accuracy: 0.000_001)
    }

    func testPolarHitTesting() {
        let leaf = file("leaf", size: 10)
        let mid = folder("mid", size: 10, children: [leaf])
        let side = file("side", size: 10)
        let root = folder("root", size: 20, children: [mid, side])
        let layout = SunburstLayout(root: root, maxDepth: 6, minimumAngle: 0)

        let center = layout.hitTest(angle: 0.2, radius: layout.centerRadius * 0.4)
        XCTAssertEqual(center?.depth, 0)
        XCTAssertEqual(center?.node.name, "root")

        let midArc = try! XCTUnwrap(layout.arcs.first { $0.node.name == "mid" })
        let midHit = layout.hitTest(
            angle: (midArc.startAngle + midArc.endAngle) / 2,
            radius: layout.centerRadius + layout.ringThickness * 0.5
        )
        XCTAssertEqual(midHit?.node.name, "mid")
        XCTAssertEqual(midHit?.depth, 1)

        let leafArc = try! XCTUnwrap(layout.arcs.first { $0.node.name == "leaf" })
        XCTAssertEqual(leafArc.depth, 2)
        let leafHit = layout.hitTest(
            angle: (leafArc.startAngle + leafArc.endAngle) / 2,
            radius: layout.centerRadius + layout.ringThickness * 1.5
        )
        XCTAssertEqual(leafHit?.node.name, "leaf")

        let outside = layout.hitTest(angle: 0, radius: layout.outerRadius + 0.05)
        XCTAssertNil(outside)

        let wrapped = layout.hitTest(angle: -0.000_1, radius: layout.centerRadius + layout.ringThickness * 0.5)
        XCTAssertNotNil(wrapped)
        XCTAssertEqual(wrapped?.depth, 1)
    }

    private func file(_ name: String, size: Int64) -> DiskUsageNode {
        DiskUsageNode(
            url: URL(fileURLWithPath: "/tmp/\(name)"),
            name: name,
            isDirectory: false,
            allocatedSize: size,
            itemCount: 1
        )
    }

    private func folder(_ name: String, size: Int64, children: [DiskUsageNode]) -> DiskUsageNode {
        DiskUsageNode(
            url: URL(fileURLWithPath: "/tmp/\(name)"),
            name: name,
            isDirectory: true,
            allocatedSize: size,
            itemCount: children.count,
            children: children
        )
    }
}
