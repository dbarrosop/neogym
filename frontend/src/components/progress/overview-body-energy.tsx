import { useMemo } from "react";
import { OverviewBodyCard } from "@/components/progress/overview-body-card";
import { OVERVIEW_WINDOW_DAYS } from "@/components/progress/overview-card";
import { OverviewEnergyCard } from "@/components/progress/overview-energy-card";
import { OverviewWeightNetCard } from "@/components/progress/weight-net-comparison";
import { buildCalorieTrend } from "@/lib/calorie-trend";
import { useBodyMeasurements } from "@/lib/hooks/use-body-measurements";
import { useCalorieHistory } from "@/lib/hooks/use-calorie-history";
import { chartWindow } from "@/lib/rolling-average";
import { useLocalToday } from "@/lib/use-local-today";

export function OverviewBodyEnergy() {
  const today = useLocalToday();
  const range = chartWindow(OVERVIEW_WINDOW_DAYS, today);
  const { start, end } = range;
  const measurements = useBodyMeasurements();
  // The comparison shows 30 completed dates; the Energy summary includes today in its window.
  const calories = useCalorieHistory(chartWindow(OVERVIEW_WINDOW_DAYS + 1, today));
  const rows = calories.query.data;
  const energyTrend = useMemo(
    () => (rows ? buildCalorieTrend(rows, { start, end, today }) : null),
    [rows, start, end, today],
  );
  return (
    <>
      <OverviewBodyCard range={range} query={measurements} />
      <OverviewEnergyCard range={range} history={{ ...calories, trend: energyTrend }} />
      <OverviewWeightNetCard today={today} measurements={measurements} calories={calories} />
    </>
  );
}
