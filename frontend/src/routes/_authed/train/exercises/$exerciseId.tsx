import { createFileRoute } from "@tanstack/react-router";
import { ExerciseDetail } from "@/components/exercise-detail";

import { useAuth } from "@/lib/nhost/auth-provider";

export const Route = createFileRoute("/_authed/train/exercises/$exerciseId")({
  component: ExerciseDetailRoute,
});

function ExerciseDetailRoute() {
  const { exerciseId } = Route.useParams();
  const { user } = useAuth();
  return <ExerciseDetail exerciseId={exerciseId} userId={user?.id} />;
}
