import NeoGymKit
import SwiftUI
import UIKit

struct TimeSeriesChartView: View {
    let series: [TimeSeriesChartSeries]
    var maxRenderedPoints = 64
    /// Every point gets a dot; past this many the dots shrink so a long line
    /// doesn't blur.
    var maxPointMarkers = 31
    var plotHeight: CGFloat = 194
    var allowsSeriesToggling = true
    /// Summary cards label only the first and last dates.
    var showsMiddleDate = true
    var showsSessionTime = false
    /// Use a symmetric scale on each visible axis and show one shared reference line.
    var centerZero = false
    var emptyMessage = "No data in this range."
    var accessibilityLabel = "Time series chart"
    var accessibilityValue: String?
    var localDatePlot: LocalDatePlot?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption2) private var scaledAxisWidth = 54.0
    @ScaledMetric(relativeTo: .caption2) private var scaledPlotInset = 10.0
    @State private var inspectedDateOverride: Date?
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

    private var selectedDate: Date? {
        let dates = inspectionDates
        if let inspectedDateOverride, dates.contains(inspectedDateOverride) { return inspectedDateOverride }
        return dates.last
    }

    private func select(_ date: Date?, latest: Date?) {
        let override = date == latest ? nil : date
        if override != inspectedDateOverride { inspectedDateOverride = override }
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
                inspectionReadout
            }
            .onChange(of: inspectionDates) { _, dates in
                if let inspectedDateOverride,
                   dates.last == inspectedDateOverride || !dates.contains(inspectedDateOverride) {
                    self.inspectedDateOverride = nil
                }
            }
        }
    }

    private var accessiblePlot: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in chartBody(size: proxy.size) }
                .frame(height: (localDatePlot?.height ?? plotHeight) + 3 * (verticalPlotInset - Self.plotInset))
            if usesExpandedDateLabels, let dates = dateCaptionRange {
                expandedDateLabels(dates)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityValue(Text(inspectionAccessibilityValue))
        .accessibilityCustomContent("Trend summary", accessibilityValue ?? defaultAccessibilityValue)
        .accessibilityHint("Swipe up or down to inspect values by date.")
        .accessibilityAdjustableAction(adjustSelection)
    }

    private func chartBody(size: CGSize) -> some View {
        let leftAxis = axisDescriptor(for: .left)
        let rightAxis = axisDescriptor(for: .right)
        let leftWidth = axisWidth(leftAxis, available: size.width)
        let rightWidth = axisWidth(rightAxis, available: size.width)
        let showsInlineDates = !usesExpandedDateLabels
        let axisSpacing: CGFloat = 8
        let axisCount = [leftAxis, rightAxis].compactMap { $0 }.count
        let plotWidth = max(size.width - leftWidth - rightWidth - axisSpacing * CGFloat(axisCount), 1)
        let plotHeight = max(size.height - (showsInlineDates ? 28 : 0), 1)

        return HStack(alignment: .top, spacing: axisSpacing) {
            if let leftAxis {
                yAxisLabels(for: leftAxis)
                    .frame(width: leftWidth, height: plotHeight)
            }
            VStack(spacing: 4) {
                plotArea(
                    size: CGSize(width: plotWidth, height: plotHeight),
                    zeroScale: centerZero ? (leftAxis ?? rightAxis)?.scale : nil
                )
                .frame(width: plotWidth, height: plotHeight)
                if showsInlineDates {
                    xAxisLabels(width: plotWidth)
                }
            }
            if let rightAxis {
                yAxisLabels(for: rightAxis)
                    .frame(width: rightWidth, height: plotHeight)
            }
        }
    }

    /// Points sit this far inside the plot, so the axis top and bottom
    /// values (and their grid lines) are not clipped.
    private static let plotInset: CGFloat = 10

    private var usesExpandedDateLabels: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    /// Give large tick labels room above/below their grid lines and grow the plot with the font.
    private var verticalPlotInset: CGFloat {
        usesExpandedDateLabels ? max(Self.plotInset, scaledPlotInset) : Self.plotInset
    }

    /// The dashed zero line replaces, rather than overlays, the middle grid line.
    private func chartGrid(size: CGSize, hasZeroLine: Bool) -> some View {
        Path { path in
            let inset = verticalPlotInset
            let positions = hasZeroLine ? [inset, size.height - inset] : [inset, size.height / 2, size.height - inset]
            for position in positions {
                path.move(to: CGPoint(x: 0, y: position))
                path.addLine(to: CGPoint(x: size.width, y: position))
            }
        }
        .stroke(NeoGymTheme.separator, lineWidth: NeoGymTheme.hairline)
    }

    private func zeroLine(scale: ChartAxisScale, size: CGSize) -> some View {
        let zeroY = yPosition(value: 0, scale: scale, height: size.height)
        return Path { path in
            path.move(to: CGPoint(x: 0, y: zeroY))
            path.addLine(to: CGPoint(x: size.width, y: zeroY))
        }
        .stroke(NeoGymTheme.textTertiary, style: StrokeStyle(lineWidth: NeoGymTheme.hairline, dash: [3, 3]))
    }

    private func plotArea(size: CGSize, zeroScale: ChartAxisScale?) -> some View {
        let horizontal = horizontalScale(width: size.width)
        let dates = inspectionDates
        func inspect(at position: CGFloat) {
            select(nearestDate(to: position, among: dates, horizontal: horizontal), latest: dates.last)
        }
        return ZStack(alignment: .topLeading) {
            chartGrid(size: size, hasZeroLine: zeroScale != nil)
            if let zeroScale {
                zeroLine(scale: zeroScale, size: size)
            }
            ForEach(effectiveVisibleSeries) { singleSeries in
                seriesLayer(singleSeries, size: size, horizontal: horizontal)
            }
            if let selectedDate, !selectedReadings.isEmpty {
                inspectionGuide(x: horizontal(selectedDate), size: size, horizontal: horizontal)
            }
            Color.clear
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { inspect(at: $0.location.x) })
                .gesture(ChartScrubGesture(onMove: inspect(at:)))
                .onContinuousHover { phase in
                    if case let .active(location) = phase { inspect(at: location.x) }
                }
        }
    }

    @ViewBuilder
    private func seriesLayer(_ series: TimeSeriesChartSeries, size: CGSize, horizontal: (Date) -> CGFloat) -> some View {
        let points = sampled(series.points, maxCount: maxRenderedPoints)
        if series.style == .bar, let scale = axisDescriptor(for: series.axis)?.scale {
            let bottom = yPosition(value: 0, scale: scale, height: size.height)
            let width = min(36, max(2, (size.width - 2 * Self.plotInset) / CGFloat(points.count) * 0.6))
            ForEach(plottedPoints(points, series: series, size: size, horizontal: horizontal)) { bar in
                let height = max(1, abs(bottom - bar.position.y))
                RoundedRectangle(cornerRadius: 3)
                    .fill(bar.color)
                    .frame(width: width, height: height)
                    .position(x: bar.position.x, y: (bar.position.y + bottom) / 2)
            }
        } else {
            lineLayer(series, plotted: plottedPoints(points, series: series, size: size, horizontal: horizontal))
        }
    }

    private func lineLayer(_ singleSeries: TimeSeriesChartSeries, plotted: [PlottedChartPoint]) -> some View {
        let partial = plotted.filter(\.point.isPartial)
        let complete = plotted.filter { !$0.point.isPartial }
        let isReadings = singleSeries.style == .readings
        // Body Trend already marks the raw readings. A standalone average still needs dots.
        let hasDailyMarkers = effectiveVisibleSeries.contains { $0.style == .readings && $0.axis == singleSeries.axis }
        let hidesAverageDots = localDatePlot != nil && singleSeries.isRollingAverage && hasDailyMarkers && complete.count > 1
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
            ForEach(hidesAverageDots ? [] : complete) { plottedPoint in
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

    private func inspectionGuide(x position: CGFloat, size: CGSize, horizontal: @escaping (Date) -> CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: position, y: verticalPlotInset))
                path.addLine(to: CGPoint(x: position, y: size.height - verticalPlotInset))
            }
            .stroke(NeoGymTheme.textTertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ForEach(selectedReadings) { reading in
                if let marker = plottedPoints([reading.point], series: reading.series, size: size, horizontal: horizontal).first {
                    Circle()
                        .fill(marker.point.isPartial ? NeoGymTheme.surface : marker.color)
                        .overlay(Circle().strokeBorder(marker.point.isPartial ? marker.color : NeoGymTheme.surface, lineWidth: 1.5))
                        .frame(width: 8, height: 8)
                        .position(marker.position)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func plottedPoints(
        _ points: [TimeSeriesChartDataPoint], series: TimeSeriesChartSeries, size: CGSize, horizontal: (Date) -> CGFloat
    ) -> [PlottedChartPoint] {
        guard let scale = axisDescriptor(for: series.axis)?.scale else { return [] }
        return points.map { point in
            PlottedChartPoint(
                id: "\(series.id)-\(point.id)", color: series.color, point: point,
                position: CGPoint(x: horizontal(point.date), y: yPosition(value: point.value, scale: scale, height: size.height))
            )
        }
    }

    private func yPosition(value: Double, scale: ChartAxisScale, height: CGFloat) -> CGFloat {
        let ratio = (value - scale.min) / max(scale.max - scale.min, 0.000_001)
        return verticalPlotInset + CGFloat(1 - ratio) * max(height - verticalPlotInset * 2, 1)
    }

    private func horizontalScale(width: CGFloat) -> (Date) -> CGFloat {
        let inset = Self.plotInset
        let innerWidth = max(width - inset * 2, 1)
        if effectiveVisibleSeries.contains(where: { $0.style == .bar }) {
            let dates = inspectionDates
            let indices = Dictionary(uniqueKeysWithValues: dates.enumerated().map { ($0.element, $0.offset) })
            return { date in
                inset + innerWidth * (CGFloat(indices[date, default: 0]) + 0.5) / CGFloat(max(dates.count, 1))
            }
        }
        let calendar = AppClock.calendar
        func coordinate(_ date: Date) -> Double {
            // Calendar trends space local dates equally, including across daylight-saving changes.
            if showsSessionTime { return date.timeIntervalSinceReferenceDate }
            return Double(DateOnly.dayOrdinal(date, calendar: calendar) ?? 0)
        }
        let start = dateCaptionRange.map { coordinate($0.lowerBound) } ?? 0
        let end = dateCaptionRange.map { coordinate($0.upperBound) } ?? start
        return { date in
            let fraction = start == end ? 0.5 : (coordinate(date) - start) / (end - start)
            return inset + CGFloat(fraction) * innerWidth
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

}

private extension TimeSeriesChartView {
    func yAxisLabels(for axis: ChartAxisDescriptor) -> some View {
        // Each label is centred on its grid line (see `chartGrid`).
        GeometryReader { proxy in
            let inset = verticalPlotInset
            let rows: [(Double, CGFloat)] = [
                (axis.scale.max, inset),
                (axis.scale.mid, proxy.size.height / 2),
                (axis.scale.min, proxy.size.height - inset)
            ]
            ForEach(rows, id: \.1) { value, position in
                Text(axisTick(value, on: axis))
                    .lineLimit(1)
                    .minimumScaleFactor(usesExpandedDateLabels ? 0.55 : 0.8)
                    .frame(width: proxy.size.width, alignment: axis.axis == .left ? .trailing : .leading)
                    .position(x: proxy.size.width / 2, y: position)
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(NeoGymTheme.textSecondary)
    }

    private func axisTick(_ value: Double, on axis: ChartAxisDescriptor) -> String {
        let label = axis.scale.label(value, distinguishesTicks: true)
        let unit = axisUnit(axis.axis)
        return value == axis.scale.max && !unit.isEmpty ? "\(label) \(unit)" : label
    }

    private func axisWidth(_ axis: ChartAxisDescriptor?, available: CGFloat) -> CGFloat {
        guard let axis else { return 0 }
        let length = [axis.scale.min, axis.scale.mid, axis.scale.max].map { axisTick($0, on: axis).count }.max() ?? 0
        return min(max(44, Double(length) * 6.5 + 2) * scaledAxisWidth / 54, available * 0.27)
    }

    private var dateCaptionRange: ClosedRange<Date>? {
        if let localDatePlot { return localDatePlot.days }
        let dates = allPoints.map(\.date)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return first...last
    }

    @ViewBuilder
    private func xAxisLabels(width: CGFloat) -> some View {
        if let days = dateCaptionRange {
            dateLabels(days)
                .frame(width: width, height: 24)
                .overlay {
                    if let middle = middleDate(in: days) {
                        let x = horizontalScale(width: width)(middle)
                        let available = min(x, width - x) - width / 4
                        if available > 0 {
                            ViewThatFits(in: .horizontal) {
                                Text(dateLabel(middle)).fixedSize()
                                Color.clear
                            }
                            .frame(width: 2 * available)
                            .position(x: x, y: 12)
                        }
                    }
                }
        }
    }

    private func middleDate(in days: ClosedRange<Date>) -> Date? {
        guard showsMiddleDate, localDatePlot == nil, inspectionDates.count > 2,
              !effectiveVisibleSeries.contains(where: { $0.style == .bar }) else { return nil }
        let calendar = AppClock.calendar
        let middle: Date?
        if showsSessionTime {
            middle = days.lowerBound.addingTimeInterval(days.upperBound.timeIntervalSince(days.lowerBound) / 2)
        } else {
            let start = calendar.startOfDay(for: days.lowerBound)
            let end = calendar.startOfDay(for: days.upperBound)
            let span = calendar.dateComponents([.day], from: start, to: end).day ?? 0
            let weekly = effectiveVisibleSeries.allSatisfy { $0.periodUnit == .week }
            let offset = weekly ? Int((Double(span) / 14).rounded()) * 7 : span / 2
            middle = calendar.date(byAdding: .day, value: offset, to: start)
        }
        guard let middle, !calendar.isDate(middle, inSameDayAs: days.lowerBound),
              !calendar.isDate(middle, inSameDayAs: days.upperBound) else { return nil }
        return middle
    }

    private func dateLabels(_ days: ClosedRange<Date>, fixedLabels: Bool = false) -> some View {
        HStack {
            if days.lowerBound == days.upperBound { Spacer() }
            Text(dateLabel(days.lowerBound)).fixedSize(horizontal: fixedLabels, vertical: fixedLabels)
            Spacer(minLength: 4)
            if days.lowerBound != days.upperBound {
                Text(dateLabel(days.upperBound)).fixedSize(horizontal: fixedLabels, vertical: fixedLabels)
            }
        }
        .padding(.horizontal, Self.plotInset)
        .font(.caption2)
        .foregroundStyle(NeoGymTheme.textSecondary)
    }

    /// Use the full card width at accessibility sizes; stack dates when even that is too narrow.
    private func expandedDateLabels(_ days: ClosedRange<Date>) -> some View {
        ViewThatFits(in: .horizontal) {
            dateLabels(days, fixedLabels: true)
            VStack(spacing: 4) {
                Text(dateLabel(days.lowerBound))
                if days.lowerBound != days.upperBound { Text(dateLabel(days.upperBound)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .font(.caption2)
            .foregroundStyle(NeoGymTheme.textSecondary)
        }
    }

    /// Signed charts share zero; level trends align on a shared reading when possible.
    private func axisDescriptor(for axis: TimeSeriesChartAxis) -> ChartAxisDescriptor? {
        let axisSeries = effectiveVisibleSeries.filter { $0.axis == axis }
        guard !axisSeries.isEmpty else { return nil }
        let values = axisSeries.flatMap { $0.points.map(\.value) }
        if centerZero {
            return ChartAxisScale.zeroCentered(values: values).map { ChartAxisDescriptor(axis: axis, scale: $0) }
        }
        if let aligned = alignedReadings {
            return ChartAxisDescriptor(axis: axis, scale: axis == .left ? aligned.left : aligned.right)
        }
        let isDuration = axisSeries.allSatisfy { $0.axisFormat == .durationSeconds }
        guard let scale = ChartAxisScale.rounded(
            values: values,
            includesZero: axisSeries.contains { $0.includesZero || $0.style == .bar },
            format: isDuration ? .durationSeconds : .number
        ) else { return nil }
        return ChartAxisDescriptor(axis: axis, scale: scale)
    }

    private var alignedReadings: (left: ChartAxisScale, right: ChartAxisScale, day: Date)? {
        let visible = effectiveVisibleSeries
        guard hasTwoAxes, !centerZero,
              visible.allSatisfy({ !$0.includesZero && $0.style != .bar && $0.axisFormat == .number }) else { return nil }
        let averagesOnly = localDatePlot?.alignAveragesOnSharedDay == true
        func readings(_ axis: TimeSeriesChartAxis) -> [(day: Date, value: Double)] {
            let eligible = visible.first { series in
                series.axis == axis && (!averagesOnly || series.isRollingAverage) && series.points.contains { !$0.isPartial }
            }
            return eligible?.points.filter { !$0.isPartial }.map {
                // Session plots key by timestamp, not by the date caption shared by same-day sessions.
                let day = showsSessionTime ? $0.date : AppClock.calendar.startOfDay(for: $0.date)
                return (day, $0.value)
            } ?? []
        }
        return ChartAxisScale.sharedDateAligned(
            dateOrderedValues(on: .left), dateOrderedValues(on: .right),
            firstReadings: readings(.left), secondReadings: readings(.right), minimumStep: averagesOnly ? 0.1 : 0
        )
    }

    func dateLabel(_ date: Date) -> String {
        DateOnly.formatShort(DateOnly.formatLocalISO(date))
    }

    private var hasTwoAxes: Bool {
        effectiveVisibleSeries.contains { $0.axis == .left } && effectiveVisibleSeries.contains { $0.axis == .right }
    }

    func axisUnit(_ axis: TimeSeriesChartAxis) -> String {
        effectiveVisibleSeries.first { $0.axis == axis }?.axisUnit ?? ""
    }

    var inspectionAccessibilityValue: String {
        guard let inspectionSummary else { return accessibilityValue ?? defaultAccessibilityValue }
        guard localDatePlot != nil || centerZero || hasTwoAxes else { return inspectionSummary }
        let axes = [TimeSeriesChartAxis.left, .right].compactMap { axis -> String? in
            let visible = effectiveVisibleSeries.filter { $0.axis == axis }
            guard let first = visible.first else { return nil }
            let unit = first.axisUnit == "pp" ? "percentage points" : first.axisUnit == "%" ? "percent" : first.axisUnit
            let names = visible.map(\.name).joined(separator: "; ")
            return "\(axis.rawValue.capitalized) axis: \(names)\(unit.isEmpty ? "" : " in \(unit)")."
        }
        var notes: [String] = []
        if centerZero {
            notes.append(hasTwoAxes ? "Shared dashed zero line." : "Dashed zero line.")
        } else if hasTwoAxes {
            if let aligned = alignedReadings {
                let subject = localDatePlot?.alignAveragesOnSharedDay == true ? "averages" : "series"
                notes.append("The \(subject) align on \(dateLabel(aligned.day)).")
            } else {
                notes.append("The scales are separate; no shared alignment point.")
            }
        }
        if effectiveVisibleSeries.contains(where: { $0.points.contains { $0.segment != nil || $0.detail != nil } }) {
            notes.append("Gaps mean no comparison; isolated points can use a single reading in a week.")
        }
        return (["\(inspectionSummary)."] + axes + notes).joined(separator: " ")
    }

    struct InspectionReading: Identifiable {
        let series: TimeSeriesChartSeries
        let point: TimeSeriesChartDataPoint
        var id: String { "\(series.id)-\(point.id)" }
        var value: String { series.valueFormatter(point.value) }
    }

    func inspectionDate(_ date: Date) -> Date {
        localDatePlot == nil ? date : AppClock.calendar.startOfDay(for: date)
    }

    var inspectionDates: [Date] {
        Set(effectiveVisibleSeries.flatMap { series in
            sampled(series.points, maxCount: maxRenderedPoints).map { inspectionDate($0.date) }
        }).sorted()
    }

    func nearestDate(to position: CGFloat, among dates: [Date], horizontal: (Date) -> CGFloat) -> Date? {
        dates.min { abs(horizontal($0) - position) < abs(horizontal($1) - position) }
    }

    var selectedReadings: [InspectionReading] {
        guard let selectedDate else { return [] }
        return effectiveVisibleSeries.flatMap { series in
            series.points.filter { inspectionDate($0.date) == selectedDate }.map { InspectionReading(series: series, point: $0) }
        }
    }

    func inspectionTitle(_ date: Date, readings: [InspectionReading]) -> String {
        let formatted = date.formatted(date: .abbreviated, time: showsSessionTime ? .shortened : .omitted)
        let title = readings.first?.series.periodUnit == .week ? "Week of \(formatted)" : formatted
        return readings.contains(where: { $0.point.isPartial }) ? "\(title) · so far" : title
    }

    var inspectionSummary: String? {
        let readings = selectedReadings
        guard let selectedDate, !readings.isEmpty else { return nil }
        return ([inspectionTitle(selectedDate, readings: readings)] + readings.map { reading in
            [reading.series.name, reading.value, reading.point.detail].compactMap { $0 }.joined(separator: " · ")
        }).joined(separator: ". ")
    }

    var inspectionDetailLineCount: Int {
        var counts: [Date: Int] = [:]
        for point in allPoints where point.detail != nil {
            counts[inspectionDate(point.date), default: 0] += 1
        }
        return counts.values.max() ?? 0
    }

    @ViewBuilder var inspectionReadout: some View {
        let readings = selectedReadings
        if let selectedDate, !readings.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(inspectionTitle(selectedDate, readings: readings))
                    .foregroundStyle(NeoGymTheme.textSecondary)
                    .accessibilityHidden(true)
                ForEach(candidateSeries) { series in
                    let visible = effectiveVisibleSeries.contains { $0.id == series.id }
                    let reading = readings.first { $0.series.id == series.id }
                    let toggleName = series.axisUnit.isEmpty ? series.name : "\(series.name) (\(series.axisUnit))"
                    if allowsSeriesToggling && candidateSeries.count > 1 {
                        Button {
                            visibilityState.toggle(series.id, among: candidateSeries.map(\.id))
                        } label: {
                            inspectionRow(series, reading: reading, visible: visible, toggles: true)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("\(toggleName) series"))
                        .accessibilityValue(Text(visible ? "Visible" : "Hidden"))
                        .accessibilityHint(Text(visible ? "Double-tap to hide this series." : "Double-tap to show this series."))
                        .accessibilityAddTraits(visible ? .isSelected : [])
                    } else {
                        inspectionRow(series, reading: reading, visible: visible, toggles: false)
                            .accessibilityHidden(true)
                    }
                    if let note = series.inspectionNote {
                        Text(note).foregroundStyle(NeoGymTheme.textSecondary)
                            .accessibilityLabel(Text("\(series.name): \(note)"))
                    }
                    if let detail = reading?.point.detail {
                        Text(detail).foregroundStyle(NeoGymTheme.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(0..<max(0, inspectionDetailLineCount - readings.filter { $0.point.detail != nil }.count), id: \.self) { _ in
                    Text(" ").hidden().accessibilityHidden(true)
                }
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NeoGymTheme.spacingSM)
            .insetCard()
        }
    }

    func inspectionRow(
        _ series: TimeSeriesChartSeries, reading: InspectionReading?, visible: Bool, toggles: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            LegendSwatch(color: series.color, style: series.style)
            Text(hasTwoAxes ? "\(series.name) · \(series.axis.rawValue) axis" : series.name)
                .foregroundStyle(NeoGymTheme.textSecondary)
            Spacer(minLength: 4)
            Text(reading?.value ?? "—")
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
            if toggles {
                Image(systemName: visible ? "eye" : "eye.slash")
                    .imageScale(.small)
                    .foregroundStyle(NeoGymTheme.textSecondary)
            }
        }
        .foregroundStyle(reading == nil ? NeoGymTheme.textSecondary : NeoGymTheme.text)
    }

    func adjustSelection(_ direction: AccessibilityAdjustmentDirection) {
        let dates = inspectionDates
        guard let latest = dates.last,
              let selectedDate, let current = dates.firstIndex(of: selectedDate) else { return }
        switch direction {
        case .increment:
            select(dates[min(current + 1, dates.count - 1)], latest: latest)
        case .decrement:
            select(dates[max(current - 1, 0)], latest: latest)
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

/// Recognize horizontal intent before the enclosing scroll view commits to a pan.
private struct ChartScrubGesture: UIGestureRecognizerRepresentable {
    var onMove: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed, .ended: onMove(context.converter.localLocation.x)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let motion = pan.translation(in: pan.view)
            return abs(motion.x) > abs(motion.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            // The scroll view waits for the direction check. Vertical pans make the
            // chart recognizer fail immediately so scrolling can proceed normally.
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }
    }
}

/// A legend key drawn like its series: a solid bar for a line, a faint bar
/// with a dot for daily readings.
struct LegendSwatch: View {
    let color: Color
    var style: TimeSeriesChartSeriesStyle = .line

    var body: some View {
        switch style {
        case .bar:
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 8)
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
