import { useState } from "react";
import { OverviewBodyCard } from "@/components/progress/overview-body-card";
import { OVERVIEW_WINDOW_DAYS } from "@/components/progress/overview-card";
import { OverviewEnergyCard } from "@/components/progress/overview-energy-card";
import { WeightNetComparison } from "@/components/progress/weight-net-comparison";
import { Button } from "@/components/ui/button";
import { useBodyMeasurements } from "@/lib/hooks/use-body-measurements";
import { useCalorieHistory } from "@/lib/hooks/use-calorie-history";
import { useAuth } from "@/lib/nhost/auth-provider";
import { chartWindow } from "@/lib/rolling-average";
import { useLocalToday } from "@/lib/use-local-today";

export function OverviewBodyEnergy() {
  const { user } = useAuth();
  return <BodyEnergyCards key={user?.id} />;
}

function BodyEnergyCards() {
  const [comparing, setComparing] = useState(false);
  const range = chartWindow(OVERVIEW_WINDOW_DAYS, useLocalToday());
  // The same observers and keys serve both modes; no new queries on toggle.
  const measurements = useBodyMeasurements();
  const calories = useCalorieHistory(range);
  return (
    <>
      <div className="col-span-full">
        <Button
          type="button"
          size="lg"
          variant={comparing ? "default" : "outline"}
          className="h-auto min-h-11 max-w-full whitespace-normal"
          aria-pressed={comparing}
          onClick={() => setComparing(!comparing)}
        >
          Compare weight &amp; logged Net
        </Button>
      </div>
      {comparing ? (
        <WeightNetComparison range={range} measurements={measurements} calories={calories} />
      ) : (
        <>
          <OverviewBodyCard range={range} query={measurements} />
          <OverviewEnergyCard range={range} history={calories} />
        </>
      )}
    </>
  );
}
