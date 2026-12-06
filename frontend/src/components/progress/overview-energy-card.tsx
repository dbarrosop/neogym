import { TrendChart } from "@/components/charts/trend-chart";
import {
  OVERVIEW_WINDOW_DAYS,
  OverviewCard,
  OverviewMessage,
  OverviewQueryState,
} from "@/components/progress/overview-card";
import { loggedNetCoverage, wholeKcalNetBreakdown } from "@/lib/calorie-trend";
import type { useCalorieHistory } from "@/lib/hooks/use-calorie-history";
import { formatKcalNumber, metricFormat } from "@/lib/metric-format";
import { addLocalDateDays } from "@/lib/nutrition";
import type { ChartWindow } from "@/lib/rolling-average";

/**
 * Overview › Energy: the latest 7-day average net (consumed − burned) with
 * the consumed and burned per day behind it, over daily net and its 7-day
 * average for the last 30 days. Today is partial, so net ends yesterday.
 * Uses the same loaded rows as the comparison, clipped to this card's own window.
 */
export function OverviewEnergyCard({
  range,
  history: { query, trend },
}: {
  range: ChartWindow;
  history: ReturnType<typeof useCalorieHistory>;
}) {
  const yesterday = addLocalDateDays(range.end, -1);
  const perDay = trend?.latestNetWindow ?? null;
  const breakdown = perDay && wholeKcalNetBreakdown(perDay);
  return (
    <OverviewCard title="Energy" to="/progress/energy">
      <OverviewQueryState query={query} errorTitle="Couldn't load calories" />
      {trend && !perDay ? (
        <OverviewMessage>
          No full days with food logged and energy recorded in the last {OVERVIEW_WINDOW_DAYS} days.
        </OverviewMessage>
      ) : null}
      {trend && perDay && breakdown ? (
        <>
          <p className="text-[13px] font-semibold text-muted-foreground">Net calories</p>
          <p className="text-[13px] text-muted-foreground">
            Consumed {formatKcalNumber(breakdown.consumed)} · burned{" "}
            {formatKcalNumber(breakdown.burned)} per day
          </p>
          <p className="text-[13px] text-muted-foreground">{loggedNetCoverage(perDay)}</p>
          <TrendChart
            title="Net calories, daily and 7-day average"
            height={120}
            xTicks="first-last"
            domain={{ start: range.start, end: yesterday }}
            axes={{ left: { unit: "kcal" } }}
            centerZero
            series={[
              {
                id: "daily",
                name: "Daily",
                color: "chart-2",
                style: "daily",
                points: trend.net,
                format: metricFormat.netKcal,
              },
              {
                id: "average",
                name: "7-day avg",
                color: "chart-2",
                style: "average",
                points: trend.netAverage,
                format: metricFormat.netKcal,
              },
            ]}
          />
        </>
      ) : null}
    </OverviewCard>
  );
}
