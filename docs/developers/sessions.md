# Sessions

A **session** (`workout_sessions`) is the record of one workout you actually did — a timestamped container with an ordered list of exercises, and per-exercise entries (sets for strength, metric entries for cardio). Sessions belong to a user; there is no public/shared session concept. Apple Health workouts are stored separately in `health_workouts` as raw snapshots and are not converted to sessions (see [`health-workouts.md`](health-workouts.md)).

This document is the source of truth for how the session data model behaves. If something here disagrees with the schema or the migrations, the schema wins — please open a PR to fix the doc.

## Data model

```
workouts (template, optional)
  └─ workout_exercises (ordered list, template only; kind synced from parent exercise)

workout_sessions  ◄── workout_id is NULLABLE (ad-hoc) or → workouts.id
  └─ workout_session_exercises (ordered list, owned by the session; kind synced from parent exercise)
       │
       │  composite FKs on (workout_session_exercise_id, parent_kind) enforce
       │  the strength/cardio split — see exercises.md for the full pattern.
       │
       ├─ workout_session_strength_sets   (parent_kind = 'strength' — set_number, reps, weight)
       └─ workout_session_cardio_entries  (parent_kind = 'cardio'   — entry_number, metrics jsonb)
```

Key files:
- Tables: `backend/nhost/migrations/default/1746230400000_init/up.sql` (sessions, strength sets — originally named `workout_session_sets`), `1790000420000_workout_session_cardio_entries/up.sql` (cardio entries), `1790000425000_workout_session_sets_parent_kind/up.sql` (strength-side composite FK), `1790000450000_rename_workout_session_strength_sets/up.sql` (renames `workout_session_sets` → `workout_session_strength_sets`).
- `kind` discriminator and trigger on `workout_*_exercises`: `1790000415000_exercises_kind_composite/up.sql`.
- Nullable `workout_id`: `1790000430000_workout_sessions_nullable_workout/up.sql`.
- Hasura permissions: `backend/nhost/metadata/databases/default/tables/public_workout_sessions.yaml` and `public_workout_session_*.yaml`.
- Frontend creation: `frontend/src/lib/hooks/use-start-session.ts`.
- Display name resolution: `frontend/src/lib/sessions.ts` (`sessionDisplayName`).

## Archiving workouts

`workouts.archived` defaults to `false` (migration
`1796359301140_template_archive`). Owners can archive or restore their private
workouts; Postgres rejects archived public workouts. The web and iPhone exclude
archived workouts from the default Workouts list and don't offer Start for them.
**Show archived** reveals them and their detail provides **Restore workout**. On
iPhone, press and hold a row for Start session (active only), Edit workout and
Archive/Restore (private only). A tap still opens the details, and public rows
only offer Start session in their menu. Swipe an active workout row toward the
leading edge to reveal **Start session**; it takes a separate tap to start.
Archived workouts have no swipe action. Archiving is a library state, not a row permission or a delete: the template,
its exercises and labels, all session links and strength reports remain intact.

## The two ways to start a session

Sessions can be started in two shapes. The same `insertWorkoutSession` mutation handles both — it's just whether `workout_id` is set.

### 1. From a workout (templated)

