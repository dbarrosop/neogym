import NeoGymKit
import SwiftUI

struct TimeSeriesChartView: View {
    let series: [TimeSeriesChartSeries]
    var maxRenderedPoints = 64
    /// Every point gets a dot; past this many the dots shrink so a long line
    /// doesn't blur.
    var maxPointMarkers = 31
    var showsAxes = true
    var showsLegend = true
    /// Summary cards label only the first and last dates.
    var showsMiddleDate = true
    var emptyMessage = "No data in this range."
    var accessibilityLabel = "Time series chart"
    var accessibilityValue: String?
    var localDatePlot: LocalDatePlot?

    @ScaledMetric(relativeTo: .caption2) private var dateAxisWidth = 54.0
    @State private var selectedPointID: String?
    @State private var visibilityState = ChartSeriesVisibilityState()

    var candidateSeries: [TimeSeriesChartSeries] {
        series.filter { !$0.points.isEmpty }
    }

    var effectiveVisibleSeries: [TimeSeriesChartSeries] {
        let visibleIDs = Set(visibilityState.visibleIDs(among: candidateSeries.map(\.id)))
        return candidateSeries.filter { visibleIDs.contains($0.id) }
    }

    private var allPoints: [TimeSeriesChartDataPoint] {
        effectiveVisibleSeries.flatMap(\.points)
    }

    private var visiblePointIdentity: [String] {
        effectiveVisibleSeries.flatMap { singleSeries in
            singleSeries.points.map { point in "\(singleSeries.id)-\(point.id)" }
        }
    }

