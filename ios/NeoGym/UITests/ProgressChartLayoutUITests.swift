import XCTest

/// Run in demo mode on a dedicated simulator with the desired Dynamic Type setting.
@MainActor
final class ProgressChartLayoutUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLocalDatePlotsFitWithBothDateLabels() {
        for (screen, label) in [
            ("progress/body", "Weight and body fat trend"),
            ("progress/overview", "Weekly weight change and logged Net 7-day average")
        ] {
            app.launchArguments = ["--demo", "--demo-screen", screen]
            app.launch()
            let banner = app.descendants(matching: .any)["demo.banner"].firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 20))
            let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
            // At larger sizes earlier cards fill several screens. Scroll from inside
            // the content, not the side gutter or the translucent tab bar.
            // The plot and dates share one accessibility element. Check its visible
            // frame instead of requiring XCTest to find a tap target on a drawn line.
            let usable = app.frame.insetBy(dx: 0, dy: app.frame.height * 0.17)
            for _ in 0..<16 where !hasVisibleFrame(chart, in: usable) {
                dragChartPage(from: 0.75, to: 0.28, velocity: .default)
            }
            for _ in 0..<6 where hasVisibleFrame(chart, in: usable) && !usable.contains(chart.frame) {
                let offset = (chart.frame.midY - usable.midY) / app.frame.height
                dragChartPage(from: 0.50, to: 0.50 - min(max(offset, -0.3), 0.3), velocity: .slow)
            }
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = label
            attachment.lifetime = .keepAlways
            add(attachment)
            let fits = hasVisibleFrame(chart, in: usable) && usable.contains(chart.frame)
            if !fits { add(XCTAttachment(string: app.debugDescription)) }
            XCTAssertTrue(fits, "The complete chart should fit on screen: \(label)")
        }
    }

    private func hasVisibleFrame(_ element: XCUIElement, in viewport: CGRect) -> Bool {
        element.exists && !element.frame.isEmpty && viewport.intersects(element.frame)
    }

    private func dragChartPage(from: CGFloat, to: CGFloat, velocity: XCUIGestureVelocity) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: from))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: to)),
                   withVelocity: velocity, thenHoldForDuration: 0.1)
    }
}
