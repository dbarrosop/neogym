// Run in a subprocess so DOM globals and module mocks stay isolated.
import { mock } from "bun:test";
import assert from "node:assert/strict";
import {
  type DocumentNode,
  type FieldNode,
  getOperationAST,
  type SelectionSetNode,
  valueFromASTUntyped,
} from "graphql";
import { Window as TestWindow } from "happy-dom";
import { act, type ComponentProps } from "react";
import {
  type EarlierWorkoutSessionsQuery,
  type EarlierWorkoutSessionsQueryVariables,
  type InsertWorkoutSessionCardioEntryMutationVariables,
  type InsertWorkoutSessionStrengthSetMutationVariables,
  MuscleGroups_Enum,
  type PriorSessionsPerExerciseQuery,
  type PriorSessionsPerExerciseQueryVariables,
  type SessionDetailQuery,
  type StartSessionMutationVariables,
  type UpdateWorkoutSessionStrengthSetMutationVariables,
} from "@/gql/graphql";

const dom = new TestWindow({ url: "http://localhost" });
const window = dom as unknown as typeof globalThis.window;
Object.assign(globalThis, {
  window,
  document: window.document,
  navigator: window.navigator,
  HTMLElement: window.HTMLElement,
  HTMLInputElement: window.HTMLInputElement,
  Node: window.Node,
  NodeFilter: window.NodeFilter,
  Element: window.Element,
  DocumentFragment: window.DocumentFragment,
  MutationObserver: window.MutationObserver,
  CustomEvent: window.CustomEvent,
  getComputedStyle: window.getComputedStyle.bind(window),
  requestAnimationFrame: window.requestAnimationFrame.bind(window),
  cancelAnimationFrame: window.cancelAnimationFrame.bind(window),
  IS_REACT_ACT_ENVIRONMENT: true,
});
const navigations: unknown[] = [];
mock.module("@tanstack/react-router", () => ({
  createFileRoute: () => (options: unknown) => ({
    options,
    useParams: () => ({ sessionId: "session" }),
  }),
  useNavigate: () => (options: unknown) => navigations.push(options),
  Link: ({ children, className }: ComponentProps<"a">) => (
    <a href="#test" className={className}>
      {children}
    </a>
  ),
}));
mock.module("@/lib/storage", () => ({ fileUrl: () => "#test-image" }));

const errors: string[] = [];
mock.module("sonner", () => ({ toast: { error: (message: string) => errors.push(message) } }));
type Session = NonNullable<SessionDetailQuery["workoutSession"]>;
type Exercise = Session["workoutSessionExercises"][number];
type HistoryRow =
  PriorSessionsPerExerciseQuery["exercises"][number]["workoutSessionExercises"][number] & {
    workoutId: string | null;
  };
type EarlierRow = EarlierWorkoutSessionsQuery["workoutSessions"][number] & { workoutId: string };
let session!: Session;
let prior: { id: string; workoutSessionExercises: HistoryRow[] }[];
let earlier: EarlierRow[];
let historyUnavailable = false;
let detailReads = 0;
let detailGate: Promise<void> | null = null;
let strengthInserts = 0;
let exerciseDeletes = 0;

