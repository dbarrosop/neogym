import { describe, expect, it } from "bun:test";
import { calculateDailyEnergyBalance, calculateDailyEnergyProjection } from "./daily-energy";

const today = "2026-11-02";
const input = {
  date: today,
  today,
  caloriesIn: 2000,
  dailyEnergy: { energyOn: today, activeKcal: "400", restingKcal: "1000" },
  history: [
    { energyOn: "2026-11-01", restingKcal: "1700" },
    { energyOn: "2026-10-26", restingKcal: "1900" },
  ],
};

describe("today energy projection", () => {
  it("takes the midpoint of the two middle readings and keeps actuals unchanged", () => {
    expect(calculateDailyEnergyProjection(input)).toEqual({
      estimatedBurnedKcal: 2200,
      estimatedNetKcal: -200,
      restingMedianKcal: 1800,
      historyDayCount: 2,
    });
    expect(
      calculateDailyEnergyBalance({
        caloriesIn: 2000,
        activeKcal: 400,
        restingKcal: 1000,
        hasEnergyEntry: true,
      }).net,
    ).toBe(600);
  });

  it("uses the median of distinct dates, not the mean or the median of unique values", () => {
    const history = [
      { energyOn: "2026-10-05", restingKcal: 1700 },
      { energyOn: "2026-10-06", restingKcal: 9000 },
      ...input.history,
    ];
    expect(calculateDailyEnergyProjection({ ...input, history })).toMatchObject({
      restingMedianKcal: 1800,
      historyDayCount: 4,
    });
    history.push({ energyOn: "2026-10-07", restingKcal: 700 });
    expect(calculateDailyEnergyProjection({ ...input, history })).toMatchObject({
      restingMedianKcal: 1700,
      historyDayCount: 5,
    });
  });

  it("includes all 28 previous local dates across DST and year boundaries", () => {
    const history = Array.from({ length: 27 }, (_, i) => ({
      energyOn: `2026-10-${String(i + 5).padStart(2, "0")}`,
      restingKcal: 1800,
    }));
    history.push({ energyOn: "2026-11-01", restingKcal: 1800 });
    expect(calculateDailyEnergyProjection({ ...input, history })?.historyDayCount).toBe(28);
    expect(
      calculateDailyEnergyProjection({
        ...input,
        date: "2027-01-01",
        today: "2027-01-01",
        dailyEnergy: { energyOn: "2027-01-01", activeKcal: "0", restingKcal: "0" },
        history: [{ energyOn: "2026-12-04", restingKcal: "1800" }],
      })?.estimatedBurnedKcal,
    ).toBe(1800);
  });

  it("ignores today, future, old, missing, zero, invalid and duplicate historical values", () => {
    expect(
      calculateDailyEnergyProjection({
        ...input,
        history: [
          { energyOn: today, restingKcal: "100" },
          { energyOn: "2026-11-03", restingKcal: "9000" },
          { energyOn: "2026-10-04", restingKcal: "9000" },
          { energyOn: "2026-10-26", restingKcal: "" },
          { energyOn: "2026-10-27", restingKcal: "0" },
          { energyOn: "2026-10-28", restingKcal: "-1" },
          { energyOn: "2026-10-29", restingKcal: "NaN" },
          { energyOn: "2026-10-30", restingKcal: "30000" },
          { energyOn: "2026-10-31", restingKcal: null },
          { energyOn: "2026-11-01", restingKcal: "1800,50" },
          { energyOn: "2026-11-01", restingKcal: "9000" },
        ],
      }),
    ).toMatchObject({ restingMedianKcal: 1800.5, historyDayCount: 1 });
  });

  it("floors resting at the already recorded value without adding the baseline twice", () => {
    expect(
      calculateDailyEnergyProjection({
        ...input,
        dailyEnergy: { energyOn: today, activeKcal: "400", restingKcal: "2000" },
      }),
    ).toMatchObject({ estimatedBurnedKcal: 2400, estimatedNetKcal: -400 });
  });

  it("keeps missing current components at zero but requires a current row and history", () => {
    expect(
      calculateDailyEnergyProjection({
        ...input,
        dailyEnergy: { energyOn: today, restingKcal: "1000" },
      })?.estimatedBurnedKcal,
    ).toBe(1800);
    expect(calculateDailyEnergyProjection({ ...input, dailyEnergy: null })).toBeNull();
    expect(calculateDailyEnergyProjection({ ...input, history: [] })).toBeNull();
    expect(calculateDailyEnergyProjection({ ...input, date: "2026-11-01" })).toBeNull();
    expect(calculateDailyEnergyProjection({ ...input, date: "2026-11-03" })).toBeNull();
    expect(calculateDailyEnergyProjection({ ...input, caloriesIn: Number.NaN })).toBeNull();
    expect(
      calculateDailyEnergyProjection({
        ...input,
        dailyEnergy: { energyOn: today, activeKcal: "Infinity" },
      }),
    ).toBeNull();
  });

  it("uses the same signed net semantics for deficit, balance and surplus", () => {
    for (const caloriesIn of [0, 2200, 3000]) {
      expect(calculateDailyEnergyProjection({ ...input, caloriesIn })?.estimatedNetKcal).toBe(
        caloriesIn - 2200,
      );
    }
  });
});

