import { useMemo } from "react";
import { TrendChart } from "@/components/charts/trend-chart";
import {
  OVERVIEW_WINDOW_DAYS,
  OverviewCard,
  OverviewMessage,
} from "@/components/progress/overview-card";
import { bodyWeeklyChangeCoverage } from "@/lib/body-trend";
import type { useBodyMeasurements } from "@/lib/hooks/use-body-measurements";
import type { useCalorieHistory } from "@/lib/hooks/use-calorie-history";
import { metricFormat } from "@/lib/metric-format";
import { buildWeightNetTrend } from "@/lib/weight-net-comparison";

export function OverviewWeightNetCard({
  today,
  measurements,
  calories,
}: {
  today: string;
  measurements: ReturnType<typeof useBodyMeasurements>;
  calories: ReturnType<typeof useCalorieHistory>;
}) {
  const rows = measurements.data?.bodyMeasurements;
  const netAverage = calories.trend?.netAverage;
  const { domain, weight, net } = useMemo(
    () => buildWeightNetTrend(today, OVERVIEW_WINDOW_DAYS, rows ?? [], netAverage ?? []),
    [today, rows, netAverage],
  );
  const weightStatus = measurements.error ? "Weight unavailable." : "Loading weight…";
  const netStatus = calories.query.error ? "Logged Net unavailable." : "Loading logged Net…";
  const axisNotes = [
    weight.length > 0
      ? "Weight change on the left axis (kg): latest seven days versus the preceding seven. Gaps in weight change mean no comparison; isolated points can use a single reading in a week."
      : "",
    net.length > 0 ? "Logged Net on the right axis (kcal), with a dashed zero line." : "",
  ].filter(Boolean);
  return (
    <OverviewCard title="Weight change & logged Net" className="col-span-full">
      <OverviewMessage>Weight: 7-day average vs prior 7 days · Net: 7-day average</OverviewMessage>
      {weight.length > 0 || net.length > 0 ? (
        <TrendChart
          title="Weekly weight change and logged Net 7-day average"
          height={200}
          domain={domain}
          xTicks="first-last"
          alignAxes={false}
          minGapDays={0}
          summaryNote={axisNotes.join(" ")}
          axes={{
            left: { includeZero: true, unit: "kg" },
            right: { includeZero: true, unit: "kcal" },
          }}
          {...(net.length > 0 ? { zeroLine: "right" as const } : {})}
          series={[
            {
              id: "weight",
              name: "Weight change",
              legendLabel: "Weight change (kg)",
              color: "chart-1",
              points: weight.map((point) => ({
                ...point,
                detail: bodyWeeklyChangeCoverage(point),
              })),
              format: metricFormat.weightChange,
            },
            {
              id: "net",
              name: "Logged Net",
              legendLabel: "Logged Net (kcal)",
              color: "chart-2",
              axis: "right",
              points: net,
              rollingAverage: true,
              format: metricFormat.netKcal,
            },
          ]}
        />
      ) : null}
      {weight.length === 0 ? (
        <OverviewMessage>
          {rows ? "No comparable weeks for weight in this range." : weightStatus}
        </OverviewMessage>
      ) : null}
      {net.length === 0 ? (
        <OverviewMessage>
          {netAverage ? "No dates with both food and energy recorded in this range." : netStatus}
        </OverviewMessage>
      ) : null}
    </OverviewCard>
  );
}