The user picks a workout on `/train/workouts/$workoutId` and taps **Start session**. `useStartSession` is called with `{ workoutId, exercises: [{exerciseId, position}, ...] }` (the caller copies the workout's `workout_exercises` into `workoutSessionExercises.data` via a nested insert).

```ts
startSession.mutate({
  workoutId: workout.id,
  exercises: workout.workoutExercises.map((we) => ({
    exerciseId: we.exercise.id,
    position: we.position,
  })),
});
```

The mutation inserts the `workout_sessions` row **and** seeds the session's exercise list in a single round-trip via Hasura's nested `workoutSessionExercises: { data: [...] }`. The web disables **Start session** until a workout has exercises. iOS can start from an empty workout: it omits `workoutSessionExercises` but still sets `workoutId`, so exercises can be added later. Constellation rejects nested `data: []` for session or workout creation, so both clients omit optional empty relationships in their payloads. The `kind` column on each `workout_session_exercise` is auto-populated by the `sync_public_workout_session_exercises_kind` trigger — the frontend doesn't pass it.

### 2. Ad-hoc (no workout)

The user opens an exercise on `/train/exercises/$exerciseId` (or any cardio detail page) and taps **Start session**. `useStartSession` is called with `{ exerciseId }`:

```ts
startSession.mutate({ exerciseId: exercise.id });
```

This produces a session with `workout_id = NULL` and a single `workout_session_exercise` at `position: 0` for that exercise. The user can then add more exercises from the session detail page.

In both cases, `useStartSession` navigates to `/train/sessions/$sessionId` without `replace`, so back-navigation lands on the originating workout/exercise detail page. The originating page is a legit destination, not a "spent" form/picker, so the CLAUDE.md `replace: true` rule does not apply here.

## The workout link is a template, not a contract

**The most important invariant to internalize:** once a session exists, its `workout_id` is a *historical link*. Nothing in Postgres or Hasura enforces that the session's exercises match the workout's exercises. There is no foreign key from `workout_session_exercises` to `workout_exercises`.

Concretely:

- A session can be created from workout X, then the user can add, remove, or reorder exercises on that session without ever touching workout X.
- A session can be created from workout X, then workout X can be edited (or deleted — the session detaches to ad-hoc, see below).
- A session's `workout_id` can be `UPDATE`d after the fact (the user role has `workout_id` in the `update_permissions.columns` list).
- An ad-hoc session can later be assigned a `workout_id`, or a templated session can be detached by setting `workout_id = NULL` — both are permitted.

The workout reference is therefore best thought of as a label/seed, used by the UI to:

- Pre-fill the exercise list at session creation.
- Render the workout's name on `/train/sessions` and `/train/sessions/$sessionId` (via `sessionDisplayName()`).
- Show a "session of X" attribution in exercise history.

It is **not** used to validate the session's contents or constrain edits. The web's logging hints use earlier logged history linked to the same current workout (see “Editing a session” below), not the template's exercise list or prescribed sets/reps.

### What happens if the workout is deleted

`workout_sessions.workout_id` has `ON DELETE SET NULL` referencing `workouts.id` (migration `1790000460000_workout_sessions_set_null_on_workout_delete`). **Deleting a workout detaches every session that was created from it — the sessions become ad-hoc.** `sessionDisplayName()` falls back to the first exercise's name (or "Untitled session") once the workout link is gone, so the session keeps a sensible label without any frontend work.

This pairs with the nullable `workout_id` column (migration `1790000430000`): together they mean a session is logged history that outlives the template it was seeded from. The original init migration used `CASCADE`, which silently destroyed session history on workout deletion; that contradicted the "template, not a contract" framing above and the user-facing copy on the workout-delete confirmation dialog.

## Hasura permissions

`workout_sessions` (`public_workout_sessions.yaml`):

- **Insert:** `user_id = X-Hasura-User-Id` AND (`workout_id IS NULL` OR `workout.user_id = X-Hasura-User-Id` OR `workout.is_public = true`). `user_id` is auto-set via `set:`.
- **Select / Update / Delete:** scoped to `user_id = X-Hasura-User-Id`. Update additionally enforces the same `workout_id` rule on the new value, so a user cannot reassign their session to someone else's private workout.

`workout_session_exercises`, `workout_session_strength_sets`, and `workout_session_cardio_entries`: scope all CRUD to the owning user via the `workoutSession.user_id = X-Hasura-User-Id` filter (transitively through relationships). This means the FK chain `entry → workout_session_exercise → workout_session → user` is the security boundary — there's no separate `user_id` column on the children.

The user-role insert permission columns deliberately exclude the discriminator columns (`workout_session_exercises.kind`, `workout_session_strength_sets.parent_kind`, `workout_session_cardio_entries.parent_kind`): on session-exercises a trigger populates `kind` from the parent exercise, and on children the CHECK + DEFAULT keep `parent_kind` pinned to the right value. Clients pass `exercise_id` (and `workout_session_exercise_id` for children) and the discriminator falls out structurally.

## Strength vs cardio at the session-exercise level

`workout_session_exercises.kind` is the binary discriminator (`'strength' | 'cardio'`), auto-synced from `exercises.kind` by a trigger. The UI branches on it directly:

- `exercise.kind === 'cardio'` → render the `CardioExerciseLog` row (uses `workout_session_cardio_entries`, reading the per-exercise schema from `exercise.cardio.metricsSchema`).
- Otherwise → render the strength `ExerciseLog` row (uses `workout_session_strength_sets`, reading `exercise.strength?.doubleWeight` for the per-side multiplier).

This branch is in `frontend/src/routes/_authed/train/sessions/_split/$sessionId.tsx`'s `ExerciseRow` component. **The database enforces the split symmetrically** via composite FKs to `workout_session_exercises(id, kind)` — strength sets can only attach to strength session-exercises, cardio entries can only attach to cardio ones. Inserting a `workout_session_set` against a cardio session-exercise is an FK violation (`23503`), not a permission error and not a runtime check. See `exercises.md` → "How the strength/cardio split is enforced structurally" for the full pattern.

### Why `workout_session_exercises.exercise_id` is immutable for the user role

The `update_permissions.columns` list for the `user` role on `workout_session_exercises` is just `position` — `exercise_id` is **not** updatable. Inserts and deletes are allowed; reordering is allowed; re-pointing an existing row at a different exercise is not.

This closes a kind-mismatch loophole. If `exercise_id` were updatable, swapping it would change `kind` (the sync trigger fires on `UPDATE OF exercise_id`), but the children (sets/cardio entries) attached to that session-exercise would still have their old `parent_kind`. The composite FK would then fail the update — not silently bad, but a confusing error path. By keeping `exercise_id` immutable for users, the only way to switch which exercise a row points at is delete + insert, which cascades to the children. This matches the Add/Remove UX in `/train/sessions/$sessionId`.

## Display names

Sessions don't carry a name field. The label shown in the UI is computed by `sessionDisplayName()`:

1. If `workout.name` is set → use it.
2. Else if any exercises are attached → first exercise's name (+ `"+N more"` if more than one).
3. Else → `"Untitled session"`.

This means ad-hoc sessions get a sensible label without storing one, and templated sessions follow the workout name even if the user later renames the workout.

## Native progress and comparison

In the iOS session detail, strength Sets/Reps/Volume totals are followed by up to three earlier sessions linked to the **same current `workout_id`**, newest first. This is only a historical comparison, not a constraint that those sessions contain the same exercises. Ad-hoc sessions have no matching workout comparison; a workout deleted or detached from a session also removes it from this comparison. Each exercise card compares against "last time": the most recent earlier session of the same workout that logged the exercise, falling back to the exercise's own history across workouts (always for ad-hoc sessions). As on the web, `PriorSessionsPerExercise` reads up to three occurrences per exercise strictly before the session's `startedAt`, excludes occurrences without strength sets or cardio entries before that limit, and adds a same-workout alias so newer history from other workouts cannot displace it. The first strength exercise with fewer sets than last time (at least one), or the first cardio exercise without entries, opens by default; finished exercises collapse to one summary line.

The native inline next-set controls stay editable while Log is pending. Inline and editor-added strength sets start the rest timer and notify other training screens immediately after the insert succeeds, before the session-detail reload. Log and editor Save remain pending until that reload settles so they cannot reuse stale set numbering. A successful inline submission then clears only the unchanged stored draft; weight or reps prepared during the request remain available for the next set.

The iPhone rest accessory's **Dismiss rest timer** (×) button is available only while idle. It hides the accessory on all tabs without closing the session. Starting a rest from the session header or logging a set brings back the active countdown; after Skip or expiry, the idle accessory stays hidden until the open session closes or changes.

Native prior-exercise history is reused within the session detail model while the distinct exercise IDs, session start, workout link and session ID are unchanged; current-session set or cardio mutations cannot affect history bounded strictly before that start. Pull-to-refresh forces both prior-exercise and same-workout comparisons. Failed or cancelled history refreshes retain their previous display but remain retryable, and superseded loads cannot replace newer detail or comparison results. This is model-lifetime query deduplication, not an additional persisted cache; SDK-managed user scoping and cached-first session-detail revalidation are unchanged.

The iOS Progress tab's **Muscles** and **Strength** sections show these reports; its sections are Overview · Muscles · Strength · Body · Energy, and it opens on **Overview** (the web's `/progress` opens Overview too, at `/progress/overview`). Muscle sets shows server-calculated weighted sets by muscle and a selectable muscle's trailing seven-local-day history; its summary is descriptive, with no targets or interpretation labels. Strength restores the previous weekly-volume dashboard and volume/estimated-1RM charts for exercises logged in the last ten local dates, including links to exercise detail. Only the selected section is rendered; the Muscles and Strength view models live in the Progress root and Overview shares them, loading both reports when the tab first opens. Loaded history survives section switches, and a section revisited after a training mutation (or on a new local day) revalidates. The exercise detail screen separately retains its strength history. Progress loads the last 180 local days by default and can extend to one year when an older custom chart period is selected. Queries use the SDK's user-scoped sessions cache for offline/fast revisits and revalidate against the backend. Each load streams the exact requested range's SDK cache entry followed by a fresh result. Before a cold default-history stream, the shared model probes today's key and at most seven previous local-day 180-date keys, nearest first, through SDK cache-only reads with the stream's identical query, variables, sessions namespace and tags. The first eligible hit (including empty datasets) renders with its actual displayed range and, for prior-day data, a cached-through label. Today's network query is unchanged; a current-key emission replaces the fallback and clears the label, while network failure retains it. Cache read errors are treated as misses except cancellation, and version/cancellation guards prevent late probes from overwriting newer loads or starting superseded streams. An already open view retains yesterday's displayed rows, labels them through their date, and attempts a current-day refresh on foreground return; a same-day foreground return does not reload. Extended/custom history also uses only its exact key rather than presenting a shorter default snapshot as complete; previously displayed shorter history is labeled partial while that wider request runs or fails. Only SDK-age-eligible, managed-user-scoped cache reads qualify, with no app-owned storage. Server-calculated trailing seven-local-day totals and the selected time zone are unchanged.

