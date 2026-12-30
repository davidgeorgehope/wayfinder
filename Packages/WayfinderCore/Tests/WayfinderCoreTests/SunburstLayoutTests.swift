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

    func testPlacedLabelBoxesStayInsideTheirWedgesAndDoNotOverlap() {
        let movies = folder("Movies", size: 40, children: [
            file("Harbor", size: 8),
            file("Reel", size: 7),
            file("Clip", size: 6),
            folder("Edits", size: 19, children: [
                file("Cut", size: 10),
                file("Grade", size: 9)
            ])
        ])
        let pictures = folder("Pictures", size: 30, children: [
            folder("Trips", size: 18, children: [file("Day", size: 18)]),
            folder("Raw", size: 12, children: [file("Frame", size: 12)])
        ])
        let downloads = folder("Downloads", size: 20, children: [
            folder("Installers", size: 11, children: [file("Editor", size: 11)]),
            file("Archive", size: 9)
        ])
        let root = folder("Home", size: 90, children: [movies, pictures, downloads])
        let layout = SunburstLayout(root: root, maxDepth: 4, minimumAngle: 0)
        let chartRadius = 280.0
        let center = 300.0
        let placed = SunburstLabelLayout.placeAll(
            layout: layout,
            chartRadius: chartRadius,
            centerX: center,
            centerY: center,
            measure: Self.measure
        )
        XCTAssertFalse(placed.isEmpty)
        for label in placed {
            let arc = try! XCTUnwrap(layout.arcs.first { $0.id == label.arcID })
            let bounds = try! XCTUnwrap(SunburstLabelLayout.drawnBounds(for: arc, layout: layout, chartRadius: chartRadius))
            XCTAssertTrue(
                SunburstLabelLayout.boxFits(
                    label,
                    start: bounds.start,
                    end: bounds.end,
                    inner: bounds.inner,
                    outer: bounds.outer,
                    centerX: center,
                    centerY: center
                ),
                label.text
            )
            for corner in label.corners {
                let dx = corner.x - center
                let dy = corner.y - center
                let radius = hypot(dx, dy)
                XCTAssertGreaterThanOrEqual(radius, bounds.inner)
                XCTAssertLessThanOrEqual(radius, bounds.outer)
            }
        }
        for (index, label) in placed.enumerated() {
            for other in placed.dropFirst(index + 1) {
                XCTAssertFalse(SunburstLabelLayout.boxesOverlap(label, other), "\(label.text) overlaps \(other.text)")
            }
        }
    }

    func testNarrowWedgeOmitsALabelShorterThanSixTruncatedCharacters() {
        let root = folder("Home", size: 100, children: [
            file("Documents", size: 99),
            file("X", size: 1)
        ])
        let layout = SunburstLayout(root: root, maxDepth: 2, minimumAngle: 0)
        let tiny = try! XCTUnwrap(layout.arcs.first { $0.node.name == "X" })
        let placed = SunburstLabelLayout.place(
            arc: tiny,
            layout: layout,
            chartRadius: 280,
            centerX: 300,
            centerY: 300,
            occupied: [],
            measure: Self.measure
        )
        XCTAssertNil(placed)
    }

    func testLongNameTruncatesOnlyWhenSixCharactersFit() {
        let root = folder("Home", size: 100, children: [
            file("Family Reunion Extra Long Take.mov", size: 12),
            file("Other", size: 88)
        ])
        let layout = SunburstLayout(root: root, maxDepth: 2, minimumAngle: 0)
        let arc = try! XCTUnwrap(layout.arcs.first { $0.node.name.hasPrefix("Family") })
        let placed = try! XCTUnwrap(
            SunburstLabelLayout.place(
                arc: arc,
                layout: layout,
                chartRadius: 280,
                centerX: 300,
                centerY: 300,
                occupied: [],
                measure: Self.measure
            )
        )
        XCTAssertNotEqual(placed.text, arc.node.name)
        XCTAssertTrue(placed.text.hasSuffix("…"))
        let stem = String(placed.text.dropLast())
        XCTAssertGreaterThanOrEqual(stem.count, SunburstLabelLayout.minimumTruncatedCharacters)
        let bounds = try! XCTUnwrap(SunburstLabelLayout.drawnBounds(for: arc, layout: layout, chartRadius: 280))
        XCTAssertTrue(
            SunburstLabelLayout.boxFits(
                placed,
                start: bounds.start,
                end: bounds.end,
                inner: bounds.inner,
                outer: bounds.outer,
                centerX: 300,
                centerY: 300
            )
        )
    }

    private static func measure(_ text: String, _ fontSize: Double) -> SunburstLabelMetrics {
        SunburstLabelMetrics(width: Double(text.count) * fontSize * 0.62, height: fontSize + 3)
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
