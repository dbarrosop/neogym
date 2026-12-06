// Run separately so DOM globals and boundary mocks cannot leak into other tests.
import { mock } from "bun:test";
import assert from "node:assert/strict";
import { Window as TestWindow } from "happy-dom";
import { act, type ReactNode } from "react";
import { todayLocalISO } from "@/lib/dates";
import { addLocalDateDays, localDateToDate } from "@/lib/nutrition";

const dom = new TestWindow({ url: "http://localhost" });
const window = dom as unknown as typeof globalThis.window;
Object.assign(globalThis, {
  window,
  document: window.document,
  navigator: window.navigator,
  HTMLElement: window.HTMLElement,
  Node: window.Node,
  ResizeObserver: window.ResizeObserver,
  requestAnimationFrame: window.requestAnimationFrame.bind(window),
  cancelAnimationFrame: window.cancelAnimationFrame.bind(window),
  IS_REACT_ACT_ENVIRONMENT: true,
});
const today = todayLocalISO();
const middle = addLocalDateDays(today, -1);
const start = addLocalDateDays(today, -2);
const benchStart = addLocalDateDays(today, -6);
const stamp = (day: string) => {
  const date = localDateToDate(day);
  assert(date);
  return date.getTime();
};

let search: { days?: number } = {};
mock.module("@tanstack/react-router", () => ({
  createFileRoute: () => (options: unknown) => ({
    options,
    useSearch: () => search,
    useNavigate:
      () =>
      ({
        search: update,
        replace,
      }: {
        search?: (previous: typeof search) => typeof search;
        replace?: boolean;
      } = {}) => {
        if (update) {
          assert.equal(replace, true);
          search = update(search);
        }
      },
  }),
  Link: ({ to, children, className }: { to: string; children: ReactNode; className?: string }) => (
    <a href={to} className={className}>
      {children}
    </a>
  ),
}));
mock.module("@/components/shell/area-tabs", () => ({ AreaTabs: () => null }));
mock.module("@/components/progress/quick-entry-forms", () => ({
  QuickBodyMeasurementForm: () => null,
  QuickDailyEnergyForm: () => null,
}));
mock.module("@/components/today-energy-estimate", () => ({ TodayEnergyEstimate: () => null }));
// Body's photo card reads its own count; it isn't a chart (see progress-photos.fixture.tsx).
mock.module("@/components/progress-photos/photo-summary-card", () => ({
  PhotoSummaryCard: () => null,
}));
mock.module("@/lib/nhost/auth-provider", () => ({
  useAuth: () => ({ user: { id: "test-user" } }),
}));
mock.module("@/lib/use-local-today", () => ({ useLocalToday: () => today }));
mock.module("@/lib/graphql", () => ({
  gqlRequest: () => {
    throw new Error("Chart labels must use the plotted query data without extra requests");
  },
}));

