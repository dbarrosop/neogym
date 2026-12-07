import { expect, test } from "bun:test";
import { ExerciseCategories_Enum, MuscleGroups_Enum } from "@/gql/graphql";
import {
  type CardioPreset,
  cardioPresetLabels,
  exerciseInsert,
  exerciseUpdate,
  newExerciseDraft,
} from "./exercise-editor";

const draft = {
  ...newExerciseDraft,
  name: "  Belt squat  ",
  primaryMuscleGroup: MuscleGroups_Enum.Quadriceps,
};

test("create sends a private exercise and its strength sidecar, without an empty relationship", () => {
  expect(
    exerciseInsert({ ...draft, instructions: " Brace.\n\n Squat. ", doubleWeight: true }),
  ).toEqual({
    name: "Belt squat",
    primaryMuscleGroup: MuscleGroups_Enum.Quadriceps,
    category: ExerciseCategories_Enum.Strength,
    level: null,
    equipment: null,
    instructions: ["Brace.", "Squat."],
    strength: { data: { doubleWeight: true, force: null, mechanic: null } },
  });
  expect(() => exerciseInsert({ ...draft, name: "   " })).toThrow("Enter a name");
  expect(() => exerciseInsert(newExerciseDraft)).toThrow("choose a primary muscle");
});

for (const preset of Object.keys(cardioPresetLabels) as CardioPreset[]) {
  test(`create cardio with the ${preset} preset and only distinct secondary muscles`, () => {
    const result = exerciseInsert({
      ...draft,
      category: ExerciseCategories_Enum.Cardio,
      cardioPreset: preset,
      secondaryMuscles: [
        MuscleGroups_Enum.Glutes,
        MuscleGroups_Enum.Glutes,
        draft.primaryMuscleGroup,
      ],
    });
    expect(result.strength).toBeUndefined();
    expect(result.cardio?.data.metricsSchema).toMatchObject({
      type: "object",
      required: ["duration_s"],
      properties: { duration_s: { "x-format": "duration_seconds" } },
    });
    expect(result.secondaryMuscleGroups?.data).toEqual([{ muscleGroup: MuscleGroups_Enum.Glutes }]);
  });
}

test("edit changes just the secondary mappings changed in the draft and preserves untouched instructions", () => {
  const instructions = ["Brace.\nSquat.", " "];
  const original = {
    ...draft,
    instructions: instructions.join("\n"),
    secondaryMuscles: [MuscleGroups_Enum.Glutes, MuscleGroups_Enum.LowerBack],
  };
  expect(
    exerciseUpdate(
      "id",
      { ...original, secondaryMuscles: [MuscleGroups_Enum.Glutes, MuscleGroups_Enum.Hamstrings] },
      original,
      instructions,
    ),
  ).toMatchObject({
    set: { instructions },
    removed: ["lower_back"],
    hasRemoved: true,
    added: [{ exerciseId: "id", muscleGroup: "hamstrings" }],
    hasAdded: true,
    isStrength: true,
  });
  expect(exerciseUpdate("id", original, original, [])).toMatchObject({
    hasAdded: false,
    hasRemoved: false,
  });
});

test("exercise writes cannot send an empty category", () => {
  expect(() => exerciseUpdate("id", { ...draft, category: "" }, draft, [])).toThrow(
    "Choose a category",
  );
  expect(() => exerciseInsert({ ...draft, category: "" })).toThrow("Choose a category");
});

test("existing cardio schemas are not replaced and the logging kind cannot change", () => {
  const cardio = { ...draft, category: ExerciseCategories_Enum.Cardio };
  expect(exerciseUpdate("id", cardio, cardio, []).isStrength).toBe(false);
  expect(() => exerciseUpdate("id", draft, cardio, [])).toThrow("can't switch");
  expect(() => exerciseUpdate("id", cardio, draft, [])).toThrow("can't switch");
});

test("web and iPhone offer the same cardio schema presets", async () => {
  const native = await Bun.file(
    new URL(
      "../../../ios/NeoGym/Sources/NeoGymKit/Resources/cardio-exercise-presets.json",
      import.meta.url,
    ),
  ).json();
  const web = await Bun.file(new URL("./cardio-exercise-presets.json", import.meta.url)).json();
  expect(web).toEqual(native);
});

test("web editors create, block non-owners, and keep the draft after failed saves", () => {
  const result = Bun.spawnSync(
    [
      process.execPath,
      new URL("../../scripts/exercise-editor.fixture.tsx", import.meta.url).pathname,
    ],
    { timeout: 10_000 },
  );
  expect({ exitCode: result.exitCode, error: result.stderr.toString() }).toEqual({
    exitCode: 0,
    error: "",
  });
}, 15_000);