describe("remaining activity", () => {
  const dailyEnergy = {
    ...input.dailyEnergy,
    notes: "Imported from Apple Health",
    updatedAt: new Date(2026, 10, 2, 13, 15, 30).toISOString(),
  };
  const remainingKcal = Array.from({ length: 25 }, (_, hour) =>
    hour <= 13 ? 360 : 12 * (24 - hour),
  );
  const activityProfile = { profileOn: "2026-10-27", dayCount: 7, remainingKcal };
  const imported = { ...input, dailyEnergy, activityProfile };

  it("interpolates the local update time to the second, not the current time", () => {
    // 13:15:30 is 930 seconds into the drop from 360 to 120 kcal.
    expect(calculateDailyEnergyProjection(imported)).toMatchObject({
      estimatedBurnedKcal: 2498,
      estimatedNetKcal: -498,
    });
    expect(calculateDailyEnergyProjection({ ...imported, history: [] })).toBeNull();
    expect(calculateDailyEnergyProjection({ ...imported, dailyEnergy: null })).toBeNull();
  });

  it("uses independent sample ends and ignores later sync times", () => {
    const local = (time: string) => new Date(`${today}T${time}`).toISOString();
    const entry = {
      ...dailyEnergy,
      restingKcal: 1651,
      activeKcal: 740,
      restingThrough: local("21:40:00"),
      activeThrough: local("21:30:00"),
      updatedAt: local("22:00:00"),
    };
    const reading = { ...imported, dailyEnergy: entry, caloriesIn: 2565 };
    // 1,651 + 175 remaining rest, plus 740 + 30 remaining activity.
    const expected = { estimatedBurnedKcal: 2596, estimatedNetKcal: -31 };
    expect(calculateDailyEnergyProjection(reading)).toMatchObject(expected);
    expect(
      calculateDailyEnergyProjection({
        ...reading,
        dailyEnergy: { ...entry, updatedAt: local("23:45:00") },
      }),
    ).toMatchObject(expected);
    expect(calculateDailyEnergyProjection({ ...reading, activityProfile: null })).toMatchObject({
      estimatedBurnedKcal: 2566,
      estimatedNetKcal: -1,
    });
    for (const patch of [
      { restingThrough: "invalid" },
      { restingThrough: local("22:01:00") },
      { restingThrough: new Date(2026, 10, 1, 21).toISOString() },
      { restingKcal: null },
    ]) {
      expect(
        calculateDailyEnergyProjection({ ...reading, dailyEnergy: { ...entry, ...patch } })
          ?.estimatedBurnedKcal,
      ).toBe(2570); // Keep the 30 active kcal even without usable rest coverage.
    }
    expect(
      calculateDailyEnergyProjection({ ...reading, dailyEnergy: { ...entry, notes: "Edited" } })
        ?.estimatedNetKcal,
    ).toBe(25);
    for (const activeThrough of [null, local("22:01:00"), "invalid"]) {
      expect(
        calculateDailyEnergyProjection({ ...reading, dailyEnergy: { ...entry, activeThrough } })
          ?.estimatedBurnedKcal,
      ).toBe(2590); // Activity falls back to 22:00; rest still uses 21:40.
    }
  });

  it("converges on the measured total on either side of the historical median", () => {
    const end = new Date(`${today}T23:59:59`).toISOString();
    for (const restingKcal of [1750, 1826]) {
      const reading = { ...dailyEnergy, restingKcal, restingThrough: end, updatedAt: end };
      expect(
        calculateDailyEnergyProjection({ ...input, dailyEnergy: reading })?.estimatedBurnedKcal,
      ).toBeCloseTo(400 + restingKcal + 1800 / 86400, 5);
    }
  });

  it("uses the first and final hourly segments and keeps the recorded resting floor", () => {
    for (const [time, extra] of [
      ["00:00:00", 360],
      ["23:30:00", 6],
    ] as const) {
      expect(
        calculateDailyEnergyProjection({
          ...imported,
          dailyEnergy: {
            ...dailyEnergy,
            restingKcal: "2000",
            updatedAt: new Date(`${today}T${time}`).toISOString(),
          },
          activityProfile: { ...activityProfile, profileOn: today, dayCount: 28 },
        })?.estimatedBurnedKcal,
      ).toBe(2400 + extra);
    }
  });

  it("adds nothing for manual or edited rows, or an invalid or other-day timestamp", () => {
    for (const entry of [
      input.dailyEnergy,
      { ...dailyEnergy, notes: null },
      { ...dailyEnergy, notes: `${dailyEnergy.notes} ` },
      { ...dailyEnergy, updatedAt: null },
      { ...dailyEnergy, updatedAt: "invalid" },
      { ...dailyEnergy, updatedAt: today },
      { ...dailyEnergy, updatedAt: new Date(2026, 10, 1, 23, 59).toISOString() },
      { ...dailyEnergy, updatedAt: new Date(2026, 10, 3, 0, 1).toISOString() },
    ]) {
      expect(calculateDailyEnergyProjection({ ...imported, dailyEnergy: entry })).toMatchObject({
        estimatedBurnedKcal: 2200,
        estimatedNetKcal: -200,
      });
    }
  });

  it("falls back to recorded activity for missing, stale, future or invalid profiles", () => {
    for (const profile of [
      null,
      ...["2026-10-26", "2026-11-03", "2026-10-32"].map((profileOn) => ({
        ...activityProfile,
        profileOn,
      })),
      ...[6, 7.5, 29].map((dayCount) => ({ ...activityProfile, dayCount })),
      ...[
        null,
        {},
        remainingKcal.slice(1),
        [...remainingKcal, 0],
        new Array(25).fill(0),
        remainingKcal.with(0, 30_000),
        remainingKcal.with(0, Number.POSITIVE_INFINITY),
        remainingKcal.with(1, Number.NaN),
        remainingKcal.with(1, 361),
        remainingKcal.with(23, -1),
        remainingKcal.with(24, 1),
        remainingKcal.map(String),
      ].map((curve) => ({ ...activityProfile, remainingKcal: curve })),
    ]) {
      expect(
        calculateDailyEnergyProjection({ ...imported, activityProfile: profile })
          ?.estimatedBurnedKcal,
      ).toBe(2200);
    }
  });
});
