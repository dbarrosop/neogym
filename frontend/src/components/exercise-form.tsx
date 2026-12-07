import { type SubmitEvent, useId, useState } from "react";
import { FormActions, FormSection } from "@/components/patterns/form-actions";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import {
  ExerciseCategories_Enum,
  ExerciseEquipments_Enum,
  ExerciseForces_Enum,
  ExerciseLevels_Enum,
  ExerciseMechanics_Enum,
  MuscleGroups_Enum,
} from "@/gql/graphql";
import { cardioPresetLabels, type ExerciseDraft, isCardio } from "@/lib/exercise-editor";
import { useFormPageSlots } from "@/lib/form-page-context";
import { formatMuscle } from "@/lib/utils";

const muscles = Object.values(MuscleGroups_Enum);
const categories = Object.values(ExerciseCategories_Enum);
const strengthCategories = categories.filter(
  (category) => category !== ExerciseCategories_Enum.Cardio,
);

function muscleLabel(value: string) {
  return value === MuscleGroups_Enum.Shoulders ? "Shoulders (unspecified)" : formatMuscle(value);
}

function Choice<T extends string>({
  label,
  value,
  options,
  onChange,
  empty,
  format = formatMuscle,
  required,
  disabled,
}: {
  label: string;
  value: T | "";
  options: T[];
  onChange: (value: T | "") => void;
  empty?: string | undefined;
  format?: (option: T) => string;
  required?: boolean;
  disabled?: boolean;
}) {
  const id = useId();
  return (
    <div className="space-y-2">
      <Label htmlFor={id}>{label}</Label>
      <select
        id={id}
        className="h-11 w-full min-w-0 rounded-[9px] border border-input bg-card px-3 text-base outline-none focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring/50 disabled:opacity-70 md:text-[15px]"
        value={value}
        onChange={(event) =>
          onChange(options.find((option) => option === event.target.value) ?? "")
        }
        required={required}
        disabled={disabled}
      >
        {empty && (
          <option value="" disabled={required}>
            {empty}
          </option>
        )}
        {options.map((option) => (
          <option key={option} value={option}>
            {format(option)}
          </option>
        ))}
      </select>
    </div>
  );
}

