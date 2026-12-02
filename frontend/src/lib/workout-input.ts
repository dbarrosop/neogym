import type { WorkoutFormValues } from "@/components/workout-form";
import {
  Labels_Constraint,
  type WorkoutSessions_Insert_Input,
  type Workouts_Insert_Input,
} from "@/gql/graphql";

export function workoutInsert(values: WorkoutFormValues): Workouts_Insert_Input {
  const object: Workouts_Insert_Input = {
    name: values.name,
    description: values.description || null,
  };
  // Constellation rejects nested data: []. Both relationships are optional.
  if (values.exercises.length > 0) {
    object.workoutExercises = {
      data: values.exercises.map((exercise, index) => ({
        exerciseId: exercise.exerciseId,
        position: index + 1,
      })),
    };
  }
  if (values.labels.length > 0) {
    object.workoutLabels = {
      data: values.labels.map((label) =>
        label.id
          ? { labelId: label.id }
          : {
              label: {
                data: { name: label.name },
                on_conflict: {
                  constraint: Labels_Constraint.LabelsUserNameKey,
                  update_columns: [],
                },
              },
            },
      ),
    };
  }
  return object;
}

export type SessionStart =
  | { workoutId: string; exercises: Array<{ exerciseId: string; position: number }> }
  | { exerciseId: string };

export function sessionStartInsert(
  start: SessionStart,
  startedAt: string,
): WorkoutSessions_Insert_Input {
  const fromWorkout = "workoutId" in start;
  const exercises = fromWorkout ? start.exercises : [{ exerciseId: start.exerciseId, position: 0 }];
  const object: WorkoutSessions_Insert_Input = {
    workoutId: fromWorkout ? start.workoutId : null,
    startedAt,
  };
  // An empty template still starts a session linked to the workout.
  if (exercises.length > 0) {
    object.workoutSessionExercises = { data: exercises };
  }
  return object;
}
