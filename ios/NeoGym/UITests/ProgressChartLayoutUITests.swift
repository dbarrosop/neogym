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
            ("progress/overview", "Weight and body fat 7-day averages"),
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
            if label == "Weight and body fat 7-day averages" {
                XCTAssertTrue((chart.value as? String)?.contains("The series align on") == true)
            }
        }
    }

    func testOverviewEnergyStartsOnLatestAndKeepsInspectedDate() {
        app.launchArguments = ["--demo", "--demo-screen", "progress/overview"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["demo.banner"].firstMatch.waitForExistence(timeout: 20))
        let chart = app.descendants(matching: .any)["Net calories, daily and 7-day average"].firstMatch
        let viewport = app.frame.insetBy(dx: 0, dy: app.frame.height * 0.18)
        for _ in 0..<12 where !hasVisibleFrame(chart, in: viewport) {
            dragChartPage(from: 0.75, to: 0.30, velocity: .default)
        }
        XCTAssertTrue(hasVisibleFrame(chart, in: viewport))
        for _ in 0..<5 where !viewport.contains(chart.frame) {
            let distance = (chart.frame.midY - viewport.midY) / app.frame.height
            dragChartPage(from: 0.50, to: 0.50 - min(max(distance, -0.3), 0.3), velocity: .slow)
        }
        XCTAssertTrue(viewport.contains(chart.frame))
        let initialValue = chart.value as? String ?? ""
        XCTAssertTrue(initialValue.contains("Daily ·") && initialValue.contains("7-day avg ·"), initialValue)
        let column = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.33))
        column.tap()
        let selected = chart.value as? String ?? ""
        XCTAssertNotEqual(initialValue, selected)
        XCTAssertTrue(selected.contains("Daily ·") && selected.contains("7-day avg ·"), selected)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Overview Energy chart with a shared-date readout"
        attachment.lifetime = .keepAlways
        add(attachment)
        column.tap()
        XCTAssertEqual(chart.value as? String, selected, "Tapping the same date keeps its values visible")

        let earlierColumn = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.33))
        let originalY = chart.frame.minY
        column.press(forDuration: 0.02, thenDragTo: earlierColumn, withVelocity: .slow, thenHoldForDuration: 0.1)
        let scrubbed = chart.value as? String ?? ""
        XCTAssertNotEqual(scrubbed, selected, "Dragging across the plot should select another date")
        XCTAssertTrue(scrubbed.contains("Daily ·") && scrubbed.contains("7-day avg ·"), scrubbed)
        XCTAssertEqual(chart.frame.minY, originalY, accuracy: 3, "Horizontal scrubbing should not scroll the page")
        earlierColumn.tap()
        XCTAssertEqual(chart.value as? String, scrubbed, "Scrubbing and tapping the same column select the same readings")

        earlierColumn.press(forDuration: 0.02, thenDragTo: column, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertEqual(chart.value as? String, selected, "Dragging back restores the original column")

        let scrollStart = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.75))
        let scrollEnd = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.22))
        scrollStart.press(forDuration: 0.02, thenDragTo: scrollEnd, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertLessThan(chart.frame.minY, originalY - 30, "A vertical drag that starts on the plot should scroll")
        XCTAssertEqual(chart.value as? String, selected, "Vertical scrolling should not change chart selection")
    }

    func testEnergySeriesToggleLivesInReadout() {
        app.launchArguments = ["--demo", "--demo-screen", "progress/energy"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["demo.banner"].firstMatch.waitForExistence(timeout: 20))
        let chart = app.descendants(matching: .any)["Active and resting energy trend chart"].firstMatch
        let active = app.buttons.matching(NSPredicate(format: "label == %@", "Active (kcal) series"))
        for _ in 0..<12 where !active.firstMatch.isHittable {
            dragChartPage(from: 0.75, to: 0.42, velocity: .slow)
        }
        XCTAssertTrue(active.firstMatch.isHittable)
        XCTAssertEqual(active.count, 1, "No second series control under the readout")
        XCTAssertEqual(active.firstMatch.value as? String, "Visible")
        active.firstMatch.tap()
        XCTAssertEqual(active.firstMatch.value as? String, "Hidden")
        XCTAssertFalse((chart.value as? String ?? "").contains("Active ·"))
        active.firstMatch.tap()
        XCTAssertEqual(active.firstMatch.value as? String, "Visible")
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
