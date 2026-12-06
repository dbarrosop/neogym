import Foundation
@testable import NeoGymKit
import XCTest

final class ChartAxisScaleTests: XCTestCase {
    private let enUS = Locale(identifier: "en_US")

    func testNiceStepRoundsUpToOneTwoTwoAndAHalfOrFive() {
        XCTAssertEqual(ChartAxisScale.niceStep(atLeast: 0.7), 1)
        XCTAssertEqual(ChartAxisScale.niceStep(atLeast: 1.3), 2)
        XCTAssertEqual(ChartAxisScale.niceStep(atLeast: 2.2), 2.5)
        XCTAssertEqual(ChartAxisScale.niceStep(atLeast: 3.4), 5)
        XCTAssertEqual(ChartAxisScale.niceStep(atLeast: 6), 10)
        XCTAssertEqual(ChartAxisScale.niceStep(atLeast: 13_300), 20_000)
    }

    func testCountAxisStartsAtZero() throws {
        let scale = try XCTUnwrap(ChartAxisScale.rounded(values: [3, 7.5, 11], includesZero: true))
        XCTAssertEqual(scale.min, 0)
        XCTAssertEqual(scale.mid, 10)
        XCTAssertEqual(scale.max, 20)
        let tight = try XCTUnwrap(ChartAxisScale.rounded(values: [3, 9, 10], includesZero: true))
        XCTAssertEqual([tight.min, tight.mid, tight.max], [0, 5, 10])
    }

    func testSignedAxesShareAMiddleZeroWhileRoundingTheirOwnRanges() throws {
        let weight = try XCTUnwrap(ChartAxisScale.zeroCentered(values: [-0.7, 1.4]))
        let fat = try XCTUnwrap(ChartAxisScale.zeroCentered(values: [-0.24, -0.07]))
        let unchanged = try XCTUnwrap(ChartAxisScale.zeroCentered(values: [0]))
        XCTAssertEqual([weight.min, weight.mid, weight.max], [-2, 0, 2])
        XCTAssertEqual([fat.min, fat.mid, fat.max].map { fat.label($0, locale: enUS) }, ["−0.25", "0", "+0.25"])
        let net = try XCTUnwrap(ChartAxisScale.zeroCentered(values: [317, 700]))
        XCTAssertEqual([net.min, net.mid, net.max], [-1_000, 0, 1_000])
        XCTAssertEqual((0 - weight.min) / (weight.max - weight.min), (0 - net.min) / (net.max - net.min))
        XCTAssertEqual([unchanged.min, unchanged.mid, unchanged.max].map { unchanged.label($0, locale: enUS) }, ["−0.1", "0", "+0.1"])
        XCTAssertNil(ChartAxisScale.zeroCentered(values: []))
    }

    func testBodyWeightAxisHugsTheReadings() throws {
        let scale = try XCTUnwrap(ChartAxisScale.rounded(values: [70.45, 71.25, 71.9]))
        XCTAssertEqual([scale.min, scale.mid, scale.max], [70, 71, 72])
        XCTAssertEqual(scale.label(71, locale: enUS), "71")
    }

    func testRangeAlwaysContainsTheData() throws {
        for values in [[22_000.0, 48_596], [1_812, 2_640], [0.4, 0.9], [-1_180, 360], [158, 186]] {
            let scale = try XCTUnwrap(ChartAxisScale.rounded(values: values))
            XCTAssertLessThanOrEqual(scale.min, values.min()!)
            XCTAssertGreaterThanOrEqual(scale.max, values.max()!)
        }
    }

    func testSingleValueGetsARange() throws {
        let scale = try XCTUnwrap(ChartAxisScale.rounded(values: [70]))
        XCTAssertLessThan(scale.min, 70)
        XCTAssertGreaterThan(scale.max, 70)
        let zero = try XCTUnwrap(ChartAxisScale.rounded(values: [0]))
        XCTAssertEqual(zero.min, 0)
        XCTAssertGreaterThan(zero.max, 0)
    }

