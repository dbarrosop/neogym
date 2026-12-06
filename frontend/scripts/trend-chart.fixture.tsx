// Run in a subprocess so browser globals cannot leak into other tests.
import assert from "node:assert/strict";
import { Window as TestWindow } from "happy-dom";
import { act } from "react";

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

const { createRoot } = await import("react-dom/client");
const { ResponsiveContainer } = await import("recharts");
const { TrendChart } = await import("@/components/charts/trend-chart");
type TrendChartProps = import("@/components/charts/trend-chart").TrendChartProps;
const { metricFormat } = await import("@/lib/metric-format");

const container = document.createElement("div");
document.body.append(container);
const root = createRoot(container);
const locale = "en-GB";

async function settle(action: () => unknown = () => undefined) {
  await act(async () => {
    await action();
    await new Promise((resolve) => setTimeout(resolve, 20));
  });
}
async function render(props: TrendChartProps) {
  await settle(() =>
    root.render(
      <ResponsiveContainer width={640} height={240}>
        <TrendChart key={props.title} {...props} />
      </ResponsiveContainer>,
    ),
  );
  for (let attempt = 0; attempt < 50; attempt += 1) {
    if (container.querySelector(".recharts-line-curve, .recharts-bar-rectangle")) {
      return;
    }
    // biome-ignore lint/performance/noAwaitInLoops: Let Recharts resolve dimensions and state.
    await settle();
  }
  throw new Error(`Timed out waiting for the chart: ${container.innerHTML.slice(0, 400)}`);
}
function all(selector: string) {
  return [...container.querySelectorAll(selector)];
}
function one(selector: string) {
  const element = container.querySelector(selector);
  assert(element, `Missing ${selector}`);
  return element;
}
/** The [x, y] vertices of a Recharts line path ("M1,2L3,4…"). */
function vertices(path: Element) {
  const d = path.getAttribute("d") ?? "";
  return [...d.matchAll(/(-?[\d.]+),(-?[\d.]+)/g)].map((match) => [
    Number(match[1]),
    Number(match[2]),
  ]);
}
const inspection = () => one("[data-chart-inspection]");
const guide = () => one(".trend-chart-inspection-guide line");
async function stepInspection(chart: Element, key: "ArrowLeft" | "ArrowRight") {
  await settle(() =>
    chart.dispatchEvent(new window.KeyboardEvent("keydown", { key, bubbles: true })),
  );
}
async function pointAt(
  target: Element,
  x: number,
  type: "pointermove" | "pointerup",
  pointerType: "mouse" | "touch",
) {
  const attr = (name: string) => Number(target.getAttribute(name));
  target.getBoundingClientRect = () =>
    new window.DOMRect(attr("x"), attr("y"), attr("width"), attr("height"));
  await settle(() =>
    target.dispatchEvent(
      new window.PointerEvent(type, {
        pointerType,
        clientX: x,
        clientY: attr("y") + 4,
        bubbles: true,
      }),
    ),
  );
}
function layer(style: string) {
  return one(`.trend-chart-line-${style}`);
}
const day = (value: number) => `2026-11-${String(value).padStart(2, "0")}`;

