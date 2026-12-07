import { expect } from "@playwright/test";
import type { CaptureBackend } from "./backend";
import type { GalleryDriver } from "./driver";
import fixture from "./profile.json";

const EXERCISE_DETAIL = /\/train\/exercises\/[0-9a-f-]{36}$/;
const initialName = "Belt squat";
const updatedName = "Paused belt squat";

export const EXERCISE_EDITOR_CHECKS = {
  exercise: `query GalleryCheckExercise($id: uuid!) {
    exercise(id: $id) {
      name isPublic userId category kind primaryMuscleGroup
      strength { doubleWeight }
      secondaryMuscleGroups { muscleGroup }
    }
  }`,
  management: `query GalleryCheckExerciseManagement($id: uuid!) {
    exercise(id: $id) { archived image1FileId image2FileId }
  }`,
  builtIn: `query GalleryBuiltInExercise {
    exercises(where: { isPublic: { _eq: true } }, order_by: { name: asc }, limit: 1) { id name }
  }`,
};

export async function captureExerciseEditor(guide: GalleryDriver, backend: CaptureBackend) {
  const { page } = guide;
  const { exercises } = await backend.query<{ exercises: { id: string; name: string }[] }>(
    EXERCISE_EDITOR_CHECKS.builtIn,
  );
  const builtIn = exercises[0];
  if (!builtIn) {
    throw new Error("The local catalog has no built-in exercise");
  }
  guide.step("Open a built-in exercise and check that it cannot be edited");
  await guide.open(`/train/exercises/${builtIn.id}`, builtIn.name);
  const edit = page.getByRole("link", { name: "Edit exercise", exact: true });
  await expect(edit).toHaveCount(0);
  guide.check("The built-in exercise has no Edit action");

  await guide.open("/train/exercises", "Train");
  guide.step("Create a private strength exercise with a primary and secondary muscle");
  const newExercise = page.getByRole("link", { name: "New exercise", exact: true });
  await newExercise.click();
  await expect(page.getByRole("heading", { name: "New exercise", exact: true })).toBeVisible();
  const name = page.getByLabel("Name", { exact: true });
  const primary = page.getByLabel("Primary muscle", { exact: true });
  await name.fill(initialName);
  await primary.selectOption("quadriceps");
  await page.getByLabel("Equipment", { exact: true }).selectOption("machine");
  const secondaries = page.locator("summary").filter({ hasText: "Secondary muscles" });
  await secondaries.click();
  await page.getByRole("checkbox", { name: "Glutes", exact: true }).check();
  await secondaries.click();
  await page.evaluate(() => window.scrollTo(0, 0));
  await guide.shot("draft", "New exercise: private strength draft with muscle targets");
  await page.getByRole("button", { name: "Create exercise", exact: true }).click();
  await expect(page).toHaveURL(EXERCISE_DETAIL);
  await expect(page.getByRole("heading", { name: initialName, exact: true })).toBeVisible();
  const detailUrl = page.url();
  const id = new URL(detailUrl).pathname.split("/").at(-1);
  if (!id) {
    throw new Error("Missing exercise ID");
  }
  await expect(edit).toBeVisible();
  const original = {
    name: initialName,
    userId: fixture.account.id,
    isPublic: false,
    category: "strength",
    kind: "strength",
    primaryMuscleGroup: "quadriceps",
    strength: { doubleWeight: false },
    secondaryMuscleGroups: [{ muscleGroup: "glutes" }],
  };
  expect(await backend.query(EXERCISE_EDITOR_CHECKS.exercise, { id })).toEqual({
    exercise: original,
  });
  guide.check(
    "A fresh user-role read confirmed the private owner, strength sidecar and muscle targets",
  );
  await guide.shot("saved", "Exercise detail: saved private exercise with an Edit action");

  guide.step("Edit the name and replace one secondary muscle without changing logging type");
  await edit.click();
  await expect(page.getByRole("heading", { name: "Edit exercise", exact: true })).toBeVisible();
  await expect(name).toHaveValue(initialName);
  await name.fill(updatedName);
  await secondaries.click();
  await page.getByRole("checkbox", { name: "Glutes", exact: true }).uncheck();
  await page.getByRole("checkbox", { name: "Hamstrings", exact: true }).check();
  await secondaries.click();
  await page.evaluate(() => window.scrollTo(0, 0));
  await guide.shot(
    "edit",
    "Edit exercise: change a private exercise without switching logging type",
  );
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page).toHaveURL(detailUrl);
  await expect(page.getByRole("heading", { name: updatedName, exact: true })).toBeVisible();
  expect(await backend.query(EXERCISE_EDITOR_CHECKS.exercise, { id })).toEqual({
    exercise: {
      ...original,
      name: updatedName,
      secondaryMuscleGroups: [{ muscleGroup: "hamstrings" }],
    },
  });
  guide.check("A fresh read of the same ID confirmed the rename and replaced secondary muscle");
  await guide.shot("updated", "Exercise detail: updated name and secondary muscle");

  await captureManagement(guide, backend, id);

  // Wait for the exercise index to finish revalidating after deletion.
  await guide.settle();
  guide.step("Choose Cardio in a new draft and inspect the metrics presets, then cancel");
  await newExercise.click();
  await page.getByLabel("Category", { exact: true }).selectOption("cardio");
  const presets = page.getByLabel("Metrics preset", { exact: true });
  await expect(presets.locator("option")).toHaveCount(3);
  await presets.selectOption("intervals");
  // Scroll past the sticky mobile Save/Cancel bar so the control is visible.
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await expect(presets).toBeInViewport({ ratio: 1 });
  await guide.shot("cardio", "New cardio exercise: Intervals logging preset selected");
  await page.getByRole("button", { name: "Cancel", exact: true }).click();
  await expect(newExercise).toBeVisible();
  guide.check("New cardio offers three presets; Cancel returned to the library without saving");
}