### Server-calculated muscle set Progress

The iOS Muscle sets pane reads `muscleSetProgress(args: {from_day, through_day, time_zone})` instead of downloading raw sets. Its query and `MuscleSetProgressRow` select/decode only `day`, `muscleGroup`, and the three `rolling*Sets` fields used by the list and chart; daily `directSets`, `indirectSets`, and `weightedSets` remain available server-side for other reports. The dense day-by-muscle grid and its zero points are unchanged. The `STABLE` Postgres function takes the authenticated Hasura `hasura_session` argument (never a client-supplied user ID), materializes that user's qualifying sets once in the requested local-date range plus six warm-up days, expands each set to its primary and distinct secondary muscle credits, and returns one row per local day and muscle with direct (1/set), indirect (0.5/set), and rolling seven-local-day totals. A strength-style set with `reps > 0` counts regardless of weight, including bodyweight, unless the exercise's current `category` is `stretching`; stretching earns neither direct nor indirect credit, including in rolling totals. All other strength-style categories (`strength`, `powerlifting`, `plyometrics`, `olympic_weightlifting`, `strongman`) remain eligible. Migration `1790000600000_progress_exclude_stretching` replaces the function for existing installations as well as fresh databases. Stretching still uses the strength-set editor and remains in ordinary workout/exercise strength reports; only muscle-set Progress excludes it. `double_weight` does not affect set counts. Duplicate primary+secondary target credit is suppressed. The range is limited to 366 days, and an IANA time zone is required so midnight/DST use the user's calendar. Unspecified `shoulders` remain separate from the three delt heads. There is no RIR, warm-up classification, interpretation band, or stored summary; editing or deleting sets and reclassifying catalog exercises changes subsequent reads. The return-shape table `muscle_set_progress_rows` is empty and read-only; the function filters `workout_sessions.user_id` itself and Hasura's `user` role also filters its result rows by user ID. Integration tests include cross-user isolation and local-day windows. The local-only `1790000570001_progress_recent.sql` seed adds 91 sessions (every other UTC day for the trailing 180 days) for the existing dev user, with five strength exercises and 21 sets per session (one zero-rep bench entry); it advances on a fresh local reset/reseed, not continuously. This makes recent Progress visible in the dev app and gives the backend suite a repeatable correctness fixture. It is not applied in production. For performance checks, run `cd backend && nix develop ../ --command bun tests/benchmark-muscle-set-progress.ts` against local Hasura. It uses the user role (seven warm requests after one warm-up) and reports median/p95 response times and row counts for 180/366 UTC days; timings are observations, not portable CI thresholds. For database-only timings and buffers, `EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM public.muscle_set_progress(from_day, through_day, 'UTC', '{"x-hasura-user-id":"<dev-user-uuid>"}'::json)` on local Postgres measures the function scan, though PL/pgSQL does not expose its internal plan there.

