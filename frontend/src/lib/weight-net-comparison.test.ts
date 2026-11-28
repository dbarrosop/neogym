import { expect, test } from "bun:test";
import { fileURLToPath } from "node:url";
import { buildCalorieTrend } from "@/lib/calorie-trend";
import { chartWindow, dayNumber } from "@/lib/rolling-average";
import { buildWeightNetComparison, inspectWeightNet } from "@/lib/weight-net-comparison";

test("Overview comparison shares query observers and keeps independent retry states", () => {
  const fixture = fileURLToPath(
    new URL("../../scripts/weight-net-comparison.fixture.tsx", import.meta.url),
  );
  const result = Bun.spawnSync([process.execPath, fixture], { timeout: 10_000 });
  expect({ code: result.exitCode, stderr: result.stderr.toString() }).toEqual({
    code: 0,
    stderr: "",
  });
  expect(result.stdout.toString()).toContain("independent owner-scoped states");
}, 15_000);

const today = "2026-03-12";
const measurements = [
  ["2026-01-28", 80],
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

test("one 30-date local domain preserves zeros, window coverage and gaps independently", () => {
  const { start } = chartWindow(30, today);
  const trend = buildCalorieTrend(data, { start, today });
  const comparison = buildWeightNetComparison(today, measurements, {
    trend,
    completeRange: { start, end: "2026-03-11" },
  });
  expect(comparison.domain).toEqual({ start: "2026-02-10", end: "2026-03-11" });
  expect(dayNumber(comparison.domain.end) - dayNumber(comparison.domain.start)).toBe(29);
  expect(inspectWeightNet(comparison, "2026-02-10")).toMatchObject({
    weight: { value: 2, currentCount: 1, priorCount: 1 },
    net: undefined,
    netOutsideHistory: true,
  });
  expect(inspectWeightNet(comparison, "2026-02-11").net).toMatchObject({
    value: 100 / 3,
    dates: 3,
  });
  const sunday = inspectWeightNet(comparison, "2026-03-08");
  expect(sunday.weight).toMatchObject({ value: 0, currentCount: 4, priorCount: 2 });
  expect(sunday.net).toMatchObject({ value: 0, dates: 3 });
  expect(inspectWeightNet(comparison, "2026-03-09")).toEqual({
    weight: undefined,
    net: undefined,
    netOutsideHistory: false,
  });
  const tuesday = inspectWeightNet(comparison, "2026-03-10");
  expect(tuesday.weight?.segment).not.toBe(sunday.weight?.segment);
  expect(tuesday.net).toBeUndefined();
  const latest = inspectWeightNet(comparison, "2026-03-11");
  expect(latest.weight?.value).toBeCloseTo(0.4);
  expect(latest.weight?.segment).toBe(tuesday.weight?.segment);
  expect(latest.net).toMatchObject({ value: -50, dates: 4 });
  expect(latest.net?.segment).not.toBe(sunday.net?.segment);
  expect(comparison.net.some(({ date }) => date === today)).toBe(false);
  expect(comparison.weight.some(({ date }) => date === today)).toBe(false);
});

test("older calorie bounds leave later dates outside history without hiding weight", () => {
  const trend = buildCalorieTrend(data, { start: "2026-02-09", today: "2026-03-10" });
  const comparison = buildWeightNetComparison(today, measurements, {
    trend,
    completeRange: { start: "2026-02-09", end: "2026-03-09" },
  });
  expect(comparison.netRange).toEqual({ start: "2026-02-10", end: "2026-03-09" });
  expect(comparison.net.at(-1)?.date).toBe("2026-03-08");
  expect(inspectWeightNet(comparison, "2026-03-09").netOutsideHistory).toBe(false);
  expect(inspectWeightNet(comparison, "2026-03-11")).toMatchObject({
    net: undefined,
    netOutsideHistory: true,
  });
  expect(inspectWeightNet(comparison, "2026-03-11").weight?.value).toBeCloseTo(0.4);
});
