import { OverviewBodyCard } from "@/components/progress/overview-body-card";
import { OVERVIEW_WINDOW_DAYS } from "@/components/progress/overview-card";
import { OverviewEnergyCard } from "@/components/progress/overview-energy-card";
import { OverviewWeightNetCard } from "@/components/progress/weight-net-comparison";
import { useBodyMeasurements } from "@/lib/hooks/use-body-measurements";
import { useCalorieHistory } from "@/lib/hooks/use-calorie-history";
import { chartWindow } from "@/lib/rolling-average";
import { useLocalToday } from "@/lib/use-local-today";

export function OverviewBodyEnergy() {
  const range = chartWindow(OVERVIEW_WINDOW_DAYS, useLocalToday());
  const measurements = useBodyMeasurements();
  const calories = useCalorieHistory(range);
  return (
    <>
      <OverviewBodyCard range={range} query={measurements} />
      <OverviewEnergyCard range={range} history={calories} />
      <OverviewWeightNetCard today={range.end} measurements={measurements} calories={calories} />
    </>
  );
}
