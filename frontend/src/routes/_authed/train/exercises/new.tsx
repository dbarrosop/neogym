import { useMutation } from "@tanstack/react-query";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { ExerciseForm } from "@/components/exercise-form";
import { FormPage } from "@/components/patterns/form-page";
import {
  CreateExerciseMutation,
  type ExerciseDraft,
  exerciseInsert,
  exerciseSaveMessage,
  newExerciseDraft,
} from "@/lib/exercise-editor";
import { gqlRequest } from "@/lib/graphql";
import { useInvalidateExerciseReads } from "@/lib/hooks/use-exercise-write";
import { useAuth } from "@/lib/nhost/auth-provider";

export const Route = createFileRoute("/_authed/train/exercises/new")({
  component: NewExerciseRoute,
});

function NewExerciseRoute() {
  const { user } = useAuth();
  return user ? <NewExerciseEditor key={user.id} /> : null;
}

function NewExerciseEditor() {
  const navigate = useNavigate();
  const invalidate = useInvalidateExerciseReads();
  const mutation = useMutation({
    mutationFn: async (draft: ExerciseDraft) => {
      const data = await gqlRequest(CreateExerciseMutation, { object: exerciseInsert(draft) });
      if (!data.insertExercise) {
        throw new Error("The exercise could not be created.");
      }
      return data.insertExercise.id;
    },
    onSuccess: () => invalidate(false),
  });
  return (
    <FormPage title="New exercise" layout="sections">
      <ExerciseForm
        initial={newExerciseDraft}
        saving={mutation.isPending}
        error={exerciseSaveMessage(mutation.error)}
        onCancel={() => navigate({ to: "/train/exercises", replace: true })}
        onSubmit={(draft) =>
          mutation.mutate(draft, {
            onSuccess: (exerciseId) =>
              navigate({
                to: "/train/exercises/$exerciseId",
                params: { exerciseId },
                replace: true,
              }),
          })
        }
      />
    </FormPage>
  );
}