    var body: some View {
        if candidateSeries.isEmpty {
            Text(emptyMessage)
                .font(.subheadline)
                .foregroundColor(NeoGymTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: localDatePlot == nil ? 180 : 48)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                accessiblePlot
                if localDatePlot != nil, let selectionText {
                    Text(selectionText)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(NeoGymTheme.textSecondary)
                        .accessibilityHidden(true)
                }
                if showsLegend {
                    legend
                }
            }
            .onChange(of: visiblePointIdentity) { _, _ in selectedPointID = nil }
            .onChange(of: localDatePlot?.days) { _, _ in selectedPointID = nil }
        }
    }

    @ViewBuilder
    private var accessiblePlot: some View {
        let plot = GeometryReader { proxy in chartBody(size: proxy.size) }
            .frame(height: localDatePlot?.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(accessibilityLabel))
        if localDatePlot?.inspectedDay != nil {
            plot.accessibilityValue(Text(accessibilityValue ?? defaultAccessibilityValue))
                .accessibilityHint("Use the comparison date control to inspect both plots.")
        } else if localDatePlot != nil {
            plot.accessibilityValue(Text(selectionText ?? datePlotAccessibilitySummary))
                .accessibilityHint("Swipe up or down to inspect measurements by date.")
                .accessibilityAdjustableAction(adjustSelection)
        } else {
            plot.accessibilityValue(Text(accessibilityValue ?? defaultAccessibilityValue))
        }
    }

    private func chartBody(size: CGSize) -> some View {
        let leftAxis = axisDescriptor(for: .left)
        let rightAxis = axisDescriptor(for: .right)
        let axisWidth = localDatePlot == nil ? 42 : min(dateAxisWidth, size.width * 0.27)
        let leftAxisWidth = showsAxes && leftAxis != nil ? axisWidth : 0
        let rightAxisWidth = showsAxes && rightAxis != nil ? axisWidth : 0
        let xAxisHeight: CGFloat = showsAxes ? 24 : 0
        let axisSpacing: CGFloat = showsAxes ? 8 : 0
        let axisCount = [leftAxis, rightAxis].compactMap { $0 }.count
        let horizontalAxisSpacing = axisSpacing * CGFloat(axisCount)
        let plotWidth = max(size.width - leftAxisWidth - rightAxisWidth - horizontalAxisSpacing, 1)
        let plotHeight = max(size.height - xAxisHeight - (localDatePlot != nil && showsAxes ? 4 : 0), 1)

        return HStack(alignment: .top, spacing: axisSpacing) {
            if showsAxes, let leftAxis {
                yAxisLabels(for: leftAxis)
                    .frame(width: leftAxisWidth, height: plotHeight)
            }

            VStack(spacing: 4) {
                plotArea(size: CGSize(width: plotWidth, height: plotHeight), zeroScale: leftAxis?.scale)
                    .frame(width: plotWidth, height: plotHeight)
                if showsAxes {
                    xAxisLabels
                        .frame(width: plotWidth, height: xAxisHeight)
                }
            }

            if showsAxes, let rightAxis {
                yAxisLabels(for: rightAxis)
                    .frame(width: rightAxisWidth, height: plotHeight)
            }
        }
    }

    /// Points sit this far inside the plot, so the axis top and bottom
    /// values (and their grid lines) are not clipped.
    private static let plotInset: CGFloat = 10

    /// No chart border: one separator-colour grid line per axis label
    /// (bottom, middle, top).
    private func chartGrid(size: CGSize) -> some View {
        Path { path in
            let inset = Self.plotInset
            for y in [inset, size.height / 2, size.height - inset] {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(NeoGymTheme.separator, lineWidth: NeoGymTheme.hairline)
    }

    private func zeroLine(scale: ChartAxisScale, size: CGSize) -> some View {
        let zeroY = Self.plotInset + CGFloat(1 + scale.min / (scale.max - scale.min)) * (size.height - 2 * Self.plotInset)
        return Path { path in
            path.move(to: CGPoint(x: 0, y: zeroY))
            path.addLine(to: CGPoint(x: size.width, y: zeroY))
        }
        .stroke(NeoGymTheme.textTertiary, style: StrokeStyle(lineWidth: NeoGymTheme.hairline, dash: [3, 3]))
    }

    private func plotArea(size: CGSize, zeroScale: ChartAxisScale?) -> some View {
        ZStack(alignment: .topLeading) {
            if showsAxes {
                chartGrid(size: size)
                if localDatePlot?.showsZero == true, let zeroScale {
                    zeroLine(scale: zeroScale, size: size)
                }
            }
            ForEach(effectiveVisibleSeries) { singleSeries in
                seriesLayer(singleSeries, size: size)
            }
            if let plot = localDatePlot, let day = plot.inspectedDay {
                let cursor = plotX(fraction: dateFraction(day, in: plot.days, calendar: AppClock.calendar), width: size.width)
                Path { path in
                    path.move(to: CGPoint(x: cursor, y: 0))
                    path.addLine(to: CGPoint(x: cursor, y: size.height))
                }
                .stroke(NeoGymTheme.textSecondary, lineWidth: 1)
            } else {
                if let selectedPointID, let point = plottedPoints(size: size).first(where: { $0.id == selectedPointID }) {
                    selectedPointLayer(point, size: size)
                }
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(selectionGesture(size: size))
            }
        }
    }

    private func seriesLayer(_ singleSeries: TimeSeriesChartSeries, size: CGSize) -> some View {
        let plotted = plottedPoints(for: singleSeries, size: size)
        let partial = plotted.filter(\.point.isPartial)
        let complete = plotted.filter { !$0.point.isPartial }
        let isReadings = singleSeries.style == .readings
        let hideAverageDots = localDatePlot != nil && localDatePlot?.inspectedDay == nil && singleSeries.isRollingAverage
        // Every reading gets a dot (missing days are joined with a straight
        // line); dots shrink on long lines.
        let markerSize: CGFloat = plotted.count > maxPointMarkers ? 3.6 : (isReadings ? 5 : 6)

        return Path { path in
            guard let first = complete.first else { return }
            path.move(to: first.position)
            var previous = first.point.segment
            for point in complete.dropFirst() {
                if previous == point.point.segment {
                    path.addLine(to: point.position)
                } else {
                    path.move(to: point.position)
                }
                previous = point.point.segment
            }
        }
        .stroke(
            singleSeries.color.opacity(isReadings ? 0.5 : 1),
            style: StrokeStyle(lineWidth: isReadings ? 1.5 : 2.5, lineCap: .round, lineJoin: .round)
        )
        .overlay {
            // A partial period (today, this week) joins with a dashed segment.
            if let last = complete.last {
                Path { path in
                    for point in partial {
                        path.move(to: last.position)
                        path.addLine(to: point.position)
                    }
                }
                .stroke(singleSeries.color.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))
            }
            ForEach(hideAverageDots && complete.count > 1 ? [] : complete) { plottedPoint in
                Circle()
                    .fill(singleSeries.color.opacity(isReadings ? 0.85 : 1))
                    .frame(width: markerSize, height: markerSize)
                    .position(plottedPoint.position)
            }
            ForEach(partial) { plottedPoint in
                Circle()
                    .fill(NeoGymTheme.surface)
                    .overlay(Circle().stroke(singleSeries.color, lineWidth: 1.5))
                    .frame(width: 6, height: 6)
                    .position(plottedPoint.position)
            }
        }
    }

    private func selectedPointLayer(_ plottedPoint: PlottedChartPoint, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: plottedPoint.position.x, y: 0))
                path.addLine(to: CGPoint(x: plottedPoint.position.x, y: size.height))
            }
            .stroke(plottedPoint.color.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            Circle()
                .fill(plottedPoint.color)
                .frame(width: 10, height: 10)
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .position(plottedPoint.position)

            if localDatePlot == nil {
                selectedPointCallout(plottedPoint, size: size)
            }
        }
        .allowsHitTesting(false)
    }

    private func selectedPointCallout(_ plottedPoint: PlottedChartPoint, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(plottedPoint.color).frame(width: 6, height: 6)
                Text(plottedPoint.point.isPartial ? "\(plottedPoint.seriesName) · so far" : plottedPoint.seriesName)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(NeoGymTheme.textSecondary)
            }
            Text(plottedPoint.formattedValue)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(NeoGymTheme.text)
            Text(timeSeriesChartCalloutDateFormatter.string(from: plottedPoint.point.date))
                .font(.caption2)
                .foregroundColor(NeoGymTheme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .cardSurface(
            cornerRadius: NeoGymTheme.radiusSM,
            fill: NeoGymTheme.inset,
            stroke: NeoGymTheme.separator
        )
        .position(calloutPosition(for: plottedPoint.position, size: size))
    }

    private func calloutPosition(for point: CGPoint, size: CGSize) -> CGPoint {
        let xPosition = min(max(point.x, 72), max(size.width - 72, 72))
        let yOffset: CGFloat = point.y > 74 ? -54 : 54
        let yPosition = min(max(point.y + yOffset, 38), max(size.height - 38, 38))
        return CGPoint(x: xPosition, y: yPosition)
    }

    private func plottedPoints(for singleSeries: TimeSeriesChartSeries, size: CGSize) -> [PlottedChartPoint] {
        let sampledPoints = sampled(singleSeries.points, maxCount: maxRenderedPoints)
        let positions = normalizedPoints(sampledPoints, series: singleSeries, size: size)

        return zip(sampledPoints, positions).map { point, position in
            PlottedChartPoint(
                id: "\(singleSeries.id)-\(point.id)",
                seriesName: singleSeries.name,
                color: singleSeries.color,
                point: point,
                formattedValue: singleSeries.valueFormatter(point.value),
                position: position
            )
        }
    }

    private func plottedPoints(size: CGSize) -> [PlottedChartPoint] {
        effectiveVisibleSeries.flatMap { plottedPoints(for: $0, size: size) }
    }

    private func selectionGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                selectedPointID = nearestPoint(to: value.location, size: size)?.id
            }
    }

    private func nearestPoint(to location: CGPoint, size: CGSize) -> PlottedChartPoint? {
        let points = plottedPoints(size: size)
        guard let nearest = points.min(by: {
            distanceSquared($0.position, location) < distanceSquared($1.position, location)
        }) else {
            return nil
        }

        return distanceSquared(nearest.position, location) <= 36 * 36 ? nearest : nil
    }

    private func distanceSquared(_ left: CGPoint, _ right: CGPoint) -> CGFloat {
        let dx = left.x - right.x
        let dy = left.y - right.y
        return dx * dx + dy * dy
    }

    private func dateFraction(_ day: Date, in days: ClosedRange<Date>, calendar: Calendar) -> Double {
        let first = DateOnly.dayOrdinal(days.lowerBound, calendar: calendar) ?? 0
        let last = DateOnly.dayOrdinal(days.upperBound, calendar: calendar) ?? first
        let current = DateOnly.dayOrdinal(day, calendar: calendar) ?? first
        return first == last ? 0.5 : Double(current - first) / Double(max(last - first, 1))
    }

    private func plotX(fraction: Double, width: CGFloat) -> CGFloat {
        Self.plotInset + CGFloat(fraction) * max(width - Self.plotInset * 2, 1)
    }

    private func normalizedPoints(
        _ points: [TimeSeriesChartDataPoint],
        series: TimeSeriesChartSeries,
        size: CGSize
    ) -> [CGPoint] {
        guard !points.isEmpty else { return [] }
        let dateDomain = localDatePlot?.days
        let calendar = AppClock.calendar
        let observationTimes = dateDomain == nil ? allPoints.map { $0.date.timeIntervalSince1970 } : []
        let minX = observationTimes.min() ?? 0
        let maxX = observationTimes.max() ?? minX
        let scale = axisDescriptor(for: series.axis)?.scale
            ?? ChartAxisScale.rounded(
                values: series.points.map(\.value), includesZero: series.includesZero, format: series.axisFormat
            )
            ?? ChartAxisScale(min: points[0].value - 1, step: 1)
        let horizontalSpan = max(maxX - minX, 1)
        let verticalSpan = max(scale.max - scale.min, 0.000_001)
        let inset = Self.plotInset
        let height = max(size.height - inset * 2, 1)

        return points.map { point in
            let fraction = dateDomain.map { dateFraction(point.date, in: $0, calendar: calendar) }
                ?? (point.date.timeIntervalSince1970 - minX) / horizontalSpan
            let xPosition = plotX(fraction: fraction, width: size.width)
            let yRatio = (point.value - scale.min) / verticalSpan
            let yPosition = inset + CGFloat(1 - yRatio) * height
            return CGPoint(x: xPosition, y: yPosition)
        }
    }

    private func sampled(_ points: [TimeSeriesChartDataPoint], maxCount: Int) -> [TimeSeriesChartDataPoint] {
        guard maxCount > 1, points.count > maxCount else { return points }
        let lastIndex = points.count - 1
        let step = Double(lastIndex) / Double(maxCount - 1)
        var lastChosenIndex = -1
        var sampledPoints: [TimeSeriesChartDataPoint] = []

        for bucket in 0..<maxCount {
            let index = min(lastIndex, Int((Double(bucket) * step).rounded()))
            guard index != lastChosenIndex else { continue }
            sampledPoints.append(points[index])
            lastChosenIndex = index
        }

        if sampledPoints.last?.id != points.last?.id {
            sampledPoints.append(points[lastIndex])
        }
        return sampledPoints
    }

    private func yAxisLabels(for axis: ChartAxisDescriptor) -> some View {
        // Each label is centred on its grid line (see `chartGrid`).
        GeometryReader { proxy in
            let inset = Self.plotInset
            let rows: [(Double, CGFloat)] = [
                (axis.scale.max, inset),
                (axis.scale.mid, proxy.size.height / 2),
                (axis.scale.min, proxy.size.height - inset)
            ]
            ForEach(rows, id: \.1) { value, y in
                let label = axis.scale.label(value, distinguishesTicks: localDatePlot != nil)
                let unit = localDatePlot?.units[axis.axis]
                Text(value == axis.scale.max && unit != nil ? "\(label) \(unit ?? "")" : label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: proxy.size.width, alignment: axis.axis == .left ? .trailing : .leading)
                    .position(x: proxy.size.width / 2, y: y)
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(NeoGymTheme.textSecondary)
    }

    @ViewBuilder
    private var xAxisLabels: some View {
        if let days = localDatePlot?.days {
            HStack {
                if days.lowerBound == days.upperBound { Spacer() }
                Text(dateLabel(days.lowerBound))
                Spacer(minLength: 4)
                if days.lowerBound != days.upperBound { Text(dateLabel(days.upperBound)) }
            }
            .padding(.horizontal, Self.plotInset)
            .font(.caption2)
            .foregroundStyle(NeoGymTheme.textSecondary)
        } else {
            observationDateLabels
        }
    }

    private var observationDateLabels: some View {
        let sortedPoints = allPoints.sorted { $0.date < $1.date }
        return HStack(alignment: .top) {
            Text(sortedPoints.first.map { timeSeriesChartAxisDateFormatter.string(from: $0.date) } ?? "")
            Spacer(minLength: 4)
            if showsMiddleDate, sortedPoints.count > 2 {
                Text(timeSeriesChartAxisDateFormatter.string(from: sortedPoints[sortedPoints.count / 2].date))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(sortedPoints.last.map { timeSeriesChartAxisDateFormatter.string(from: $0.date) } ?? "")
        }
        .font(.caption2)
        .foregroundColor(NeoGymTheme.textSecondary)
    }

    private var legend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(candidateSeries) { singleSeries in
                    legendButton(for: singleSeries)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
        }
        .accessibilityElement(children: .contain)
    }

    private func legendButton(for singleSeries: TimeSeriesChartSeries) -> some View {
        let isEffectivelyVisible = effectiveVisibleSeries.contains { $0.id == singleSeries.id }

        return Button {
            visibilityState.toggle(singleSeries.id, among: candidateSeries.map(\.id))
            selectedPointID = nil
        } label: {
            HStack(spacing: 6) {
                LegendSwatch(color: singleSeries.color, style: singleSeries.style)
                    .opacity(isEffectivelyVisible ? 1 : 0.35)
                Text(singleSeries.name)
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundColor(isEffectivelyVisible ? NeoGymTheme.textSecondary : NeoGymTheme.textSecondary.opacity(0.55))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(singleSeries.name) series"))
        .accessibilityValue(Text(isEffectivelyVisible ? "Visible" : "Hidden"))
        .accessibilityHint(Text(isEffectivelyVisible ? "Double-tap to hide this series." : "Double-tap to show this series."))
        .accessibilityAddTraits(isEffectivelyVisible ? .isSelected : [])
    }

    /// Two measures on left and right axes start at the same height
    /// (`ChartAxisScale.startAligned`); a single axis gets rounded labels.
    private func axisDescriptor(for axis: TimeSeriesChartAxis) -> ChartAxisDescriptor? {
        let axisSeries = effectiveVisibleSeries.filter { $0.axis == axis }
        guard !axisSeries.isEmpty else { return nil }
        let other: TimeSeriesChartAxis = axis == .left ? .right : .left
        if localDatePlot?.alignAveragesOnSharedDay == true {
            if let aligned = alignedAverages {
                return ChartAxisDescriptor(axis: axis, scale: axis == .left ? aligned.left : aligned.right)
            }
        } else if effectiveVisibleSeries.contains(where: { $0.axis == other }),
                  let (left, right) = ChartAxisScale.startAligned(dateOrderedValues(on: .left), dateOrderedValues(on: .right)) {
            return ChartAxisDescriptor(axis: axis, scale: axis == .left ? left : right)
        }
        let values = axisSeries.flatMap { $0.points.map(\.value) }
        let isDuration = axisSeries.allSatisfy { $0.axisFormat == .durationSeconds }
        guard let scale = ChartAxisScale.rounded(
            values: values,
            includesZero: axisSeries.contains(where: \.includesZero),
            format: isDuration ? .durationSeconds : .number
        ) else { return nil }
        return ChartAxisDescriptor(axis: axis, scale: scale)
    }

}

private extension TimeSeriesChartView {
    var alignedAverages: (left: ChartAxisScale, right: ChartAxisScale, day: Date)? {
        func averages(_ axis: TimeSeriesChartAxis) -> [(day: Date, value: Double)] {
            effectiveVisibleSeries.first { $0.axis == axis && $0.isRollingAverage }?.points.map { ($0.date, $0.value) } ?? []
        }
        return ChartAxisScale.sharedDateAligned(
            dateOrderedValues(on: .left), dateOrderedValues(on: .right),
            firstAverage: averages(.left), secondAverage: averages(.right), minimumStep: 0.1
        )
    }

    func dateLabel(_ date: Date) -> String {
        DateOnly.formatShort(DateOnly.formatLocalISO(date))
    }

    var datePlotAccessibilitySummary: String {
        guard let plot = localDatePlot else { return defaultAccessibilityValue }
        let axes = [(.left, "Left"), (.right, "Right")].compactMap { (axis: TimeSeriesChartAxis, side: String) in
            plot.units[axis].map { "\(side) axis: \($0 == "pp" ? "percentage points" : $0 == "%" ? "percent" : $0)." }
        }
        let first = DateOnly.formatLong(DateOnly.formatLocalISO(plot.days.lowerBound))
        let last = DateOnly.formatLong(DateOnly.formatLocalISO(plot.days.upperBound))
        let range = first == last ? "\(first)." : "\(first) to \(last)."
        let note: String
        if plot.showsZero {
            note = "Dashed zero line. Gaps mean no comparison; isolated points can use a single reading in a week."
        } else if plot.alignAveragesOnSharedDay && plot.units[.right] != nil {
            note = alignedAverages.map { "The averages align on \(dateLabel($0.day))." } ?? "No shared observation date."
        } else {
            note = ""
        }
        return ([range] + axes + [note, defaultAccessibilityValue]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    var inspectionPoints: [(id: String, series: TimeSeriesChartSeries, point: TimeSeriesChartDataPoint)] {
        effectiveVisibleSeries.flatMap { series in
            sampled(series.points, maxCount: maxRenderedPoints).map { point in ("\(series.id)-\(point.id)", series, point) }
        }.sorted { $0.point.date < $1.point.date }
    }

    var selectionText: String? {
        guard let selectedPointID, let match = inspectionPoints.first(where: { $0.id == selectedPointID }) else { return nil }
        return [dateLabel(match.point.date), match.series.name, match.series.valueFormatter(match.point.value), match.point.detail]
            .compactMap { $0 }.joined(separator: " · ")
    }

    func adjustSelection(_ direction: AccessibilityAdjustmentDirection) {
        let ids = inspectionPoints.map(\.id)
        guard let first = ids.first, let last = ids.last else { return }
        let current = ids.firstIndex { $0 == selectedPointID }
        switch direction {
        case .increment:
            selectedPointID = current.map { ids[min($0 + 1, ids.count - 1)] } ?? first
        case .decrement:
            if let current {
                selectedPointID = current > 0 ? ids[current - 1] : nil
            } else {
                selectedPointID = last
            }
        @unknown default:
            break
        }
    }

    func dateOrderedValues(on axis: TimeSeriesChartAxis) -> [Double] {
        effectiveVisibleSeries.filter { $0.axis == axis }
            .flatMap(\.points)
            .sorted { $0.date < $1.date }
            .map(\.value)
    }
}

/// A legend key drawn like its series: a solid bar for a line, a faint bar
/// with a dot for daily readings.
struct LegendSwatch: View {
    let color: Color
    var style: TimeSeriesChartSeriesStyle = .line

    var body: some View {
        switch style {
        case .line:
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 16, height: 3)
        case .readings:
            ZStack {
                Capsule().fill(color.opacity(0.5)).frame(width: 16, height: 2)
                Circle().fill(color).frame(width: 6, height: 6)
            }
            .frame(width: 16, height: 8)
        }
    }
}