function field(selection: SelectionSetNode | undefined, name: string): FieldNode {
  const node = selection?.selections.find(
    (item) => item.kind === "Field" && (item.alias?.value ?? item.name.value) === name,
  );
  assert(node?.kind === "Field", `Missing GraphQL field ${name}`);
  return node;
}
function argument<T>(node: FieldNode, name: string, variables: Record<string, unknown>): T {
  const arg = node.arguments?.find((item) => item.name.value === name);
  assert(arg, `Missing GraphQL argument ${name}`);
  return structuredClone(valueFromASTUntyped(arg.value, variables)) as T;
}
function priorResponse(document: DocumentNode, variables: Record<string, unknown>) {
  const { before, workoutId, hasWorkout, exerciseIds } =
    variables as PriorSessionsPerExerciseQueryVariables;
  assert.equal(before, session.startedAt);
  assert.equal(workoutId, session.workoutId ?? null);
  assert.equal(hasWorkout, !!session.workoutId);
  const exercises = field(getOperationAST(document)?.selectionSet, "exercises");
  assert.deepEqual(argument(exercises, "where", variables), { id: { _in: exerciseIds } });
  const history = field(exercises.selectionSet, "workoutSessionExercises");
  const sameWorkout = field(exercises.selectionSet, "sameWorkoutSessions");
  assert.deepEqual(
    sameWorkout.directives?.map((directive) => ({
      name: directive.name.value,
      args: directive.arguments?.map((arg) => valueFromASTUntyped(arg.value, variables)),
    })),
    [{ name: "include", args: [hasWorkout] }],
  );
  function select(rows: HistoryRow[], node: FieldNode, preferred: boolean) {
    // Check the real generated document at the request boundary, then emulate
    // its filtering/order/limit over an unfiltered pool (including skipped rows).
    assert.deepEqual(argument(node, "where", variables), {
      workoutSession: {
        startedAt: { _lt: before },
        ...(preferred ? { workoutId: { _eq: workoutId } } : {}),
      },
      _or: [{ workoutSessionStrengthSets: {} }, { workoutSessionCardioEntries: {} }],
    });
    assert.deepEqual(argument(node, "order_by", variables), {
      workoutSession: { startedAt: "desc" },
    });
    assert.equal(argument(node, "limit", variables), 3);
    return rows
      .filter(
        (row) =>
          row.workoutSession.startedAt < before &&
          (!preferred || row.workoutId === workoutId) &&
          (row.workoutSessionStrengthSets.length > 0 || row.workoutSessionCardioEntries.length > 0),
      )
      .sort((a, b) => b.workoutSession.startedAt.localeCompare(a.workoutSession.startedAt))
      .slice(0, 3);
  }
  return {
    exercises: prior
      .filter((item) => exerciseIds.includes(item.id))
      .map((item) => ({
        id: item.id,
        workoutSessionExercises: select(item.workoutSessionExercises, history, false),
        ...(hasWorkout
          ? { sameWorkoutSessions: select(item.workoutSessionExercises, sameWorkout, true) }
          : {}),
      })),
  };
}
function earlierResponse(document: DocumentNode, variables: Record<string, unknown>) {
  const { before, workoutId } = variables as EarlierWorkoutSessionsQueryVariables;
  const sessions = field(getOperationAST(document)?.selectionSet, "workoutSessions");
  assert.deepEqual(argument(sessions, "where", variables), {
    startedAt: { _lt: before },
    workoutId: { _eq: workoutId },
  });
  assert.deepEqual(argument(sessions, "order_by", variables), { startedAt: "desc" });
  const limit = argument<number>(sessions, "limit", variables);
  return {
    workoutSessions: earlier
      .filter((row) => row.startedAt < before && row.workoutId === workoutId)
      .sort((a, b) => b.startedAt.localeCompare(a.startedAt))
      .slice(0, limit),
  };
}
mock.module("@/lib/graphql", () => ({
  gqlRequest: (document: DocumentNode, variables: Record<string, unknown>) => {
    switch (getOperationAST(document)?.name?.value) {
      case "SessionDetail": {
        detailReads += 1;
        const response = { workoutSession: structuredClone(session) };
        return detailGate ? detailGate.then(() => response) : Promise.resolve(response);
      }
      case "PriorSessionsPerExercise":
        return historyUnavailable
          ? Promise.reject(new Error("History unavailable"))
          : Promise.resolve(structuredClone(priorResponse(document, variables)));
      case "EarlierWorkoutSessions":
        return Promise.resolve(structuredClone(earlierResponse(document, variables)));
      case "InsertWorkoutSessionStrengthSet": {
        strengthInserts += 1;
        const { obj } = variables as InsertWorkoutSessionStrengthSetMutationVariables;
        const exercise = session.workoutSessionExercises.find(
          (item) => item.id === obj.workoutSessionExerciseId,
        );
        assert(exercise);
        assert.equal(typeof obj.setNumber, "number");
        assert.equal(typeof obj.reps, "number");
        const id = `${exercise.id}-set-${obj.setNumber}`;
        exercise.workoutSessionStrengthSets.push({
          id,
          setNumber: obj.setNumber as number,
          reps: obj.reps as number,
          weight: obj.weight,
        });
        return Promise.resolve({ insertWorkoutSessionStrengthSet: { id } });
      }
      case "UpdateWorkoutSessionStrengthSet": {
        const { id, set } = variables as UpdateWorkoutSessionStrengthSetMutationVariables;
        const row = session.workoutSessionExercises
          .flatMap((item) => item.workoutSessionStrengthSets)
          .find((item) => item.id === id);
        assert(row);
        assert.equal(typeof set.reps, "number");
        row.reps = set.reps as number;
        row.weight = set.weight;
        return Promise.resolve({ updateWorkoutSessionStrengthSet: { id } });
      }
      case "DeleteWorkoutSessionStrengthSet": {
        const { id } = variables;
        for (const item of session.workoutSessionExercises) {
          item.workoutSessionStrengthSets = item.workoutSessionStrengthSets.filter(
            (row) => row.id !== id,
          );
        }
        return Promise.resolve({ deleteWorkoutSessionStrengthSet: { id } });
      }
      case "DeleteWorkoutSessionExercise": {
        const { id } = variables;
        exerciseDeletes++;
        session.workoutSessionExercises = session.workoutSessionExercises.filter(
          (item) => item.id !== id,
        );
        return Promise.resolve({ deleteWorkoutSessionExercise: { id } });
      }
      case "DeleteWorkoutSession":
        assert.equal(variables["id"], session.id);
        return Promise.resolve({ deleteWorkoutSession: { id: session.id } });
      case "StartSession": {
        const { obj } = variables as StartSessionMutationVariables;
        assert.equal(typeof obj.startedAt, "string");
        assert(["workout", null].includes(obj.workoutId));
        assert.deepEqual(obj.workoutSessionExercises?.data, [{ exerciseId: "Squat", position: 0 }]);
        return Promise.resolve({ insertWorkoutSession: { id: "new-session" } });
      }
      case "InsertWorkoutSessionCardioEntry": {
        const { obj } = variables as InsertWorkoutSessionCardioEntryMutationVariables;
        const exercise = session.workoutSessionExercises.find(
          (item) => item.id === obj.workoutSessionExerciseId,
        );
        assert(exercise);
        assert.equal(typeof obj.entryNumber, "number");
        const id = `${exercise.id}-entry-${obj.entryNumber}`;
        exercise.workoutSessionCardioEntries.push({
          id,
          entryNumber: obj.entryNumber as number,
          metrics: obj.metrics,
        });
        return Promise.resolve({ insertWorkoutSessionCardioEntry: { id } });
      }
      default:
        throw new Error("Unexpected GraphQL operation");
    }
  },
}));

const { createRoot } = await import("react-dom/client");
const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
const { useStartSession } = await import("@/lib/hooks/use-start-session");
const { RestTimerProvider, useRestTimer } = await import("@/lib/rest-timer");
const { Route } = await import("@/routes/_authed/train/sessions/_split/$sessionId");
function TimerLabel() {
  const { timer } = useRestTimer();
  return (
    <output aria-label="Rest label" data-session-id={timer?.sessionId}>
      {timer?.label}
    </output>
  );
}
function StartSessionButton({ templated }: { templated: boolean }) {
  const startSession = useStartSession();
  return (
    <button
      type="button"
      disabled={startSession.isPending}
      onClick={() =>
        startSession.mutate(
          templated
            ? { workoutId: "workout", exercises: [{ exerciseId: "Squat", position: 0 }] }
            : { exerciseId: "Squat" },
        )
      }
    >
      Start session
    </button>
  );
}
const client = new QueryClient({
  defaultOptions: {
    queries: { retry: false, refetchOnWindowFocus: false, staleTime: Number.POSITIVE_INFINITY },
    mutations: { gcTime: Number.POSITIVE_INFINITY },
  },
});
const container = document.createElement("div");
document.body.append(container);
const root = createRoot(container);

