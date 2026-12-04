import { expect } from "@playwright/test";
import type { CaptureBackend } from "./backend";
import type { GalleryDriver } from "./driver";
import type { FixtureIDs } from "./fixtures";

export const ARCHIVE_CHECKS = {
  workout: `query GalleryWorkoutArchive($id: uuid!, $linkId: uuid!) {
    template: workout(id: $id) { archived }
    link: workoutSession(id: $linkId) { templateId: workoutId }
  }`,
  plan: `query GalleryPlanArchive($id: uuid!, $linkId: uuid!) {
    template: nutritionPlan(id: $id) { archived }
    link: nutritionDay(id: $linkId) { templateId: nutritionPlanId }
  }`,
};

export async function captureTemplateArchive(
  guide: GalleryDriver,
  backend: CaptureBackend,
  ids: FixtureIDs,
  kind: keyof typeof ARCHIVE_CHECKS,
) {
  const { page } = guide;
  const workout = kind === "workout";
  const path = workout ? "/train/workouts" : "/nutrition/plans";
  const id = ids[kind];
  const name = workout ? "Full body A" : "Training day";
  const archive = page.getByRole("button", { name: `Archive ${kind}`, exact: true });
  const restore = page.getByRole("button", { name: `Restore ${kind}`, exact: true });
  const toggle = page.getByRole("button", { name: "Show archived", exact: true });
  const templateLink = page
    .getByRole("link")
    .and(page.locator(`[href^="${path}/${id}"]`))
    .filter({ hasText: name });
  const verifyArchive = async (archived: boolean) => {
    const result = await backend.query<{
      template: { archived: boolean };
      link: { templateId: string };
    }>(ARCHIVE_CHECKS[kind], { id, linkId: workout ? ids.session : ids.day });
    expect(result).toEqual({ template: { archived }, link: { templateId: id } });
  };

  await guide.open(`${path}/${id}`, name);
  guide.step(`Archive ${name} without deleting it`);
  await archive.click();
  await expect(restore).toBeVisible();
  if (workout) {
    await expect(page.getByRole("button", { name: "Start session", exact: true })).toHaveCount(0);
  }
  await verifyArchive(true);
  await guide.shot("detail", `${name}: archived template with Restore`);
  guide.check(
    `The ${kind} was archived, and its ${workout ? "existing session" : "selected day"} stayed linked`,
  );

  await guide.open(path, workout ? "Train" : "Nutrition");
  await expect(toggle).toHaveAttribute("aria-pressed", "false");
  await expect(templateLink).toHaveCount(0);
  guide.step("Turn on Show archived to reveal the template");
  await toggle.click();
  await expect(templateLink).toBeVisible();
  await expect(templateLink).toContainText("Archived");
  await guide.shot("shown", `${name}: visible in the library with Show archived enabled`);
  guide.check(
    "The default list hid the template; Show archived revealed it with an Archived badge",
  );

  guide.step("Open the archived template and restore it");
  await templateLink.click();
  await restore.click();
  await expect(archive).toBeVisible();
  await verifyArchive(false);
  await guide.open(path, workout ? "Train" : "Nutrition");
  await expect(templateLink).toBeVisible();
  guide.check(
    "After Restore, the template reappeared in the default list and the link was unchanged",
  );
}
