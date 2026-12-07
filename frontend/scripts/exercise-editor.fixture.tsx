import { mock } from "bun:test";
import assert from "node:assert/strict";
import { type DocumentNode, getOperationAST } from "graphql";
import { Window } from "happy-dom";
import { act } from "react";
import { ExerciseCategories_Enum, MuscleGroups_Enum } from "@/gql/graphql";

const window = new Window() as unknown as typeof globalThis.window;
Object.assign(globalThis, {
  window,
  document: window.document,
  navigator: window.navigator,
  HTMLElement: window.HTMLElement,
  Node: window.Node,
  HTMLInputElement: window.HTMLInputElement,
  NodeFilter: window.NodeFilter,
  Element: window.Element,
  DocumentFragment: window.DocumentFragment,
  MutationObserver: window.MutationObserver,
  CustomEvent: window.CustomEvent,
  getComputedStyle: window.getComputedStyle.bind(window),
  Event: window.Event,
  IS_REACT_ACT_ENVIRONMENT: true,
});

let navigation: unknown;
let owner = "owner";
let saveError: string | null = "Couldn’t save; try again.";
let denyDelete = true;
let usedInSession = true;
let archived = false;
const uploads = new Map<number, (id: string) => void>();
const imageReads = new Map<string, { resolve: (body: Blob) => void; reject: () => void }>();
mock.module("@/lib/exercise-images", () => ({
  writeExerciseImage: (_id: string, slot: number) =>
    new Promise((resolve) => uploads.set(slot, resolve)),
  fetchPrivateExerciseImage: (id: string) =>
    new Promise<Blob>((resolve, reject) => {
      imageReads.set(id, { resolve, reject: () => reject(new Error("Read failed")) });
    }),
}));
const requests: Array<{ name: string | undefined; variables: unknown }> = [];
const back = {
  to: "/train/exercises/$exerciseId",
  params: { exerciseId: "exercise" },
  replace: true,
};
mock.module("@tanstack/react-router", () => ({
  createFileRoute: () => (options: unknown) => ({
    options,
    useParams: () => ({ exerciseId: "exercise" }),
  }),
  useNavigate: () => (options: unknown) => {
    navigation = options;
  },
  Navigate: (options: unknown) => {
    navigation = options;
    return null;
  },
}));
mock.module("@/components/breadcrumbs", () => ({ Breadcrumbs: () => null }));
mock.module("@/lib/nhost/auth-provider", () => ({ useAuth: () => ({ user: { id: owner } }) }));
mock.module("@/lib/graphql", () => ({
  gqlRequest: (document: DocumentNode, variables: unknown) => {
    const name = getOperationAST(document)?.name?.value;
    requests.push({ name, variables });
    switch (name) {
      case "CreateExercise":
        return { insertExercise: { id: "exercise" } };
      case "EditExercise":
        return {
          exercise: {
            id: "exercise",
            userId: "owner",
            isPublic: owner === "public-visitor",
            archived,
            name: "Hill intervals",
            category: "cardio",
            primaryMuscleGroup: "calves",
            instructions: [],
            secondaryMuscleGroups: [],
            workoutSessionExercises: usedInSession ? [{ id: "session-link" }] : [],
            workoutExercises: [
              { id: "workout-link", workout: { id: "workout", userId: "owner", isPublic: false } },
            ],
          },
        };
      case "SaveExercise": {
        if (saveError) {
          throw new Error(saveError);
        }
        return { updateExercise: { id: "exercise" } };
      }
      case "SetExerciseArchived":
        archived = (variables as { archived: boolean }).archived;
        return { updateExercise: { id: "exercise", archived } };
      case "DeleteExercise":
        if (denyDelete) {
          throw new Error("Foreign key violation");
        }
        return { deleteExercise: { id: "exercise" } };
      default:
        throw new Error(`Unexpected operation: ${name}`);
    }
  },
}));

