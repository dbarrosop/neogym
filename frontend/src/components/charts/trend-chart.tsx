import { type PointerEvent, useEffect, useState } from "react";
import {
  Bar,
  type BarShapeProps,
  CartesianGrid,
  ComposedChart,
  Curve,
  type CurveProps,
  DefaultZIndexes,
  type DotItemDotProps,
  Line,
  Rectangle,
  ReferenceLine,
  ResponsiveContainer,
  usePlotArea,
  useXAxisScale,
  XAxis,
  type XAxisTickContentProps,
  YAxis,
  type YAxisTickContentProps,
  ZIndexLayer,
} from "recharts";
import { ChartSwatch } from "@/components/charts/chart-legend";
import {
  buildTrendChartModel,
  type TrendAxisModel,
  type TrendChartModel,
  type TrendChartModelOptions,
  type TrendChartRow,
  type TrendLineModel,
} from "@/components/charts/trend-chart-model";
import { formatChartDate, formatWeekOf } from "@/lib/metric-format";
import { cn } from "@/lib/utils";

export interface TrendChartProps extends TrendChartModelOptions {
  /** Chart height in px, excluding the readout (default 180). */
  height?: number;
  /** Fill of the open partial dot: the surface the chart sits on (default the card). */
  surface?: string;
  className?: string;
}

const TICK_STYLE = { fontSize: 11, fill: "var(--color-tertiary-foreground)" } as const;

function axisLabelFor(axis: TrendAxisModel, value: number) {
  let nearest = 0;
  for (const [index, tick] of axis.ticks.entries()) {
    if (Math.abs(tick - value) < Math.abs((axis.ticks[nearest] ?? 0) - value)) {
      nearest = index;
    }
  }
  return axis.labels[nearest] ?? "";
}

function TrendInspection({
  model,
  period,
  locale,
  row,
}: {
  model: TrendChartModel;
  period: TrendChartProps["period"];
  locale: string | undefined;
  row: TrendChartRow;
}) {
  const lines = model.lines.filter((line) => line.count > 0 || line.partialX !== null);
  const paired = model.axes.left !== null && model.axes.right !== null;
  const detailLines = model.rows.reduce(
    (max, point) => Math.max(max, point.entries.filter((entry) => entry.detail).length),
    0,
  );
  const reserved =
    lines.length + lines.filter((line) => line.series.inspectionNote).length + detailLines;
  const partial = row.entries.some((entry) => entry.partial);
  const date =
    period === "week"
      ? formatWeekOf(row.date, { locale })
      : formatChartDate(row.date, { weekday: true, locale });
  const time =
    row.sessionTime === undefined
      ? null
      : new Date(row.sessionTime).toLocaleTimeString(locale, {
          hour: "2-digit",
          minute: "2-digit",
        });
  return (
    <div
      data-chart-inspection=""
      role="status"
      className="grid content-start gap-1 rounded-md bg-surface-inset px-3 py-2 text-sm"
      style={{ minBlockSize: `calc(${reserved + 1}lh + ${reserved * 0.25 + 1}rem)` }}
    >
      <p className="text-muted-foreground">
        {date}
        {time ? ` · ${time}` : ""}
        {partial ? " · so far" : ""}
      </p>
      {lines.map((line) => {
        const reading = row.entries.find((entry) => entry.seriesIndex === line.seriesIndex);
        return (
          <div className="grid gap-1" key={line.key}>
            <p className="flex items-start justify-between gap-2 font-medium tabular-nums">
              <span className="inline-flex min-w-0 items-center gap-1.5 text-muted-foreground">
                <ChartSwatch color={line.series.color} style={line.style} />
                <span>
                  {line.series.name}
                  {paired ? ` · ${line.axis} axis` : ""}
                </span>
              </span>
              {reading ? (
                <span className="text-right text-foreground">
                  {line.series.format(reading.value)}
                </span>
              ) : (
                <span className="text-muted-foreground">
                  <span aria-hidden="true">—</span>
                  <span className="sr-only">No reading for this date</span>
                </span>
              )}
            </p>
            {reading?.detail ? <p className="text-muted-foreground">{reading.detail}</p> : null}
            {line.series.inspectionNote ? (
              <p className="text-muted-foreground">{line.series.inspectionNote}</p>
            ) : null}
          </div>
        );
      })}
    </div>
  );
}