const { createRoot } = await import("react-dom/client");
const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
const { ResponsiveContainer } = await import("recharts");
const { Route: Muscles } = await import("@/routes/_authed/progress/muscles");
const { Route: Strength } = await import("@/routes/_authed/progress/strength");
const { Route: Overview } = await import("@/routes/_authed/progress/overview");
const { formatChartDate, formatDateRange, metricFormat } = await import("@/lib/metric-format");
const { weekStartOf, weeklyVolumeLabel } = await import("@/lib/strength-progress");
const { chartWindow } = await import("@/lib/rolling-average");
const { calorieHistoryQueryKey } = await import("@/lib/hooks/use-calorie-history");
const { Route: Body } = await import("@/routes/_authed/progress/body/index");
const { Route: Energy } = await import("@/routes/_authed/progress/energy/index");
const { bodyMeasurementsQueryKey } = await import("@/lib/hooks/use-body-measurements");
const { dailyEnergyListQueryKey, dailyEnergyRangeQueryKey } = await import(
  "@/lib/hooks/use-daily-energy"
);
const client = new QueryClient({
  defaultOptions: { queries: { retry: false, staleTime: Number.POSITIVE_INFINITY } },
});
// Muscles and Strength (and Overview) read their default 8-week periods.
client.setQueryData(["progress", "muscles", today, 56, "test-user"], {
  muscleSetProgress: [
    {
      day: start,
      muscleGroup: "chest",
      rollingDirectSets: 8,
      rollingIndirectSets: 0,
      rollingWeightedSets: 8,
    },
    {
      day: today,
      muscleGroup: "chest",
      rollingDirectSets: 12,
      rollingIndirectSets: 1,
      rollingWeightedSets: 12.5,
    },
  ],
});
client.setQueryData(["progress", "strength", today, 8, "test-user"], {
  strengthProgress: [
    ...[92.5, 100, null].map((estimatedOneRepMax, index) => ({
      exerciseId: "bench",
      sessionId: `bench-${index}`,
      startedAt: new Date(stamp([benchStart, middle, today][index] ?? today)).toISOString(),
      volume: 500,
      estimatedOneRepMax,
      exercise: { id: "bench", name: "Bench Press" },
    })),
    ...[0, 100].map((volume, index) => ({
      exerciseId: "row",
      sessionId: `row-${index}`,
      startedAt: new Date(stamp(index === 0 ? start : today)).toISOString(),
      volume,
      estimatedOneRepMax: null,
      exercise: { id: "row", name: "Row" },
    })),
  ],
});
// Body and Energy: every measurement, the energy list (with its count), the
// energy-out chart's 30-day range and the Calories card's 30-day history.
client.setQueryData(bodyMeasurementsQueryKey("test-user"), {
  bodyMeasurements: [
    { id: "body-3", measuredOn: today, weightKg: 80.9, bodyFatPct: 17.5 },
    { id: "body-2", measuredOn: middle, weightKg: 81.7, bodyFatPct: 18.2 },
    { id: "body-1", measuredOn: start, weightKg: 82.4, bodyFatPct: null },
  ],
});
const energyRows = [
  { id: "energy-1", energyOn: start, activeKcal: 350, restingKcal: 1800 },
  { id: "energy-2", energyOn: middle, activeKcal: null, restingKcal: 1750 },
  { id: "energy-3", energyOn: today, activeKcal: 0, restingKcal: null },
];
client.setQueryData(dailyEnergyListQueryKey("test-user"), {
  pages: [
    {
      dailyEnergyEntries: [...energyRows].reverse().map((row) => ({ ...row, notes: null })),
      dailyEnergyEntriesAggregate: { aggregate: { count: energyRows.length } },
    },
  ],
  pageParams: [0],
});
const energyRange = chartWindow(30, today);
client.setQueryData(dailyEnergyRangeQueryKey(energyRange.start, today, "test-user"), {
  dailyEnergyEntries: energyRows,
});
client.setQueryData(calorieHistoryQueryKey(energyRange.fetchFrom, today, "test-user"), {
  nutritionDays: [
    [start, 1000, 200],
    [middle, 1000, 250],
    [today, 400, 200],
  ].map(([logDate, grams, snapshotKcalPer100g]) => ({
    id: `day-${logDate}`,
    logDate,
    nutritionLogEntries: [{ id: `log-${logDate}`, grams, snapshotKcalPer100g }],
  })),
  dailyEnergyEntries: energyRows,
});