export function ExerciseForm({
  initial,
  editing = false,
  saving,
  locked = false,
  error,
  onSubmit,
  onCancel,
}: {
  initial: ExerciseDraft;
  editing?: boolean;
  saving: boolean;
  locked?: boolean;
  error: string | null;
  onSubmit: (draft: ExerciseDraft) => void;
  onCancel: () => void;
}) {
  const page = useFormPageSlots();
  const nameId = useId();
  const instructionsId = useId();
  const nameErrorId = useId();
  const [draft, setDraft] = useState(initial);
  const [nameError, setNameError] = useState(false);
  const cardio = isCardio(draft);

  let categoryOptions = categories;
  if (editing) {
    categoryOptions = cardio ? [ExerciseCategories_Enum.Cardio] : strengthCategories;
  }

  function set<K extends keyof ExerciseDraft>(key: K, value: ExerciseDraft[K]) {
    setDraft((current) => ({ ...current, [key]: value }));
  }

  function submit(event: SubmitEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving || locked) {
      return;
    }
    if (!draft.name.trim()) {
      setNameError(true);
      document.getElementById(nameId)?.focus();
      return;
    }
    onSubmit(draft);
  }

  return (
    <form id={page?.formId} onSubmit={submit} className="space-y-4">
      <fieldset disabled={saving || locked} className="grid min-w-0 gap-4">
        <FormSection
          card
          title="Details"
          description={editing ? undefined : "Only you can see and use this exercise."}
        >
          <div className="space-y-2">
            <Label htmlFor={nameId}>Name</Label>
            <Input
              id={nameId}
              value={draft.name}
              required
              aria-invalid={nameError}
              aria-describedby={nameError ? nameErrorId : undefined}
              onChange={(event) => {
                set("name", event.target.value);
                setNameError(false);
              }}
            />
            {nameError && (
              <p id={nameErrorId} className="text-sm text-destructive">
                Enter a name.
              </p>
            )}
          </div>
          <div className="grid gap-4 sm:grid-cols-2">
            <Choice
              label="Category"
              value={draft.category}
              options={categoryOptions}
              disabled={editing && cardio}
              required
              onChange={(value) => set("category", value)}
            />
            <Choice
              label="Equipment"
              value={draft.equipment}
              options={Object.values(ExerciseEquipments_Enum)}
              empty="Not specified"
              onChange={(value) => set("equipment", value)}
            />
            <Choice
              label="Level"
              value={draft.level}
              options={Object.values(ExerciseLevels_Enum)}
              empty="Not specified"
              onChange={(value) => set("level", value)}
            />
          </div>
          {editing && (
            <p className="text-sm text-muted-foreground">
              An existing exercise can’t switch between strength and cardio.
            </p>
          )}
        </FormSection>
        <FormSection
          card
          title="Muscles"
          description={
            editing
              ? "Changing muscle targets also changes how past sets count in Progress."
              : undefined
          }
        >
          <Choice
            label="Primary muscle"
            value={draft.primaryMuscleGroup}
            options={muscles}
            empty="Choose a muscle"
            required
            format={muscleLabel}
            onChange={(value) =>
              setDraft((current) => ({
                ...current,
                primaryMuscleGroup: value,
                secondaryMuscles: current.secondaryMuscles.filter((muscle) => muscle !== value),
              }))
            }
          />
          <details className="min-w-0">
            <summary className="min-h-11 cursor-pointer py-3 text-sm font-medium">
              Secondary muscles (
              {
                draft.secondaryMuscles.filter((muscle) => muscle !== draft.primaryMuscleGroup)
                  .length
              }
              )
            </summary>
            <fieldset aria-label="Secondary muscles">
              <div className="grid gap-x-4 sm:grid-cols-2 lg:grid-cols-3">
                {muscles
                  .filter((muscle) => muscle !== draft.primaryMuscleGroup)
                  .map((muscle) => (
                    <label key={muscle} className="flex min-h-11 items-center gap-2 text-sm">
                      <input
                        type="checkbox"
                        className="size-4 shrink-0 accent-primary"
                        checked={draft.secondaryMuscles.includes(muscle)}
                        onChange={(event) =>
                          set(
                            "secondaryMuscles",
                            event.target.checked
                              ? [...draft.secondaryMuscles, muscle]
                              : draft.secondaryMuscles.filter((value) => value !== muscle),
                          )
                        }
                      />
                      {muscleLabel(muscle)}
                    </label>
                  ))}
              </div>
            </fieldset>
          </details>
        </FormSection>
        <LoggingFields draft={draft} editing={editing} set={set} />
        <FormSection card title="How to">
          <Label htmlFor={instructionsId}>Instructions (optional)</Label>
          <Textarea
            id={instructionsId}
            rows={4}
            value={draft.instructions}
            placeholder="One step per line"
            onChange={(event) => set("instructions", event.target.value)}
          />
        </FormSection>
      </fieldset>
      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}
      <FormActions
        onCancel={onCancel}
        submitLabel={editing ? "Save" : "Create exercise"}
        isSubmitting={saving}
        submitDisabled={locked}
        cancelDisabled={locked}
      />
    </form>
  );
}

function LoggingFields({
  draft,
  editing,
  set,
}: {
  draft: ExerciseDraft;
  editing: boolean;
  set: <K extends keyof ExerciseDraft>(key: K, value: ExerciseDraft[K]) => void;
}) {
  if (isCardio(draft)) {
    return (
      <FormSection card title="Cardio logging">
        {editing ? (
          <p className="text-sm text-muted-foreground">
            The metrics used to log this exercise stay the same.
          </p>
        ) : (
          <Choice
            label="Metrics preset"
            value={draft.cardioPreset}
            options={["distance", "stairs", "intervals"]}
            format={(preset) => cardioPresetLabels[preset]}
            onChange={(preset) => {
              if (preset) {
                set("cardioPreset", preset);
              }
            }}
          />
        )}
      </FormSection>
    );
  }
  return (
    <FormSection card title="Strength logging">
      <div className="grid gap-4 sm:grid-cols-2">
        <Choice
          label="Force"
          value={draft.force}
          options={Object.values(ExerciseForces_Enum)}
          empty="Not specified"
          onChange={(value) => set("force", value)}
        />
        <Choice
          label="Mechanic"
          value={draft.mechanic}
          options={Object.values(ExerciseMechanics_Enum)}
          empty="Not specified"
          onChange={(value) => set("mechanic", value)}
        />
      </div>
      <label className="flex min-h-11 items-center gap-2 text-sm">
        <input
          type="checkbox"
          className="size-4 accent-primary"
          checked={draft.doubleWeight}
          onChange={(event) => set("doubleWeight", event.target.checked)}
        />
        Logged weight is per side (double it for volume)
      </label>
    </FormSection>
  );
}