const { createRoot } = await import("react-dom/client");
const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
const { Route: Create } = await import("@/routes/_authed/train/exercises/new");
const { Route: Edit } = await import("@/routes/_authed/train/exercises/$exerciseId_.edit");
const NewExercise = Create.options.component;
const EditExercise = Edit.options.component;
assert(NewExercise && EditExercise);
const container = document.body.appendChild(document.createElement("div"));
const root = createRoot(container);
const client = new QueryClient({
  defaultOptions: { queries: { retry: false, gcTime: 0 }, mutations: { gcTime: 0 } },
});

async function settle(action: () => void = () => undefined) {
  await act(async () => {
    action();
    await new Promise((resolve) => setTimeout(resolve, 15));
  });
}
function show(Screen: NonNullable<typeof NewExercise>) {
  return settle(() =>
    root.render(
      <QueryClientProvider client={client}>
        <Screen />
      </QueryClientProvider>,
    ),
  );
}
function field<T extends HTMLInputElement | HTMLSelectElement>(label: string): T {
  const match = [...container.querySelectorAll("label")].find((item) => item.textContent === label);
  assert(match?.htmlFor, `Missing ${label}`);
  const element = document.getElementById(match.htmlFor);
  assert(element);
  return element as T;
}
function input(label: string, value: string) {
  const element = field<HTMLInputElement>(label);
  Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value")?.set?.call(
    element,
    value,
  );
  element.dispatchEvent(new window.Event("input", { bubbles: true }));
}
function choose(label: string, value: string) {
  const element = field<HTMLSelectElement>(label);
  element.value = value;
  element.dispatchEvent(new window.Event("change", { bubbles: true }));
}
function submit(label: string) {
  const button = [
    ...container.querySelectorAll<HTMLButtonElement>("[data-slot=form-page-actions] button"),
  ].find((item) => item.textContent === label);
  assert(button?.form, `Missing ${label} form target`);
  button.form.requestSubmit(button);
}

function clickButton(scope: ParentNode, label: string) {
  const button = [...scope.querySelectorAll<HTMLButtonElement>("button")].find(
    (item) => item.textContent === label,
  );
  assert(
    button,
    `Missing ${label} button; rendered ${scope.querySelectorAll("button").length} buttons`,
  );
  button.click();
}

function pickImage(slot: number) {
  const control = field<HTMLInputElement>(`Image ${slot}`);
  Object.defineProperty(control, "files", {
    configurable: true,
    value: [new File(["test"], "image.jpg", { type: "image/jpeg" })],
  });
  control.dispatchEvent(new window.Event("change", { bubbles: true }));
}

async function assertImagesWhileEditing() {
  const actions = () => [
    ...container.querySelectorAll<HTMLButtonElement>("[data-slot=form-page-actions] button"),
  ];
  const assertLocked = () => {
    assert(actions().some((button) => button.textContent === "Save"));
    assert(actions().some((button) => button.textContent === "Cancel"));
    assert(actions().every((button) => button.disabled));
  };
  const savesBefore = requests.filter(({ name }) => name === "SaveExercise").length;
  await settle(() => pickImage(1));
  await settle(() => pickImage(2));
  assert.equal(uploads.size, 2);
  assertLocked();
  assert(container.textContent?.includes("Updating image…"));
  await settle(() => {
    actions()
      .find((button) => button.textContent === "Cancel")
      ?.click();
    submit("Save");
  });
  assert.equal(requests.filter(({ name }) => name === "SaveExercise").length, savesBefore);
  assert.equal(navigation, undefined);
  await settle(() => uploads.get(1)?.("first-image"));
  assertLocked();
  assert(imageReads.has("first-image"));
  assert.equal(container.querySelector(".lucide-image-off"), null);
  await settle(() => imageReads.get("first-image")?.resolve(new Blob(["JPEG"])));
  assert(container.querySelector('img[alt="Exercise image 1"]'));
  await settle(() => uploads.get(2)?.("second-image"));
  assert(actions().every((button) => !button.disabled));
  assert(imageReads.has("second-image"));
  assert.equal(container.querySelector(".lucide-image-off"), null);
  await settle(() => imageReads.get("second-image")?.reject());
  assert(container.querySelector(".lucide-image-off"));
}