### Strength dashboard

Migration `1793029694424_strength_progress` adds the tracked `strengthProgress(args: {from_day, through_day, time_zone})` root for the restored Strength pane. It aggregates the existing `strength_set_report_facts` view to one point per exercise/session with at least one logged strength set, across both templated and ad-hoc sessions. Repeated occurrences of an exercise in the same session merge; strength-free sessions/exercises produce no point. It reuses the empty `exercise_strength_history_rows` return shape, its owner-only select permission (with hidden `user_id`), and the shared volume/e1RM formulas. SQL independently enforces the injected session owner and the same inclusive, at-most-366-local-date/IANA-zone contract as the other report roots. The shape's manual `exercise` relationship supplies the current visible exercise name without relaxing catalog visibility.

`StrengthProgressBuilder` only groups the server totals into local calendar weeks and selects exercises logged during the last ten local dates (today plus nine preceding dates); their charts retain all loaded history. Empty intervening weeks are zero-filled. The first week may be partial at the requested history boundary and is labeled accordingly. A null load-based e1RM is omitted rather than invented for bodyweight/zero-rep-only entries. Stretching remains included in this ordinary strength report, unlike the Muscle sets exclusion. Both panes share `ProgressHistoryViewModel`'s 180-day default, 366-date cap, bounded default-day SDK cache-only fallback plus exact-key revalidation, prior-day/partial-history labels, cancellation/version guards, and foreground-day refresh behavior; no retired raw-set Progress query or app-owned snapshot returns.