function OpenDot({
  line,
  surface,
  ...props
}: DotItemDotProps & { line: TrendLineModel; surface: string }) {
  const row = props.payload as TrendChartRow | undefined;
  if (row?.x !== line.partialX || props.cx === undefined || props.cy === undefined) {
    return null;
  }
  return (
    <circle
      className="trend-chart-open-dot"
      cx={props.cx}
      cy={props.cy}
      r={3}
      fill={surface}
      stroke={line.color}
      strokeWidth={1.5}
    />
  );
}

/** Keep each reading in Recharts' navigation/dot layer, but draw only within a segment. */
function segmentedCurve({ points = [], ...props }: CurveProps, line: TrendLineModel) {
  let path = "";
  let previous: number | undefined;
  for (const point of points) {
    const row = (point as typeof point & { payload?: TrendChartRow }).payload;
    const segment = row?.entries.find((entry) => entry.seriesIndex === line.seriesIndex)?.segment;
    // Rows from another series are not breaks in this series' geometry.
    if (segment === undefined || point.x === null || point.y === null) {
      continue;
    }
    path += `${segment === previous ? "L" : "M"}${point.x},${point.y}`;
    previous = segment;
  }
  return <Curve {...props} path={path} />;
}

function renderLine(line: TrendLineModel) {
  const daily = line.style === "daily";
  return (
    <Line
      key={line.key}
      className={`trend-chart-line trend-chart-line-${line.style}`}
      yAxisId={line.axis}
      name={line.series.name}
      dataKey={(row: TrendChartRow) => row.values[line.key] ?? null}
      type="linear"
      stroke={line.color}
      strokeWidth={daily ? 1.5 : 2.5}
      strokeOpacity={daily ? 0.5 : 1}
      strokeLinecap="round"
      strokeLinejoin="round"
      dot={
        line.dotRadius > 0
          ? {
              className: `trend-chart-dot trend-chart-dot-${line.style}`,
              r: line.dotRadius,
              fill: line.color,
              fillOpacity: daily ? 0.85 : 1,
              stroke: "none",
              strokeWidth: 0,
            }
          : false
      }
      activeDot={false}
      {...(line.series.points.some((point) => point.segment !== undefined)
        ? { shape: (props: CurveProps) => segmentedCurve(props, line) }
        : {})}
      connectNulls
      isAnimationActive={false}
    />
  );
}

function renderBar(line: TrendLineModel) {
  return (
    <Bar
      key={line.key}
      className="trend-chart-bar"
      yAxisId={line.axis}
      name={line.series.name}
      dataKey={(row: TrendChartRow) => row.values[line.key] ?? null}
      fill={line.color}
      shape={({ x, y, width, height, index }: BarShapeProps) => (
        <Rectangle
          x={x}
          y={y}
          width={width}
          height={height}
          radius={[4, 4, 0, 0]}
          fill={line.color}
          fillOpacity={index === line.count - 1 ? 1 : 0.55}
        />
      )}
      barSize={32}
      maxBarSize={32}
      isAnimationActive={false}
    />
  );
}

function renderPartialLine(line: TrendLineModel, surface: string) {
  const key = line.partialKey;
  if (!key) {
    return null;
  }
  return (
    <Line
      key={key}
      className="trend-chart-partial"
      yAxisId={line.axis}
      name={line.series.name}
      dataKey={(row: TrendChartRow) => row.values[key] ?? null}
      type="linear"
      stroke={line.color}
      strokeWidth={1.5}
      strokeOpacity={0.7}
      strokeDasharray="3 3"
      strokeLinecap="round"
      dot={(props: DotItemDotProps) => (
        <OpenDot key={`${key}-${props.index}`} {...props} line={line} surface={surface} />
      )}
      activeDot={false}
      legendType="none"
      connectNulls
      isAnimationActive={false}
    />
  );
}

