import { describe, expect, test } from "bun:test";
import { buildBodyDetailTrend, buildBodyTrend } from "./body-trend";
import { metricFormat } from "./metric-format";
import { addLocalDateDays } from "./nutrition";

const day = (value: number) => `2026-11-${String(value).padStart(2, "0")}`;

describe("body trend", () => {
  test("rolling averages use the seven days ending at each reading (iOS parity)", () => {
    const trend = buildBodyTrend(
      [
        { measuredOn: day(1), weightKg: 70, bodyFatPct: null },
        { measuredOn: day(3), weightKg: "72", bodyFatPct: null },
        { measuredOn: day(9), weightKg: 71, bodyFatPct: null },
      ],
      { today: day(12), start: day(1) },
    );
    expect(trend.weight.rollingAverage).toEqual([
      { date: day(1), value: 70 },
      { date: day(3), value: 71 },
      { date: day(9), value: 71.5 },
    ]);
    expect(trend.bodyFat.rollingAverage).toEqual([]);
    expect(trend.isEmpty).toBe(false);
  });

  test("warm-up readings feed the first averages but are not plotted", () => {
    const trend = buildBodyTrend(
      [
        { measuredOn: "2026-10-10", weightKg: 72 },
        { measuredOn: "2026-10-14", weightKg: 71 },
        { measuredOn: "2026-10-20", weightKg: 70 },
      ],
      { today: "2026-11-12", start: "2026-10-14" },
    );
    expect(trend.weight.readings.map((reading) => reading.date)).toEqual([
      "2026-10-14",
      "2026-10-20",
    ]);
    expect(trend.weight.rollingAverage).toEqual([
      { date: "2026-10-14", value: 71.5 },
      { date: "2026-10-20", value: 70.5 },
    ]);
  });

  test("the week average, its change and the latest reading match Today's card", () => {
    const rows = [
      { measuredOn: day(1), weightKg: 72, bodyFatPct: 13.4 },
      { measuredOn: day(4), weightKg: 71.6, bodyFatPct: null },
      { measuredOn: day(7), weightKg: 70.8, bodyFatPct: 12.8 },
      { measuredOn: day(10), weightKg: 70.6, bodyFatPct: null },
      { measuredOn: day(12), weightKg: 70.85, bodyFatPct: 12.6 },
    ];
    const trend = buildBodyTrend(rows, { today: day(12), start: "2026-10-14" });
    // Week: 6 to 12 Nov. Prior week: 30 Oct to 5 Nov.
    expect(trend.weight.weekAverage).toBeCloseTo((70.8 + 70.6 + 70.85) / 3, 10);
    expect(trend.weight.priorWeekAverage).toBeCloseTo((72 + 71.6) / 2, 10);
    expect(trend.weight.weekChange).toBeCloseTo((70.8 + 70.6 + 70.85) / 3 - 71.8, 10);
    expect(trend.weight.latest).toEqual({ date: day(12), value: 70.85 });
    expect(trend.bodyFat.latest).toEqual({ date: day(12), value: 12.6 });
    expect(trend.bodyFat.weekAverage).toBeCloseTo(12.7, 10);
    expect(trend.bodyFat.priorWeekAverage).toBe(13.4);
  });

  test("weekly change uses 13 warm-up local dates, rejects day 14 and today's reading is complete", () => {
    const start = "2026-11-05"; // crosses the US fall DST transition after Nov 1
    const result = buildBodyDetailTrend(
      [
        { measuredOn: "2026-10-22", weightKg: 100, bodyFatPct: 100 },
        { measuredOn: "2026-10-23", weightKg: 70, bodyFatPct: 24 },
        { measuredOn: start, weightKg: 71.25, bodyFatPct: 23.5 },
      ],
      { today: start, start },
    );
    const [weight] = result.weeklyChange.weight;
    const [fat] = result.weeklyChange.bodyFat;
    expect(weight).toMatchObject({ date: start, value: 1.25, currentCount: 1, priorCount: 1 });
    expect(fat).toMatchObject({ date: start, value: -0.5, currentCount: 1, priorCount: 1 });
    expect(result.weight.readings).toHaveLength(1);
    expect(metricFormat.weightChange(1.2)).toEqual("+1.2 kg");
    expect(metricFormat.bodyFatChange(-0.5)).toEqual("−0.5 pp");
  });

  test("keeps real zero, count-qualified segments, isolated singletons, and no empty-window points", () => {
    const start = day(8);
    const today = day(30);
    const trend = buildBodyDetailTrend(
      [
        ...[1, 2, 7, 8, 9, 11, 25, 26, 30].map((date) => ({
          measuredOn: day(date),
          weightKg: 70.1,
        })),
      ],
      { today, start },
    );
    expect(
      trend.weeklyChange.weight.map(({ date, value, currentCount, priorCount }) => [
        date,
        value,
        currentCount,
        priorCount,
      ]),
    ).toEqual([
      [day(8), 0, 3, 1],
      [day(9), 0, 3, 2],
      [day(11), 0, 4, 2],
    ]);
    expect(trend.weeklyChange.weight.map(({ segment }) => segment)).toEqual([3, 4, 4]);
    expect(trend.weeklyChange.bodyFat).toEqual([]);
    expect(metricFormat.weightChange(0)).toBe("0.0 kg");
    expect(metricFormat.bodyFatChange(-0)).toBe("0.0 pp");

    const dense = buildBodyDetailTrend(
      Array.from({ length: 11 }, (_, index) => ({ measuredOn: day(index + 1), weightKg: 71 })),
      { today: addLocalDateDays(day(11), 1), start },
    );
    expect(dense.weeklyChange.weight.map((point) => point.segment)).toEqual([7, 8, 8, 8]);
    expect(dense.weeklyChange.weight.at(-1)?.date).toBe(day(11));
    expect(dense.weight.weekChange).toBe(0); // a dated caption need not have a plotted point today
  });

  test("readings every third day keep one line when both windows have coverage", () => {
    const rows = Array.from({ length: 14 }, (_, index) => ({
      measuredOn: addLocalDateDays("2026-10-20", index * 3),
      weightKg: 73 - index * 0.25,
    }));
    const points = buildBodyDetailTrend(rows, { today: day(30), start: day(1) }).weeklyChange
      .weight;
    expect(points.map(({ date }) => date)).toEqual(
      rows.slice(4).map(({ measuredOn }) => measuredOn),
    );
    expect(
      points.every(({ currentCount, priorCount }) => currentCount >= 2 && priorCount >= 2),
    ).toBe(true);
    expect(new Set(points.map(({ segment }) => segment)).size).toBe(1);
  });

  test("no readings in the window is empty; no prior week has no change", () => {
    const trend = buildBodyTrend([{ measuredOn: day(12), weightKg: 70 }], {
      today: day(12),
      start: day(10),
    });
    expect(trend.weight.weekChange).toBeNull();
    expect(buildBodyTrend([], { today: day(12), start: day(1) }).isEmpty).toBe(true);
  });
});
