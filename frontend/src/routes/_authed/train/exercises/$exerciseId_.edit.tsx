import type { ResultOf } from "@graphql-typed-document-node/core";
import { useMutation, useQuery } from "@tanstack/react-query";
import { createFileRoute, Navigate, useNavigate } from "@tanstack/react-router";
import { useState } from "react";
import { ExerciseForm } from "@/components/exercise-form";
import { ExerciseImagesEditor } from "@/components/exercise-images-editor";
import { ConfirmActionDialog } from "@/components/patterns/confirm-action-dialog";
import { FormSection } from "@/components/patterns/form-actions";
import { DangerZone, FormPage } from "@/components/patterns/form-page";
import { EmptyState, ErrorState } from "@/components/patterns/query-states";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import {
  DeleteExerciseMutation,
  EditExerciseQuery,
  type ExerciseDraft,
  exerciseSaveMessage,
  exerciseUpdate,
  newExerciseDraft,
  SaveExerciseMutation,
  SetExerciseArchivedMutation,
} from "@/lib/exercise-editor";
import type { ExerciseImageSlot } from "@/lib/exercise-images";
import { gqlRequest } from "@/lib/graphql";
import { useInvalidateExerciseReads } from "@/lib/hooks/use-exercise-write";
import { useAuth } from "@/lib/nhost/auth-provider";

export const Route = createFileRoute("/_authed/train/exercises/$exerciseId_/edit")({
  component: EditExerciseRoute,
});

type EditableExercise = NonNullable<ResultOf<typeof EditExerciseQuery>["exercise"]>;

function EditExerciseRoute() {
  const { exerciseId } = Route.useParams();
  const { user } = useAuth();
  return user ? (
    <EditExerciseLoader key={`${user.id}:${exerciseId}`} exerciseId={exerciseId} userId={user.id} />
  ) : null;
}

function EditExerciseLoader({ exerciseId, userId }: { exerciseId: string; userId: string }) {
  const query = useQuery({
    queryKey: ["exercise-editor", userId, exerciseId],
    queryFn: ({ signal }) =>
      gqlRequest(EditExerciseQuery, { id: exerciseId }, { signal, cache: "no-store" }),
    gcTime: 0,
    refetchOnMount: "always",
    refetchOnWindowFocus: false,
    refetchOnReconnect: false,
  });
  const exercise = query.data?.exercise;
  if (query.isFetchedAfterMount && exercise && (exercise.isPublic || exercise.userId !== userId)) {
    return <Navigate to="/train/exercises/$exerciseId" params={{ exerciseId }} replace />;
  }
  let content = <Skeleton className="h-48 w-full" />;
  if (query.isError) {
    content = (
      <ErrorState
        title="Couldn't open exercise"
        message={query.error.message}
        onRetry={() => query.refetch()}
        isRetrying={query.isFetching}
      />
    );
  } else if (query.isFetchedAfterMount) {
    if (exercise) {
      return <EditExerciseEditor exercise={exercise} userId={userId} />;
    }
    content = (
      <EmptyState
        title="Exercise not found"
        description="It may have been deleted or is not shared with you."
      />
    );
  }
  return (
    <FormPage title="Edit exercise" layout="sections">
      {content}
    </FormPage>
  );
}

