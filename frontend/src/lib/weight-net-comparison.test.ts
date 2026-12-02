import { expect, test } from "bun:test";
import { fileURLToPath } from "node:url";
import { buildCalorieTrend } from "@/lib/calorie-trend";
import { chartWindow, dayNumber } from "@/lib/rolling-average";
import { buildWeightNetTrend } from "@/lib/weight-net-comparison";

test("Overview has one permanent dual-axis chart and shares owner-scoped reads", () => {
  const fixture = fileURLToPath(
    new URL("../../scripts/weight-net-comparison.fixture.tsx", import.meta.url),
  );
  const result = Bun.spawnSync([process.execPath, fixture], { timeout: 10_000 });
  expect({ code: result.exitCode, stderr: result.stderr.toString() }).toEqual({
    code: 0,
    stderr: "",
  });
  expect(result.stdout.toString()).toContain("one owner-scoped dual-axis chart");
}, 15_000);

const today = "2026-03-12";
const measurements = [
  ["2026-01-28", 84],
  ["2026-02-05", 80],
  ["2026-02-10", 82],
  ["2026-02-28", 80],
  ["2026-03-01", 80],
  ["2026-03-02", 80],
  ["2026-03-06", 80],
  ["2026-03-07", 80],
  ["2026-03-08", 80],
  ["2026-03-10", 80],
  ["2026-03-11", 82],
  [today, 105],
].map(([measuredOn, weightKg]) => ({ measuredOn: String(measuredOn), weightKg }));
const data = {
  nutritionDays: [
    ["2026-02-05", 100],
    ["2026-02-10", 400],
    ["2026-02-11", 200],
    ["2026-03-05", 2100],
    ["2026-03-07", 1100],
    ["2026-03-08", 2000],
    ["2026-03-09", 5000],
    ["2026-03-11", 1800],
    [today, 2900],
  ].map(([logDate, kcal]) => ({
    logDate: String(logDate),
    nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: kcal }],
  })),
  dailyEnergyEntries: [
    ["2026-02-05", 200],
    ["2026-02-10", 200],
    ["2026-02-11", 200],
    ["2026-03-05", 2200],
    ["2026-03-07", 1000],
    ["2026-03-08", 2000],
    ["2026-03-10", 2000],
    ["2026-03-11", 2000],
    [today, 2000],
  ].map(([energyOn, activeKcal]) => ({
    energyOn: String(energyOn),
    activeKcal,
    restingKcal: null,
  })),
};

test("plots signed weekly weight change and the existing Net average over 30 complete local dates", () => {
  const { start } = chartWindow(30, today);
  const trend = buildCalorieTrend(data, { start, today });
  const comparison = buildWeightNetTrend(today, 30, measurements, trend.netAverage);
  expect(comparison.domain).toEqual({ start: "2026-02-10", end: "2026-03-11" });
  expect(dayNumber(comparison.domain.end) - dayNumber(comparison.domain.start)).toBe(29);
  expect(comparison.weight[0]).toMatchObject({
    date: "2026-02-10",
    value: -3,
    currentCount: 2,
    priorCount: 1,
  });
  expect(comparison.weight.some(({ date }) => date === "2026-02-28")).toBe(false);
  expect(comparison.weight.find(({ date }) => date === "2026-03-08")?.value).toBe(0);
  expect(comparison.weight.at(-1)?.value).toBeCloseTo(0.4);
  expect(comparison.net[0]).toEqual({ date: "2026-02-11", value: 100 / 3 });
  expect(comparison.net.find(({ date }) => date === "2026-03-08")?.value).toBe(0);
  expect(comparison.net.at(-1)?.value).toBe(-50);
  expect(comparison.net.some(({ date }) => date === "2026-03-09" || date === "2026-03-10")).toBe(
    false,
  );
  expect(comparison.weight.some(({ date }) => date === today)).toBe(false);
  expect(comparison.net.some(({ date }) => date === today)).toBe(false);
});

test("retains either observed series without inventing a point for the other", () => {
  expect(buildWeightNetTrend(today, 30, measurements, []).net).toEqual([]);
  const net = [{ date: "2026-03-11", value: 0 }];
  expect(
    buildWeightNetTrend(
      today,
      30,
      [{ measuredOn: "2026-03-11", weightKg: 80 }],
      [...net, { date: today, value: 900 }],
    ),
  ).toMatchObject({
    weight: [],
    net,
  });
});