async function settle(action: () => unknown = () => undefined) {
  await act(async () => {
    await action();
    await new Promise((resolve) => setTimeout(resolve, 20));
  });
}
async function waitFor(condition: () => boolean) {
  for (let attempt = 0; attempt < 50; attempt += 1) {
    // biome-ignore lint/performance/noAwaitInLoops: Flush React/query notifications between polls.
    await settle();
    if (condition()) {
      return;
    }
  }
  throw new Error(`Timed out waiting for session UI: ${document.body.textContent}`);
}
function button(label: string, within: ParentNode = container) {
  const element = [...within.querySelectorAll<HTMLButtonElement>("button")].find(
    (item) => (item.getAttribute("aria-label") ?? item.textContent) === label,
  );
  assert(element, `Missing button: ${label}`);
  return element;
}
function card(name: string) {
  const element = container.querySelector<HTMLElement>(`section[aria-label="${name}"]`);
  assert(element, `Missing expanded card: ${name}`);
  return element;
}
function collapsed(name: string) {
  const element = [
    ...container.querySelectorAll<HTMLButtonElement>('button[aria-expanded="false"]'),
  ].find((item) => item.querySelector("strong")?.textContent === name);
  assert(element, `Missing collapsed card: ${name}`);
  return element;
}
function recentDate(day: string) {
  return new Date(`${day}T12:00:00Z`).toLocaleDateString(undefined, {
    day: "numeric",
    month: "short",
  });
}
function recentPanel(name: string) {
  return card(name).querySelector("dl")?.textContent;
}
function fill(input: HTMLInputElement, value: string) {
  const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value")?.set;
  assert(setter);
  setter.call(input, value);
  input.dispatchEvent(new window.Event("input", { bubbles: true }));
}
function exercise(name: string, position = 0, kind = "strength"): Exercise {
  return {
    id: `session-${name}`,
    position,
    exercise: {
      id: name,
      name,
      kind,
      primaryMuscleGroup: MuscleGroups_Enum.Quadriceps,
      image1FileId: null,
      image2FileId: null,
      strength: kind === "strength" ? { doubleWeight: false } : null,
      cardio:
        kind === "cardio"
          ? {
              metricsSchema: {
                type: "object",
                required: ["duration_s"],
                properties: {
                  duration_s: {
                    type: "integer",
                    minimum: 0,
                    "x-label": "Duration",
                    "x-format": "duration_seconds",
                  },
                  distance_km: { type: "number", "x-label": "Distance", "x-unit": "km" },
                },
              },
            }
          : null,
    },
    workoutSessionStrengthSets: [],
    workoutSessionCardioEntries: [],
  };
}
function historyRow(
  id: string,
  startedAt: string,
  count: number,
  workoutId: string | null = "workout",
  weight = 50,
  kind = "strength",
): HistoryRow {
  return {
    id,
    workoutId,
    workoutSession: { id, startedAt },
    workoutSessionStrengthSets:
      kind === "cardio"
        ? []
        : Array.from({ length: count }, (_, i) => ({
            id: `${id}-set-${i}`,
            setNumber: i + 1,
            weight,
            reps: 8,
          })),
    workoutSessionCardioEntries:
      kind === "cardio"
        ? Array.from({ length: count }, (_, i) => ({
            id: `${id}-entry-${i}`,
            entryNumber: i + 1,
            metrics: { duration_s: 60 },
          }))
        : [],
  };
}
function earlierRow(row: HistoryRow): EarlierRow {
  return {
    id: row.id,
    startedAt: row.workoutSession.startedAt,
    workoutId: row.workoutId ?? "workout",
    workoutSessionExercises: [
      {
        id: row.id,
        exercise: { id: "Squat", strength: { doubleWeight: false } },
        workoutSessionStrengthSets: row.workoutSessionStrengthSets,
      },
    ],
  };
}
async function openSession(
  exercises: Exercise[],
  references: number[] = [],
  templated = false,
  options: { history?: typeof prior; earlier?: EarlierRow[] } = {},
) {
  const Page = Route.options.component;
  assert(Page);
  await settle(() => root.render(null));
  client.clear();
  window.localStorage.clear();
  session = {
    id: "session",
    startedAt: "2026-06-01T12:00:00Z",
    workoutId: templated ? "workout" : null,
    workout: templated ? { id: "workout", name: "Workout" } : null,
    workoutSessionExercises: exercises,
  };
  prior =
    options.history ??
    exercises.map((item, index) => ({
      id: item.exercise.id,
      workoutSessionExercises:
        references[index] === undefined
          ? []
          : [
              historyRow(
                `prior-${item.id}`,
                "2026-05-30T12:00:00Z",
                references[index] ?? 0,
                templated ? "workout" : null,
                50,
                item.exercise.kind ?? "strength",
              ),
            ],
    }));
  earlier = options.earlier ?? [];
  await settle(() =>
    root.render(
      <QueryClientProvider client={client}>
        <RestTimerProvider userId="test-user">
          <Page />
          <TimerLabel />
        </RestTimerProvider>
      </QueryClientProvider>,
    ),
  );
  // The history query starts only after the detail query renders, so idle
  // fetching alone can be observed before it begins.
  await waitFor(
    () =>
      client.isFetching() === 0 &&
      client
        .getQueryCache()
        .findAll({ queryKey: ["sessions", "prior-per-exercise"] })
        .some((query) => query.state.status !== "pending"),
  );
  // The cache can settle a tick before React renders the history-backed
  // prefill and Recent panel, so flush once more before asserting on them.
  await settle();
  if (!historyUnavailable) {
    for (const query of client.getQueryCache().findAll()) {
      assert.equal(query.state.error, null, `Failed fixture query: ${query.queryHash}`);
    }
  }
}
async function requestExerciseRemoval(name: string) {
  const trigger = button(`Options for ${name}`);
  await settle(() => {
    trigger.focus();
    trigger.dispatchEvent(new window.KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
  });
  const menu = container.querySelector<HTMLElement>('[role="menu"]');
  assert(menu);
  const first = button("Exercise details", menu);
  assert.equal(document.activeElement, first);
  await settle(() =>
    first.dispatchEvent(new window.KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true })),
  );
  const remove = button("Remove from session", menu);
  assert.equal(document.activeElement, remove);
  for (const action of [first, remove]) {
    assert(action.classList.contains("focus-visible:outline-2"));
    assert(action.classList.contains("focus-visible:outline-link"));
  }
  await settle(() =>
    remove.dispatchEvent(new window.KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true })),
  );
  assert.equal(document.activeElement, first);
  await settle(() =>
    first.dispatchEvent(new window.KeyboardEvent("keydown", { key: "End", bubbles: true })),
  );
  assert.equal(document.activeElement, remove);
  await settle(() => remove.click());
  const dialog = document.querySelector<HTMLElement>('[role="alertdialog"]');
  assert(dialog);
  assert(dialog.textContent?.includes(`Remove ${name}?`));
  assert.equal(document.activeElement, button("Cancel", dialog));
  return dialog;
}

