import { type BodyMeasurementRow, buildWeightWeeklyChange } from "@/lib/body-trend";
import type { CalorieTrend } from "@/lib/calorie-trend";
import { addLocalDateDays } from "@/lib/nutrition";
import {
  chartWindow,
  type DatedValue,
  dateFromDayNumber,
  dayNumber,
  withinWindow,
} from "@/lib/rolling-average";

export const COMPARISON_DAYS = 30;

type DateRange = { start: string; end: string };

function withCalendarGaps<T extends DatedValue & { segment?: number }>(points: readonly T[]) {
  let segment = 0;
  return points.map((point, index) => {
    const previous = points[index - 1];
    if (
      previous &&
      (dayNumber(point.date) - dayNumber(previous.date) !== 1 || point.segment !== previous.segment)
    ) {
      segment += 1;
    }
    return { ...point, segment };
  });
}

/** A display-only join. Warm-up dates may feed averages but cannot widen loaded Net coverage. */
export function buildWeightNetComparison(
  today: string,
  measurements: readonly BodyMeasurementRow[],
  calories: { trend: CalorieTrend; completeRange: DateRange } | null,
) {
  const { start, end } = chartWindow(COMPARISON_DAYS, addLocalDateDays(today, -1));
  const domain = { start, end };
  const weight = withCalendarGaps(buildWeightWeeklyChange(measurements, domain));
  const netRange = calories && {
    start: dateFromDayNumber(Math.max(dayNumber(calories.completeRange.start), dayNumber(start))),
    end: dateFromDayNumber(Math.min(dayNumber(calories.completeRange.end), dayNumber(end))),
  };
  const net =
    calories && netRange
      ? withCalendarGaps(withinWindow(calories.trend.netAverage, netRange.start, netRange.end)).map(
          (point) => ({
            ...point,
            dates: calories.trend.netDateCounts.get(point.date) ?? 0,
          }),
        )
      : [];
  return { domain, weight, net, netRange };
}

export function inspectWeightNet(
  comparison: ReturnType<typeof buildWeightNetComparison>,
  date: string,
) {
  return {
    weight: comparison.weight.find((point) => point.date === date),
    net: comparison.net.find((point) => point.date === date),
    netOutsideHistory:
      !!comparison.netRange && (date < comparison.netRange.start || date > comparison.netRange.end),
  };
}