    func testNoValuesHaveNoScale() {
        XCTAssertNil(ChartAxisScale.rounded(values: []))
        XCTAssertNil(ChartAxisScale.rounded(values: [.nan]))
    }

    func testLabelsAreBareCompactNumbers() throws {
        let volume = try XCTUnwrap(ChartAxisScale.rounded(values: [22_000, 48_596]))
        XCTAssertEqual(volume.label(volume.max, locale: enUS), "60k")
        XCTAssertEqual(volume.label(volume.mid, locale: enUS), "40k")
        XCTAssertEqual(ChartAxisScale(min: 0, step: 25_000).label(0, locale: enUS), "0")
        XCTAssertEqual(ChartAxisScale(min: -10_000, step: 10_000).label(0, locale: enUS), "0")
        let energy = ChartAxisScale(min: 0, step: 1_000)
        XCTAssertEqual(energy.label(2_000, locale: enUS), "2,000")
        XCTAssertEqual(energy.label(0, locale: enUS), "0")
        let fractional = ChartAxisScale(min: 0, step: 2.5)
        XCTAssertEqual(fractional.label(2.5, locale: enUS), "2.5")
        XCTAssertEqual(fractional.label(5, locale: enUS), "5")
    }

    func testNarrowHighVolumeRangeDoesNotRepeatCompactTicks() throws {
        let scale = try XCTUnwrap(ChartAxisScale.rounded(values: [12_000, 12_025, 12_050]))
        XCTAssertEqual([scale.min, scale.mid, scale.max].map { scale.label($0, locale: enUS) },
                       ["12,000", "12,025", "12,050"])
    }

    func testRoundedQuarterStepAxesLabelActualTickValues() throws {
        for (values, labels) in [
            ([0.05, 0.45], ["0", "0.25", "0.5"]),
            ([-0.25, 0.2], ["−0.25", "0", "+0.25"]),
            ([0.005, 0.045], ["0", "0.025", "0.05"])
        ] {
            let scale = try XCTUnwrap(ChartAxisScale.rounded(values: values, includesZero: true))
            for distinguishesTicks in [false, true] {
                let actual = [scale.min, scale.mid, scale.max].map {
                    scale.label($0, locale: enUS, distinguishesTicks: distinguishesTicks)
                }
                XCTAssertEqual(actual, labels)
            }
        }
    }

    func testDurationAxesUseWholeMinuteTicksInTheValuesNotation() throws {
        let zero = try XCTUnwrap(ChartAxisScale.rounded(values: [0], format: .durationSeconds))
        XCTAssertEqual([zero.min, zero.mid, zero.max].map { zero.label($0) }, ["0:00", "1:00", "2:00"])
        // 26:30 to 35:00 per session, stored in seconds.
        let rowing = try XCTUnwrap(ChartAxisScale.rounded(values: [1_590, 1_800, 2_100], format: .durationSeconds))
        XCTAssertEqual(rowing.step.truncatingRemainder(dividingBy: 60), 0)
        XCTAssertLessThanOrEqual(rowing.min, 1_590)
        XCTAssertGreaterThanOrEqual(rowing.max, 2_100)
        XCTAssertEqual([rowing.min, rowing.mid, rowing.max].map { rowing.label($0) }, ["25:00", "30:00", "35:00"])

        let single = try XCTUnwrap(ChartAxisScale.rounded(values: [2_100], format: .durationSeconds))
        XCTAssertEqual(single.step.truncatingRemainder(dividingBy: 60), 0)
        XCTAssertLessThan(single.min, 2_100)
        XCTAssertGreaterThan(single.max, 2_100)

        let long = try XCTUnwrap(ChartAxisScale.rounded(values: [3_000, 11_000], format: .durationSeconds))
        XCTAssertEqual(long.step.truncatingRemainder(dividingBy: 60), 0)
        XCTAssertEqual(
            [long.min, long.mid, long.max].map { long.label($0) }, ["0:00:00", "2:00:00", "4:00:00"],
            "Once the axis reaches an hour, every label is h:mm:ss"
        )
        XCTAssertEqual(ChartAxisScale(min: 0, step: 1_800, format: .durationSeconds).label(1_800), "0:30:00")
        XCTAssertEqual(ChartAxisScale(min: 0, step: 1_800, format: .durationSeconds).label(3_600), "1:00:00")
        XCTAssertEqual(ChartAxisScale(min: 0, step: 60, format: .durationSeconds).label(0), "0:00")
        XCTAssertEqual(ChartAxisScale.rounded(values: [1_590, 2_100])?.format, .number)
    }

