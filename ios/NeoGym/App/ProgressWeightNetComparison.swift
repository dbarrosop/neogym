import NeoGymKit
import SwiftUI

struct ProgressWeightNetCard: View {
    @ObservedObject var bodyModel: BodyMeasurementsListViewModel
    @ObservedObject var calorieModel: NutritionCalorieHistoryViewModel
    let today: String
    let dayCount: Int

    var body: some View {
        let calories = calorieModel.trend(today: today)
        let trend = WeightNetTrend(
            today: today, dayCount: dayCount, measurements: bodyModel.trendData.points, netAverage: calories?.netAverage ?? []
        )
        OverviewCard(title: "Weight change & logged Net") {
            if !trend.weight.isEmpty || !trend.net.isEmpty,
               let first = DateOnly.parse(trend.days.lowerBound),
               let last = DateOnly.parse(trend.days.upperBound) {
                chart(trend, days: first...last)
            }
            if trend.weight.isEmpty {
                if bodyModel.state.value != nil {
                    note("No comparable weeks for weight in this range.")
                } else {
                    note(bodyModel.state.errorMessage == nil ? "Loading weight…" : "Weight unavailable.")
                }
            }
            if trend.net.isEmpty {
                if calories != nil {
                    note("No dates with both food and energy recorded in this range.")
                } else {
                    note(calorieModel.state.errorMessage == nil ? "Loading logged Net…" : "Logged Net unavailable.")
                }
            }
            if let through = calorieModel.cachedThrough {
                SavedCaloriesThrough(through: through)
            }
        }
    }

    private func chart(_ trend: WeightNetTrend, days: ClosedRange<Date>) -> some View {
        TimeSeriesChartView(
            series: [
                TimeSeriesChartSeries(
                    id: "weight", name: "Weight change", color: NeoGymTheme.chart1, includesZero: true,
                    points: BodyMetricTrendCard.changePoints(trend.weight),
                    axisUnit: "kg", valueFormatter: { "\(MetricFormat.signedDecimal($0)) kg" },
                    inspectionNote: "7-day avg vs prior 7 days"
                ),
                TimeSeriesChartSeries(
                    id: "net", name: "Logged Net · 7-day avg", color: NeoGymTheme.chart2, axis: .right, includesZero: true,
                    points: trend.net.map(CalorieHistorySection.point),
                    axisUnit: "kcal", valueFormatter: CalorieHistorySection.signedKcalText, isRollingAverage: true
                )
            ],
            allowsSeriesToggling: false, showsMiddleDate: false, alignAxes: false,
            accessibilityLabel: "Weekly weight change and logged Net 7-day average",
            localDatePlot: LocalDatePlot(days: days, height: 176, zeroAxis: .right)
        )
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(NeoGymTheme.textSecondary)
    }
}