try {
  // 1. Consumed: daily readings under the 7-day average, today partial.
  const consumed = [
    { date: day(6), value: 2_140 },
    { date: day(7), value: 2_584 },
    // 8 and 9 November: nothing logged; the lines join across them.
    { date: day(10), value: 2_310 },
    { date: day(11), value: 2_386 },
  ];
  const average = [
    { date: day(6), value: 2_140 },
    { date: day(7), value: 2_362 },
    { date: day(10), value: 2_345 },
    { date: day(11), value: 2_355 },
  ];
  await render({
    title: "Calories consumed per day and 7-day average",
    domain: { start: day(6), end: day(12) },
    locale,
    series: [
      {
        id: "daily",
        name: "Daily",
        color: "chart-1",
        style: "daily",
        points: [...consumed, { date: day(12), value: 1_461, partial: true }],
        format: metricFormat.kcal,
      },
      {
        id: "avg",
        name: "7-day avg",
        color: "chart-1",
        style: "average",
        points: average,
        format: metricFormat.kcal,
      },
    ],
  });
  const chart = one('svg[role="application"]');
  assert.equal(
    chart.getAttribute("aria-label"),
    "Calories consumed per day and 7-day average, 6 Nov to 11 Nov. Daily: lowest 2,140 kcal, " +
      "highest 2,584 kcal, average 2,355 kcal, latest 2,386 kcal on 11 Nov. 7-day avg: lowest " +
      "2,140 kcal, highest 2,362 kcal, latest 2,355 kcal on 11 Nov. Today so far: 1,461 kcal.",
  );
  assert.equal(chart.getAttribute("tabindex"), "0", "Keep Recharts keyboard accessibility");
  assert.equal(chart.closest('[role="img"]'), null, "Do not hide the interactive SVG");

  const dailyCurve = layer("daily").querySelector(".recharts-line-curve");
  assert(dailyCurve);
  assert.equal(dailyCurve.getAttribute("stroke"), "var(--color-chart-1)");
  assert.equal(dailyCurve.getAttribute("stroke-width"), "1.5");
  assert.equal(dailyCurve.getAttribute("stroke-opacity"), "0.5");
  const dailyDots = all("circle.trend-chart-dot-daily");
  assert.equal(dailyDots.length, consumed.length, "A dot on every complete reading");
  for (const dot of dailyDots) {
    assert.equal(dot.getAttribute("r"), "2.5");
    assert.equal(dot.getAttribute("fill"), "var(--color-chart-1)");
  }
  // Missing days are joined: one straight path through every reading.
  assert.equal(vertices(dailyCurve).length, consumed.length);

  const averageCurve = layer("average").querySelector(".recharts-line-curve");
  assert(averageCurve);
  assert.equal(averageCurve.getAttribute("stroke-width"), "2.5");
  assert.equal(all("circle.trend-chart-dot-average").length, 0);

  const partialCurve = one(".trend-chart-partial .recharts-line-curve");
  assert.equal(partialCurve.getAttribute("stroke-dasharray"), "3 3");
  assert.equal(partialCurve.getAttribute("stroke-width"), "1.5");
  assert.equal(partialCurve.getAttribute("stroke-opacity"), "0.7");
  const openDots = all(".trend-chart-open-dot");
  assert.equal(openDots.length, 1, "One open dot for today");
  const openDot = openDots[0];
  assert(openDot);
  assert.equal(openDot.getAttribute("fill"), "var(--color-card)");
  assert.equal(openDot.getAttribute("stroke"), "var(--color-chart-1)");
  const openX = Number(openDot.getAttribute("cx"));
  const [dashStart, dashEnd] = vertices(partialCurve);
  const lastDaily = vertices(dailyCurve).at(-1);
  assert.deepEqual(dashStart, lastDaily, "The dashed segment starts at the last full day");
  assert.equal(dashEnd?.[0], openX);
  const averageEnd = vertices(averageCurve).at(-1)?.[0] ?? Number.POSITIVE_INFINITY;
  assert(averageEnd < openX, "The 7-day average stops before the partial day");

  const ticks = all(".recharts-yAxis-tick-labels text").map((tick) => tick.textContent);
  assert.deepEqual(ticks, ["1,000", "2,000", "3,000"], "Rounded labels include today");
  const dates = all(".recharts-xAxis-tick-labels text").map((text) => text.textContent);
  assert.deepEqual(dates, ["6 Nov", "9 Nov", "12 Nov"]);
  assert.equal(container.querySelector("ul"), null, "The readout is the only legend");
  assert.equal(all('[data-chart-inspection] [data-swatch="daily"]').length, 1);

  const readout = inspection();
  const reservedHeight = (readout as HTMLElement).style.minBlockSize;
  assert(reservedHeight, "Reserve space for more than one reading");
  assert.equal(container.querySelector("svg [role=status]"), null);
  assert.equal(guide().getAttribute("stroke-dasharray"), "3 3");
  assert.equal(Number(guide().getAttribute("x1")), openX);
  assert(readout.textContent?.includes("Thu 12 Nov · so far"));
  assert(readout.textContent?.includes("Daily1,461 kcal"));
  assert(
    readout.textContent?.includes("7-day avg—No reading for this date"),
    "The legend stays visible without inventing a value",
  );

  await settle(() => chart.dispatchEvent(new window.FocusEvent("focusin", { bubbles: true })));
  assert(readout.textContent?.includes("Thu 12 Nov · so far"), "Focus does not reset selection");
  for (let step = 0; step < 4; step += 1) {
    // biome-ignore lint/performance/noAwaitInLoops: Walk the keyboard selection back to the first reading.
    await stepInspection(chart, "ArrowLeft");
  }
  assert(readout.textContent?.includes("Fri 6 Nov"), readout.textContent ?? "");
  assert(readout.textContent?.includes("Daily2,140 kcal"));
  assert(readout.textContent?.includes("7-day avg2,140 kcal"));
  assert.equal((readout as HTMLElement).style.minBlockSize, reservedHeight);
  await settle(() => chart.dispatchEvent(new window.FocusEvent("focusout", { bubbles: true })));
  assert(readout.textContent?.includes("Fri 6 Nov"), "The last selection survives blur");

  // 2. Net: orange by metric, zero kept, one series reads inline.
  await render({
    title: "Net calories per day",
    locale,
    axes: { left: { includeZero: true } },
    series: [
      {
        id: "net",
        name: "Net",
        color: "chart-2",
        points: [
          { date: day(9), value: -500 },
          { date: day(10), value: -200 },
          { date: day(11), value: -600 },
        ],
        format: metricFormat.netKcal,
      },
    ],
  });
  assert.equal(
    one(".trend-chart-line-line .recharts-line-curve").getAttribute("stroke"),
    "var(--color-chart-2)",
  );
  assert.equal(all(".trend-chart-open-dot").length, 0);
  assert.deepEqual(
    all(".recharts-yAxis-tick-labels text").map((tick) => tick.textContent),
    ["−1,000", "−500", "0"],
  );
  assert.equal(
    one('svg[role="application"]').getAttribute("aria-label"),
    "Net calories per day, 9 Nov to 11 Nov: lowest −600 kcal, highest −200 kcal, " +
      "average −433 kcal, latest −600 kcal on 11 Nov.",
  );

  // 3. Exercise volume and Est. 1RM align at the first shared reading on separate axes.
  const sessions = ["2026-10-08", "2026-10-15", "2026-10-22", "2026-10-29", "2026-11-05", day(12)];
  const volume = [3_500, 3_000, 2_800, 3_100, 4_000, 2_660];
  const estimate = [169, 173.3, 175.5, 180, 172.7];
  await render({
    title: "Romanian Deadlift volume and estimated one-rep max",
    period: "session",
    xScale: "index",
    locale,
    height: 220,
    series: [
      {
        id: "volume",
        name: "Volume",
        color: "chart-1",
        points: sessions.map((date, index) => ({ date, value: volume[index] ?? 0 })),
        format: metricFormat.volume,
      },
      {
        id: "e1rm",
        name: "Est. 1RM",
        color: "chart-2",
        axis: "right",
        points: sessions.slice(1).map((date, index) => ({ date, value: estimate[index] ?? 0 })),
        format: metricFormat.estimatedOneRepMax,
      },
    ],
  });
  const curves = all(".trend-chart-line-line .recharts-line-curve");
  assert.deepEqual(
    curves.map((curve) => curve.getAttribute("stroke")),
    ["var(--color-chart-1)", "var(--color-chart-2)"],
  );
  const volumeStart = curves[0] && vertices(curves[0])[0];
  const volumeShared = curves[0] && vertices(curves[0])[1];
  const estimateStart = curves[1] && vertices(curves[1])[0];
  assert(volumeStart && volumeShared && estimateStart);
  assert.equal(volumeShared[0], estimateStart[0]);
  assert(
    Math.abs((volumeShared[1] ?? 0) - (estimateStart[1] ?? 0)) < 0.01,
    "Both lines align at the first shared date",
  );
  assert.notEqual(volumeStart[1], estimateStart[1], "Earlier volume keeps its true position");
  assert.equal(all(".recharts-yAxis-tick-labels").length, 2, "Left and right labels");
  const labels = one('svg[role="application"]').getAttribute("aria-label") ?? "";
  assert(
    labels.endsWith(
      "Volume on the left axis, Est. 1RM on the right. The series align on 15 Oct. The scales are separate.",
    ),
    labels,
  );
  assert.equal(container.querySelector("ul"), null);
  assert.match(inspection().textContent ?? "", /Volume.*kg.*Est. 1RM.*kg/);
  assert.deepEqual(
    all(".recharts-xAxis-tick-labels text").map((text) => text.textContent),
    ["8 Oct", "22 Oct", "12 Nov"],
  );

  // Two observations on one date get two keyboard stops and their own readings.
  await render({
    title: "Same-day session volumes",
    period: "session",
    xScale: "index",
    locale,
    series: [
      {
        id: "volume",
        name: "Volume",
        color: "chart-1",
        points: [
          {
            date: day(12),
            value: 200,
            session: { id: "later", startedAt: new Date(2026, 10, 12, 16).getTime() },
          },
          {
            date: day(12),
            value: 100,
            session: { id: "earlier", startedAt: new Date(2026, 10, 12, 8).getTime() },
          },
        ],
        format: metricFormat.volume,
      },
    ],
  });
  const sameDay = one('svg[role="application"]');
  const dots = all("circle.trend-chart-dot-line");
  assert.equal(dots.length, 2);
  assert.notEqual(dots[0]?.getAttribute("cx"), dots[1]?.getAttribute("cx"));
  assert(inspection().textContent?.includes("Thu 12 Nov · 16:00"));
  assert(inspection().textContent?.includes("Volume200 kg"));
  await stepInspection(sameDay, "ArrowLeft");
  assert(inspection().textContent?.includes("Thu 12 Nov · 08:00"));
  assert(inspection().textContent?.includes("Volume100 kg"));
  assert(!inspection().textContent?.includes("Volume200 kg"));

  // In a segmented line, rows with only the other series must not restart the curve.
  await render({
    title: "Weekly weight change and Net with different observation dates",
    centerZero: true,
    locale,
    series: [
      {
        id: "weight",
        name: "Weight change",
        inspectionNote: "7-day avg vs prior 7 days",
        color: "chart-1",
        format: metricFormat.weightChange,
        points: [
          { date: day(6), value: -0.2, segment: 0 },
          { date: day(8), value: 0, segment: 0 },
          { date: day(10), value: 0.2, segment: 0 },
          { date: day(12), value: 0.5, segment: 1 },
        ],
      },
      {
        id: "net",
        name: "Net",
        color: "chart-2",
        axis: "right",
        format: metricFormat.netKcal,
        points: [7, 9, 11].map((date) => ({ date: day(date), value: -date * 20 })),
      },
    ],
  });
  const context = all("[data-chart-inspection] p").find(
    (p) => p.textContent === "7-day avg vs prior 7 days",
  );
  assert(
    context?.classList.contains("text-muted-foreground"),
    "Summary and change context stay neutral",
  );
  const baseline = one(".trend-chart-zero-line line");
  assert.equal(baseline.getAttribute("stroke-dasharray"), "3 3");
  const zeroY = baseline.getAttribute("y1");
  const zeros = all(".recharts-yAxis-tick-labels text").filter((tick) => tick.textContent === "0");
  assert.equal(zeros.length, 2);
  assert(zeros.every((tick) => tick.getAttribute("y") === zeroY));
  assert(
    all(".recharts-cartesian-grid-horizontal line").every(
      (line) => line.getAttribute("y1") !== zeroY,
    ),
  );
  assert(inspection().textContent?.includes("Weight change · left axis"));
  assert(inspection().textContent?.includes("Net · right axis"));
  const weightCurve = one('.recharts-line-curve[stroke="var(--color-chart-1)"]');
  const weightPath = weightCurve.getAttribute("d") ?? "";
  assert.deepEqual(weightPath.match(/[ML]/g), ["M", "L", "L", "M"], weightPath);

  // 4. Compact charts still show value labels and a unit.
  const dense = Array.from({ length: 40 }, (_, index) => ({
    date: new Date(Date.UTC(2026, 9, 1 + index)).toISOString().slice(0, 10),
    value: 8 + (index % 4),
  }));
  await render({
    title: "Side delts weighted sets",
    xTicks: "none",
    axes: { left: { includeZero: true, unit: "sets" } },
    locale,
    series: [
      { id: "sets", name: "Sets", color: "chart-1", points: dense, format: metricFormat.sets },
    ],
  });
  const denseDots = all("circle.trend-chart-dot-line");
  assert.equal(denseDots.length, 40);
  assert(
    denseDots.every((dot) => dot.getAttribute("r") === "1.8"),
    "Smaller dots past 31",
  );
  assert.equal(all(".recharts-yAxis-tick-labels text").length, 3);
  assert.match(all(".recharts-yAxis-tick-labels text").at(-1)?.textContent ?? "", / sets$/);
  assert.equal(all(".recharts-cartesian-grid-horizontal line").length, 3);
  assert.equal(container.querySelector("ul"), null);

  const volumeBars = (dates: number[]): TrendChartProps => ({
    title: "Workout volume bars",
    period: "session",
    xScale: "index",
    axes: { left: { includeZero: true, unit: "kg" } },
    locale,
    series: [
      {
        id: "volume",
        name: "Volume",
        color: "chart-1",
        style: "bar",
        format: metricFormat.volume,
        points: dates.map((date) => ({
          date: day(date),
          value: date * 100,
          session: { id: String(date), startedAt: new Date(2026, 10, date, 9).getTime() },
        })),
      },
    ],
  });
  await render(volumeBars([2, 6, 8]));
  assert.equal(all(".recharts-bar-rectangle").length, 3);
  const bars = one('svg[role="application"]');
  assert(inspection().textContent?.includes("Volume800 kg"));
  assert.equal(guide().getAttribute("stroke-dasharray"), "3 3");
  await stepInspection(bars, "ArrowLeft");
  assert(inspection().textContent?.includes("Volume600 kg"));
  await render(volumeBars([6, 8, 9]));
  assert(inspection().textContent?.includes("Volume600 kg"), "Keep the session, not its old index");
  await render(volumeBars([8, 9]));
  assert(
    inspection().textContent?.includes("Volume900 kg"),
    "Fall back to the latest visible session",
  );
  await render(volumeBars([6, 8, 9, 10]));
  assert(
    inspection().textContent?.includes("Volume1,000 kg"),
    "Follow new data when on the latest session",
  );

  const target = one("[data-chart-inspection-target]");
  const rects = all(".recharts-bar-rectangle path");
  const x = (index: number, fraction = 0.5) =>
    Number(rects[index]?.getAttribute("x")) +
    Number(rects[index]?.getAttribute("width")) * fraction;
  await pointAt(target, x(0, 0.9), "pointermove", "mouse");
  assert(inspection().textContent?.includes("Volume600 kg"));
  await settle(() =>
    target.dispatchEvent(
      new window.PointerEvent("pointerout", { pointerType: "mouse", bubbles: true }),
    ),
  );
  assert(
    inspection().textContent?.includes("Volume600 kg"),
    "Pointer exit keeps the selected session",
  );
  await pointAt(target, x(1), "pointermove", "touch");
  assert(
    inspection().textContent?.includes("Volume600 kg"),
    "Touch scrolling does not select while moving",
  );
  await pointAt(target, x(1, 0.9), "pointerup", "touch");
  assert(inspection().textContent?.includes("Volume800 kg"));
  for (const [index, volume] of ["600", "800", "900", "1,000"].entries()) {
    for (const fraction of [0.1, 0.9]) {
      // biome-ignore lint/performance/noAwaitInLoops: Assert each pointer selection after React settles.
      await pointAt(target, x(index, fraction), "pointermove", "mouse");
      assert(inspection().textContent?.includes(`Volume${volume} kg`));
      const guideX = Number(guide().getAttribute("x1"));
      // Recharts rounds the bar width, but the guide uses the unrounded band centre.
      assert(Math.abs(guideX - x(index)) <= 1, `Guide at ${guideX}, bar centre at ${x(index)}`);
    }
  }
} finally {
  act(() => root.unmount());
  await dom.happyDOM.close();
}
console.info(
  "Trend charts colour by metric, dot every reading, dash the partial period to an open dot, align dual axes and speak their summaries.",
);
