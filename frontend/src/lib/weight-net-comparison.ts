import { type BodyMeasurementRow, buildWeightWeeklyChange } from "@/lib/body-trend";
import { addLocalDateDays } from "@/lib/nutrition";
import { chartWindow, type DatedValue, withinWindow } from "@/lib/rolling-average";

/** Pair Body’s weekly weight change with the existing Net average, through yesterday. */
export function buildWeightNetTrend(
  today: string,
  days: number,
  measurements: readonly BodyMeasurementRow[],
  netAverage: readonly DatedValue[],
) {
  const { start, end } = chartWindow(days, addLocalDateDays(today, -1));
  return {
    domain: { start, end },
    weight: buildWeightWeeklyChange(measurements, { start, end }),
    net: withinWindow(netAverage, start, end),
  };
}