On the web, Progress › Strength (and the Overview Strength card) uses the same `useLocalToday()` date for the query range, Monday-based weekly buckets, and ten-local-date recent-exercise window. The range starts on the Monday `weeks − 1` weeks before this week's (`strengthPeriodStart` in `frontend/src/lib/strength-progress.ts`), so the first week is complete and only the current week is partial; no "first week may be partial" label is needed. Session days are parsed as local dates, not UTC, and the range advances with the query at midnight or on focus/visibility returns without remounting the page.

### Shared workout and exercise strength reports

Migration `1790000580000_strength_reporting` defines an untracked, non-materialized `strength_set_report_facts` SQL view as the common calculation for reps, volume, and estimated 1RM. **Use the tracked root functions** `workoutStrengthReport(args: {workout_id, from_day, through_day, time_zone})` and `exerciseStrengthReport(args: {exercise_id, from_day, through_day, time_zone})` for app reports (migration `1790000590000`); they work through both local Constellation and Hasura. They return **one row per session currently linked to that workout**, including strength-free sessions with zero totals, or **one row per session containing that strength exercise** (even if logged twice in a session); a strength exercise with no sets gets zero totals and a null estimate. Both return session IDs and timestamps and expose a `workoutSession` relationship. The nested `workouts.strengthHistory(args: {from_at, before_at})` and `exercises.strengthHistory(...)` computed fields delegate to the same calculation. Both checked-in user SDLs (`backend/schemas/schema.hasura.user.graphqls` and the canonical app schema `backend/schemas/schema.nhost.user.graphqls`) include these computed fields and the tracked roots. Their `*_strength_history_rows` tables are empty return shapes, not stored summaries.