function XTick({
  x,
  y,
  payload,
  ticks,
  centered,
}: XAxisTickContentProps & { ticks: TrendChartModel["xTicks"]; centered: boolean }) {
  const tick = ticks.find((item) => item.value === payload.value);
  if (!tick) {
    return null;
  }
  return (
    <text x={x} y={Number(y) + 14} textAnchor={centered ? "middle" : tick.anchor} {...TICK_STYLE}>
      {tick.label}
    </text>
  );
}

/**
 * Plain SVG text: Recharts' default tick word-wraps labels to the axis width,
 * which splits unit labels such as "13.5 %" onto two clipped lines.
 */
function YTick({
  x,
  y,
  payload,
  textAnchor,
  axis,
}: YAxisTickContentProps & { axis: TrendAxisModel }) {
  return (
    <text
      className="recharts-cartesian-axis-tick-value"
      x={x}
      y={y}
      dy="0.355em"
      textAnchor={textAnchor}
      {...TICK_STYLE}
    >
      {axisLabelFor(axis, Number(payload.value))}
    </text>
  );
}

function renderYAxis(axis: TrendAxisModel | null) {
  if (!axis) {
    return null;
  }
  return (
    <YAxis
      key={axis.side}
      yAxisId={axis.side}
      orientation={axis.side}
      type="number"
      domain={axis.domain}
      ticks={axis.ticks}
      interval={0}
      width={axis.width}
      tick={(props: YAxisTickContentProps) => <YTick {...props} axis={axis} />}
      tickLine={false}
      axisLine={false}
    />
  );
}

/** The plot handles pointer selection only; keyboard focus stays on the chart SVG. */
function InspectionTarget({
  rows,
  onSelect,
}: {
  rows: readonly TrendChartRow[];
  onSelect: (row: TrendChartRow) => void;
}) {
  const plot = usePlotArea();
  const scale = useXAxisScale();
  if (!plot || !scale) {
    return null;
  }
  const selectAt = (event: PointerEvent<SVGRectElement>) => {
    const bounds = event.currentTarget.getBoundingClientRect();
    if (
      bounds.width <= 0 ||
      event.clientX < bounds.left ||
      event.clientX > bounds.right ||
      event.clientY < bounds.top ||
      event.clientY > bounds.bottom
    ) {
      return;
    }
    const x = plot.x + ((event.clientX - bounds.left) / bounds.width) * plot.width;
    let nearest: TrendChartRow | undefined;
    let distance = Number.POSITIVE_INFINITY;
    for (const row of rows) {
      // A band scale's default position is its leading edge, not its bar centre.
      const position = scale(row.x, { position: "middle" });
      if (position === undefined) {
        continue;
      }
      const offset = Math.abs(x - position);
      if (offset < distance) {
        nearest = row;
        distance = offset;
      }
    }
    if (nearest) {
      onSelect(nearest);
    }
  };
  return (
    <ZIndexLayer zIndex={DefaultZIndexes.activeDot}>
      <rect
        {...plot}
        data-chart-inspection-target=""
        fill="transparent"
        onPointerMove={(event) => {
          if (event.pointerType !== "touch") {
            selectAt(event);
          }
        }}
        onPointerUp={selectAt}
      />
    </ZIndexLayer>
  );
}

/**
 * The shared trend chart (Patterns › Charts): one or two series coloured by
 * metric, daily readings under their 7-day average or plain lines, a dot on
 * every reading, missing days joined, the partial current period as a dashed
 * segment to an open dot, three value labels per axis, first/middle/last dates,
 * an inline readout, and a spoken summary on the interactive SVG. Paired level
 * axes align at the first shared complete observation, or round independently
 * when none exists. Signed charts can share a dashed zero line. The readout
 * starts at the latest observation. Without data, callers show their empty state.
 */
