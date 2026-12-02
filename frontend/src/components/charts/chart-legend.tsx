import {
  type ChartColor,
  chartColor,
  type TrendSeriesStyle,
} from "@/components/charts/trend-chart-model";
import { cn } from "@/lib/utils";

/**
 * A legend key drawn like its series: a 16 × 3 line for lines and averages;
 * daily readings add a dot on a half-opacity line.
 */
export function ChartSwatch({
  color,
  style = "line",
  className,
}: {
  color: ChartColor;
  style?: TrendSeriesStyle;
  className?: string;
}) {
  const fill = chartColor(color);
  if (style === "daily") {
    return (
      <span
        aria-hidden="true"
        data-swatch="daily"
        className={cn("relative inline-block h-2 w-4 flex-none", className)}
      >
        <span
          className="absolute inset-x-0 top-[3px] h-0.5 opacity-50"
          style={{ backgroundColor: fill }}
        />
        <span
          className="absolute top-px left-[5px] size-1.5 rounded-full"
          style={{ backgroundColor: fill }}
        />
      </span>
    );
  }
  if (style === "bar") {
    return (
      <span
        aria-hidden="true"
        className={cn("inline-block h-2.5 w-3 flex-none rounded-sm", className)}
        style={{ backgroundColor: fill }}
      />
    );
  }
  return (
    <span
      aria-hidden="true"
      data-swatch="line"
      className={cn("inline-block h-[3px] w-4 flex-none rounded-[2px]", className)}
      style={{ backgroundColor: fill }}
    />
  );
}
