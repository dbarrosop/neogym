import { expect, test } from "bun:test";

const HASURA = "https://local.hasura.local.nhost.run/v1/graphql";
const PROXY = "https://local.graphql.local.nhost.run/v1";
const OWNER = "f26ac88d-4dcd-48e8-a0ae-b4248918bc1c";
const OTHER = "11111111-1111-4111-8111-111111111111";

type Result = {
  data?: Record<string, any>;
  errors?: Array<{ message: string; extensions?: { code?: string } }>;
};

async function gql(query: string, variables = {}, userId?: string, endpoint = HASURA): Promise<Result> {
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-hasura-admin-secret": "nhost-admin-secret",
      ...(userId ? { "x-hasura-role": "user", "x-hasura-user-id": userId } : {}),
    },
    body: JSON.stringify({ query, variables }),
  });
  return response.json();
}

for (const template of [
  {
    type: "Workout", list: "workouts", link: "WorkoutSession", field: "workoutId", relation: "workout",
    linkFields: 'startedAt: "2026-01-01T12:00:00Z"',
  },
  {
    type: "NutritionPlan", list: "nutritionPlans", link: "NutritionDay", field: "nutritionPlanId", relation: "nutritionPlan",
    linkFields: `logDate: "${new Date(Date.UTC(2040, 0, 1 + (Date.now() % 100_000))).toISOString().slice(0, 10)}"`,
  },
]) {
  test(`${template.type} archive and restore preserve links and respect ownership`, async () => {
    const inserted = await gql(`mutation($name: String!) {
      row: insert${template.type}(object: {name: $name}) { id archived }
    }`, { name: `Archive test ${crypto.randomUUID()}` }, OWNER);
    expect(inserted.errors).toBeUndefined();
    const { id, archived } = inserted.data!.row;
    let linkId: string | undefined;
    const setArchive = `mutation($id: uuid!, $archived: Boolean!) {
      row: update${template.type}(pk_columns: {id: $id}, _set: {archived: $archived}) { id archived }
    }`;
    try {
      expect(archived).toBe(false);
      const linked = await gql(`mutation($id: uuid!) {
        row: insert${template.link}(object: {${template.field}: $id, ${template.linkFields}}) { id }
      }`, { id }, OWNER);
      expect(linked.errors).toBeUndefined();
      linkId = linked.data!.row.id;

      const hidden = await gql(setArchive, { id, archived: true }, OWNER, PROXY);
      expect(hidden.errors).toBeUndefined();
      expect(hidden.data?.row).toEqual({ id, archived: true });
      const denied = await gql(setArchive, { id, archived: false }, OTHER);
      expect(denied.errors).toBeUndefined();
      expect(denied.data?.row).toBe(null);

      const read = await gql(`query($id: uuid!, $linkId: uuid!) {
        active: ${template.list}(where: {id: {_eq: $id}, archived: {_eq: false}}) { id }
        link: ${template.link === "WorkoutSession" ? "workoutSession" : "nutritionDay"}(id: $linkId) {
          ${template.relation} { id archived }
        }
      }`, { id, linkId }, OWNER, PROXY);
      expect(read.errors).toBeUndefined();
      expect(read.data?.active).toEqual([]);
      expect(read.data?.link?.[template.relation]).toEqual({ id, archived: true });

      const restored = await gql(setArchive, { id, archived: false }, OWNER, PROXY);
      expect(restored.errors).toBeUndefined();
      expect(restored.data?.row).toEqual({ id, archived: false });
    } finally {
      if (linkId) await gql(`mutation($id: uuid!) { delete${template.link}(id: $id) { id } }`, { id: linkId }, OWNER);
      await gql(`mutation($id: uuid!) { delete${template.type}(id: $id) { id } }`, { id }, OWNER);
    }
  });
}

test("public workouts cannot be archived", async () => {
  const inserted = await gql(`mutation($name: String!) {
    insertWorkout(object: {name: $name, isPublic: true}) { id archived }
  }`, { name: `Public archive test ${crypto.randomUUID()}` });
  expect(inserted.errors).toBeUndefined();
  const { id } = inserted.data!.insertWorkout;
  const archive = `mutation($id: uuid!) {
    updateWorkout(pk_columns: {id: $id}, _set: {archived: true}) { archived }
  }`;
  try {
    const denied = await gql(archive, { id }, OWNER);
    expect(denied.errors).toBeUndefined();
    expect(denied.data?.updateWorkout).toBe(null);
    const constraint = await gql(archive, { id });
    expect(constraint.errors?.[0]?.message).toContain("workouts_private_archive_check");
  } finally {
    await gql("mutation($id: uuid!) { deleteWorkout(id: $id) { id } }", { id });
  }
});
