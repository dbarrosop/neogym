import { expect } from "@playwright/test";
import type { CaptureBackend } from "./backend";
import type { GalleryDriver } from "./driver";

const PLAN_DETAIL = /\/nutrition\/plans\/[0-9a-f-]{36}$/;
const WORKOUT_DETAIL = /\/train\/workouts\/[0-9a-f-]{36}$/;
const PLANS = [
  { kind: "food", item: "Banana", name: "Banana snack plan" },
  // Earlier workflows edit Breakfast bowl; use an unchanged meal so a targeted capture matches a full run.
  { kind: "meal", item: "Chicken & rice", name: "Chicken lunch plan" },
] as const;

export const CREATION_CHECKS = {
  createdPlan: `query GalleryCreatedPlan($id: uuid!) {
    nutritionPlan(id: $id) {
      name nutritionPlanFoods { food { name } } nutritionPlanMeals { meal { name } }
    }
  }`,
  createdWorkout: `query GalleryCreatedWorkout($id: uuid!) {
    workout(id: $id) {
      name workoutLabels { labelId } workoutExercises { id }
    }
  }`,
};

export async function capturePlanCreation(guide: GalleryDriver, backend: CaptureBackend) {
  const { page } = guide;
  await PLANS.reduce(async (previous, { kind, item, name }) => {
    await previous;
    guide.step(`Create a ${kind}-only plan with ${item}`);
    await guide.open("/nutrition/plans/new", "New plan");
    await page.getByLabel("Name", { exact: true }).fill(name);
    await page.getByRole("button", { name: "Add time slot", exact: true }).click();
    await page.getByRole("button", { name: `Add ${kind} at`, exact: false }).click();
    await page.getByRole("option").filter({ hasText: item }).first().click();
    await guide.shot(`${kind}-draft`, `New plan: one ${kind} and no other entries`);
    await page.getByRole("button", { name: "Create plan", exact: true }).click();
    await expect(page).toHaveURL(PLAN_DETAIL);
    await expect(page.getByRole("heading", { name, exact: true })).toBeVisible();
    const { nutritionPlan } = await backend.query<{
      nutritionPlan: {
        name: string;
        nutritionPlanFoods: { food: { name: string } }[];
        nutritionPlanMeals: { meal: { name: string } }[];
      };
    }>(CREATION_CHECKS.createdPlan, { id: page.url().split("/").at(-1) });
    expect(nutritionPlan).toEqual({
      name,
      nutritionPlanFoods: kind === "food" ? [{ food: { name: item } }] : [],
      nutritionPlanMeals: kind === "meal" ? [{ meal: { name: item } }] : [],
    });
    guide.check(
      `The ${kind}-only plan opened its detail and a fresh read confirmed its single entry`,
    );
    await guide.shot(`${kind}-saved`, `Plan detail: saved ${kind}-only template`);
  }, Promise.resolve());
}

export async function captureWorkoutCreation(guide: GalleryDriver, backend: CaptureBackend) {
  const { page } = guide;
  const name = "New training template";
  await guide.open("/train/workouts/new", "New workout");
  guide.step("Save a workout template with a name, without labels or exercises");
  await page.getByLabel("Name", { exact: true }).fill(name);
  await guide.shot("draft", "New workout: named template without labels or exercises");
  await page.getByRole("button", { name: "Create workout", exact: true }).click();
  await expect(page).toHaveURL(WORKOUT_DETAIL);
  await expect(page.getByRole("heading", { name, exact: true })).toBeVisible();
  await expect(page.getByText("No exercises", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Start session", exact: true })).toBeDisabled();
  const { workout } = await backend.query<{
    workout: { name: string; workoutLabels: unknown[]; workoutExercises: unknown[] };
  }>(CREATION_CHECKS.createdWorkout, { id: page.url().split("/").at(-1) });
  expect(workout).toEqual({ name, workoutLabels: [], workoutExercises: [] });
  guide.check(
    "The saved template has no labels or exercises; Start session stays disabled until it has exercises",
  );
  await guide.shot("saved", "Workout detail: saved template ready for exercises");
}
