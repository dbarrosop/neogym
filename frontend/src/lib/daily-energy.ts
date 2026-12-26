import { z } from "zod";
import { HEALTH_IMPORT_NOTE } from "./health-import";
import { addLocalDateDays, formatLocalDate, isValidLocalDate } from "./nutrition";
import type { EntryFormError } from "./progress-entries";

export interface DailyEnergyFormValues {
  energyOn: string;
  activeKcal: string;
  restingKcal: string;
  notes: string;
}

export type DailyEnergyNumericValue = number | string | null | undefined;

export interface DailyEnergyBalanceInput {
  caloriesIn: number;
  activeKcal?: DailyEnergyNumericValue;
  restingKcal?: DailyEnergyNumericValue;
  hasEnergyEntry: boolean;
}

export interface DailyEnergyBalance {
  caloriesIn: number;
  caloriesOut: number | null;
  net: number | null;
  state: "intake-only" | "deficit" | "surplus" | "balanced";
}

export const RESTING_HISTORY_DAYS = 28;

export interface DailyEnergyBalanceEntry {
  activeKcal?: DailyEnergyNumericValue;
  restingKcal?: DailyEnergyNumericValue;
  notes?: string | null;
  updatedAt?: string | null;
  activeThrough?: string | null;
  restingThrough?: string | null;
}

export interface DailyEnergyProjectionEntry extends DailyEnergyBalanceEntry {
  energyOn: string;
}

interface EnergyActivityProfile {
  profileOn: string;
  dayCount: number;
  remainingKcal: unknown;
}

export interface DailyEnergyProjection {
  estimatedBurnedKcal: number;
  estimatedNetKcal: number;
  restingMedianKcal: number;
  historyDayCount: number;
}

/** Read-only today projection. Missing historical dates are not zero-kcal days. */
export function calculateDailyEnergyProjection({
  date,
  today,
  caloriesIn,
  dailyEnergy,
  history,
  activityProfile,
}: {
  date: string;
  today: string;
  caloriesIn: number;
  dailyEnergy: DailyEnergyProjectionEntry | null;
  history: DailyEnergyProjectionEntry[];
  activityProfile?: EnergyActivityProfile | null;
}): DailyEnergyProjection | null {
  if (
    date !== today ||
    dailyEnergy?.energyOn !== today ||
    !Number.isFinite(caloriesIn) ||
    caloriesIn < 0
  ) {
    return null;
  }
  const dates = new Set(
    Array.from({ length: RESTING_HISTORY_DAYS }, (_, i) => addLocalDateDays(today, -i - 1)),
  );
  const values = new Map<string, number>();
  for (const entry of history) {
    const value = projectionEnergyNumber(entry.restingKcal);
    if (dates.has(entry.energyOn) && value !== null && value > 0 && !values.has(entry.energyOn)) {
      values.set(entry.energyOn, value);
    }
  }
  const sorted = [...values.values()].sort((a, b) => a - b);
  const lower = sorted[Math.floor((sorted.length - 1) / 2)];
  const upper = sorted[Math.floor(sorted.length / 2)];
  if (lower === undefined || upper === undefined) {
    return null;
  }
  const restingMedianKcal = (lower + upper) / 2;
  const active =
    dailyEnergy.activeKcal == null ? 0 : projectionEnergyNumber(dailyEnergy.activeKcal);
  const resting =
    dailyEnergy.restingKcal == null ? 0 : projectionEnergyNumber(dailyEnergy.restingKcal);
  if (active === null || resting === null) {
    return null;
  }
  const timing = energyProjectionTiming(dailyEnergy);
  const remaining = remainingActivityKcal(dailyEnergy.energyOn, timing.activity, activityProfile);
  const projectedResting =
    resting > 0 && timing.restingFractionRemaining !== null
      ? resting + restingMedianKcal * timing.restingFractionRemaining
      : Math.max(resting, restingMedianKcal);
  const estimatedBurnedKcal = active + projectedResting + remaining;
  return {
    estimatedBurnedKcal,
    estimatedNetKcal: caloriesIn - estimatedBurnedKcal,
    restingMedianKcal,
    historyDayCount: values.size,
  };
}

