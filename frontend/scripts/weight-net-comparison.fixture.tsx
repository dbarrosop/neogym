// Keep mocked auth/GraphQL and DOM globals local to the fixture subprocess.
import { mock } from "bun:test";
import assert from "node:assert/strict";
import { type DocumentNode, getOperationAST } from "graphql";
import { Window } from "happy-dom";
import { act, type ReactNode } from "react";
import type { TrendChartProps } from "@/components/charts/trend-chart";
import { buildTrendChartModel } from "@/components/charts/trend-chart-model";

const window = new Window({ url: "http://localhost" }) as unknown as typeof globalThis.window;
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

const today = "2026-03-12";
let owner: string | undefined = "account-a";
let bodyFails = true;
let caloriesFail = false;
const requests: { owner: string; operation: string; variables: unknown }[] = [];
const calorieRows = {
  nutritionDays: [
    { logDate: "2026-02-04", nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 100 }] },
    { logDate: "2026-02-10", nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 1000 }] },
    { logDate: "2026-03-09", nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 5000 }] },
    { logDate: "2026-03-11", nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 1000 }] },
    { logDate: today, nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 1234 }] },
  ],
  dailyEnergyEntries: [
    { energyOn: "2026-02-04", activeKcal: 300, restingKcal: null },
    { energyOn: "2026-02-10", activeKcal: 300, restingKcal: null },
    { energyOn: "2026-03-11", activeKcal: 223, restingKcal: null },
    { energyOn: today, activeKcal: 100, restingKcal: null },
  ],
};
mock.module("@/lib/use-local-today", () => ({ useLocalToday: () => today }));
mock.module("@/lib/nhost/auth-provider", () => ({
  useAuth: () => ({ user: owner ? { id: owner } : null }),
}));
mock.module("@tanstack/react-router", () => ({
  Link: ({ to, children }: { to: string; children: ReactNode }) => <a href={to}>{children}</a>,
}));
mock.module("@/components/charts/trend-chart", () => ({
  TrendChart: (props: TrendChartProps) => {
    const model = buildTrendChartModel(props);
    return (
      <div
        role="img"
        aria-label={props.title}
        data-from={props.domain?.start}
        data-through={props.domain?.end}
        data-zero={model.zeroAxis}
        data-aligned={String(model.startAligned)}
        data-axes={JSON.stringify(model.axes)}
        data-series={JSON.stringify(props.series)}
      />
    );
  },
}));
mock.module("@/lib/graphql", () => ({
  gqlRequest: (document: DocumentNode, variables: unknown) => {
    const operation = getOperationAST(document)?.name?.value;
    assert(owner && operation);
    requests.push({ owner, operation, variables });
    switch (operation) {
      case "BodyMeasurements":
        if (owner === "account-a" && bodyFails) {
          throw new Error("Unable to read body");
        }
        return {
          bodyMeasurements:
            owner === "account-a"
              ? [
                  { measuredOn: "2026-03-04", weightKg: 80 },
                  { measuredOn: "2026-03-10", weightKg: 84 },
                  { measuredOn: "2026-03-11", weightKg: 84 },
                ]
              : [],
        };
      case "CalorieHistory":
        if (owner === "account-a" && caloriesFail) {
          throw new Error("Unable to read calories");
        }
        assert.deepEqual(variables, { from: "2026-02-04", through: today });
        return owner === "account-a" ? calorieRows : { nutritionDays: [], dailyEnergyEntries: [] };
      default:
        throw new Error(`Unexpected operation ${operation}`);
    }
  },
}));

const { createRoot } = await import("react-dom/client");
const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
const { OverviewBodyEnergy } = await import("@/components/progress/overview-body-energy");
const { calorieHistoryQueryKey } = await import("@/lib/hooks/use-calorie-history");
const client = new QueryClient({
  defaultOptions: { queries: { retry: false, staleTime: Number.POSITIVE_INFINITY } },
});
const container = document.createElement("div");
document.body.append(container);
const root = createRoot(container);

async function settle(action: () => unknown) {
  await act(async () => {
    await action();
  });
  await act(async () => {
    await new Promise((resolve) => setTimeout(resolve, 20));
  });
}
function render() {
  root.render(
    <QueryClientProvider client={client}>
      <OverviewBodyEnergy />
    </QueryClientProvider>,
  );
}
function button(label: string, within: ParentNode = container) {
  const match = [...within.querySelectorAll("button")].find(
    (element) => (element.getAttribute("aria-label") ?? element.textContent) === label,
  );
  assert(match, `Missing button: ${label}`);
  return match;
}
function section(title: string) {
  const match = [...container.querySelectorAll("section")].find(
    (element) => element.querySelector("h2")?.textContent === title,
  );
  assert(match, `Missing section: ${title}`);
  return match;
}
function plot() {
  return section("Weight change & logged Net").querySelector('[role="img"]');
}
function assertLinks() {
  for (const path of ["/progress/body", "/progress/energy"]) {
    assert(container.querySelector(`a[href="${path}"]`));
  }
}