The iOS workout detail reads the same root (up to four sessions with positive volume, same 366-local-date window, device time zone) together with each exercise's latest logged strength occurrence for its "last top set" captions; both are decorative and the screen stays usable if they fail. The web workout detail uses `workoutStrengthReport` for its volume chart: up to six sessions with positive volume, filtered on the server before the newest-first limit, within the last 366 inclusive local dates, using the browser's IANA time zone. Empty, cardio-only, and zero-load/bodyweight-only sessions do not use the chart's six slots; when no sessions have positive volume the chart is hidden and any workout notes remain visible. Bars share a zero baseline and a common plotting height so their heights are proportional to volume. Value and date captions wrap within shared grid rows at narrow widths without overlapping adjacent captions or changing individual plot heights. Its query key includes the workout, current local date, zone, and user, so crossing midnight or switching accounts cannot reuse a differently scoped report. The chart labels the past-year window. Do not send `strengthHistory(args: {})`: although the computed-field input fields are nullable in the SDL, the SQL arguments have no defaults and both non-null absolute boundaries are required. Omission fails with `Non default arguments cannot be omitted`; explicit nulls fail the SQL range check. Prefer the report roots' required date/zone arguments for app queries.

The `user` role has no insert roots for these return shapes; admin does, but actual inserts fail their `*_no_storage` CHECKs. Hasura reports these CHECK failures as `permission-error` with a `Check constraint violation` message, not `constraint-violation`. Permission tests should first confirm the exact insert root in admin introspection, then assert its absence as `user` and the named CHECK failure on an admin insert; a misspelled root or a catalog-only CHECK lookup does not prove either boundary.

The configured Constellation version is defined in `backend/nhost/nhost.toml`. A pin change does not update an already-running service or establish that the new binary has the same schema. After restarting the authorized local stack with the configured binary, verify the `user` schema exposes the workout/exercise roots, `strengthProgress`, and both nested `strengthHistory` fields before claiming compatibility, then refresh snapshots through the documented `make schema` / `bun run codegen` pipeline as appropriate. Checked-in SDLs and introspection of an older running service confirm only their respective schema contracts, not a fresh boot of the newly configured version.

Each point has `loggedSets` (includes zero-rep sets), `completedSets` (`reps > 0`), `reps` (sum), and `volume` (sum of `reps × recorded weight`, doubled when the exercise has `strength.double_weight`). Only exercise points carry `estimatedOneRepMax`: the **maximum** per-set estimate for that exercise in that session. A one-rep set uses its actual recorded weight; for two or more reps Epley is `weight × (1 + reps / 30)`. Zero-rep and zero-weight/bodyweight sets cannot provide a load-based estimate and leave it null when there is no other eligible set. Double-weight affects volume only; the estimate stays per recorded side. These are descriptive values, not prescriptions or a meaningful workout-wide combined 1RM. Web and native exercise-detail history charts temporarily compute the same formulas locally until they are migrated to server report fields; the web workout-detail volume chart and restored Strength Progress charts use server report values.

The app-facing root functions require a valid IANA time zone and an inclusive local-day interval of at most 366 dates; they convert those boundaries to an absolute half-open interval so midnight/DST behave correctly while each point retains `started_at`. The nested computed fields instead accept a half-open absolute-time range (`from_at <= started_at < before_at`) up to 367 days. All functions receive `hasura_session` from GraphQL, not the client. They filter `workout_sessions.user_id` in SQL even when the selected workout/exercise is public; the result shapes also have owner-scoped `user` select permissions. The workout grouping uses the **current nullable `workout_id`**, not an immutable creation provenance. Editing or deleting sessions/sets, changing that link, or changing `double_weight` recalculates reports on read. Keep the tracked roots as the app-facing local-day contract; benchmark before nesting computed fields on large workout/exercise lists. Muscle-by-day credits remain in `muscleSetProgress` with different qualifying-set semantics and local-day windows.

## Editing a session

The session detail page supports:

- Updating `started_at` (free-form datetime edit).
- Adding/removing `workout_session_exercises`.
- Adding/updating/removing `workout_session_strength_sets` (strength).
- Adding/updating/removing `workout_session_cardio_entries` (cardio).
- Deleting the entire session.