async function logSet(name: string, number: number) {
  const form = card(name).querySelector<HTMLFormElement>(`form[aria-label="Log set ${number}"]`);
  assert(form);
  const weight = form.querySelector<HTMLInputElement>(
    `input[aria-label="Weight in kg for set ${number}"]`,
  );
  const reps = form.querySelector<HTMLInputElement>(`input[aria-label="Reps for set ${number}"]`);
  assert(weight && reps);
  await settle(() => {
    fill(weight, "50");
    fill(reps, "8");
    weight.focus();
  });
  const readsBefore = detailReads;
  await settle(() =>
    form.dispatchEvent(new window.Event("submit", { bubbles: true, cancelable: true })),
  );
  await waitFor(() => detailReads > readsBefore && client.isFetching() === 0);
  const timer = container.querySelector('[aria-label="Rest label"]');
  assert.equal(timer?.textContent, `${name} · set ${number + 1} next`);
  assert.equal(timer?.getAttribute("data-session-id"), "session");
  return { form, weight };
}
async function logEntry(name: string, number: number) {
  await settle(() => button("Add entry", card(name)).click());
  const dialog = document.querySelector<HTMLElement>('[role="dialog"]');
  assert(dialog);
  assert(dialog.textContent?.includes(`Add entry ${number}`));
  // Durations are one "mm:ss" field, labelled by its visible label.
  const duration = dialog.querySelector<HTMLInputElement>("#metric-duration_s");
  assert(duration);
  assert.equal(
    dialog.querySelector('label[for="metric-duration_s"]')?.textContent,
    "Durationh:mm:ss",
  );
  assert.equal(duration.getAttribute("aria-required"), "true");
  assert.equal(
    dialog.querySelector('label[for="metric-distance_km"]')?.textContent,
    "DistancekmOptional",
  );
  await settle(() => fill(duration, "1:00"));
  const readsBefore = detailReads;
  await settle(() => button("Add entry", dialog).click());
  await waitFor(
    () =>
      detailReads > readsBefore &&
      client.isFetching() === 0 &&
      !document.querySelector('[role="dialog"]'),
  );
}

const workoutReportKeys = [
  ["workouts", "detail", "workout", "2026-06-01", "UTC", "test-user"],
  ["workouts", "last-sets", "workout", ["Squat"]],
];
const derivedReportKeys = [
  ["progress", "muscles", "2026-06-01", 60, "test-user"],
  ["progress", "strength", "2026-06-01", 12, "test-user"],
  ...workoutReportKeys,
];
function seedReports(queryKeys = derivedReportKeys) {
  client.setQueryData(["workouts", "index"], "cached workouts");
  for (const queryKey of queryKeys) {
    client.setQueryData(queryKey, "cached report");
    assert.equal(client.getQueryState(queryKey)?.isInvalidated, false);
  }
}
async function expectReportRefetch(operation: string, queryKeys = derivedReportKeys) {
  assert.equal(
    client.getQueryState(["workouts", "index"])?.isInvalidated,
    false,
    `${operation} does not invalidate the session-independent workouts index`,
  );
  for (const queryKey of queryKeys) {
    assert.equal(
      client.getQueryState(queryKey)?.isInvalidated,
      true,
      `${operation} invalidates ${queryKey.slice(0, 2).join("/")}`,
    );
    let fetches = 0;
    // biome-ignore lint/performance/noAwaitInLoops: Exercise each report's real cache lookup.
    const result = await client.fetchQuery({
      queryKey,
      queryFn: () => {
        fetches += 1;
        return Promise.resolve("updated report");
      },
    });
    assert.equal(result, "updated report");
    assert.equal(fetches, 1, "Returning to a fresh report must refetch after a successful write");
  }
}

async function expectStartSessionRefetch(templated: boolean) {
  await settle(() => root.render(null));
  client.clear();
  seedReports(workoutReportKeys);
  client.setQueryData(["sessions", "index"], "cached sessions");
  await settle(() =>
    root.render(
      <QueryClientProvider client={client}>
        <StartSessionButton templated={templated} />
      </QueryClientProvider>,
    ),
  );
  const navigationCount = navigations.length;
  await settle(() => button("Start session").click());
  await waitFor(() => navigations.length > navigationCount && client.isMutating() === 0);
  assert.deepEqual(navigations.at(-1), {
    to: "/train/sessions/$sessionId",
    params: { sessionId: "new-session" },
  });
  assert.equal(client.getQueryState(["sessions", "index"])?.isInvalidated, true);
  await expectReportRefetch(
    templated ? "Start templated session" : "Start ad-hoc session",
    workoutReportKeys,
  );
}