try {
  await settle(render);
  const card = section("Weight change & logged Net");
  assertLinks();
  assert.deepEqual(
    [...container.querySelectorAll("h2")].map((node) => node.textContent),
    ["Body", "Energy", "Weight change & logged Net"],
  );
  assert.equal(container.querySelector("[aria-pressed], input[type=range]"), null);
  assert.deepEqual(requests.map(({ operation }) => operation).sort(), [
    "BodyMeasurements",
    "CalorieHistory",
  ]);
  const chart = plot();
  assert(chart, "The chart renders immediately with Net even when Weight fails");
  assert.equal(chart.getAttribute("data-zero"), "right");
  assert.match(card.textContent ?? "", /Weight unavailable/);
  let axes = JSON.parse(chart.getAttribute("data-axes") ?? "null");
  assert.equal(axes.left, null);
  assert.equal(axes.right.ticks[1], 0);

  bodyFails = false;
  await settle(() => button("Retry", section("Body")).click());
  assert.equal(requests.at(-1)?.operation, "BodyMeasurements");
  assert.equal(requests.filter(({ operation }) => operation === "CalorieHistory").length, 1);
  assert.equal(chart.getAttribute("data-from"), "2026-02-10");
  assert.equal(chart.getAttribute("data-through"), "2026-03-11");
  assert.equal(chart.getAttribute("data-aligned"), "false");
  axes = JSON.parse(chart.getAttribute("data-axes") ?? "null");
  assert(axes.left.labels.at(-1).endsWith(" kg"));
  assert(axes.right.labels.at(-1).endsWith(" kcal"));
  assert.equal(chart.getAttribute("data-zero"), "left");
  for (const axis of [axes.left, axes.right]) {
    assert.equal(axis.ticks[1], 0, "Both one-sided series center on zero");
    assert.equal(axis.domain[0], -axis.domain[1]);
  }
  const [weight, net] = JSON.parse(chart.getAttribute("data-series") ?? "null");
  assert.equal(weight.name, "Weight change");
  assert.equal(net.rollingAverage, true);
  assert.equal(weight.points.at(-1).value, 4);
  assert.equal(weight.points.at(-1).detail, "Recent: 2 readings · Prior: 1 reading");
  assert.deepEqual(net.points, [
    { date: "2026-02-10", value: 250 }, // Includes the extra warm-up date six days before it.
    { date: "2026-03-11", value: 777 },
  ]);
  const energyPlot = section("Energy").querySelector('[role="img"]');
  assert.equal(energyPlot?.getAttribute("data-from"), "2026-02-11");
  assert.equal(energyPlot?.getAttribute("data-zero"), "left");
  assert.deepEqual(JSON.parse(energyPlot?.getAttribute("data-series") ?? "null")[1].points, [
    { date: "2026-03-11", value: 777 },
  ]);

  // A failed background refetch leaves both series visible; only Energy retries.
  const exactKey = calorieHistoryQueryKey("2026-02-04", today, owner);
  caloriesFail = true;
  await settle(() => client.refetchQueries({ queryKey: exactKey }));
  assert.match(section("Energy").textContent ?? "", /Unable to read calories/);
  assert.equal(
    JSON.parse(plot()?.getAttribute("data-series") ?? "null")[1].points.at(-1).value,
    777,
  );
  caloriesFail = false;
  await settle(() => button("Retry", section("Energy")).click());
  assert.equal(requests.at(-1)?.operation, "CalorieHistory");
  assert.equal(requests.filter(({ operation }) => operation === "BodyMeasurements").length, 2);

  owner = "account-b";
  await settle(render);
  assertLinks();
  assert.equal(plot(), null, "The new owner cannot see the previous owner's chart");
  assert.match(card.textContent ?? "", /No comparable weeks for weight/);
  assert.match(card.textContent ?? "", /No dates with both food and energy/);
  assert.equal(requests.filter(({ owner }) => owner === "account-b").length, 2);
} finally {
  await act(async () => root.unmount());
  client.clear();
}
process.stdout.write("Overview keeps both detail cards and one owner-scoped dual-axis chart.\n");
