import { TrendChart } from "@/components/charts/trend-chart";
import type { TrendAxisSide, TrendChartSeries } from "@/components/charts/trend-chart-model";
import type { BodyMetricTrend, BodyTrend, BodyWeeklyChangePoint } from "@/lib/body-trend";
import { formatChartDate, formatDateRange, metricFormat } from "@/lib/metric-format";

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
const METRIC_KEYS: Metric[] = ["weight", "bodyFat"];

export function BodyMetricSummaries({ trend }: { trend: BodyTrend }) {
  return (
    <div className="grid grid-cols-[repeat(auto-fit,minmax(min(132px,100%),1fr))] gap-3">
      {METRIC_KEYS.filter((kind) => trend[kind].latest).map((kind) => {
        const { title, average, reading, change } = METRICS[kind];
        const { latest, weekAverage, weekChange } = trend[kind];
        return (
          <div key={kind} className="flex min-w-0 flex-col gap-0.5 tabular-nums">
            <span className="text-[13px] text-muted-foreground">{title} · 7-day avg</span>
            <strong className="text-[26px] leading-tight font-bold">
              {weekAverage === null ? "—" : average(weekAverage)}
            </strong>
            {weekChange === null ? null : (
              <span className="text-[13px] font-semibold text-muted-foreground">
                {change(weekChange)} vs prior 7 days
              </span>
            )}
            {latest ? (
              <span className="text-[13px] text-muted-foreground">
                Latest {reading(latest.value)} · {formatChartDate(latest.date)}
              </span>
            ) : null}
          </div>
        );
      })}
    </div>
  );
}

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

function readingCount(count: number) {
  return `${count} ${count === 1 ? "reading" : "readings"}`;
}

export function BodyWeeklyChart({
  kind,
  points,
  domain,
}: {
  kind: Metric;
  points: BodyWeeklyChangePoint[];
  domain: Domain;
}) {
  const { title, color, change, changeUnit } = METRICS[kind];
  const spokenUnit = kind === "weight" ? "kilograms" : "percentage points";
  return (
    <div className="flex min-w-0 flex-col gap-1.5">
      <h3 className="text-sm font-semibold">
        {title} · {changeUnit}
      </h3>
      {points.length > 0 ? (
        <TrendChart
          title={`${title} weekly change in ${spokenUnit}`}
          domain={domain}
          xTicks="first-last"
          minGapDays={0}
          summaryNote={`Shown ${formatDateRange(domain.start, domain.end, { year: true })}. Gaps mean no comparison; isolated points can use a single reading in a week.`}
          axes={{ left: { unit: changeUnit, includeZero: true, width: 58 } }}
          zeroLine="left"
          height={126}
          legend={false}
          series={[
            {
              id: kind,
              name: title,
              color,
              points: points.map((point) => ({
                ...point,
                detail: `Recent: ${readingCount(point.currentCount)} · Prior: ${readingCount(point.priorCount)}`,
              })),
              format: change,
            },
          ]}
        />
      ) : (
        <BodyChartEmpty>No comparable weeks in this period.</BodyChartEmpty>
      )}
    </div>
  );
}

function BodyChartEmpty({ children }: { children: string }) {
  return (
    <p className="rounded-lg bg-surface-inset p-4 text-sm text-muted-foreground">{children}</p>
  );
}