function EditExerciseEditor({ exercise, userId }: { exercise: EditableExercise; userId: string }) {
  const navigate = useNavigate();
  const invalidate = useInvalidateExerciseReads();
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [pendingImages, setPendingImages] = useState<ReadonlySet<ExerciseImageSlot>>(new Set());
  const [archived, setArchived] = useState(exercise.archived);
  const workoutLinks = exercise.workoutExercises;
  const workoutCount = new Set(workoutLinks.map(({ workout }) => workout.id)).size;
  let blocked: string | null = null;
  if (exercise.workoutSessionExercises.length > 0) {
    blocked = "This exercise is used in session history and can't be deleted.";
  } else if (workoutLinks.some(({ workout }) => workout.isPublic || workout.userId !== userId)) {
    blocked = "This exercise is used in a workout you can't edit.";
  }
  const deletionDescription =
    workoutCount > 0
      ? `This also removes the exercise from ${workoutCount} of your workouts.`
      : "This permanently removes the exercise from your library.";
  const initial: ExerciseDraft = {
    ...newExerciseDraft,
    name: exercise.name,
    primaryMuscleGroup: exercise.primaryMuscleGroup,
    category: exercise.category ?? newExerciseDraft.category,
    equipment: exercise.equipment ?? "",
    level: exercise.level ?? "",
    instructions: exercise.instructions.join("\n"),
    secondaryMuscles: exercise.secondaryMuscleGroups.map((row) => row.muscleGroup),
    force: exercise.strength?.force ?? "",
    mechanic: exercise.strength?.mechanic ?? "",
    doubleWeight: exercise.strength?.doubleWeight ?? false,
  };
  const backToDetail = () =>
    navigate({
      to: "/train/exercises/$exerciseId",
      params: { exerciseId: exercise.id },
      replace: true,
    });
  const mutation = useMutation({
    mutationFn: async (draft: ExerciseDraft) => {
      const vars = exerciseUpdate(exercise.id, draft, initial, exercise.instructions);
      const data = await gqlRequest(SaveExerciseMutation, vars);
      if (!data.updateExercise || (vars.isStrength && !data.updateExerciseStrength)) {
        throw new Error("The exercise could not be saved. It may no longer be available to edit.");
      }
    },
    onSuccess: () => invalidate(true),
  });
  const removal = useMutation({
    mutationFn: async () => {
      const links = workoutLinks.map(({ id }) => id);
      try {
        const result = await gqlRequest(DeleteExerciseMutation, {
          id: exercise.id,
          links,
          hasLinks: links.length > 0,
        });
        if (result.deleteExercise?.id === exercise.id) {
          return;
        }
      } catch {
        // A newly added reference can block the whole mutation. Never retry by
        // unlinking references the owner didn't see in the confirmation.
      }
      throw new Error(
        "Couldn't delete this exercise. Reopen the editor to check whether it's still available or in use.",
      );
    },
    onSuccess: () => {
      invalidate(true);
      void navigate({ to: "/train/exercises", replace: true });
    },
    onError: () => setConfirmDelete(false),
  });
  const archive = useMutation({
    mutationFn: async () => {
      const data = await gqlRequest(SetExerciseArchivedMutation, {
        id: exercise.id,
        archived: !archived,
      });
      if (!data.updateExercise) {
        throw new Error("Couldn't change whether this exercise is archived.");
      }
      return data.updateExercise.archived;
    },
    onSuccess: (value) => {
      setArchived(value);
      invalidate(true);
    },
  });
  const saving = mutation.isPending || removal.isPending || archive.isPending;
  const imagesPending = pendingImages.size > 0;
  const busy = saving || imagesPending;
  return (
    <FormPage
      title="Edit exercise"
      layout="sections"
      danger={
        <DangerZone
          title="Delete this exercise"
          description={blocked ?? deletionDescription}
          actionLabel="Delete exercise"
          onAction={() => setConfirmDelete(true)}
          disabled={!!blocked || busy}
        />
      }
    >
      <ExerciseForm
        initial={initial}
        editing
        saving={saving}
        locked={imagesPending}
        error={
          removal.error?.message ?? archive.error?.message ?? exerciseSaveMessage(mutation.error)
        }
        onCancel={backToDetail}
        onSubmit={(draft) => {
          removal.reset();
          archive.reset();
          mutation.mutate(draft, { onSuccess: backToDetail });
        }}
      />
      <ExerciseImagesEditor
        id={exercise.id}
        image1={exercise.image1FileId}
        image2={exercise.image2FileId}
        disabled={saving || confirmDelete}
        onPendingChange={(slot, pending) =>
          setPendingImages((current) => {
            const next = new Set(current);
            if (pending) {
              next.add(slot);
            } else {
              next.delete(slot);
            }
            return next;
          })
        }
        onChange={() => invalidate(true)}
      />
      <FormSection
        card
        title="Availability"
        description={
          archived
            ? "This exercise is archived. Restore it to make it available for new selections."
            : "Archive to hide it from new selections without changing existing workouts or sessions."
        }
      >
        <Button type="button" variant="outline" disabled={busy} onClick={() => archive.mutate()}>
          {archived ? "Restore exercise" : "Archive exercise"}
        </Button>
      </FormSection>
      <ConfirmActionDialog
        open={confirmDelete}
        onOpenChange={setConfirmDelete}
        title={`Delete ${exercise.name}?`}
        description={`${deletionDescription} This can't be undone.`}
        confirmLabel="Delete exercise"
        pendingLabel="Deleting…"
        destructive
        isPending={removal.isPending}
        onConfirm={() => {
          if (!blocked && !busy) {
            removal.mutate();
          }
        }}
      />
    </FormPage>
  );
}
