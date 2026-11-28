// Keep mocked auth/GraphQL and DOM globals local to the fixture subprocess.
import { mock } from "bun:test";
import assert from "node:assert/strict";
import { type DocumentNode, getOperationAST } from "graphql";
import { Window } from "happy-dom";
import { act, type ReactNode } from "react";
import type { TrendChartProps } from "@/components/charts/trend-chart";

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
    { logDate: "2026-03-09", nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 5000 }] },
    { logDate: "2026-03-11", nutritionLogEntries: [{ grams: 100, snapshotKcalPer100g: 1000 }] },
  ],
  dailyEnergyEntries: [{ energyOn: "2026-03-11", activeKcal: 223, restingKcal: null }],
};
mock.module("@/lib/use-local-today", () => ({ useLocalToday: () => today }));
mock.module("@/lib/nhost/auth-provider", () => ({
  useAuth: () => ({ user: owner ? { id: owner } : null }),
}));
mock.module("@tanstack/react-router", () => ({
  Link: ({ to, children }: { to: string; children: ReactNode }) => <a href={to}>{children}</a>,
}));
mock.module("@/components/charts/trend-chart", () => ({
  TrendChart: ({ domain, inspectionDate, zeroLine }: TrendChartProps) => (
    <div
      data-from={domain?.start}
      data-through={domain?.end}
      data-cursor={inspectionDate}
      data-zero={zeroLine}
    />
  ),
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
        assert.deepEqual(variables, { from: "2026-02-05", through: today });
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
function status(date: string) {
  const element = container.querySelector('[role="status"]');
  assert(element);
  assert.equal(element.querySelector("time")?.dateTime, date);
  return element.textContent ?? "";
}
function assertLinks() {
  for (const path of ["/progress/body", "/progress/energy"]) {
    assert(container.querySelector(`a[href="${path}"]`));
  }
}

try {
  await settle(render);
  assertLinks();
  assert.equal(button("Compare weight & logged Net").getAttribute("aria-pressed"), "false");
  assert.deepEqual(requests.map(({ operation }) => operation).sort(), [
    "BodyMeasurements",
    "CalorieHistory",
  ]);
  await settle(() => button("Compare weight & logged Net").click());
  assert.equal(requests.length, 2, "Switching mode must not remount either query");
  assertLinks();
  assert.match(status("2026-03-11"), /Weight: Unavailable/);
  assert.match(status("2026-03-11"), /\+777 kcal\/day · 1 of 7 dates with food and energy/);
  await settle(() => button("Previous comparison date").click());
  assert.match(status("2026-03-10"), /No matched food and energy on this date/);
  assert.doesNotMatch(status("2026-03-10"), /777/);
  await settle(() => button("Previous comparison date").click());
  assert.match(status("2026-03-09"), /No matched food and energy on this date/);

  bodyFails = false;
  await settle(() => button("Retry", section("Body")).click());
  assert.equal(requests.at(-1)?.operation, "BodyMeasurements");
  assert.equal(requests.filter(({ operation }) => operation === "CalorieHistory").length, 1);
  await settle(() => button("Next comparison date").click());
  await settle(() => button("Next comparison date").click());
  assert.equal(
    container.querySelector('[role="status"] p')?.textContent,
    "Weight: +4.0 kg · Recent: 2 readings · Prior: 1 reading",
  );
  assert.equal(
    container.querySelectorAll(
      '[data-cursor="2026-03-11"][data-from="2026-02-10"][data-through="2026-03-11"][data-zero="left"]',
    ).length,
    2,
  );
  // A refetch failure on Energy preserves both panels and retries only Energy.
  const exactKey = calorieHistoryQueryKey("2026-02-05", today, owner);
  caloriesFail = true;
  await settle(() => client.refetchQueries({ queryKey: exactKey }));
  assert.match(section("Energy").textContent ?? "", /Unable to read calories/);
  assert.match(status("2026-03-11"), /777/);
  caloriesFail = false;
  await settle(() => button("Retry", section("Energy")).click());
  assert.equal(requests.at(-1)?.operation, "CalorieHistory");
  assert.equal(requests.filter(({ operation }) => operation === "BodyMeasurements").length, 2);
  assert.equal(section("Energy").querySelector('[role="alert"]'), null);

  owner = "account-b";
  await settle(render);
  assert.equal(button("Compare weight & logged Net").getAttribute("aria-pressed"), "false");
  await settle(() => button("Compare weight & logged Net").click());
  assertLinks();
  assert.doesNotMatch(container.textContent ?? "", /777|\+4\.0 kg/);
  assert.match(status("2026-03-11"), /No comparable weight reading.*No matched food and energy/);
  assert.match(section("Body").textContent ?? "", /No comparable weight readings in this period/);
  assert.match(section("Energy").textContent ?? "", /No dates with food and energy in this period/);
  assert.equal(requests.filter(({ owner }) => owner === "account-b").length, 2);
} finally {
  await act(async () => root.unmount());
  client.clear();
}
process.stdout.write("Overview comparison uses exact dates and independent owner-scoped states.\n");
