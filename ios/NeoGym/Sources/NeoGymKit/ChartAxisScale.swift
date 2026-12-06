import Foundation

/// How a value axis prints its labels: the same notation as the series'
/// values, callouts and spoken summary.
public enum ChartAxisValueFormat: Equatable, Sendable {
    /// Bare grouped numbers (`2,000`, `50k`); units live in the title and legend.
    case number
    /// Seconds, labelled m:ss (h:mm:ss past an hour) on whole-minute ticks
    /// (`20:00 · 30:00 · 40:00`), never raw seconds.
    case durationSeconds
}

/// A chart value axis with three labels (bottom, middle, top) on round
/// values, as in the unified design: `0 · 6 · 12`, `20k · 40k · 60k`,
/// `70 · 71 · 72`. Labels are bare numbers, units living in the chart's title
/// and legend, except durations, which use the values' m:ss notation.
public struct ChartAxisScale: Equatable, Sendable {
    /// The bottom of the axis.
    public let min: Double
    /// The distance between labels; the axis spans two steps.
    public let step: Double
    public let format: ChartAxisValueFormat

    public init(min: Double, step: Double, format: ChartAxisValueFormat = .number) {
        self.min = min
        self.step = step
        self.format = format
    }

    public var mid: Double { min + step }
    public var max: Double { min + 2 * step }

    /// The smallest rounded axis containing `values` (and zero when
    /// `includesZero`), or nil when there are no values. Durations step in
    /// whole minutes (1, 2, 5, 10, 15, 20, 30 or 60) or, past that, hours.
    public static func rounded(
        values: [Double],
        includesZero: Bool = false,
        format: ChartAxisValueFormat = .number
    ) -> ChartAxisScale? {
        let finite = values.filter(\.isFinite)
        guard var low = finite.min(), var high = finite.max() else { return nil }
        if includesZero {
            low = Swift.min(low, 0)
            high = Swift.max(high, 0)
        }
        if low == high {
            let padding = Swift.max(abs(low) * 0.05, 1)
            low = low >= 0 ? Swift.max(0, low - padding) : low - padding
            high += padding
        }
        var step = niceStep(atLeast: (high - low) / 2, format: format)
        var bottom = (low / step).rounded(.down) * step
        while bottom + 2 * step < high {
            step = niceStep(atLeast: step * 1.000_1, format: format)
            bottom = (low / step).rounded(.down) * step
        }
        return ChartAxisScale(min: bottom, step: step, format: format)
    }