export function TrendChart({
  height = 180,
  surface = "var(--color-card)",
  className,
  ...options
}: TrendChartProps) {
  const [selectedId, setSelectedId] = useState<string>();
  // Cheap (a few hundred points at most), so it is rebuilt with the props.
  const model = buildTrendChartModel(options);
  const last = model.rows.at(-1);
  const selected = model.rows.find((row) => row.id === selectedId);
  const inspected = selected ?? last;
  const retainedId = selected?.id === last?.id ? undefined : selected?.id;
  useEffect(() => {
    if (selectedId !== retainedId) {
      setSelectedId(retainedId);
    }
  }, [selectedId, retainedId]);
  if (!inspected) {
    return null;
  }
  const gridAxis = model.axes.left ?? model.axes.right;
  const [start, end] = model.xDomain;
  const showsBars = model.lines.some(({ style }) => style === "bar");
  const xInset = start === end ? 1 : 0;
  const xDomain: [number, number] = [start - xInset, end + xInset];

  return (
    <div className={cn("flex min-w-0 flex-col gap-2.5", className)}>
      <div
        className="w-full"
        style={{ height }}
        onKeyDownCapture={(event) => {
          if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") {
            return;
          }
          const direction = event.key === "ArrowLeft" ? -1 : 1;
          event.preventDefault();
          event.stopPropagation();
          const next = model.rows[model.rows.indexOf(inspected) + direction];
          if (next) {
            setSelectedId(next === last ? undefined : next.id);
          }
        }}
      >
        <ResponsiveContainer width="100%" height="100%">
          <ComposedChart
            data={model.rows}
            aria-label={model.label}
            margin={{
              top: 8,
              right: model.axes.right ? 0 : 6,
              // Without date labels, keep the lowest dots clear of the edge.
              bottom: model.xTicks.length === 0 ? 4 : 0,
              left: model.axes.left ? 0 : 6,
            }}
          >
            {gridAxis ? (
              <CartesianGrid
                vertical={false}
                yAxisId={gridAxis.side}
                horizontalValues={
                  model.zeroAxis ? gridAxis.ticks.filter((tick) => tick !== 0) : gridAxis.ticks
                }
                stroke="var(--color-chart-grid)"
              />
            ) : null}
            <XAxis
              dataKey="x"
              {...(showsBars
                ? { type: "category", scale: "band" }
                : { type: "number", domain: xDomain })}
              ticks={model.xTicks.map((tick) => tick.value)}
              interval={0}
              hide={model.xTicks.length === 0}
              height={24}
              tickSize={0}
              tickMargin={0}
              tick={(props: XAxisTickContentProps) => (
                <XTick {...props} ticks={model.xTicks} centered={showsBars} />
              )}
              tickLine={false}
              axisLine={false}
            />
            {renderYAxis(model.axes.left)}
            {renderYAxis(model.axes.right)}
            {model.zeroAxis ? (
              <ReferenceLine
                y={0}
                yAxisId={model.zeroAxis}
                className="trend-chart-zero-line"
                stroke="var(--color-tertiary-foreground)"
                strokeDasharray="3 3"
              />
            ) : null}
            {model.lines.map((line) => (line.style === "bar" ? renderBar(line) : renderLine(line)))}
            {model.lines.map((line) => renderPartialLine(line, surface))}
            <ReferenceLine
              x={inspected.x}
              yAxisId={gridAxis?.side ?? "left"}
              className="trend-chart-inspection-guide"
              zIndex={DefaultZIndexes.cursorLine}
              stroke="var(--color-tertiary-foreground)"
              strokeDasharray="3 3"
            />
            <InspectionTarget
              rows={model.rows}
              onSelect={(next) => setSelectedId(next === last ? undefined : next.id)}
            />
          </ComposedChart>
        </ResponsiveContainer>
      </div>
      <TrendInspection
        row={inspected}
        model={model}
        period={options.period}
        locale={options.locale}
      />
    </div>
  );
}