On the web, each exercise's **Last time** uses its most recent logged occurrence strictly before the current session's `startedAt`. Skipped occurrences (no strength sets or cardio entries) are excluded before limiting results. For a templated session, history from the same current workout takes precedence even when several newer sessions from other workouts exist; if none has logged entries, it falls back to earlier exercise history across workouts. Ad-hoc sessions always use that exercise history. The collapsed card's trailing reference ("last 135 × 10 · 9 · 8", or "Last time …" before anything is logged), the open card's Recent panel (up to three earlier occurrences), first-set prefill, strength/cardio status, and automatic expansion/collapse all use this same selected history; there are no per-set "last" captions. The comparison at the end of a templated session lists the three most recent sessions of the same workout strictly before the current start. Changing the date or workout link re-keys the affected history queries.

Web logged strength sets and cardio entries each use one in-flow native edit button with aligned metric cells and a visible check mark. Tapping anywhere in that row opens its edit/delete dialog, and keyboard users reach it once. Do not overlay absolute buttons on table rows: affected Safari versions can let that hit target cover the page. Cardio metrics scroll together when the schema has more columns than fit. The open card lets the name wrap above its tags. Next-set steppers, **Log set**, card Collapse and Options, and the Options menu actions have touch targets of at least 44 CSS pixels. Stepper buttons and inputs set their own height rather than inheriting it from the bordered wrapper, so the border does not shrink their targets.

Strength insert/update/delete mutations stay pending through the session-detail refetch; inline logging retains the submitted draft until that refetch settles so repeat clicks or Enter cannot submit the stale next-set number while it is loading. The next-set controls remain editable during the pending request; success clears only an unchanged submitted draft, preserving weight or reps prepared for the next set. The rest timer starts immediately after a successful insert, without waiting for the refetch; list, exercise-detail, workout-detail (volume chart and **Last top set**), Today and Progress (Muscles/Strength) invalidations run independently. Session date edits, exercise changes and whole-session deletion also invalidate workout-detail and Progress so returning to a recently cached report revalidates its aggregates. Starting a session invalidates the workout-detail and last-sets caches too, without invalidating the session-independent workouts index.

On iPhone, weight, reps and **Log** share one next-set row when they fit at full tap size. The layout wraps only when larger text or wider values need more room. The step buttons apply one step per tap and repeat that step while held; all controls keep at least 44 pt targets. Holding changes only the draft. Tap a value for exact entry or **Log** to insert the set and start the rest timer.

On iPhone, a collapsed exercise card is one button: its name, status and
summary are read together. Tap anywhere on the card to expand it or hold it
for **Exercise details** or **Remove from session**. Tap the expanded heading
to collapse; it also keeps the hold shortcut and a visible Options button.
Removal still requires confirmation. Swiping an individual
logged strength set reveals **Delete set**, which asks for confirmation by set
number and exercise. A swipe alone never deletes; tapping a set still opens its
editor. Cardio entries keep their editor path. On the web, the open exercise
title and chevron share a collapse button, with **Exercise details** and removal
still in Options. The web does not intercept long-press.

The session detail opens the first exercise that has not reached this reference's nonzero set/entry count. This is a presentation hint, not a prescribed target or stored completion state. With no logged earlier history or unavailable history, an exercise remains in progress after logging: its next-set row or cardio **Add entry** action stays open for repeated logging until the user manually collapses it. Manual expand/collapse choices take precedence. The same reference-count rule controls both automatic collapse and the collapsed row's status for strength and cardio.

Workout **template** exercise order is editable on both clients. Hold and drag a row on iPhone, or drag its handle (pointer or keyboard) on web; both have a tappable row menu with **Move up/down**. These change the editor draft only; Save writes the template order for future sessions. They do not reorder past or current sessions.

Reordering `workout_session_exercises` is not currently exposed in the UI but is permitted by the schema (`position` is updatable and the `(workout_session_id, position)` uniqueness is `DEFERRABLE INITIALLY DEFERRED`). `position` is the **only** column the user role can update on `workout_session_exercises` — `exercise_id` is immutable post-insert (see "Why `workout_session_exercises.exercise_id` is immutable for the user role" above). To change which exercise a row points at, delete it and add a new one.
