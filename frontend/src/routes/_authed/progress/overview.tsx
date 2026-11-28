import { createFileRoute } from "@tanstack/react-router";
import { PageHeader, PageShell } from "@/components/patterns/page-shell";
import { OverviewBodyEnergy } from "@/components/progress/overview-body-energy";
import { OverviewMusclesCard } from "@/components/progress/overview-muscles-card";
import { OverviewStrengthCard } from "@/components/progress/overview-strength-card";
import { AreaTabs } from "@/components/shell/area-tabs";

export const Route = createFileRoute("/_authed/progress/overview")({
  component: ProgressOverviewRoute,
});

/**
 * One card per section with "See all", plus a shared Weight & logged Net
 * trend using the same Body and Energy reads.
 */
function ProgressOverviewRoute() {
  return (
    <PageShell maxWidth="6xl" contentClassName="space-y-5">
      <PageHeader title="Progress" tabs={<AreaTabs area="progress" />} />
      <div className="grid grid-cols-[repeat(auto-fit,minmax(min(460px,100%),1fr))] items-start gap-5">
        <OverviewMusclesCard />
        <OverviewStrengthCard />
        <OverviewBodyEnergy />
      </div>
    </PageShell>
  );
}
