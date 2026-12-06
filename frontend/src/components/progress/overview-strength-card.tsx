import { useMemo } from "react";
import { TrendChart } from "@/components/charts/trend-chart";
import {
  OverviewCard,
  OverviewHeadline,
  OverviewMessage,
  OverviewQueryState,
} from "@/components/progress/overview-card";
import { useStrengthProgress } from "@/components/progress/progress-queries";
import { formatChartDate, metricFormat } from "@/lib/metric-format";
import { buildWeeklyStrength, weeklyVolumeLabel } from "@/lib/strength-progress";

/**
 * Overview › Strength: the best week and this week's volume so far over the
 * weekly volume line (Strength's default-period query).
 */
export function OverviewStrengthCard() {
  const { query, today } = useStrengthProgress();
  const weekly = useMemo(
    () => (query.data ? buildWeeklyStrength(query.data.strengthProgress, { today }) : null),
    [query.data, today],
  );
  const first = weekly?.weeks[0];
  const best = weekly?.bestWeek;
  return (
    <OverviewCard title="Strength" to="/progress/strength">
      <OverviewQueryState query={query} errorTitle="Couldn't load strength progress" />
      {weekly && !first ? (
        <OverviewMessage>No strength sets in the last 8 weeks.</OverviewMessage>
      ) : null}
      {weekly && first && best ? (
        <>
          <OverviewHeadline
            value={metricFormat.weeklyVolume(best.volume)}
            unit={`kg · best week, ${formatChartDate(best.weekStart)}`}
            caption={weekly.thisWeek?.volume ? null : "No sets this week yet"}
          />
          <TrendChart
            title="Weekly strength volume"
            period="week"
            height={120}
            axes={{ left: { includeZero: true, unit: "kg" } }}
            xTicks="first-last"
            series={[
              {
                id: "volume",
                name: "Volume",
                color: "chart-1",
                points: weekly.points,
                format: weeklyVolumeLabel,
              },
            ]}
          />
        </>
      ) : null}
    </OverviewCard>
  );
}
