import { expect, test } from "bun:test";
import { sessionStartInsert, workoutInsert } from "@/lib/workout-input";

test("workouts without exercises or labels omit both nested inserts", () => {
  expect(workoutInsert({ name: "Starter", description: "", exercises: [], labels: [] })).toEqual({
    name: "Starter",
    description: null,
  });
});

test("an unlabelled workout still inserts its exercises in order", () => {
  const exercise = {
    rowId: "draft",
    exerciseId: "lift",
    name: "Lift",
    kind: "strength",
    primaryMuscleGroup: "chest",
    doubleWeight: false,
  };
  const object = workoutInsert({
    name: "Training",
    description: "Notes",
    exercises: [exercise],
    labels: [],
  });
  expect(object.workoutExercises).toEqual({ data: [{ exerciseId: "lift", position: 1 }] });
  expect(object.workoutLabels).toBeUndefined();
});

test("starting from an empty workout keeps its template link without an empty insert", () => {
  const startedAt = "2026-11-18T09:00:00.000Z";
  expect(sessionStartInsert({ workoutId: "workout-1", exercises: [] }, startedAt)).toEqual({
    workoutId: "workout-1",
    startedAt,
  });
  expect(sessionStartInsert({ exerciseId: "exercise-1" }, startedAt)).toEqual({
    workoutId: null,
    startedAt,
    workoutSessionExercises: { data: [{ exerciseId: "exercise-1", position: 0 }] },
  });
});