const container = document.createElement("div");
document.body.append(container);
const root = createRoot(container);
async function settle(action: () => unknown = () => undefined) {
  await act(async () => {
    await action();
    await new Promise((resolve) => setTimeout(resolve, 20));
  });
}
type ChartRoute = typeof Muscles | typeof Strength | typeof Overview | typeof Body | typeof Energy;
async function checkChart(route: ChartRoute, labels: string[], keyboard = true) {
  const Component = route.options.component;
  assert(Component);
  await settle(() =>
    root.render(
      <QueryClientProvider client={client}>
        <ResponsiveContainer width={640} height={240}>
          <Component />
        </ResponsiveContainer>
      </QueryClientProvider>,
    ),
  );
  const selector = keyboard ? 'svg[role="application"]' : 'svg[role="img"]';
  for (
    let attempt = 0;
    attempt < 50 && container.querySelectorAll(selector).length === 0;
    attempt += 1
  ) {
    // biome-ignore lint/performance/noAwaitInLoops: Let real Recharts resolve dimensions and state.
    await settle();
  }
  const charts = [...container.querySelectorAll(selector)];
  assert.deepEqual(
    charts.map((chart) => chart.getAttribute("aria-label")),
    labels,
  );
  if (keyboard) {
    const chart = charts[0];
    assert(chart);
    assert.equal(chart.getAttribute("tabindex"), "0", "Keep Recharts keyboard accessibility");
    assert.equal(chart.closest('[role="img"]'), null, "Do not hide the interactive SVG");
    const readout = container.querySelector<HTMLElement>("[data-chart-inspection]");
    assert(readout?.textContent?.trim(), "An observation is selected before focus");
  }
  for (const query of client.getQueryCache().getAll()) {
    assert.equal(query.state.error, null, "Seeded chart queries must not fail silently");
  }
  return charts;
}

// Muscles, Strength and Overview: spoken summaries (lowest, highest, average,
// latest; rolling averages skip their average; partial weeks named last).
const chartDate = (day: string) => formatChartDate(day);
/** The seeded strength volume by Monday week: this week partial, an earlier week complete. */
function weeklyVolumeSummary() {
  const volumes = new Map<string, number>();
  const sessions: [string, number][] = [
    [benchStart, 500],
    [middle, 500],
    [today, 500],
    [start, 0],
    [today, 100],
  ];
  for (const [day, volume] of sessions) {
    const week = weekStartOf(day);
    volumes.set(week, (volumes.get(week) ?? 0) + volume);
  }
  const thisWeek = weekStartOf(today);
  const partial = `This week so far: ${weeklyVolumeLabel(volumes.get(thisWeek) ?? 0)}.`;
  const lastWeek = [...volumes.keys()].find((week) => week < thisWeek);
  if (!lastWeek) {
    return `Weekly strength volume. ${partial}`;
  }
  const week = chartDate(lastWeek);
  const value = weeklyVolumeLabel(volumes.get(lastWeek) ?? 0);
  return `Weekly strength volume, week of ${week}: latest ${value} in the week of ${week}. ${partial}`;
}
const bothAxes = (date: string) =>
  `on the right. The series align on ${chartDate(date)}. The scales are separate.`;