function projectionEnergyNumber(value: DailyEnergyNumericValue): number | null {
  if (value == null || (typeof value === "string" && value.trim() === "")) {
    return null;
  }
  const numeric = typeof value === "number" ? value : Number(value.replace(",", "."));
  return Number.isFinite(numeric) && numeric >= 0 && numeric < DAILY_ENERGY_KCAL_MAX
    ? numeric
    : null;
}

const NUMERIC_INPUT = /^\d{0,5}([.,]\d{0,2})?$/;
const NORMALIZED_KCAL = /^\d{1,5}(\.\d{0,2})?$/;

// Mirror the DB CHECK constraints in
// backend/nhost/migrations/default/1790000530000_daily_energy/up.sql so the
// user gets inline feedback rather than a generic Hasura error toast.
export const DAILY_ENERGY_KCAL_MIN = 0;
export const DAILY_ENERGY_KCAL_MAX = 30_000;

const energyTimestamp = z.string().datetime({ offset: true, local: true });
const remainingCurve = z.array(z.number().nonnegative().lt(DAILY_ENERGY_KCAL_MAX)).length(25);

function parseEnergyTime(value: string | null | undefined): Date | null {
  const parsed = energyTimestamp.safeParse(value);
  if (!parsed.success) {
    return null;
  }
  const time = new Date(parsed.data);
  return Number.isFinite(time.getTime()) ? time : null;
}

// Mirror NeoGymKit's EnergyProjectionTiming. Never advance the cutoffs with the display clock.
function energyProjectionTiming(entry: DailyEnergyProjectionEntry) {
  if (entry.notes !== HEALTH_IMPORT_NOTE) {
    return { activity: null, restingFractionRemaining: null };
  }
  const updatedAt = parseEnergyTime(entry.updatedAt);
  function sampleEnd(value: string | null | undefined) {
    const time = parseEnergyTime(value);
    return time && (!updatedAt || time <= updatedAt) && formatLocalDate(time) === entry.energyOn
      ? time
      : null;
  }
  const active = entry.activeKcal == null ? null : sampleEnd(entry.activeThrough);
  const resting = sampleEnd(entry.restingThrough);
  // Elapsed time between local midnights includes short and long DST days.
  const start = new Date(`${entry.energyOn}T00:00:00`).getTime();
  const end = new Date(`${addLocalDateDays(entry.energyOn, 1)}T00:00:00`).getTime();
  return {
    activity: active ?? updatedAt,
    restingFractionRemaining:
      resting && resting.getTime() > start ? (end - resting.getTime()) / (end - start) : null,
  };
}

function remainingActivityKcal(
  day: string,
  cutoff: Date | null,
  profile: EnergyActivityProfile | null | undefined,
): number {
  if (
    !cutoff ||
    formatLocalDate(cutoff) !== day ||
    !profile ||
    !isValidLocalDate(profile.profileOn) ||
    profile.profileOn < addLocalDateDays(day, -6) ||
    profile.profileOn > day ||
    !Number.isInteger(profile.dayCount) ||
    profile.dayCount < 7 ||
    profile.dayCount > 28
  ) {
    return 0;
  }
  const curve = remainingCurve.safeParse(profile.remainingKcal).data;
  if (
    !curve?.[0] ||
    curve[24] !== 0 ||
    curve.some((value, i) => i > 0 && value > (curve[i - 1] ?? 0))
  ) {
    return 0;
  }
  const hour = cutoff.getHours();
  const fraction = cutoff.getMinutes() / 60 + cutoff.getSeconds() / 3600;
  const start = curve[hour] ?? 0;
  const end = curve[hour + 1] ?? 0;
  return start + fraction * (end - start);
}

const dailyEnergyFormSchema = z
  .object({
    energyOn: z.string().min(1, "Date is required."),
    activeKcal: z.string(),
    restingKcal: z.string(),
    notes: z.string(),
  })
  .superRefine((values, ctx) => {
    validateKcalField(values.activeKcal, "activeKcal", "Active energy", ctx);
    validateKcalField(values.restingKcal, "restingKcal", "Resting energy", ctx);

    if (values.activeKcal.trim() === "" && values.restingKcal.trim() === "") {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["activeKcal"],
        message: "Enter active energy, resting energy, or both.",
      });
    }
  });

export function acceptsDailyEnergyNumericInput(value: string): boolean {
  return value === "" || NUMERIC_INPUT.test(value);
}

