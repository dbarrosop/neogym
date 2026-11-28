import { ChevronLeft, ChevronRight } from "lucide-react";
import { useState } from "react";
import { TrendChart } from "@/components/charts/trend-chart";
import {
  OverviewCard,
  OverviewMessage,
  OverviewQueryState,
} from "@/components/progress/overview-card";
import { Button } from "@/components/ui/button";
import { bodyWeeklyChangeCoverage } from "@/lib/body-trend";
import { loggedNetCoverage } from "@/lib/calorie-trend";
import type { useBodyMeasurements } from "@/lib/hooks/use-body-measurements";
import type { useCalorieHistory } from "@/lib/hooks/use-calorie-history";
import { formatChartDate, formatDateRange, metricFormat } from "@/lib/metric-format";
import { addLocalDateDays } from "@/lib/nutrition";
import { type ChartWindow, dayNumber } from "@/lib/rolling-average";
import {
  buildWeightNetComparison,
  COMPARISON_DAYS,
  inspectWeightNet,
} from "@/lib/weight-net-comparison";

const netFormat = (value: number) => `${metricFormat.netKcal(value)}/day`;

export function WeightNetComparison({
  range,
  measurements,
  calories,
}: {
  range: ChartWindow;
  measurements: ReturnType<typeof useBodyMeasurements>;
  calories: ReturnType<typeof useCalorieHistory>;
}) {
  const [selected, setSelected] = useState<string>();
  const comparison = buildWeightNetComparison(
    range.end,
    measurements.data?.bodyMeasurements ?? [],
    calories.trend && {
      trend: calories.trend,
      completeRange: { start: range.start, end: addLocalDateDays(range.end, -1) },
    },
  );
  const { domain, weight, net } = comparison;
  const date =
    selected && selected >= domain.start && selected <= domain.end ? selected : domain.end;
  const offset = dayNumber(date) - dayNumber(domain.start);
  const inspection = inspectWeightNet(comparison, date);
  const formattedDate = formatChartDate(date, { year: true, weekday: true });
  const weightText = inspection.weight
    ? `${metricFormat.weightChange(inspection.weight.value)} · ${bodyWeeklyChangeCoverage(inspection.weight)}`
    : missingValue(measurements, "No comparable weight reading on this date.");
  const netText = inspection.net
    ? `${netFormat(inspection.net.value)} · ${loggedNetCoverage({ days: inspection.net.dates, end: date })}`
    : missingValue(
        calories.query,
        inspection.netOutsideHistory
          ? "Outside loaded Net history."
          : "No matched food and energy on this date.",
      );
  const latestNet = net.at(-1);
  const sharedChart = {
    domain,
    inspectionDate: date,
    xTicks: "first-last",
    minGapDays: 0,
    zeroLine: "left",
    height: 126,
    legend: false,
    summaryNote: "Separate zero line. Missing dates are gaps.",
  } as const;

  return (
    <div className="col-span-full grid gap-4">
      <section
        aria-label="Inspect comparison date"
        className="min-w-0 space-y-2 rounded-xl border bg-card p-5"
      >
        <p className="text-sm text-muted-foreground">
          30 local dates through yesterday ·{" "}
          {formatDateRange(domain.start, domain.end, { month: "short", year: true })}
        </p>
        <p className="text-sm text-muted-foreground">
          Compare timing and direction only. Each plot has its own dashed zero line; gaps mean no
          value. Logged Net doesn't explain or predict weight change.
        </p>
        <div className="flex items-center gap-3">
          <Button
            type="button"
            size="icon"
            variant="outline"
            className="size-11 shrink-0"
            aria-label="Previous comparison date"
            disabled={offset === 0}
            onClick={() => setSelected(addLocalDateDays(date, -1))}
          >
            <ChevronLeft aria-hidden="true" />
          </Button>
          <input
            type="range"
            aria-label="Comparison date"
            aria-valuetext={formattedDate}
            min={0}
            max={COMPARISON_DAYS - 1}
            value={offset}
            onChange={(event) =>
              setSelected(addLocalDateDays(domain.start, event.currentTarget.valueAsNumber))
            }
            className="h-11 min-w-0 flex-1 accent-primary"
          />
          <Button
            type="button"
            size="icon"
            variant="outline"
            className="size-11 shrink-0"
            aria-label="Next comparison date"
            disabled={offset === COMPARISON_DAYS - 1}
            onClick={() => setSelected(addLocalDateDays(date, 1))}
          >
            <ChevronRight aria-hidden="true" />
          </Button>
        </div>
        <div role="status" className="space-y-1 text-sm tabular-nums">
          <time className="font-semibold" dateTime={date}>
            {formattedDate}
          </time>
          <p>
            <strong>Weight:</strong> {weightText}
          </p>
          <p>
            <strong>Logged Net:</strong> {netText}
          </p>
        </div>
      </section>
      <OverviewCard title="Body" to="/progress/body">
        <h3 className="text-sm font-semibold">Weight · weekly change (kg)</h3>
        <OverviewQueryState query={measurements} errorTitle="Couldn't load body measurements" />
        {weight.length > 0 ? (
          <TrendChart
            {...sharedChart}
            title="Weight weekly change in kilograms"
            axes={{ left: { unit: "kg", includeZero: true, width: 64 } }}
            series={[
              {
                id: "weight-change",
                name: "Weight change",
                color: "chart-1",
                points: weight,
                format: metricFormat.weightChange,
              },
            ]}
          />
        ) : null}
        {weight.length === 0 && measurements.data ? (
          <OverviewMessage>No comparable weight readings in this period.</OverviewMessage>
        ) : null}
        <OverviewMessage>
          Recent 7-day average minus the prior 7-day average, using weigh-ins only.
        </OverviewMessage>
      </OverviewCard>
      <OverviewCard title="Energy" to="/progress/energy">
        <h3 className="text-sm font-semibold">Logged Net · 7-day avg (kcal/day)</h3>
        <OverviewQueryState query={calories.query} errorTitle="Couldn't load calories" />
        {latestNet ? (
          <>
            <TrendChart
              {...sharedChart}
              title="Logged Net 7-day average in kilocalories per day"
              axes={{ left: { includeZero: true, width: 64 } }}
              series={[
                {
                  id: "logged-net",
                  name: "Logged Net",
                  color: "chart-2",
                  rollingAverage: true,
                  points: net,
                  format: netFormat,
                },
              ]}
            />
            <OverviewMessage>
              Latest window: {loggedNetCoverage({ days: latestNet.dates, end: latestNet.date })}
            </OverviewMessage>
          </>
        ) : null}
        {!latestNet && calories.trend ? (
          <OverviewMessage>No dates with food and energy in this period.</OverviewMessage>
        ) : null}
        <OverviewMessage>
          Uses positive logged food and recorded burn. Coverage is not completeness; a missing burn
          component counts as zero.
        </OverviewMessage>
      </OverviewCard>
    </div>
  );
}

function missingValue(query: { data?: unknown; error: Error | null }, empty: string) {
  if (query.data !== undefined) {
    return empty;
  }
  return query.error ? "Unavailable." : "Loading…";
}
