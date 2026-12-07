import { expect, test } from "bun:test";

const port = process.env.NEOGYM_EXERCISE_TEST_PORT;
const proxy = port
  ? `http://local.graphql.local.nhost.run:${port}/v1`
  : "https://local.graphql.local.nhost.run/v1";
const hasura = port
  ? `http://local.hasura.local.nhost.run:${port}/v1/graphql`
  : "https://local.hasura.local.nhost.run/v1/graphql";
const owner = "f26ac88d-4dcd-48e8-a0ae-b4248918bc1c";
const other = "11111111-1111-4111-8111-111111111111";

async function gql<T>(query: string, variables = {}, userId: string | null = owner, endpoint = proxy) {
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-hasura-admin-secret": "nhost-admin-secret",
      ...(userId ? { "x-hasura-role": "user", "x-hasura-user-id": userId } : {}),
    },
    body: JSON.stringify({ query, variables }),
  });
  return response.json() as Promise<{ data?: T; errors?: { message: string }[] }>;
}

const remove = `mutation DeleteExercise($id: uuid!, $links: [uuid!]!, $hasLinks: Boolean!) {
  deleteWorkoutExercises(where: { exerciseId: { _eq: $id }, id: { _in: $links } }) @include(if: $hasLinks) {
    affected_rows
  }
  deleteExercise(id: $id) { id }
}`;

test("private exercise archive and delete preserve workout and session links unless explicitly unlinked", async () => {
  const name = `Pending exercise deletion ${crypto.randomUUID()}`;
  const added = await gql<{ insertExercise: { id: string } }>(`mutation($name: String!) {
    insertExercise(object: {name: $name, primaryMuscleGroup: quadriceps, category: strength,
      strength: {data: {doubleWeight: false}}}) { id }
  }`, { name });
  expect(added.errors).toBeUndefined();
  const id = added.data!.insertExercise.id;
  let workoutId: string | undefined;
  let sessionId: string | undefined;
  try {
    const addedWorkout = await gql<{ insertWorkout: { id: string; workoutExercises: { id: string }[] } }>(`mutation($id: uuid!, $name: String!) {
      insertWorkout(object: {name: $name, workoutExercises: {data: [{exerciseId: $id, position: 0}]}}) {
        id workoutExercises { id }
      }
    }`, { id, name });
    expect(addedWorkout.errors).toBeUndefined();
    workoutId = addedWorkout.data!.insertWorkout.id;
    const links = addedWorkout.data!.insertWorkout.workoutExercises.map((row) => row.id);
    expect(links).toHaveLength(1);
    const confirmed = { id, links, hasLinks: true };
    const read = () => gql<{ exercise: { workoutExercises: { id: string }[] } | null }>(`query($id: uuid!) {
      exercise(id: $id) { id workoutExercises { id } }
    }`, { id });

    const denied = await gql<{ deleteExercise: unknown }>(remove, confirmed, other);
    expect(denied.errors).toBeUndefined();
    expect(denied.data?.deleteExercise).toBe(null);
    const unconfirmed = await gql(remove, { id, links: [], hasLinks: false });
    expect(unconfirmed.errors?.length).toBe(1);

    const addedSession = await gql<{ insertWorkoutSession: { id: string } }>(`mutation($id: uuid!) {
      insertWorkoutSession(object: {workoutSessionExercises: {data: [{exerciseId: $id, position: 0}]}}) { id }
    }`, { id });
    expect(addedSession.errors).toBeUndefined();
    sessionId = addedSession.data!.insertWorkoutSession.id;
    const toggleArchive = `mutation($id: uuid!, $archived: Boolean!) {
      updateExercise(pk_columns: { id: $id }, _set: { archived: $archived }) { id archived }
    }`;
    const archived = await gql(toggleArchive, { id, archived: true });
    expect(archived.errors).toBeUndefined();
    expect(archived.data).toEqual({ updateExercise: { id, archived: true } });
    const deniedRestore = await gql(toggleArchive, { id, archived: false }, other);
    expect(deniedRestore.errors).toBeUndefined();
    expect(deniedRestore.data).toEqual({ updateExercise: null });
    const archivedRead = await gql(`query($id: uuid!) {
      active: exercises(where: {id: {_eq: $id}, archived: {_eq: false}}) { id }
      exercise(id: $id) { archived workoutExercises { id } workoutSessionExercises { workoutSessionId } }
    }`, { id });
    expect(archivedRead.errors).toBeUndefined();
    expect(archivedRead.data).toEqual({
      active: [], exercise: {
        archived: true,
        workoutExercises: links.map((linkId) => ({ id: linkId })),
        workoutSessionExercises: [{ workoutSessionId: sessionId }],
      },
    });
    const restored = await gql(toggleArchive, { id, archived: false });
    expect(restored.errors).toBeUndefined();
    expect(restored.data).toEqual({ updateExercise: { id, archived: false } });
    const blocked = await gql(remove, confirmed);
    expect(blocked.errors?.length).toBe(1);
    const retained = await read();
    expect(retained.errors).toBeUndefined();
    expect(retained.data?.exercise?.workoutExercises).toEqual(links.map((linkId) => ({ id: linkId })));

    const dropSession = await gql("mutation($id: uuid!) { deleteWorkoutSession(id: $id) { id } }", { id: sessionId });
    expect(dropSession.errors).toBeUndefined();
    sessionId = undefined;
    const removed = await gql<{ deleteExercise: { id: string }; deleteWorkoutExercises: { affected_rows: number } }>(remove, confirmed);
    expect(removed.errors).toBeUndefined();
    expect(removed.data).toEqual({ deleteExercise: { id }, deleteWorkoutExercises: { affected_rows: 1 } });
    expect((await read()).data?.exercise).toBe(null);
  } finally {
    if (sessionId) await gql("mutation($id: uuid!) { deleteWorkoutSession(id: $id) { id } }", { id: sessionId });
    if (workoutId) await gql("mutation($id: uuid!) { deleteWorkout(id: $id) { id } }", { id: workoutId });
    await gql("mutation($id: uuid!) { deleteExercise(id: $id) { id } }", { id });
  }
});


test("public exercises cannot be archived, even by an admin", async () => {
  const publicId = "019e0675-a286-7b8a-9ed0-aff41340d088";
  const visible = await gql(`query($id: uuid!) { exercise(id: $id) { isPublic archived } }`, { id: publicId });
  expect(visible.errors).toBeUndefined();
  expect(visible.data).toEqual({ exercise: { isPublic: true, archived: false } });
  const update = `mutation($id: uuid!) {
    updateExercise(pk_columns: { id: $id }, _set: { archived: true }) { id }
  }`;
  const denied = await gql(update, { id: publicId });
  expect(denied.errors).toBeUndefined();
  expect(denied.data).toEqual({ updateExercise: null });
  const constrained = await gql(update, { id: publicId }, null, hasura);
  expect(constrained.errors?.length).toBe(1);
  expect(constrained.errors?.[0]?.message).toContain("exercises_private_archive_check");
});