export function validateDailyEnergyFormValues(
  values: DailyEnergyFormValues,
): { success: true; values: DailyEnergyFormValues } | { success: false; message: string } {
  const result = dailyEnergyFormSchema.safeParse(values);
  if (!result.success) {
    return {
      success: false,
      message: result.error.issues[0]?.message ?? "Check the energy values and try again.",
    };
  }

  return {
    success: true,
    values: {
      energyOn: result.data.energyOn,
      activeKcal: normalizeKcalInput(result.data.activeKcal),
      restingKcal: normalizeKcalInput(result.data.restingKcal),
      notes: result.data.notes.trim(),
    },
  };
}

export function calculateDailyEnergyBalance({
  caloriesIn,
  activeKcal,
  restingKcal,
  hasEnergyEntry,
}: DailyEnergyBalanceInput): DailyEnergyBalance {
  if (!hasEnergyEntry) {
    return { caloriesIn, caloriesOut: null, net: null, state: "intake-only" };
  }

  const caloriesOut = normalizeEnergyNumber(activeKcal) + normalizeEnergyNumber(restingKcal);
  const net = caloriesIn - caloriesOut;
  let state: DailyEnergyBalance["state"] = "balanced";
  if (net < 0) {
    state = "deficit";
  } else if (net > 0) {
    state = "surplus";
  }
  return { caloriesIn, caloriesOut, net, state };
}

/** GraphQL insert/update columns: empty values are null. */
export function dailyEnergyInput(values: DailyEnergyFormValues) {
  return {
    energyOn: values.energyOn,
    activeKcal: values.activeKcal ? values.activeKcal : null,
    restingKcal: values.restingKcal ? values.restingKcal : null,
    notes: values.notes ? values.notes : null,
  };
}

/**
 * A failed write in the user's terms. A date that already has an entry (the
 * per-user date UNIQUE key) belongs under the Date field, so the form shows it
 * inline instead of overwriting the other entry.
 */
export function dailyEnergyMutationError(error: Error, action: "save" | "delete"): EntryFormError {
  const message = error.message;
  if (message.includes("daily_energy_user_date_key")) {
    return { message: "You already have an energy entry for this date.", field: "date" };
  }
  if (message.includes("daily_energy_at_least_one_value_check")) {
    return { message: "Enter active energy, resting energy, or both.", field: null };
  }
  if (
    message.includes("daily_energy_active_kcal_range_check") ||
    message.includes("daily_energy_resting_kcal_range_check")
  ) {
    return {
      message: `Energy must be at least ${DAILY_ENERGY_KCAL_MIN} and less than ${DAILY_ENERGY_KCAL_MAX} kcal.`,
      field: null,
    };
  }
  return { message: `Failed to ${action}: ${message}`, field: null };
}

export function dailyEnergyMutationErrorMessage(error: Error, action: "save" | "delete"): string {
  return dailyEnergyMutationError(error, action).message;
}

function normalizeKcalInput(value: string): string {
  return value.trim().replace(",", ".");
}

function normalizeEnergyNumber(value: DailyEnergyNumericValue): number {
  if (value === null || value === undefined) {
    return 0;
  }
  const numeric = typeof value === "number" ? value : Number(value.replace(",", "."));
  return Number.isFinite(numeric) ? numeric : 0;
}

function validateKcalField(
  rawValue: string,
  path: "activeKcal" | "restingKcal",
  label: string,
  ctx: z.RefinementCtx,
) {
  const value = normalizeKcalInput(rawValue);
  if (value === "") {
    return;
  }
  if (!NORMALIZED_KCAL.test(value)) {
    ctx.addIssue({
      code: z.ZodIssueCode.custom,
      path: [path],
      message: `${label} must be a number with up to 2 decimal places.`,
    });
    return;
  }
  const n = Number(value);
  if (!Number.isFinite(n) || n < DAILY_ENERGY_KCAL_MIN || n >= DAILY_ENERGY_KCAL_MAX) {
    ctx.addIssue({
      code: z.ZodIssueCode.custom,
      path: [path],
      message: `${label} must be at least ${DAILY_ENERGY_KCAL_MIN} and less than ${DAILY_ENERGY_KCAL_MAX} kcal.`,
    });
  }
}