try {
  await checkChart(Muscles, [
    `Chest trailing seven-day weighted sets, ${chartDate(start)} to ${chartDate(today)}: lowest 8 sets, highest 12.5 sets, average ${metricFormat.sets(10.25)} sets, latest 12.5 sets on ${chartDate(today)}.`,
  ]);
  const [, bench] = await checkChart(Strength, [
    weeklyVolumeSummary(),
    `Bench Press volume and estimated one-rep max, ${chartDate(benchStart)} to ${chartDate(today)}. Volume: lowest 500 kg, highest 500 kg, average 500 kg, latest 500 kg on ${chartDate(today)}. Est. 1RM: lowest 92.5 kg, highest 100 kg, average ${metricFormat.estimatedOneRepMax(96.25)}, latest 100 kg on ${chartDate(middle)}. Volume on the left axis, Est. 1RM ${bothAxes(benchStart)}`,
    `Row volume, ${chartDate(start)} to ${chartDate(today)}: lowest 0 kg, highest 100 kg, average 50 kg, latest 100 kg on ${chartDate(today)}.`,
  ]);
  assert(bench);
  assert.deepEqual(
    [...bench.querySelectorAll(".recharts-xAxis-tick-labels text")].map((tick) => tick.textContent),
    [chartDate(benchStart), chartDate(addLocalDateDays(today, -3)), chartDate(today)],
    "The middle tick names the elapsed-date midpoint, not the middle workout date",
  );
  const volumeDots = [
    ...bench.querySelectorAll('circle.trend-chart-dot-line[fill="var(--color-chart-1)"]'),
  ];
  assert.equal(volumeDots.length, 3);
  const [firstX, middleX, lastX] = volumeDots.map((dot) => Number(dot.getAttribute("cx")));
  assert(firstX !== undefined && middleX !== undefined && lastX !== undefined && lastX > firstX);
  assert(
    Math.abs((middleX - firstX) / (lastX - firstX) - 5 / 6) < 0.001,
    "The five-day gap takes five times the space of the one-day gap",
  );
  // Body: one paired plot, not two independent first-value alignments.
  const { weight, weightAverage, bodyFat: fat, kcal } = metricFormat;
  const weightMean = (82.4 + 81.7 + 80.9) / 3;
  const fatMean = (18.2 + 17.5) / 2;
  const bodyLabel = `Weight and body fat trend, ${chartDate(start)} to ${chartDate(today)}. Weight · Daily: lowest 80.9 kg, highest 82.4 kg, average ${weight(weightMean)}, latest 80.9 kg on ${chartDate(today)}. Weight · 7-day avg: lowest ${weightAverage(weightMean)}, highest 82.4 kg, latest ${weightAverage(weightMean)} on ${chartDate(today)}. Body fat · Daily: lowest 17.5 %, highest 18.2 %, average ${fat(fatMean)}, latest 17.5 % on ${chartDate(today)}. Body fat · 7-day avg: lowest ${fat(fatMean)}, highest 18.2 %, latest ${fat(fatMean)} on ${chartDate(today)}. Weight in kg on the left, body fat in percent on the right. Separate scales; similar slopes don’t mean equal changes. The averages align on ${chartDate(middle)}.`;
  await checkChart(Body, [bodyLabel]);
  function bodyRadio(value: string) {
    const input = container.querySelector<HTMLInputElement>(
      `input[type="radio"][value="${value}"]`,
    );
    assert(input);
    return input;
  }
  assert.equal(bodyRadio("30").checked, true);
  await settle(() => bodyRadio("90").click());
  assert.equal(search.days, 90);
  await settle(() => bodyRadio("weekly").click());
  assert.equal(bodyRadio("90").checked, true, "Changing modes preserves the selected period");
  assert.equal(container.querySelectorAll('svg[role="application"]').length, 0);
  assert.equal(container.querySelectorAll('section[aria-label="Measurements"] tbody tr').length, 3);
  assert.match(container.textContent ?? "", /No comparable weeks in this period/);
  await settle(() => bodyRadio("trend").click());
  await checkChart(Body, [bodyLabel]);
  search = {};
  // Energy: today's partial row closes the energy-out summary; Calories
  // consumed adds today's intake so far, net uses full days only.
  const signed = metricFormat.netKcal;
  await checkChart(Energy, [
    `Active and resting energy per day, ${chartDate(start)} to ${chartDate(middle)}. Active: latest 350 kcal on ${chartDate(start)}. Resting: lowest 1,750 kcal, highest 1,800 kcal, average 1,775 kcal, latest 1,750 kcal on ${chartDate(middle)}. Today so far: 0 kcal.`,
    `Calories consumed per day and 7-day average, ${chartDate(start)} to ${chartDate(middle)}. Daily: lowest ${kcal(2000)}, highest ${kcal(2500)}, average ${kcal(2250)}, latest ${kcal(2500)} on ${chartDate(middle)}. 7-day avg: lowest ${kcal(2000)}, highest ${kcal(2250)}, latest ${kcal(2250)} on ${chartDate(middle)}. Today so far: ${kcal(800)}.`,
    `Net calories, daily and 7-day average, ${chartDate(start)} to ${chartDate(middle)}. Daily: lowest ${signed(-150)}, highest ${signed(750)}, average ${signed(300)}, latest ${signed(750)} on ${chartDate(middle)}. 7-day avg: lowest ${signed(-150)}, highest ${signed(300)}, latest ${signed(300)} on ${chartDate(middle)}. Dashed zero line.`,
  ]);
  // "Average out" covers the full days in the chart's window, never today.
  const averageOut = () =>
    container.querySelector('section[aria-label="Energy trend"] dt')?.textContent?.trim();
  const coverage = `2 of 7 dates with food and energy · through ${chartDate(middle)}`;
  assert(container.textContent?.includes(coverage));
  assert.equal(
    averageOut(),
    `Average out · 2 recorded days · ${chartDate(start)}–${chartDate(middle)}`,
  );
  await settle(() =>
    client.setQueryData(dailyEnergyRangeQueryKey(energyRange.start, today, "test-user"), {
      dailyEnergyEntries: energyRows.slice(0, 1),
    }),
  );
  assert.equal(averageOut(), `Average out · 1 recorded day · ${chartDate(start)}`);
  assert.equal(
    container.querySelector('section[aria-label="Energy days"] [aria-live]')?.textContent,
    "3 of 3 days",
  );

  // Overview shares Muscles/Strength's eight-week cache and Body's measurement list.
  // Its calorie query covers today and 30 completed dates, with the usual warm-up.
  const overviewRange = chartWindow(31, today);
  const prior = addLocalDateDays(today, -10);
  client.setQueryData(bodyMeasurementsQueryKey("test-user"), {
    bodyMeasurements: [
      { id: "body-3", measuredOn: today, weightKg: 80.9, bodyFatPct: 17.5 },
      { id: "body-2", measuredOn: middle, weightKg: 81.7, bodyFatPct: 18.2 },
      { id: "body-1", measuredOn: start, weightKg: 82.4, bodyFatPct: null },
      { id: "body-prior", measuredOn: prior, weightKg: 80, bodyFatPct: null },
    ],
  });
  client.setQueryData(calorieHistoryQueryKey(overviewRange.fetchFrom, today, "test-user"), {
    nutritionDays: [
      {
        id: "food-only",
        logDate: addLocalDateDays(today, -3),
        nutritionLogEntries: [{ id: "food-only-entry", grams: 1000, snapshotKcalPer100g: 900 }],
      },
      {
        id: "day-1",
        logDate: start,
        nutritionLogEntries: [{ id: "log-1", grams: 1000, snapshotKcalPer100g: 200 }],
      },
      {
        id: "day-2",
        logDate: middle,
        nutritionLogEntries: [{ id: "log-2", grams: 1000, snapshotKcalPer100g: 250 }],
      },
      {
        id: "day-3",
        logDate: today,
        nutritionLogEntries: [{ id: "log-3", grams: 400, snapshotKcalPer100g: 200 }],
      },
    ],
    dailyEnergyEntries: [
      { id: "overview-energy-1", energyOn: start, activeKcal: 350, restingKcal: 1800 },
      { id: "overview-energy-2", energyOn: middle, activeKcal: 500, restingKcal: 1750 },
    ],
  });
  const weights = [82.4, (82.4 + 81.7) / 2, (82.4 + 81.7 + 80.9) / 3];
  const bodyFat = [18.2, (18.2 + 17.5) / 2];
  const net = metricFormat.netKcal;
  await checkChart(Overview, [
    weeklyVolumeSummary(),
    `Weight and body fat 7-day averages, ${chartDate(prior)} to ${chartDate(today)}. Weight · 7-day avg: lowest ${metricFormat.weightAverage(80)}, highest ${metricFormat.weightAverage(Math.max(...weights))}, latest ${metricFormat.weightAverage(weights[2] ?? 0)} on ${chartDate(today)}. Body fat · 7-day avg: lowest ${metricFormat.bodyFat(bodyFat[1] ?? 0)}, highest 18.2 %, latest ${metricFormat.bodyFat(bodyFat[1] ?? 0)} on ${chartDate(today)}. Weight · 7-day avg on the left axis, Body fat · 7-day avg ${bothAxes(middle)} No readings ${formatDateRange(addLocalDateDays(prior, 1), addLocalDateDays(start, -1))}; the lines join across the gap.`,
    `Net calories, daily and 7-day average, ${chartDate(start)} to ${chartDate(middle)}. Daily: lowest ${net(-150)}, highest ${net(250)}, average ${net(50)}, latest ${net(250)} on ${chartDate(middle)}. 7-day avg: lowest ${net(-150)}, highest ${net(50)}, latest ${net(50)} on ${chartDate(middle)}. Dashed zero line.`,
    `Weekly weight change and logged Net 7-day average, ${chartDate(start)} to ${chartDate(middle)}. Weight change: lowest ${metricFormat.weightChange((weights[1] ?? 0) - 80)}, highest ${metricFormat.weightChange(2.4)}, average ${metricFormat.weightChange((2.4 + (weights[1] ?? 0) - 80) / 2)}, latest ${metricFormat.weightChange((weights[1] ?? 0) - 80)} on ${chartDate(middle)}. Logged Net · 7-day avg: lowest ${net(-150)}, highest ${net(50)}, latest ${net(50)} on ${chartDate(middle)}. Weight change on the left axis (kg): latest seven days versus the preceding seven. Gaps in weight change mean no comparison; isolated points can use a single reading in a week. Logged Net on the right axis (kcal). Shared dashed zero line.`,
  ]);
  assert(container.textContent?.includes(coverage));
  assert(container.textContent?.includes("Consumed 2,250 · burned 2,200 per day"));
  assert.equal(
    container.querySelector('[role="img"][aria-label^="Most trained"]')?.getAttribute("aria-label"),
    "Most trained muscles over the last 7 days: Chest 12.5",
  );

  // A pause in weigh-ins can break the weight line even when logged Net continues.
  const observations = Array.from({ length: 28 }, (_, i) => ({
    offset: i + 1,
    date: addLocalDateDays(today, -(i + 1)),
  }));
  await settle(() => {
    client.setQueryData(bodyMeasurementsQueryKey("test-user"), {
      bodyMeasurements: observations
        .filter(({ offset }) => offset < 8 || offset > 18)
        .map(({ date, offset }) => ({ id: date, measuredOn: date, weightKg: 80 + offset / 20 })),
    });
    client.setQueryData(calorieHistoryQueryKey(overviewRange.fetchFrom, today, "test-user"), {
      nutritionDays: observations.map(({ date }) => ({
        id: date,
        logDate: date,
        nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 1700 }],
      })),
      dailyEnergyEntries: observations.map(({ date }) => ({
        id: date,
        energyOn: date,
        activeKcal: 450,
        restingKcal: 1450,
      })),
    });
  });
  const comparison = container.querySelector(
    'svg[aria-label^="Weekly weight change and logged Net"]',
  );
  const comparisonLabel = comparison?.getAttribute("aria-label") ?? "";
  assert(comparisonLabel.includes("Gaps in weight change mean no comparison"), comparisonLabel);
  assert(comparisonLabel.includes("Logged Net · 7-day avg: lowest −200 kcal"), comparisonLabel);
  assert(
    !comparisonLabel.includes("No readings") && !comparisonLabel.includes("join across"),
    comparisonLabel,
  );
} finally {
  act(() => root.unmount());
  client.clear();
  await dom.happyDOM.close();
}
console.info("Progress charts announce their trends and retain chart keyboard access.");
