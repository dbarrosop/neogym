import { TrendChart } from "@/components/charts/trend-chart";
import type { TrendAxisSide, TrendChartSeries } from "@/components/charts/trend-chart-model";
import {
  type BodyMetricTrend,
  type BodyTrend,
  type BodyWeeklyChangePoint,
  bodyWeeklyChangeCoverage,
} from "@/lib/body-trend";
import { formatDateRange, metricFormat } from "@/lib/metric-format";

const METRICS = {
  weight: {
    title: "Weight",
    color: "chart-1",
    unit: "kg",
    changeUnit: "kg",
    reading: metricFormat.weight,
    average: metricFormat.weightAverage,
    change: metricFormat.weightChange,
  },
  bodyFat: {
    title: "Body fat",
    color: "chart-2",
    unit: "%",
    changeUnit: "pp",
    reading: metricFormat.bodyFat,
    average: metricFormat.bodyFat,
    change: metricFormat.bodyFatChange,
  },
} as const;

type Metric = keyof typeof METRICS;
type Domain = { start: string; end: string };
function levelSeries(
  kind: Metric,
  metric: BodyMetricTrend,
  axis: TrendAxisSide,
): TrendChartSeries[] {
  const { title, color, reading, average } = METRICS[kind];
  return [
    {
      id: `${kind}-daily`,
      name: `${title} · Daily`,
      color,
      axis,
      style: "daily",
      points: metric.readings,
      format: reading,
    },
    {
      id: `${kind}-average`,
      name: `${title} · 7-day avg`,
      color,
      axis,
      style: "average",
      points: metric.rollingAverage,
      format: average,
    },
  ];
}

export function BodyLevelChart({ trend, domain }: { trend: BodyTrend; domain: Domain }) {
  const hasWeight = trend.weight.readings.length > 0;
  const hasFat = trend.bodyFat.readings.length > 0;
  if (!hasWeight && !hasFat) {
    return <BodyChartEmpty>No measurements in this period.</BodyChartEmpty>;
  }
  const paired = hasWeight && hasFat;
  const scaleNote = "Separate scales; similar slopes don’t mean equal changes.";
  const left = METRICS[hasWeight ? "weight" : "bodyFat"];
  return (
    <div className="flex flex-col gap-2.5">
      <TrendChart
        title={paired ? "Weight and body fat trend" : `${left.title} trend`}
        domain={domain}
        xTicks="first-last"
        sharedAverageAlignment={{ minimumStep: 0.1 }}
        axes={{ left: { unit: left.unit }, right: { unit: "%" } }}
        summaryNote={
          paired
            ? `Weight in kg on the left, body fat in percent on the right. ${scaleNote}`
            : `${left.title} in ${hasWeight ? "kg" : "percent"}.`
        }
        series={[
          ...(hasWeight ? levelSeries("weight", trend.weight, "left") : []),
          ...(hasFat ? levelSeries("bodyFat", trend.bodyFat, hasWeight ? "right" : "left") : []),
        ]}
      />
      {paired ? <p className="text-[13px] text-muted-foreground">{scaleNote}</p> : null}
    </div>
  );
}

function weeklySeries(
  kind: Metric,
  points: BodyWeeklyChangePoint[],
  axis: TrendAxisSide,
): TrendChartSeries {
  const { title, color, change } = METRICS[kind];
  return {
    id: kind,
    name: title,
    color,
    axis,
    points: points.map((point) => ({ ...point, detail: bodyWeeklyChangeCoverage(point) })),
    format: change,
  };
}

export function BodyWeeklyChart({
  changes: { weight, bodyFat },
  domain,
}: {
  changes: { weight: BodyWeeklyChangePoint[]; bodyFat: BodyWeeklyChangePoint[] };
  domain: Domain;
}) {
  const hasWeight = weight.length > 0;
  const hasFat = bodyFat.length > 0;
  if (!hasWeight && !hasFat) {
    return <BodyChartEmpty>No comparable weeks in this period.</BodyChartEmpty>;
  }
  const paired = hasWeight && hasFat;
  const left = METRICS[hasWeight ? "weight" : "bodyFat"];
  const view = paired ? "Weight and body fat" : left.title;
  const axesNote = paired
    ? "Weight in kilograms on the left, body fat in percentage points on the right. The dashed zero line is shared."
    : `Dashed zero line. ${left.title} in ${hasWeight ? "kilograms" : "percentage points"}.`;
  return (
    <div className="flex min-w-0 flex-col gap-2.5">
      <TrendChart
        title={`${view} weekly change`}
        domain={domain}
        xTicks="first-last"
        minGapDays={0}
        summaryNote={`Shown ${formatDateRange(domain.start, domain.end, { year: true })}. ${axesNote} Gaps mean no comparison; isolated points can use a single reading in a week.`}
        axes={{
          left: { unit: left.changeUnit, centerZero: true },
          right: { unit: METRICS.bodyFat.changeUnit, centerZero: true },
        }}
        zeroLine="left"
        series={[
          ...(hasWeight ? [weeklySeries("weight", weight, "left")] : []),
          ...(hasFat ? [weeklySeries("bodyFat", bodyFat, hasWeight ? "right" : "left")] : []),
        ]}
      />
      {paired ? null : (
        <p className="text-[13px] text-muted-foreground">
          No comparable weeks for {hasWeight ? "body fat" : "weight"} in this period.
        </p>
      )}
    </div>
  );
}

function BodyChartEmpty({ children }: { children: string }) {
  return (
    <p className="rounded-lg bg-surface-inset p-4 text-sm text-muted-foreground">{children}</p>
  );
}
