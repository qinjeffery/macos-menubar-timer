import CoreGraphics
import XCTest
@testable import Timelist

final class HUDWindowPlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    func testRepeatedExpansionRestoresCompactFrameAcrossSizesAndPositions() {
        let compactSizes = [
            CGSize(width: 100, height: 32),
            CGSize(width: 250, height: 70),
            // A large pill can be both taller than the old 120-point cutoff
            // and considerably wider than the expanded card.
            CGSize(width: 850, height: 180)
        ]
        let expandedSizes = [
            CGSize(width: 326, height: 180),
            CGSize(width: 326, height: 420),
            CGSize(width: 600, height: 540)
        ]
        let anchors = [
            CGPoint(x: 720, y: 450),
            CGPoint(x: 70, y: 60),
            CGPoint(x: 1370, y: 60),
            CGPoint(x: 70, y: 840),
            CGPoint(x: 1370, y: 840)
        ]

        for position in HUDPosition.allCases {
            for anchor in anchors {
                for compactSize in compactSizes {
                    let placement = HUDWindowPlacement(center: anchor)
                    let baseline = placement.frame(for: compactSize, position: position, visibleFrame: screen)

                    for cycle in 0..<30 {
                        let expanded = placement.frame(
                            for: expandedSizes[cycle % expandedSizes.count],
                            position: position,
                            visibleFrame: screen
                        )
                        XCTAssertTrue(screen.insetBy(dx: 8, dy: 8).contains(expanded))
                        let collapsed = placement.frame(for: compactSize, position: position, visibleFrame: screen)
                        assertRectEqual(collapsed, baseline, "Cycle \(cycle), \(position), compact \(compactSize)")
                    }
                    XCTAssertEqual(placement.center, anchor)
                }
            }
        }
    }

    func testTemporaryScreenClampingDoesNotReplaceFreeAnchor() {
        let anchor = CGPoint(x: 1270, y: 130)
        let placement = HUDWindowPlacement(center: anchor)
        let compactSize = CGSize(width: 200, height: 60)
        let compact = placement.frame(for: compactSize, position: .free, visibleFrame: screen)
        let expanded = placement.frame(for: CGSize(width: 600, height: 400), position: .free, visibleFrame: screen)

        XCTAssertEqual(compact.midX, anchor.x)
        XCTAssertEqual(compact.midY, anchor.y)
        XCTAssertEqual(expanded.maxX, screen.maxX - 8)
        XCTAssertEqual(expanded.minY, screen.minY + 8)
        XCTAssertNotEqual(expanded.midX, anchor.x)
        XCTAssertNotEqual(expanded.midY, anchor.y)
        assertRectEqual(placement.frame(for: compactSize, position: .free, visibleFrame: screen), compact)
        XCTAssertEqual(placement.center, anchor)
    }

    func testNamedPositionsKeepTheSameScreenEdgesAtDifferentSizes() {
        let placement = HUDWindowPlacement(center: CGPoint(x: 700, y: 400))
        for size in [CGSize(width: 220, height: 60), CGSize(width: 850, height: 180), CGSize(width: 326, height: 500)] {
            for position in HUDPosition.allCases where position != .free {
                let frame = placement.frame(for: size, position: position, visibleFrame: screen)
                switch position {
                case .topLeft, .centerLeft, .bottomLeft:
                    XCTAssertEqual(frame.minX, screen.minX + 8)
                case .topRight, .centerRight, .bottomRight:
                    XCTAssertEqual(frame.maxX, screen.maxX - 8)
                case .topCenter, .bottomCenter:
                    XCTAssertEqual(frame.midX, screen.midX)
                case .free:
                    XCTFail("Free placement is covered separately")
                }
                switch position {
                case .topLeft, .topCenter, .topRight:
                    XCTAssertEqual(frame.maxY, screen.maxY - 8)
                case .bottomLeft, .bottomCenter, .bottomRight:
                    XCTAssertEqual(frame.minY, screen.minY + 8)
                case .centerLeft, .centerRight:
                    XCTAssertEqual(frame.midY, screen.midY)
                case .free:
                    XCTFail("Free placement is covered separately")
                }
            }
        }
    }

    func testDraggingClampedExpandedCardMovesOriginalAnchorByDragDistance() {
        var placement = HUDWindowPlacement(center: CGPoint(x: 1270, y: 130))
        let expanded = placement.frame(for: CGSize(width: 600, height: 400), position: .free, visibleFrame: screen)
        let dragged = expanded.offsetBy(dx: -45, dy: 30)

        placement.userDragged(from: expanded, to: dragged, position: .free)

        XCTAssertEqual(placement.center, CGPoint(x: 1225, y: 160))
        let collapsed = placement.frame(for: CGSize(width: 200, height: 60), position: .free, visibleFrame: screen)
        XCTAssertEqual(collapsed.midX, 1225)
        XCTAssertEqual(collapsed.midY, 160)
        XCTAssertNotEqual(collapsed.midX, dragged.midX)
        XCTAssertNotEqual(collapsed.midY, dragged.midY)
    }

    func testDraggingNamedPositionSeedsFreeAnchorFromActualFrame() {
        for position in HUDPosition.allCases where position != .free {
            var placement = HUDWindowPlacement(center: CGPoint(x: -5000, y: -5000))
            let initial = placement.frame(for: CGSize(width: 326, height: 300), position: position, visibleFrame: screen)
            let dragged = initial.offsetBy(dx: 17, dy: -23)

            placement.userDragged(from: initial, to: dragged, position: position)

            XCTAssertEqual(placement.center, CGPoint(x: dragged.midX, y: dragged.midY))
        }
    }

    func testNegativeCoordinateScreenClampingAndRestoration() {
        let secondaryScreen = CGRect(x: -1920, y: 120, width: 1920, height: 1080)
        let placement = HUDWindowPlacement(center: CGPoint(x: -100, y: 200))
        let compactSize = CGSize(width: 160, height: 60)
        let baseline = placement.frame(for: compactSize, position: .free, visibleFrame: secondaryScreen)

        for _ in 0..<30 {
            let expanded = placement.frame(
                for: CGSize(width: 600, height: 400),
                position: .free,
                visibleFrame: secondaryScreen
            )
            XCTAssertEqual(expanded.maxX, -8)
            XCTAssertEqual(expanded.minY, 128)
            assertRectEqual(
                placement.frame(for: compactSize, position: .free, visibleFrame: secondaryScreen),
                baseline
            )
        }
        XCTAssertEqual(baseline.midX, -100)
        XCTAssertEqual(baseline.midY, 200)
    }

    func testOversizedContentCentersWithoutCorruptingAnchor() {
        let anchor = CGPoint(x: 100, y: 100)
        let placement = HUDWindowPlacement(center: anchor)
        let oversized = CGSize(width: 1800, height: 1000)

        for position in HUDPosition.allCases {
            let frame = placement.frame(for: oversized, position: position, visibleFrame: screen)
            XCTAssertEqual(frame.size, oversized)
            XCTAssertEqual(frame.midX, screen.midX)
            XCTAssertEqual(frame.midY, screen.midY)
        }
        XCTAssertEqual(placement.center, anchor)
        let compact = placement.frame(for: CGSize(width: 160, height: 60), position: .free, visibleFrame: screen)
        XCTAssertEqual(compact.midX, anchor.x)
        XCTAssertEqual(compact.midY, anchor.y)
    }

    private func assertRectEqual(
        _ actual: CGRect,
        _ expected: CGRect,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.origin.x, expected.origin.x, accuracy: 0.001, message, file: file, line: line)
        XCTAssertEqual(actual.origin.y, expected.origin.y, accuracy: 0.001, message, file: file, line: line)
        XCTAssertEqual(actual.size.width, expected.size.width, accuracy: 0.001, message, file: file, line: line)
        XCTAssertEqual(actual.size.height, expected.size.height, accuracy: 0.001, message, file: file, line: line)
    }
}
