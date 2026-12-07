import { graphql } from "@/gql";
import {
  ExerciseCategories_Enum,
  type ExerciseEquipments_Enum,
  type ExerciseForces_Enum,
  type ExerciseLevels_Enum,
  type ExerciseMechanics_Enum,
  type Exercises_Insert_Input,
  type Exercises_Set_Input,
  type MuscleGroups_Enum,
  type SaveExerciseMutationVariables,
} from "@/gql/graphql";
import cardioPresets from "./cardio-exercise-presets.json";

export const cardioPresetLabels = {
  distance: "Distance · Duration, distance, calories, heart rate",
  stairs: "Stairs · Duration, floors, steps, calories",
  intervals: "Intervals · Duration, rounds, calories",
} as const;

export type CardioPreset = keyof typeof cardioPresetLabels;
const INSTRUCTION_LINE = /\r?\n/;

export interface ExerciseDraft {
  name: string;
  primaryMuscleGroup: MuscleGroups_Enum | "";
  category: ExerciseCategories_Enum | "";
  equipment: ExerciseEquipments_Enum | "";
  level: ExerciseLevels_Enum | "";
  instructions: string;
  secondaryMuscles: MuscleGroups_Enum[];
  force: ExerciseForces_Enum | "";
  mechanic: ExerciseMechanics_Enum | "";
  doubleWeight: boolean;
  cardioPreset: CardioPreset;
}

export const newExerciseDraft: ExerciseDraft = {
  name: "",
  primaryMuscleGroup: "",
  category: ExerciseCategories_Enum.Strength,
  equipment: "",
  level: "",
  instructions: "",
  secondaryMuscles: [],
  force: "",
  mechanic: "",
  doubleWeight: false,
  cardioPreset: "distance",
};

export const EditExerciseQuery = graphql(`
  query EditExercise($id: uuid!) {
    exercise(id: $id) {
      id
      userId
      isPublic
      archived
      image1FileId
      image2FileId
      name
      primaryMuscleGroup
      category
      equipment
      level
      instructions
      strength { doubleWeight force mechanic }
      secondaryMuscleGroups { muscleGroup }
      workoutExercises { id workout { id userId isPublic } }
      workoutSessionExercises(limit: 1) { id }
    }
  }
`);

export const SetExerciseArchivedMutation = graphql(`
  mutation SetExerciseArchived($id: uuid!, $archived: Boolean!) {
    updateExercise(pk_columns: { id: $id }, _set: { archived: $archived }) { id archived }
  }
`);

export const DeleteExerciseMutation = graphql(`
  mutation DeleteExercise($id: uuid!, $links: [uuid!]!, $hasLinks: Boolean!) {
    deleteWorkoutExercises(where: { exerciseId: { _eq: $id }, id: { _in: $links } }) @include(if: $hasLinks) {
      affected_rows
    }
    deleteExercise(id: $id) { id }
  }
`);

export const CreateExerciseMutation = graphql(`
  mutation CreateExercise($object: exercises_insert_input!) {
    insertExercise(object: $object) { id }
  }
`);

export const SaveExerciseMutation = graphql(`
  mutation SaveExercise(
    $id: uuid!
    $set: exercises_set_input!
    $strength: exercisesStrength_set_input!
    $isStrength: Boolean!
    $removed: [muscleGroups_enum!]!
    $hasRemoved: Boolean!
    $added: [exerciseSecondaryMuscleGroups_insert_input!]!
    $hasAdded: Boolean!
  ) {
    updateExercise(pk_columns: { id: $id }, _set: $set) { id }
    updateExerciseStrength(pk_columns: { exerciseId: $id }, _set: $strength) @include(if: $isStrength) {
      exerciseId
    }
    deleteExerciseSecondaryMuscleGroups(where: { exerciseId: { _eq: $id }, muscleGroup: { _in: $removed } }) @include(if: $hasRemoved) {
      affected_rows
    }
    insertExerciseSecondaryMuscleGroups(objects: $added) @include(if: $hasAdded) {
      affected_rows
    }
  }
`);

export function isCardio(draft: ExerciseDraft): boolean {
  return draft.category === ExerciseCategories_Enum.Cardio;
}

function baseInput(draft: ExerciseDraft, originalInstructions?: string[]): Exercises_Set_Input {
  if (!draft.name.trim() || !draft.primaryMuscleGroup) {
    throw new Error("Enter a name and choose a primary muscle.");
  }
  if (!draft.category) {
    throw new Error("Choose a category.");
  }
  return {
    name: draft.name.trim(),
    primaryMuscleGroup: draft.primaryMuscleGroup,
    category: draft.category,
    equipment: draft.equipment || null,
    level: draft.level || null,
    instructions:
      originalInstructions?.join("\n") === draft.instructions
        ? originalInstructions
        : draft.instructions
            .split(INSTRUCTION_LINE)
            .map((line) => line.trim())
            .filter(Boolean),
  };
}

function strengthInput(draft: ExerciseDraft) {
  return {
    doubleWeight: draft.doubleWeight,
    force: draft.force || null,
    mechanic: draft.mechanic || null,
  };
}

function secondaryMuscles(draft: ExerciseDraft) {
  return [...new Set(draft.secondaryMuscles)].filter(
    (muscle) => muscle !== draft.primaryMuscleGroup,
  );
}

export function exerciseInsert(draft: ExerciseDraft): Exercises_Insert_Input {
  const secondary = secondaryMuscles(draft);
  return {
    ...baseInput(draft),
    ...(isCardio(draft)
      ? { cardio: { data: { metricsSchema: cardioPresets[draft.cardioPreset] } } }
      : { strength: { data: strengthInput(draft) } }),
    ...(secondary.length > 0 && {
      secondaryMuscleGroups: { data: secondary.map((muscleGroup) => ({ muscleGroup })) },
    }),
  };
}

export function exerciseUpdate(
  id: string,
  draft: ExerciseDraft,
  original: ExerciseDraft,
  originalInstructions: string[],
): SaveExerciseMutationVariables {
  if (isCardio(draft) !== isCardio(original)) {
    throw new Error("An existing exercise can't switch between strength and cardio.");
  }
  const secondary = secondaryMuscles(draft);
  const removed = original.secondaryMuscles.filter((muscle) => !secondary.includes(muscle));
  const added = secondary
    .filter((muscle) => !original.secondaryMuscles.includes(muscle))
    .map((muscleGroup) => ({ exerciseId: id, muscleGroup }));
  return {
    id,
    set: baseInput(draft, originalInstructions),
    strength: strengthInput(draft),
    isStrength: !isCardio(draft),
    removed,
    hasRemoved: removed.length > 0,
    added,
    hasAdded: added.length > 0,
  };
}

export function exerciseSaveMessage(error: Error | null): string | null {
  return error?.message.includes("exercises_user_name_uq")
    ? "You already have an exercise with this name. Check archived exercises too."
    : (error?.message ?? null);
}