    /// A signed scale whose middle tick is exactly zero, independent of the other axis.
    public static func zeroCentered(values: [Double]) -> ChartAxisScale? {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return nil }
        let limit = finite.reduce(0.1) { Swift.max($0, abs($1)) }
        let step = niceStep(atLeast: limit)
        return ChartAxisScale(min: -step, step: step)
    }

    /// Scales for two measures sharing a chart on left and right axes
    /// (exercise volume and Est. 1RM, weight and body fat): each fits its own
    /// data, and both first values sit at the same height so their movement
    /// can be compared. Values are in date order; the labels come out less
    /// round than `rounded` (4.8k · 3.7k · 2.6k).
    public static func startAligned(_ first: [Double], _ second: [Double]) -> (ChartAxisScale, ChartAxisScale)? {
        aligned(first, second, anchors: nil)
    }

    /// Fit all values on each axis, but align the two series on their earliest shared observation.
    /// Observations are ordered by date. No overlap means no alignment.
    public static func sharedDateAligned<Day: Hashable>(
        _ first: [Double], _ second: [Double],
        firstReadings: [(day: Day, value: Double)], secondReadings: [(day: Day, value: Double)],
        minimumStep: Double = 0
    ) -> (left: ChartAxisScale, right: ChartAxisScale, day: Day)? {
        let secondByDay = Dictionary(secondReadings.filter { $0.value.isFinite }.map { ($0.day, $0.value) }, uniquingKeysWith: { first, _ in first })
        for point in firstReadings where point.value.isFinite {
            if let match = secondByDay[point.day],
               let (left, right) = aligned(first, second, anchors: (point.value, match), minimumStep: minimumStep) {
                return (left, right, point.day)
            }
        }
        return nil
    }

    private static func aligned(
        _ first: [Double], _ second: [Double], anchors: (Double, Double)?, minimumStep: Double = 0
    ) -> (ChartAxisScale, ChartAxisScale)? {
        let firstValues = first.filter(\.isFinite)
        let secondValues = second.filter(\.isFinite)
        guard let firstStart = anchors?.0 ?? firstValues.first, let secondStart = anchors?.1 ?? secondValues.first else { return nil }
        let firstSpread = spread(firstValues, from: firstStart)
        let secondSpread = spread(secondValues, from: secondStart)
        // Where each start falls within its own data, averaged, keeps both
        // lines using most of the height.
        let natural = [firstSpread, secondSpread].compactMap { spread -> Double? in
            let total = spread.below + spread.above
            return total > 0 ? spread.below / total : nil
        }
        let average = natural.isEmpty ? 0.5 : natural.reduce(0, +) / Double(natural.count)
        let fraction = Swift.min(Swift.max(average, 0.1), 0.9)
        func scale(start: Double, spread: (below: Double, above: Double)) -> ChartAxisScale {
            var range = Swift.max(spread.below / fraction, spread.above / (1 - fraction))
            if range <= 0 { range = Swift.max(abs(start) * 0.1, 1) }
            range = Swift.max(range, 2 * minimumStep)
            return ChartAxisScale(min: start - fraction * range, step: range / 2)
        }
        return (scale(start: firstStart, spread: firstSpread), scale(start: secondStart, spread: secondSpread))
    }

    private static func spread(_ values: [Double], from start: Double) -> (below: Double, above: Double) {
        (start - (values.min() ?? start), (values.max() ?? start) - start)
    }

    /// The smallest 1, 2, 2.5 or 5 × 10ⁿ that is at least `value`.
    static func niceStep(atLeast value: Double) -> Double {
        guard value > 0, value.isFinite else { return 1 }
        let base = pow(10, (log10(value)).rounded(.down))
        let fraction = value / base
        let nice: Double = switch fraction {
        case ...1: 1
        case ...2: 2
        case ...2.5: 2.5
        case ...5: 5
        default: 10
        }
        return nice * base
    }

    private static func niceStep(atLeast value: Double, format: ChartAxisValueFormat) -> Double {
        switch format {
        case .number: niceStep(atLeast: value)
        case .durationSeconds: niceDurationStep(atLeast: value)
        }
    }

    /// A whole-minute duration step in seconds of at least `value`.
    static func niceDurationStep(atLeast value: Double) -> Double {
        let minutes: [Double] = [1, 2, 5, 10, 15, 20, 30, 60]
        if let step = minutes.map({ $0 * 60 }).first(where: { $0 >= value }) { return step }
        return niceStep(atLeast: value / 3_600) * 3_600
    }

    /// A rounded 2.5-family step needs one extra place (0.25, 0.025, …).
    /// Check the tick lattice too, so off-grid start-aligned axes retain their notation.
    private var roundedStepDecimals: Int {
        guard step > 0, step.isFinite else { return 0 }
        let exponent = floor(log10(step))
        let mantissa = step / pow(10, exponent)
        let gridIndex = min / step
        guard abs(mantissa - 2.5) < 1e-9,
              abs(gridIndex - gridIndex.rounded()) < 1e-9 else { return 0 }
        return Int(1 - exponent)
    }

    /// An axis label: grouped digits below 10,000 (`2,000`), thousands as
    /// `k` above (`50k`), and an explicit sign when the axis crosses zero
    /// (`+400`, `−1,200`). Durations read `35:00`, and every label reads
    /// h:mm:ss once the axis reaches an hour (`0:00:00 · 2:00:00 · 4:00:00`).
    public func label(_ value: Double, locale: Locale = .current, distinguishesTicks: Bool = false) -> String {
        if format == .durationSeconds {
            let seconds = Swift.max(value.rounded(), 0)
            if max >= 3_600, seconds < 3_600 {
                let whole = Int(seconds)
                return String(format: "0:%02d:%02d", whole / 60, whole % 60)
            }
            return CardioMetricsSchemaHelpers.formatSecondsAsDuration(seconds)
        }
        let magnitude = Swift.max(abs(min), abs(max))
        let snapped = abs(value) < step * 1e-6 ? 0 : value
        if snapped == 0 { return "0" }
        let digits: String
        if magnitude >= 10_000, step >= 100 {
            digits = (abs(snapped) / 1000).formatted(
                .number.precision(.fractionLength(0 ... 1)).grouping(.never).locale(locale)
            ) + "k"
        } else {
            // Start-aligned steps are not round: whole numbers from a step of 5.
            let decimals = step >= 5 || (step >= 1 && step.rounded() == step) ? 0 : (step >= 0.1 ? 1 : 2)
            let distinctPlaces = distinguishesTicks && step > 0 && step.isFinite ? Int(ceil(-log10(step))) : 0
            let precision = Swift.min(20, Swift.max(decimals, roundedStepDecimals, distinctPlaces))
            digits = abs(snapped).formatted(.number.precision(.fractionLength(0 ... precision)).locale(locale))
        }
        if snapped < 0 { return "−" + digits }
        if snapped > 0, min < 0 { return "+" + digits }
        return digits
    }
}