    func testAxisCrossingZeroShowsSigns() throws {
        let net = try XCTUnwrap(ChartAxisScale.rounded(values: [-1_180, 360], includesZero: true))
        XCTAssertLessThan(net.min, 0)
        XCTAssertTrue(net.label(net.max, locale: enUS).hasPrefix("+"))
        XCTAssertTrue(net.label(net.min, locale: enUS).hasPrefix("−"))
        XCTAssertEqual(ChartAxisScale(min: -2_000, step: 2_000).label(0, locale: enUS), "0")
    }

    func testStartAlignedAxesPutBothFirstValuesAtTheSameHeight() throws {
        let volume = [3_500.0, 3_000, 2_800, 3_100, 4_000, 2_660]
        let estimate = [166.7, 169, 173.3, 175.5, 180, 172.7]
        let (left, right) = try XCTUnwrap(ChartAxisScale.startAligned(volume, estimate))
        for (scale, values) in [(left, volume), (right, estimate)] {
            XCTAssertLessThanOrEqual(scale.min, values.min()!)
            XCTAssertGreaterThanOrEqual(scale.max, values.max()!)
        }
        let leftHeight = (volume[0] - left.min) / (left.max - left.min)
        let rightHeight = (estimate[0] - right.min) / (right.max - right.min)
        XCTAssertEqual(leftHeight, rightHeight, accuracy: 1e-9)
        XCTAssertFalse(left.label(left.max, locale: enUS).contains("."))
    }

    func testProgressAlignmentUsesTheFirstSharedSessionNotTheFirstReadingOnEachAxis() throws {
        let early = Date(timeIntervalSince1970: 3600)
        let middle = early.addingTimeInterval(3600)
        let later = middle.addingTimeInterval(3600)
        let volume = [(early, 300.0), (later, 500.0)]
        let estimate = [(middle, 75.0), (later, 80.0)]
        let aligned = try XCTUnwrap(ChartAxisScale.sharedDateAligned(
            [300, 500], [75, 80], firstReadings: volume, secondReadings: estimate
        ))
        XCTAssertEqual(aligned.day, later)
        func height(_ value: Double, _ scale: ChartAxisScale) -> Double { (value - scale.min) / (scale.max - scale.min) }
        XCTAssertEqual(height(500, aligned.left), height(80, aligned.right), accuracy: 1e-9)
        XCTAssertNil(ChartAxisScale.sharedDateAligned(
            [300], [75], firstReadings: [(early, 300)], secondReadings: [(middle, 75)]
        ))
    }

    func testStartAlignedHandlesAFlatSeriesAndMissingData() throws {
        let (weight, fat) = try XCTUnwrap(ChartAxisScale.startAligned([70, 70], [13.2, 12.6, 12.9]))
        XCTAssertLessThan(weight.min, 70)
        XCTAssertGreaterThan(weight.max, 70)
        XCTAssertEqual((70 - weight.min) / (weight.max - weight.min), (13.2 - fat.min) / (fat.max - fat.min), accuracy: 1e-9)
        XCTAssertNil(ChartAxisScale.startAligned([], [1, 2]))
    }
}