async function captureManagement(guide: GalleryDriver, backend: CaptureBackend, id: string) {
  const { page } = guide;
  const state = async () =>
    (
      await backend.query<{ exercise: { archived: boolean; image1FileId: string | null } | null }>(
        EXERCISE_EDITOR_CHECKS.management,
        { id },
      )
    ).exercise;
  await page.getByRole("link", { name: "Edit exercise", exact: true }).click();
  guide.step("Upload a generated illustration, verify its private preview, then remove it");
  const illustration = await page.evaluate(() => {
    const canvas = document.createElement("canvas");
    canvas.width = 480;
    canvas.height = 270;
    const ctx = canvas.getContext("2d");
    if (!ctx) {
      throw new Error("No canvas context for synthetic exercise image");
    }
    ctx.fillStyle = "#d8e1ed";
    ctx.fillRect(0, 0, 480, 270);
    ctx.fillStyle = "#9aaabd";
    ctx.fillRect(0, 205, 480, 65);
    ctx.fillStyle = "#293748";
    for (const [x, y, w, h] of [
      [90, 67, 24, 164],
      [366, 67, 24, 164],
      [90, 65, 300, 15],
      [156, 201, 168, 28],
    ] as const) {
      ctx.fillRect(x, y, w, h);
    }
    ctx.fillStyle = "#3463e0";
    ctx.fillRect(167, 193, 148, 12);
    ctx.beginPath();
    ctx.arc(280, 172, 32, 0, 2 * Math.PI);
    ctx.fill();
    return canvas.toDataURL("image/png").split(",")[1] ?? "";
  });
  const upload = page.getByLabel("Image 1", { exact: true });
  await upload.setInputFiles({
    name: "belt-squat-illustration.png",
    mimeType: "image/png",
    buffer: Buffer.from(illustration, "base64"),
  });
  const image = page.getByRole("img", { name: "Exercise image 1", exact: true });
  await expect(image).toBeVisible();
  await expect
    .poll(() => image.evaluate((img: HTMLImageElement) => img.naturalWidth))
    .toBeGreaterThan(0);
  expect((await state())?.image1FileId).toBeTruthy();
  const imageHeading = page.getByRole("heading", { name: "Exercise images", exact: true });
  // Leave room above the card for the sticky header and show the upload controls below it.
  await imageHeading.evaluate((heading) =>
    window.scrollBy(0, heading.getBoundingClientRect().top - 96),
  );
  await expect(page.getByRole("button", { name: "Remove image 1", exact: true })).toBeInViewport();
  await guide.shot("images", "Exercise images: private illustration attached to Image 1");
  await page.getByRole("button", { name: "Remove image 1", exact: true }).click();
  await expect(image).toHaveCount(0);
  expect((await state())?.image1FileId).toBeNull();
  guide.check(
    "The user's uploaded illustration decoded in the editor and removal cleared its slot",
  );

  guide.step("Archive and restore the exercise without changing its ID");
  const archive = page.getByRole("button", { name: "Archive exercise", exact: true });
  await archive.click();
  const restore = page.getByRole("button", { name: "Restore exercise", exact: true });
  await expect(restore).toBeVisible();
  expect((await state())?.archived).toBe(true);
  await restore.evaluate((button) => button.scrollIntoView({ block: "center" }));
  await guide.shot("archive", "Availability: an archived exercise can be restored");
  await restore.click();
  await expect(archive).toBeVisible();
  expect((await state())?.archived).toBe(false);
  guide.check("Archiving and restoring changed availability without changing the exercise ID");

  guide.step("Confirm deletion of the unused exercise");
  await page.getByRole("button", { name: "Delete exercise", exact: true }).click();
  const dialog = page.getByRole("alertdialog", { name: `Delete ${updatedName}?` });
  await expect(dialog).toBeVisible();
  await guide.shot("delete", "Delete exercise: named confirmation before permanent removal");
  await dialog.getByRole("button", { name: "Delete exercise", exact: true }).click();
  await expect(page.getByRole("link", { name: "New exercise", exact: true })).toBeVisible();
  expect(await state()).toBeNull();
  guide.check("Delete returned to the library and a fresh user-role read found no exercise");
}
