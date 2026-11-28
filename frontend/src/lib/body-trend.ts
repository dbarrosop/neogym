// Weight and body fat for Today, Progress › Overview and Progress › Body:
// each metric's readings in a chart window, the trailing 7-day average at each
// reading (fed by warm-up readings before the window), the latest reading,
// and the average of the last seven local days against the seven before.
// Mirrors NeoGymKit `BodyTrendSummary` / `BodyMetricTrend` (TodaySummary.swift).

import { addLocalDateDays } from "@/lib/nutrition";
import {
  type DatedValue,
  dayNumber,
  mean,
  numericOrNull,
  rollingAverage,
  withinWindow,
} from "@/lib/rolling-average";

/** A body measurement row as the GraphQL queries return it. */
export interface BodyMeasurementRow {
  measuredOn: string;
  weightKg?: unknown;
  bodyFatPct?: unknown;
}

export interface BodyMetricTrend {
  /** Readings dated within the window, oldest first. */
  readings: DatedValue[];
  /**
   * At each reading in the window, the mean of the readings dated within the
   * seven local days ending on it, warm-up readings before the window included.
   */
  rollingAverage: DatedValue[];
  /** The newest reading on or before the window's end, even before the window. */
  latest: DatedValue | null;
  /** Mean of the readings dated today and the six days before. */
  weekAverage: number | null;
  /** Mean of the readings dated 7 to 13 days before today. */
  priorWeekAverage: number | null;
  /** `weekAverage − priorWeekAverage`; shown neutral (no weight goal). */
  weekChange: number | null;
}

export interface BodyTrend {
  weight: BodyMetricTrend;
  bodyFat: BodyMetricTrend;
  /** No reading of either metric in the window. */
  isEmpty: boolean;
}

export interface BodyTrendOptions {
  /** Today's local date: the 7-day average and its change end here. */
  today: string;
  /** First plotted date. Fetch from six days earlier for full averages. */
  start: string;
  /** Last plotted date (default `today`). */
  end?: string;
}

function metricTrend(readings: DatedValue[], options: BodyTrendOptions): BodyMetricTrend {
  const { today, start } = options;
  const end = options.end ?? today;
  const upToEnd = readings.filter((reading) => reading.date <= end);
  const weekStart = addLocalDateDays(today, -6);
  const priorStart = addLocalDateDays(today, -13);
  const weekAverage = mean(
    withinWindow(readings, weekStart, today).map((reading) => reading.value),
  );
  const priorWeekAverage = mean(
    readings
      .filter((reading) => reading.date >= priorStart && reading.date < weekStart)
      .map((reading) => reading.value),
  );
  return {
    readings: withinWindow(upToEnd, start, end),
    rollingAverage: withinWindow(rollingAverage(upToEnd), start, end),
    latest: upToEnd.at(-1) ?? null,
    weekAverage,
    priorWeekAverage,
    weekChange:
      weekAverage === null || priorWeekAverage === null ? null : weekAverage - priorWeekAverage,
  };
}

function readingsOf(
  rows: readonly BodyMeasurementRow[],
  pick: (row: BodyMeasurementRow) => unknown,
) {
  return rows
    .flatMap((row) => {
      const value = numericOrNull(pick(row));
      return value === null ? [] : [{ date: row.measuredOn, value }];
    })
    .sort((left, right) => left.date.localeCompare(right.date));
}

/**
 * Both body metrics from measurement rows (any order). The metrics are
 * independent, so a body-fat-only reading still shows.
 */
export function buildBodyTrend(
  rows: readonly BodyMeasurementRow[],
  options: BodyTrendOptions,
): BodyTrend {
  return trendFromReadings(bodyReadings(rows), options);
}

function bodyReadings(rows: readonly BodyMeasurementRow[]) {
  return {
    weight: readingsOf(rows, (row) => row.weightKg),
    bodyFat: readingsOf(rows, (row) => row.bodyFatPct),
  };
}

function trendFromReadings(readings: ReturnType<typeof bodyReadings>, options: BodyTrendOptions) {
  const weight = metricTrend(readings.weight, options);
  const bodyFat = metricTrend(readings.bodyFat, options);
  return {
    weight,
    bodyFat,
    isEmpty: weight.readings.length === 0 && bodyFat.readings.length === 0,
  };
}

export function buildBodyDetailTrend(
  rows: readonly BodyMeasurementRow[],
  options: BodyTrendOptions,
) {
  const readings = bodyReadings(rows);
  const domain = { start: options.start, end: options.end ?? options.today };
  return {
    ...trendFromReadings(readings, options),
    weeklyChange: {
      weight: buildBodyWeeklyChange(readings.weight, domain),
      bodyFat: buildBodyWeeklyChange(readings.bodyFat, domain),
    },
  };
}

export function buildWeightWeeklyChange(
  rows: readonly BodyMeasurementRow[],
  domain: { start: string; end: string },
) {
  return buildBodyWeeklyChange(
    readingsOf(rows, (row) => row.weightKg),
    domain,
  );
}

export interface BodyWeeklyChangePoint extends DatedValue {
  currentCount: number;
  priorCount: number;
  /** Successive readings share a segment if both comparisons have at least two readings per window. */
  segment: number;
}

function readingCount(count: number) {
  return `${count} ${count === 1 ? "reading" : "readings"}`;
}

export function bodyWeeklyChangeCoverage({
  currentCount,
  priorCount,
}: Pick<BodyWeeklyChangePoint, "currentCount" | "priorCount">): string {
  return `Recent: ${readingCount(currentCount)} · Prior: ${readingCount(priorCount)}`;
}

/** Two seven-local-date means at each reading (oldest first), with 13 warm-up dates. */
export function buildBodyWeeklyChange(
  readings: readonly DatedValue[],
  { start, end }: { start: string; end: string },
): BodyWeeklyChangePoint[] {
  const sorted = withinWindow(readings, addLocalDateDays(start, -13), end).map((point) => ({
    ...point,
    day: dayNumber(point.date),
  }));
  const points: BodyWeeklyChangePoint[] = [];
  let prior = 0;
  let current = 0;
  let previousIndex: number | undefined;
  for (const [index, reading] of sorted.entries()) {
    const { day } = reading;
    while ((sorted[current]?.day ?? day) < day - 6) {
      current += 1;
    }
    while ((sorted[prior]?.day ?? day) < day - 13) {
      prior += 1;
    }
    if (reading.date < start || current === prior) {
      continue;
    }
    const currentCount = index - current + 1;
    const priorCount = current - prior;
    const previous = points.at(-1);
    // An unmeasured date is not a gap, but a skipped comparison breaks the line.
    const connected =
      previous !== undefined &&
      previousIndex === index - 1 &&
      Math.min(previous.currentCount, previous.priorCount, currentCount, priorCount) > 1;
    // Each window has at most seven daily rows. Summing locally avoids
    // residual error accumulating over the full measurement history.
    const average = (from: number, to: number) =>
      sorted.slice(from, to).reduce((sum, point) => sum + point.value, 0) / (to - from);
    const value = average(current, index + 1) - average(prior, current);
    points.push({
      date: reading.date,
      value: Math.abs(value) < 1e-10 ? 0 : value,
      currentCount,
      priorCount,
      segment: connected ? previous.segment : index,
    });
    previousIndex = index;
  }
  return points;
}
