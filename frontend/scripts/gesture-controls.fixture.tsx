// Isolate DOM globals and router/auth mocks from other Bun tests.
import { mock } from "bun:test";
import assert from "node:assert/strict";
import { Window as TestWindow } from "happy-dom";
import { type AnchorHTMLAttributes, act } from "react";
import type { WorkoutFormValues } from "@/components/workout-form";

const dom = new TestWindow({ url: "http://localhost", width: 390, height: 844 });
const window = dom as unknown as typeof globalThis.window;
Object.assign(globalThis, {
  window,
  document: window.document,
  navigator: window.navigator,
  HTMLElement: window.HTMLElement,
  Node: window.Node,
  IS_REACT_ACT_ENVIRONMENT: true,
});
const navigations: string[] = [];
mock.module("@tanstack/react-router", () => ({
  Link: ({
    params,
    to,
    ...props
  }: AnchorHTMLAttributes<HTMLAnchorElement> & {
    params: { date: string };
    to: string;
  }) => (
    <a
      {...props}
      href={to.replace("$date", params.date)}
      onClick={(event) => {
        event.preventDefault();
        navigations.push(params.date);
      }}
    />
  ),
  useNavigate:
    () =>
    ({ params }: { params: { date: string } }) =>
      navigations.push(params.date),
  useRouterState: () => "/nutrition/log/2025-01-15",
}));
mock.module("@/lib/nhost/auth-provider", () => ({ useAuth: () => ({ user: null }) }));

const { DayNavigator } = await import("@/components/nutrition-day-navigator");
const { WorkoutForm } = await import("@/components/workout-form");
const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
const { createRoot } = await import("react-dom/client");
const client = new QueryClient();
const root = createRoot(document.body);

function find<E extends Element>(selector: string) {
  const element = document.querySelector<E>(selector);
  assert(element, `Missing ${selector}`);
  return element;
}

function touch(element: Element, type: string, x: number, y: number, id = 1, primary = true) {
  element.dispatchEvent(
    new window.PointerEvent(type, {
      bubbles: true,
      cancelable: true,
      pointerId: id,
      pointerType: "touch",
      isPrimary: primary,
      clientX: x,
      clientY: y,
    }),
  );
}

try {
  act(() => {
    root.render(
      <QueryClientProvider client={client}>
        <DayNavigator date="2025-01-15" />
      </QueryClientProvider>,
    );
  });
  const previous = find<HTMLAnchorElement>('a[aria-label="Previous week"]');
  const next = find<HTMLAnchorElement>('a[aria-label="Next week"]');
  assert.equal(previous.pathname, "/nutrition/log/2025-01-08");
  assert.equal(next.pathname, "/nutrition/log/2025-01-22");
  assert(find('[aria-live="polite"]').textContent?.includes("2025"));
  const today = find('nav[aria-label="Week"] a[aria-current="date"]');
  act(() => {
    touch(today, "pointerdown", 180, 110);
    touch(today, "pointerup", 100, 115);
    // Safari can send a click after pointerup on the starting day link.
    today.dispatchEvent(
      new window.MouseEvent("click", { bubbles: true, cancelable: true, detail: 1 }),
    );
    touch(today, "pointerdown", 180, 110);
    touch(today, "pointerup", 260, 115);
    touch(today, "pointerdown", 180, 110);
    touch(today, "pointerup", 170, 190); // vertical page scroll
    touch(today, "pointerdown", 18, 110);
    touch(today, "pointerup", 150, 110); // browser's edge
    touch(today, "pointerdown", 180, 110);
    touch(today, "pointercancel", 150, 110);
    touch(today, "pointerup", 100, 110);
    touch(today, "pointerdown", 180, 110);
    touch(today, "pointerdown", 200, 110, 2, false); // pinch
    touch(today, "pointerup", 100, 110);
    touch(today, "pointerdown", 180, 110);
    touch(today, "pointerup", 181, 111);
    today.dispatchEvent(
      new window.MouseEvent("click", { bubbles: true, cancelable: true, detail: 1 }),
    );
  });
  assert.deepEqual(navigations, ["2025-01-22", "2025-01-08", "2025-01-15"]);

  const submitted: WorkoutFormValues[] = [];
  act(() => {
    root.render(
      <WorkoutForm
        initialValues={{
          name: "Workout",
          description: "",
          labels: [],
          exercises: ["Bench", "Squat", "Row"].map((name) => ({
            name,
            rowId: name,
            exerciseId: name,
            kind: "strength",
            primaryMuscleGroup: "chest",
            doubleWeight: false,
          })),
        }}
        submitLabel="Save"
        onSubmit={(values) => submitted.push(values)}
        onCancel={() => undefined}
        isSubmitting={false}
        labelSuggestions={[]}
      />,
    );
  });
  const options = find<HTMLButtonElement>('button[aria-label="Options for Bench"]');
  act(() => options.click());
  const moveDown = Array.from(
    document.querySelectorAll<HTMLButtonElement>('[role="menuitem"]'),
  ).find((item) => item.textContent === "Move down");
  assert(moveDown);
  assert(
    find<HTMLButtonElement>('[role="menuitem"]:first-child').disabled,
    "The first row can't move up",
  );
  act(() => moveDown.click());
  assert.equal(document.activeElement, options, "Focus stays with the moved row");
  assert.equal(submitted.length, 0, "Moving a row only changes the draft");
  act(() => find<HTMLButtonElement>('button[type="submit"]').click());
  assert.deepEqual(
    submitted.map((draft) => draft.exercises.map((exercise) => exercise.name)),
    [["Squat", "Bench", "Row"]],
  );
} finally {
  act(() => root.unmount());
  client.clear();
  await dom.happyDOM.close();
}