try {
  await show(NewExercise);
  await settle(() => input("Name", "Hill intervals"));
  await settle(() => choose("Category", ExerciseCategories_Enum.Cardio));
  await settle(() => choose("Primary muscle", MuscleGroups_Enum.Calves));
  await settle(() => choose("Metrics preset", "intervals"));
  await settle(() => submit("Create exercise"));
  assert.deepEqual(navigation, back);
  assert.equal(requests[0]?.name, "CreateExercise");
  const created = requests[0]?.variables as {
    object: {
      name: string;
      cardio: { data: { metricsSchema: { properties: Record<string, unknown> } } };
    };
  };
  assert.equal(created.object.name, "Hill intervals");
  assert("rounds" in created.object.cardio.data.metricsSchema.properties);

  navigation = undefined;
  owner = "other";
  await show(EditExercise);
  await settle();
  assert.deepEqual(navigation, back);
  assert.equal(container.querySelector("form"), null);
  owner = "public-visitor";
  navigation = undefined;
  await show(EditExercise);
  await settle();
  assert.deepEqual(navigation, back);
  assert.equal(container.querySelector("form"), null);

  owner = "owner";
  navigation = undefined;
  await show(EditExercise);
  await settle();
  assert(field<HTMLSelectElement>("Category").disabled);
  assert(!container.textContent?.includes("Metrics preset"));
  assert(container.textContent?.includes("used in session history"));
  await settle(() => clickButton(container, "Delete exercise"));
  assert.equal(document.querySelector('[role="alertdialog"]'), null);
  await settle(() => clickButton(container, "Archive exercise"));
  assert.equal(archived, true);
  await settle(() => clickButton(container, "Restore exercise"));
  assert.equal(archived, false);
  await settle(() => input("Name", "Revised intervals"));
  await settle(() => submit("Save"));
  assert.equal(navigation, undefined);
  assert.equal(container.querySelector("[role=alert]")?.textContent, "Couldn’t save; try again.");
  assert.equal(field<HTMLInputElement>("Name").value, "Revised intervals");
  saveError = 'duplicate key violates unique constraint "exercises_user_name_uq"';
  await settle(() => submit("Save"));
  assert.equal(
    container.querySelector("[role=alert]")?.textContent,
    "You already have an exercise with this name. Check archived exercises too.",
  );
  saveError = null;
  await assertImagesWhileEditing();
  await settle(() => submit("Save"));
  assert.deepEqual(navigation, back);

  usedInSession = false;
  navigation = undefined;
  await show(NewExercise);
  await show(EditExercise);
  await settle();
  await settle(() => clickButton(container, "Delete exercise"));
  const dialog = () => {
    const alert = document.querySelector('[role="alertdialog"]');
    assert(alert, "Expected the delete confirmation");
    return alert;
  };
  assert(dialog().textContent?.includes("removes the exercise from 1 of your workouts"));
  await settle(() => clickButton(dialog(), "Cancel"));
  assert.equal(requests.filter(({ name }) => name === "DeleteExercise").length, 0);
  await settle(() => clickButton(container, "Delete exercise"));
  await settle(() => clickButton(dialog(), "Delete exercise"));
  assert.equal(navigation, undefined);
  assert(container.querySelector("[role=alert]")?.textContent?.includes("Couldn't delete"));
  denyDelete = false;
  await settle(() => clickButton(container, "Delete exercise"));
  await settle(() => clickButton(dialog(), "Delete exercise"));
  assert.deepEqual(requests.at(-1), {
    name: "DeleteExercise",
    variables: { id: "exercise", links: ["workout-link"], hasLinks: true },
  });
  assert.deepEqual(navigation, { to: "/train/exercises", replace: true });
} finally {
  await settle(() => root.unmount());
  client.clear();
}
