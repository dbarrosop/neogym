import { useMemo } from "react";
import { TrendChart } from "@/components/charts/trend-chart";
import {
  OVERVIEW_WINDOW_DAYS,
  OverviewCard,
  OverviewMessage,
  OverviewQueryState,
} from "@/components/progress/overview-card";
import { type BodyMetricTrend, buildBodyTrend } from "@/lib/body-trend";
import type { useBodyMeasurements } from "@/lib/hooks/use-body-measurements";
import { metricFormat } from "@/lib/metric-format";
import type { ChartWindow } from "@/lib/rolling-average";

function weeklyContext(metric: BodyMetricTrend, format: (value: number) => string) {
  return metric.weekChange === null
    ? null
    : `Latest week: ${format(metric.weekChange)} vs prior 7 days`;
}

/**
 * Overview › Body: weight and body fat averages over 30 days on separate
 * axes, aligned on the first shared date when there is one.
 */
export function OverviewBodyCard({
  range,
  query,
}: {
  range: ChartWindow;
  query: ReturnType<typeof useBodyMeasurements>;
}) {
  const today = range.end;
  const body = useMemo(
    () =>
      query.data
        ? buildBodyTrend(query.data.bodyMeasurements, { today, start: range.start })
        : null,
    [query.data, today, range.start],
  );
  return (
    <OverviewCard title="Body" to="/progress/body">
      <OverviewQueryState query={query} errorTitle="Couldn't load body measurements" />
      {body?.isEmpty ? (
        <OverviewMessage>No measurements in the last {OVERVIEW_WINDOW_DAYS} days.</OverviewMessage>
      ) : null}
      {body && !body.isEmpty ? (
        <TrendChart
          title="Weight and body fat 7-day averages"
          height={150}
          xTicks="first-last"
          axes={{ left: { unit: "kg" }, right: { unit: "%" } }}
          domain={range}
          series={[
            {
              id: "weight",
              name: "Weight · 7-day avg",
              inspectionNote: weeklyContext(body.weight, metricFormat.weightChange),
              color: "chart-1",
              style: "line",
              rollingAverage: true,
              points: body.weight.rollingAverage,
              format: metricFormat.weightAverage,
            },
            {
              id: "body-fat",
              name: "Body fat · 7-day avg",
              inspectionNote: weeklyContext(body.bodyFat, metricFormat.bodyFatChange),
              color: "chart-2",
              style: "line",
              rollingAverage: true,
              axis: "right",
              points: body.bodyFat.rollingAverage,
              format: metricFormat.bodyFat,
            },
          ]}
        />
      ) : null}
    </OverviewCard>
  );
}