try {
  // Inactive reports must refresh after writes, even within their freshness window.
  await openSession([exercise("Squat")], [], true);
  seedReports();
  await logSet("Squat", 1);
  await expectReportRefetch("Insert set");

  seedReports();
  await settle(() => button("Edit set 1", card("Squat")).click());
  const editDialog = document.querySelector<HTMLElement>('[role="dialog"]');
  assert(editDialog);
  const editReps = editDialog.querySelector<HTMLInputElement>("#set-reps");
  assert(editReps);
  await settle(() => fill(editReps, "10"));
  await settle(() => button("Save", editDialog).click());
  await waitFor(() => !document.querySelector('[role="dialog"]') && client.isMutating() === 0);
  assert.equal(session.workoutSessionExercises[0]?.workoutSessionStrengthSets[0]?.reps, 10);
  await expectReportRefetch("Update set");

  seedReports();
  await settle(() => button("Edit set 1", card("Squat")).click());
  const deleteSetDialog = document.querySelector<HTMLElement>('[role="dialog"]');
  assert(deleteSetDialog);
  await settle(() => button("Delete", deleteSetDialog).click());
  await waitFor(() => !document.querySelector('[role="dialog"]') && client.isMutating() === 0);
  assert.equal(session.workoutSessionExercises[0]?.workoutSessionStrengthSets.length, 0);
  await expectReportRefetch("Delete set");

  // Whole-session deletion has its own success handler rather than onMutated.
  await logSet("Squat", 1);
  seedReports();
  await settle(() => button("Delete session").click());
  const deleteDialog = document.querySelector<HTMLElement>('[role="alertdialog"]');
  assert(deleteDialog);
  await settle(() => button("Delete session", deleteDialog).click());
  await waitFor(() => navigations.length === 1 && client.isMutating() === 0);
  await expectReportRefetch("Delete session");
  assert.deepEqual(navigations[0], { to: "/train/sessions", replace: true });

  // First-ever ad-hoc logging must retain the same next-set controls and focus.
  await openSession([exercise("Squat")]);
  await settle(() => button("Rest 90 s").click());
  assert.equal(
    container.querySelector('[aria-label="Rest label"]')?.getAttribute("data-session-id"),
    "session",
  );
  // Controls own their 44 px sizes, including inside the bordered stepper.
  for (const label of [
    "Decrease Weight in kg for set 1",
    "Increase Weight in kg for set 1",
    "Decrease Reps for set 1",
    "Increase Reps for set 1",
    "Options for Squat",
  ]) {
    assert(button(label).classList.contains("size-11"), `${label} needs a 44 px target`);
  }
  const collapse = button("Collapse Squat");
  assert(collapse.classList.contains("min-h-11"));
  assert(
    collapse.textContent?.includes("Squat"),
    "The exercise title is inside the collapse target",
  );
  // Removing lives in the options menu (as on iOS), never one tap from Collapse.
  assert(!container.querySelector('[aria-label="Remove Squat from session"]'));
  const options = button("Options for Squat");
  assert.equal(options.getAttribute("aria-haspopup"), "menu");
  await settle(() => options.click());
  const menu = container.querySelector<HTMLElement>('[role="menu"]');
  assert(menu);
  const menuItems = [...menu.querySelectorAll('[role="menuitem"]')];
  assert.deepEqual(
    menuItems.map((item) => item.textContent),
    ["Exercise details", "Remove from session"],
  );
  assert(
    menuItems.every((item) => item.classList.contains("min-h-11")),
    "Menu actions need 44 px targets",
  );
  await settle(() => button("Exercise details", menu).click());
  assert.deepEqual(navigations.at(-1), {
    to: "/train/exercises/$exerciseId",
    params: { exerciseId: "Squat" },
  });
  const removeDialog = await requestExerciseRemoval("Squat");
  await settle(() => button("Cancel", removeDialog).click());
  await waitFor(
    () => !document.querySelector('[role="alertdialog"]') && document.activeElement === options,
  );
  const escapeDialog = await requestExerciseRemoval("Squat");
  await settle(() =>
    button("Cancel", escapeDialog).dispatchEvent(
      new window.KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    ),
  );
  await waitFor(
    () => !document.querySelector('[role="alertdialog"]') && document.activeElement === options,
  );
  assert.equal(exerciseDeletes, 0);
  assert(card("Squat"));
  assert(button("Log set").classList.contains("h-11"));
  const firstWeight = card("Squat").querySelector<HTMLInputElement>(
    'input[aria-label="Weight in kg for set 1"]',
  );
  assert(firstWeight);
  assert(firstWeight.classList.contains("h-11"));
  await settle(() => button("Increase Weight in kg for set 1").click());
  assert.equal(firstWeight.value, "2.5");
  await settle(() => button("Decrease Weight in kg for set 1").click());
  assert.equal(firstWeight.value, "0");
  for (const number of [1, 2, 3]) {
    // biome-ignore lint/performance/noAwaitInLoops: Exercise consecutive real mutations/refetches.
    const { form, weight } = await logSet("Squat", number);
    assert.equal(card("Squat").querySelector("form"), form);
    assert.equal(form.getAttribute("aria-label"), `Log set ${number + 1}`);
    assert.equal(document.activeElement, weight);
  }
  // Each row has one full-row native edit button, not a pencil-only target.
  for (const number of [1, 2]) {
    const edit = button(`Edit set ${number}`, card("Squat"));
    const row = edit.closest("li");
    assert(row);
    assert.equal(row.querySelectorAll("button").length, 1);
    assert(edit.classList.contains("min-h-11"));
    assert(edit.classList.contains("w-full"));
    assert(
      !edit.classList.contains("absolute"),
      "Set hit targets must stay in normal flow on Safari",
    );
    assert(!edit.closest("table"));
    assert(edit.textContent?.includes("Weight: 50 kgReps: 8"));
    assert(edit.querySelector("svg"), "The tick stays inside its own row button");
    // biome-ignore lint/performance/noAwaitInLoops: Open and dismiss each real set dialog.
    await settle(() => {
      edit.focus();
      assert.equal(document.activeElement, edit);
      edit.click();
    });
    const dialog = document.querySelector<HTMLElement>('[role="dialog"]');
    assert(dialog);
    assert(dialog.textContent?.includes(`Edit set ${number}`));
    assert.equal(dialog.querySelector<HTMLInputElement>("#set-weight")?.value, "50");
    assert.equal(dialog.querySelector<HTMLInputElement>("#set-reps")?.value, "8");
    assert(button("Save", dialog));
    assert(button("Delete", dialog));
    await settle(() => button("Cancel", dialog).click());
    assert(!document.querySelector('[role="dialog"]'));
  }
  assert(card("Squat").textContent?.includes("Tap a logged set to edit or delete it."));
  const collapseTitle = [...button("Collapse Squat").querySelectorAll("span")].find(
    (span) => span.textContent === "Squat",
  );
  assert(collapseTitle);
  await settle(() => collapseTitle.click());
  assert(collapsed("Squat").querySelector('[aria-label="In progress"]'));
  assert(!collapsed("Squat").querySelector('[aria-label="Done"]'));

  await openSession([exercise("Squat")], [], true);
  const firstSetRead = Promise.withResolvers<void>();
  detailGate = firstSetRead.promise;
  const firstSetReps = card("Squat").querySelector<HTMLInputElement>(
    'input[aria-label="Reps for set 1"]',
  );
  const firstSetWeight = card("Squat").querySelector<HTMLInputElement>(
    'input[aria-label="Weight in kg for set 1"]',
  );
  const firstSetForm = firstSetReps?.closest("form");
  assert(firstSetReps && firstSetWeight && firstSetForm);
  await settle(() => {
    fill(firstSetWeight, "50");
    fill(firstSetReps, "8");
  });
  await settle(() =>
    firstSetForm.dispatchEvent(new window.Event("submit", { bubbles: true, cancelable: true })),
  );
  await waitFor(() => session.workoutSessionExercises[0]?.workoutSessionStrengthSets.length === 1);
  assert.equal(card("Squat").querySelector('[aria-label="Edit set 1"]'), null);
  const staleRemove = await requestExerciseRemoval("Squat");
  assert(staleRemove.textContent?.includes("permanently deletes any logged sets"));
  assert(staleRemove.textContent?.includes("The workout template is not changed."));
  await settle(() => {
    firstSetRead.resolve();
    detailGate = null;
  });
  await waitFor(() => !!card("Squat").querySelector('[aria-label="Edit set 1"]'));
  assert(staleRemove.textContent?.includes("permanently deletes any logged sets"));
  await settle(() => button("Cancel", staleRemove).click());
  assert.equal(exerciseDeletes, 0);

  await openSession([exercise("Intervals", 0, "cardio")]);
  const cardioRemove = await requestExerciseRemoval("Intervals");
  assert(cardioRemove.textContent?.includes("permanently deletes any logged cardio entries"));
  await settle(() => button("Remove exercise", cardioRemove).click());
  await waitFor(() => exerciseDeletes === 1 && !document.querySelector('[role="alertdialog"]'));
  // The header is stable even when removing the last exercise adds an empty-state button.
  const header = container.querySelector("header");
  assert(header);
  await waitFor(() => document.activeElement === button("Add exercise", header));

  // A successful insert must stay pending until the session refetch supplies
  // the next number/prefill, even when the user clicks or submits with Enter again.
  const delayed = exercise("Squat");
  delayed.workoutSessionStrengthSets = historyRow(
    "current",
    session.startedAt,
    1,
    null,
    60,
  ).workoutSessionStrengthSets;
  await openSession([delayed]);
  const delayedForm = card("Squat").querySelector<HTMLFormElement>('form[aria-label="Log set 2"]');
  assert(delayedForm);
  const delayedWeight = delayedForm.querySelector<HTMLInputElement>(
    'input[aria-label="Weight in kg for set 2"]',
  );
  const delayedReps = delayedForm.querySelector<HTMLInputElement>(
    'input[aria-label="Reps for set 2"]',
  );
  assert(delayedWeight && delayedReps);
  assert.equal(delayedWeight.value, "60");
  await settle(() => {
    fill(delayedWeight, "65");
    fill(delayedReps, "10");
  });
  let releaseDetail!: () => void;
  detailGate = new Promise<void>((resolve) => {
    releaseDetail = resolve;
  });
  const insertsBefore = strengthInserts;
  const readsBefore = detailReads;
  await settle(() => button("Log set", delayedForm).click());
  await waitFor(() => detailReads > readsBefore);
  assert.equal(session.workoutSessionExercises[0]?.workoutSessionStrengthSets.length, 2);
  assert.equal(client.isFetching({ queryKey: ["sessions", "detail", "session"] }), 1);
  assert.equal(button("Log set", delayedForm).disabled, true);
  assert.equal(client.isMutating(), 1);
  assert.equal(
    container.querySelector('[aria-label="Rest label"]')?.textContent,
    "Squat · set 3 next",
    "The rest timer starts on insert success, not after the refetch",
  );
  await settle(() => {
    button("Log set", delayedForm).click();
    delayedForm.dispatchEvent(new window.Event("submit", { bubbles: true, cancelable: true }));
  });
  assert.equal(strengthInserts, insertsBefore + 1, "Pending click/Enter cannot repeat the insert");
  assert.equal(delayedForm.getAttribute("aria-label"), "Log set 2");
  assert.equal(delayedWeight.value, "65", "The submitted weight never falls back to the old set");
  assert.equal(delayedReps.value, "10");
  // Preparing the next weight remains possible while the previous log refetches.
  await settle(() => button("Increase Weight in kg for set 2", delayedForm).click());
  assert.equal(delayedWeight.value, "67.5");
  await settle(() => {
    releaseDetail();
    detailGate = null;
  });
  await waitFor(() => client.isFetching() === 0 && client.isMutating() === 0);
  assert.equal(delayedForm.getAttribute("aria-label"), "Log set 3");
  assert.equal(delayedWeight.value, "67.5", "Refetch completion preserves the next weight");
  assert.equal(delayedReps.value, "10");
  assert.equal(button("Log set", delayedForm).disabled, false);

  // A reps-only text edit must survive too, even when weight has not changed.
  detailGate = new Promise<void>((resolve) => {
    releaseDetail = resolve;
  });
  const nextReadsBefore = detailReads;
  await settle(() =>
    delayedForm.dispatchEvent(new window.Event("submit", { bubbles: true, cancelable: true })),
  );
  await waitFor(() => detailReads > nextReadsBefore);
  assert.equal(button("Log set", delayedForm).disabled, true);
  await settle(() => fill(delayedReps, "12"));
  await settle(() => {
    releaseDetail();
    detailGate = null;
  });
  await waitFor(() => client.isFetching() === 0 && client.isMutating() === 0);
  assert.equal(strengthInserts, insertsBefore + 2);
  assert.equal(delayedForm.getAttribute("aria-label"), "Log set 4");
  assert.equal(delayedWeight.value, "67.5");
  assert.equal(delayedReps.value, "12", "Refetch completion preserves the next reps");
  await settle(() => button("Log set", delayedForm).click());
  await waitFor(() => client.isFetching() === 0 && client.isMutating() === 0);
  assert.equal(strengthInserts, insertsBefore + 3);
  assert.deepEqual(
    session.workoutSessionExercises[0]?.workoutSessionStrengthSets.map(
      ({ setNumber, weight, reps }) => ({ setNumber, weight, reps }),
    ),
    [
      { setNumber: 1, weight: 60, reps: 8 },
      { setNumber: 2, weight: 65, reps: 10 },
      { setNumber: 3, weight: 67.5, reps: 10 },
      { setNumber: 4, weight: 67.5, reps: 12 },
    ],
    "Each insert sends the submitted values, including edits prepared during the previous log",
  );
  assert.equal(delayedForm.getAttribute("aria-label"), "Log set 5");
  assert.equal(delayedWeight.value, "67.5");
  assert.equal(delayedReps.value, "12");

  // First-run templates must not jump to the next exercise after one set.
  await openSession([exercise("Squat"), exercise("Lunge", 1)], [], true);
  await logSet("Squat", 1);
  assert(card("Squat").querySelector('form[aria-label="Log set 2"]'));
  assert(collapsed("Lunge").querySelector('[aria-label="Not started"]'));
  await settle(() => {
    button("Collapse Squat").click();
    collapsed("Lunge").click();
  });
  await logSet("Lunge", 1);
  assert(card("Lunge").querySelector('form[aria-label="Log set 2"]'));
  assert(collapsed("Squat").querySelector('[aria-label="In progress"]'));

  // A real reference count still collapses the completed card and advances.
  await openSession([exercise("Squat"), exercise("Lunge", 1)], [3], true);
  await logSet("Squat", 1);
  await logSet("Squat", 2);
  assert(card("Squat").querySelector('form[aria-label="Log set 3"]'));
  await logSet("Squat", 3);
  assert(collapsed("Squat").querySelector('[aria-label="Done"]'));
  assert(card("Lunge").querySelector('form[aria-label="Log set 1"]'));

  // Empty or unavailable history cannot manufacture a one-set target.
  await openSession([exercise("Squat")], [0]);
  await logSet("Squat", 1);
  await settle(() => button("Collapse Squat").click());
  assert(collapsed("Squat").querySelector('[aria-label="In progress"]'));
  historyUnavailable = true;
  await openSession([exercise("Squat")]);
  await logSet("Squat", 1);
  assert(card("Squat").querySelector('form[aria-label="Log set 2"]'));
  historyUnavailable = false;

  // Cardio without history keeps Add entry available for consecutive intervals.
  await openSession([exercise("Intervals", 0, "cardio")]);
  await logEntry("Intervals", 1);
  assert(button("Add entry", card("Intervals")));
  await logEntry("Intervals", 2);
  const entry = button("Edit entry 2", card("Intervals"));
  assert(entry.closest('ol[aria-label="Logged entries"]'));
  assert(!entry.closest("table"));
  assert(entry.classList.contains("min-h-11") && !entry.classList.contains("absolute"));
  const metric = document.getElementById(
    entry.getAttribute("aria-describedby")?.split(" ")[0] ?? "",
  );
  assert(metric && entry.contains(metric));
  assert.equal(metric.textContent, "Duration: 1:00");
  await settle(() => metric.dispatchEvent(new window.MouseEvent("click", { bubbles: true })));
  const editEntry = document.querySelector<HTMLElement>('[role="dialog"]');
  assert(editEntry?.textContent?.includes("Edit entry 2"));
  await settle(() => button("Cancel", editEntry ?? document.body).click());
  await settle(() => button("Collapse Intervals").click());
  assert(collapsed("Intervals").querySelector('[aria-label="In progress"]'));

  // Historical interval counts use the same completion rule as strength.
  await openSession([exercise("Intervals", 0, "cardio"), exercise("Squat", 1)], [2]);
  await logEntry("Intervals", 1);
  assert(button("Add entry", card("Intervals")));
  await logEntry("Intervals", 2);
  assert(collapsed("Intervals").querySelector('[aria-label="Done"]'));
  assert(card("Squat").querySelector('form[aria-label="Log set 1"]'));

  // Same-workout history is independently bounded: four skipped rows and
  // three newer other-workout rows must not hide its last logged occurrence.
  const history = [
    historyRow("future", "2026-06-02T12:00:00Z", 4, "workout", 100),
    historyRow("same-time", "2026-06-01T12:00:00Z", 4, "workout", 110),
    ...[31, 30, 29, 28].map((day) => historyRow(`skipped-${day}`, `2026-05-${day}T12:00:00Z`, 0)),
    ...[27, 26, 25].map((day) =>
      historyRow(`other-${day}`, `2026-05-${day}T12:00:00Z`, 4, "other-workout", 90),
    ),
    historyRow("same-workout", "2026-05-20T12:00:00Z", 3, "workout", 60),
  ];
  const historyOptions = {
    history: [{ id: "Squat", workoutSessionExercises: history }],
    earlier: history.map(earlierRow),
  };
  await openSession([exercise("Squat"), exercise("Lunge", 1)], [], true, historyOptions);
  assert.equal(
    card("Squat").querySelector<HTMLInputElement>('input[aria-label="Weight in kg for set 1"]')
      ?.value,
    "60",
  );
  // The open card's Recent panel replaces per-set "last" captions.
  assert.equal(recentPanel("Squat"), `${recentDate("2026-05-20")}60 × 8 · 8 · 8`);
  assert(!card("Squat").textContent?.includes("Last time"));
  const earlierSection = container.querySelector('section[aria-label="Earlier Workout sessions"]');
  assert(earlierSection);
  assert.equal(earlierSection.querySelectorAll("li").length, 3);
  assert(!earlierSection.textContent?.includes("4 sets"));
  await logSet("Squat", 1);
  assert.equal(
    button("Edit set 1", card("Squat")).textContent,
    "1Weight: 50 kgReps: 8Volume: 400 kg",
  );
  assert(card("Squat").querySelector('form[aria-label="Log set 2"]'));
  await logSet("Squat", 2);
  await logSet("Squat", 3);
  assert(collapsed("Squat").querySelector('[aria-label="Done"]'));
  assert(card("Lunge").querySelector('form[aria-label="Log set 1"]'));

  // A completed old session must not become incomplete against a later one.
  const completed = exercise("Squat");
  completed.workoutSessionStrengthSets = historyRow(
    "logged",
    session.startedAt,
    3,
  ).workoutSessionStrengthSets;
  await openSession([completed, exercise("Lunge", 1)], [], true, historyOptions);
  assert(collapsed("Squat").querySelector('[aria-label="Done"]'));
  // Collapsed: this session's sets, then last time's reference.
  assert(collapsed("Squat").textContent?.includes("50 kg × 8 · 8 · 8last 60 × 8 · 8 · 8"));
  assert(card("Lunge"));

  // With no logged same-workout history, fall back to earlier exercise history.
  const fallbackOptions = {
    history: [
      {
        id: "Squat",
        workoutSessionExercises: history.filter((row) => row.id !== "same-workout"),
      },
    ],
  };
  await openSession([exercise("Lunge"), exercise("Squat", 1)], [], true, fallbackOptions);
  assert(collapsed("Squat").textContent?.includes("Last time 90 kg × 8 · 8 · 8 · 8"));
  await settle(() => collapsed("Squat").click());
  assert.equal(
    recentPanel("Squat"),
    [27, 26, 25].map((day) => `${recentDate(`2026-05-${day}`)}90 × 8 · 8 · 8 · 8`).join(""),
  );

  // Ad-hoc sessions use the newest earlier logged exercise occurrence, not a workout preference.
  await openSession([exercise("Squat")], [], false, historyOptions);
  assert.equal(
    card("Squat").querySelector<HTMLInputElement>('input[aria-label="Weight in kg for set 1"]')
      ?.value,
    "90",
  );

  // Date/link changes must re-key both history queries even while the old key is fresh.
  await openSession([exercise("Squat")], [], true, historyOptions);
  session.startedAt = "2026-06-03T12:00:00Z";
  await settle(() =>
    client.setQueryData(["sessions", "detail", "session"], {
      workoutSession: structuredClone(session),
    }),
  );
  await waitFor(
    () =>
      card("Squat").querySelector<HTMLInputElement>('input[aria-label="Weight in kg for set 1"]')
        ?.value === "100" &&
      !!container
        .querySelector('section[aria-label="Earlier Workout sessions"]')
        ?.textContent?.includes("4 sets"),
  );
  session.workoutId = "other-workout";
  session.workout = { id: "other-workout", name: "Other workout" };
  await settle(() =>
    client.setQueryData(["sessions", "detail", "session"], {
      workoutSession: structuredClone(session),
    }),
  );
  await waitFor(
    () =>
      card("Squat").querySelector<HTMLInputElement>('input[aria-label="Weight in kg for set 1"]')
        ?.value === "90",
  );

  // A template whose catalog row is no longer visible still has a workout link.
  await openSession([exercise("Squat")], [], true, historyOptions);
  session.workout = null;
  await settle(() =>
    client.setQueryData(["sessions", "detail", "session"], {
      workoutSession: structuredClone(session),
    }),
  );
  assert.equal(
    card("Squat").querySelector<HTMLInputElement>('input[aria-label="Weight in kg for set 1"]')
      ?.value,
    "60",
  );

  // Cardio uses the identical earlier/nonempty/same-workout reference-count rule.
  await openSession([exercise("Intervals", 0, "cardio"), exercise("Squat", 1)], [], true, {
    history: [
      {
        id: "Intervals",
        workoutSessionExercises: [
          historyRow("future", "2026-06-02T12:00:00Z", 4, "workout", 0, "cardio"),
          historyRow("skipped", "2026-05-31T12:00:00Z", 0, "workout", 0, "cardio"),
          historyRow("other", "2026-05-30T12:00:00Z", 4, "other-workout", 0, "cardio"),
          historyRow("same-workout", "2026-05-20T12:00:00Z", 2, "workout", 0, "cardio"),
        ],
      },
    ],
  });
  await logEntry("Intervals", 1);
  assert(button("Add entry", card("Intervals")));
  await logEntry("Intervals", 2);
  assert(collapsed("Intervals").querySelector('[aria-label="Done"]'));
  assert(card("Squat"));

  // Starting from either a workout or an exercise also changes session-derived caches.
  await expectStartSessionRefetch(true);
  await expectStartSessionRefetch(false);
  assert.deepEqual(errors, []);
} finally {
  act(() => root.unmount());
  client.clear();
  await dom.happyDOM.close();
}
console.info(
  "Session writes refresh workout reports and Progress and handle missing history and earlier logged same-workout references.",
);
