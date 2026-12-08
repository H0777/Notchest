import CoreGraphics
import XCTest
@testable import Notchest

final class IslandFrameTransitionTests: XCTestCase {
    private let compact = CGRect(x: -350, y: 766, width: 300, height: 34)
    private let expanded = CGRect(x: -580, y: 256, width: 760, height: 544)

    func testOpeningExpandsFromTopCenterAndEasesIntoItsTarget() {
        let opening = IslandFrameTransition(start: compact, target: expanded, expanded: true)
        let middle = opening.frame(at: 0.5)
        XCTAssertEqual(middle.midX, compact.midX, accuracy: 0.001)
        XCTAssertEqual(middle.maxY, compact.maxY, accuracy: 0.001)
        let widthFraction = (middle.width - compact.width) / (expanded.width - compact.width)
        let heightFraction = (middle.height - compact.height) / (expanded.height - compact.height)
        XCTAssertEqual(widthFraction, heightFraction, accuracy: 0.001)
        XCTAssertGreaterThan(widthFraction, 0.5)
        XCTAssertLessThan(widthFraction, 1)
        XCTAssertEqual(opening.frame(at: -0.1), compact)
        XCTAssertEqual(opening.frame(at: 1), expanded)
        XCTAssertEqual(opening.frame(at: 1.1), expanded)
    }

    func testOpeningStartsSoftlyAndTheHoverFrameStaysWithinScreenLimits() {
        let opening = IslandFrameTransition(start: compact, target: expanded, expanded: true)
        XCTAssertLessThan(opening.frame(at: 0.1).width - compact.width, (expanded.width - compact.width) * 0.1)

        let display = IslandDisplay(frame: CGRect(x: -333, y: 0, width: 333, height: 800))
        let rest = display.windowFrame(preferences: .init(), expanded: false)
        let hover = display.compactHoverFrame(preferences: .init())
        XCTAssertEqual(hover.midX, rest.midX)
        XCTAssertEqual(hover.maxY, rest.maxY)
        XCTAssertEqual(hover.height, rest.height)
        XCTAssertEqual(hover.width, 317)
    }

    func testMidFlightReversalStartsAtTheVisibleFrameAndKeepsItsScreenAnchor() {
        let opening = IslandFrameTransition(start: compact, target: expanded, expanded: true)
        let visible = opening.frame(at: 0.35)
        let closing = IslandFrameTransition(start: visible, target: compact, expanded: false)
        XCTAssertEqual(closing.frame(at: 0), visible)

        let middle = closing.frame(at: 0.5)
        XCTAssertEqual(middle.midX, compact.midX, accuracy: 0.001)
        XCTAssertEqual(middle.maxY, compact.maxY, accuracy: 0.001)
        XCTAssertEqual(middle.width, (visible.width + compact.width) / 2, accuracy: 0.001)
        XCTAssertEqual(middle.height, (visible.height + compact.height) / 2, accuracy: 0.001)
        XCTAssertEqual(closing.frame(at: 1), compact)
    }

    func testReversalCarriesVelocityWhileBrakingWithoutLeavingTheScreenAnchor() {
        let opening = IslandFrameTransition(start: compact, target: expanded, expanded: true, duration: 0.42)
        let progress: CGFloat = 0.35
        let visible = opening.frame(at: progress)
        let rate = opening.rate(at: progress)
        let closing = IslandFrameTransition(start: visible, target: compact, expanded: false,
                                           duration: 0.25, initialRate: rate, previousTarget: expanded)

        XCTAssertEqual(closing.frame(at: 0), visible)
        XCTAssertEqual(closing.rate(at: 0), rate)
        XCTAssertEqual(closing.rate(at: 1), .zero)
        let frames = (0...100).map { closing.frame(at: CGFloat($0) / 100) }
        XCTAssertGreaterThan(frames[1].width, visible.width)
        for frame in frames {
            XCTAssertEqual(frame.midX, compact.midX, accuracy: 0.001)
            XCTAssertEqual(frame.maxY, compact.maxY, accuracy: 0.001)
            XCTAssertLessThanOrEqual(frame.width, visible.width + 9.001)
            XCTAssertLessThanOrEqual(frame.height, visible.height + 9.001)
        }
        XCTAssertEqual(frames.last, compact)
    }

    func testExpansionContinuesTheHoverMovementAndSettlesWithoutOvershooting() {
        let hovered = compact.insetBy(dx: -12, dy: 0)
        let hover = IslandFrameTransition(start: compact, target: hovered, expanded: false, duration: 0.18)
        let progress: CGFloat = 0.4
        let visible = hover.frame(at: progress)
        let rate = hover.rate(at: progress)
        let opening = IslandFrameTransition(start: visible, target: expanded, expanded: true,
                                           duration: 0.42, initialRate: rate, previousTarget: hovered)

        XCTAssertEqual(opening.rate(at: 0), rate)
        let frames = (0...100).map { opening.frame(at: CGFloat($0) / 100) }
        for (previous, next) in zip(frames, frames.dropFirst()) {
            XCTAssertGreaterThan(next.width, previous.width)
            XCTAssertGreaterThan(next.height, previous.height)
            XCTAssertEqual(next.maxY, compact.maxY, accuracy: 0.001)
        }
        XCTAssertEqual(frames.last, expanded)
    }

    func testClosingMovesMonotonicallyAndEasesAtBothEnds() {
        let closing = IslandFrameTransition(start: expanded, target: compact, expanded: false)
        let widths = (0...4).map { closing.frame(at: CGFloat($0) / 4).width }
        let travel = expanded.width - compact.width
        XCTAssertEqual(widths.first, expanded.width)
        XCTAssertEqual(widths.last, compact.width)
        for (previous, next) in zip(widths, widths.dropFirst()) {
            XCTAssertGreaterThan(previous, next)
        }
        XCTAssertLessThan(expanded.width - widths[1], travel / 4)
        XCTAssertLessThan(widths[3] - compact.width, travel / 4)
    }
}
