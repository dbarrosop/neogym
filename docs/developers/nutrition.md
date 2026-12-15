# Nutrition domain

Nutrition tracks reusable foods, meals, daily meal plans, and what the user actually ate on a calendar day. The backend contract is additive and lives in migrations `1790000500000_nutrition` and `1790000510000_nutrition_plan_foods`; Hasura metadata exposes it to the `user` role through the same permission patterns described in [`permissions.md`](permissions.md).

## Foods

`foods` is an owner-or-public catalog table, like `exercises`, `workouts`, and `labels`:

- Public/admin rows have `is_public = true` and `user_id IS NULL`.
- User-created private rows have `is_public = false` and `user_id = auth.users.id`.
- `UNIQUE NULLS NOT DISTINCT (user_id, name)` gives one public namespace and one private namespace per user.
- There is deliberately no `brand` column in v1.
- Nutrition is canonical per 100 grams: kcal, fat, carbs, protein, fiber, and sugar.

Users can read public foods and their private foods, but can insert/update/delete only their private foods. Public foods are seeded locally for tests/manual browsing. Production public-food bootstrapping is an admin/catalog operation; do not assume local Nhost seeds populate cloud projects.

## Meal and plan templates

`meals` and `nutrition_plans` are private per-user roots.

- `meal_ingredients` belongs to a meal and references a visible food. `food_id` is intentionally immutable to the user role after insert; changing a meal ingredient's food is delete+insert. `grams` and `position` are editable.
- `nutrition_plan_meals` belongs to a plan and references an owned meal. A plan is a reusable one-day template with ordered, required `slot_time` rows. `meal_id` is immutable after insert; changing a slot's meal is delete+insert.
- `nutrition_plan_foods` is the sibling direct-food slot table for plans. It belongs to a plan,
  references a visible food (public or the user's private food), stores `grams`, `slot_time`,
  legacy optional `label`, and `position`, and keeps `nutrition_plan_id`/`food_id` immutable to
  the user role after insert. Changing the source food is delete+insert. Current clients do not
  expose or display direct-food labels; direct food slots use the source food name to avoid extra
  UI labels.
- Sort children stably by `(position, id)` for meal ingredients. Mixed plan entries sort by `(slot_time, position, kind, id)` after merging `nutrition_plan_meals` and `nutrition_plan_foods`; clients display, edit, and selected-day log them grouped by normalized time slot, and editors write a global `position` within each plan/time slot across both tables. Reorder controls are slot-local; moving entries to another time changes their `slot_time`, which re-groups and re-numbers on save. In both editors a slot's single Time control retimes all of its entries (a time another slot already uses merges the two), and "Move to another time" moves one entry. Both editors append new entries and entries moved to a different normalized time after all meals and foods already in that slot (web helpers in `frontend/src/lib/nutrition-plan-draft.ts`); equivalent time representations keep the current order. There are no unique position constraints, so reorder swaps do not need deferred uniqueness tricks.

In the web plan editor, changing a time with Enter or tabbing into a card that disappears after a retime or merge restores focus to the resulting slot's Time field. Focus already moving outside the edited card is left alone. Closing a move prompt returns focus to the entry's row menu at its new time, or at its original time on Cancel.

When creating a plan, both clients omit the unused nested relationship for food-only or meal-only plans: Constellation rejects nested `data: []`. On iOS, inline food and meal editors refresh the picker choices without replacing the open plan draft's baseline. Saving returns to the revalidated plan detail only after the backend confirms the plan update. Validation or write failures leave the draft open and show an alert even when the editor is scrolled.

Template FKs intentionally restrict deletion: a food used by any `meal_ingredients` or `nutrition_plan_foods` row cannot be deleted until that reference is removed, and a meal used by any `nutrition_plan_meals` row cannot be deleted until the slot is removed. Both the web and iOS meal editors read the referencing plans and disable Delete up front, naming them; the FK error remains the fallback. The web editor starts the draft from a fresh recipe on entry and diffs changes against that same snapshot. A rename does not rewrite the ingredients; if a later read finds a changed recipe, cancel and reopen before saving.

The template's `archived` flag defaults to `false` (migration
`1796359301140_template_archive`) and is editable by its owner. Web and iPhone
hide archived templates in Plans until **Show archived** is enabled, and offer
**Restore plan** on the detail. On iPhone, press and hold a plan row for
Use for today (active only), Edit plan and Archive/Restore. A tap opens the
detail. Swipe an active plan row toward the leading edge to reveal **Use for
today**, then tap it to apply the plan. There is no full-swipe write, and archived
plans have no swipe action. Archiving or restoring from the iPhone detail refreshes the library without
reloading the open detail or letting an older read overwrite its confirmed state.
Archived plans are not offered for new day
selections. An existing day stays linked, showing its archived plan, targets and
loggable slots; clearing or changing the selection is still allowed. Archiving
does not change plan entries, logged snapshots, provenance or how any FK
handles deletion. The template's name remains reserved until it is renamed or
deleted.

## Daily logs

`nutrition_days` is one private row per `(user_id, log_date)`. `nutrition_plan_id` is nullable and uses `ON DELETE SET NULL`: it records which template was selected as suggestions, not a scheduled assignment or binding contract.

Web daily-log writes invalidate both the nutrition day queries and the `["today"]` overview prefix,
including selected-plan changes and clearing a day. This keeps Today's intake and selected-plan
summary fresh on return even within the app-wide 30-second query freshness window.

`nutrition_log_meals` is an optional group/provenance row for a logged meal. It may point at a source `meal` and/or `nutrition_plan_meal`, but both FKs use `ON DELETE SET NULL` so historical logs remain if templates are deleted. `name` is a client-copied display snapshot. `slot_time` is the actual logged time-of-day chosen by the user, defaulting to now; for planned meals it must not be copied blindly from the template slot time.

`nutrition_log_entries` stores the actual consumed food rows. Each row has `source = 'food' | 'ad_hoc'` so the database can distinguish a reusable-food snapshot from a one-off snapshot even after a source food is deleted and `food_id` becomes null. Standalone entries have `nutrition_log_meal_id IS NULL` and their own `slot_time` logged time-of-day, defaulting to now; user-role updates can correct `grams`, `position`, and `slot_time`. Direct plan-food logs are standalone food-backed entries with nullable `nutrition_plan_food_id` provenance; the database rejects combining that provenance with a logged meal group and rejects any row whose `food_id` differs from the referenced plan food. Ad-hoc rows are standalone only (`food_id IS NULL`, `nutrition_plan_food_id IS NULL`, and `nutrition_log_meal_id IS NULL`) and users provide/edit their own snapshot name and per-100g nutrients. Grouped entries use the composite FK `(nutrition_log_meal_id, nutrition_day_id) -> nutrition_log_meals(id, nutrition_day_id) ON DELETE CASCADE`; their display time comes from the parent logged meal group, whose `slot_time` is also user-editable. That FK both cascades group deletes and rejects a child entry whose group belongs to a different day. Day-scoped log ordering indexes lead with `(nutrition_day_id, slot_time, position, id)` for both meal groups and log entries so the database supports the slot-time-first daily intake display.

## Snapshot sources

`nutrition_log_entries` uses a source-aware snapshot pattern:

- `source = 'food'` is the default for existing and reusable-food logging paths. On `BEFORE INSERT`, `populate_nutrition_log_entry_food_snapshot()` requires `food_id IS NOT NULL` and copies food name plus per-100g nutrients into `snapshot_*` columns, overwriting any client-supplied snapshot values.
- Food-backed snapshots are immutable after insert. Users can still correct `grams`, `position`, and `slot_time`, and later food edits/deletes do not change historical rows.
- Later food deletes set `nutrition_log_entries.food_id` to null but keep `source = 'food'` and the non-null `snapshot_*` values. Do not infer ad-hoc status from `food_id IS NULL`.
- `source = 'ad_hoc'` is for one-off log-only rows. These rows must have no `food_id`, `nutrition_plan_food_id`, or `nutrition_log_meal_id`, and must provide a nonblank `snapshot_food_name` plus all non-null, nonnegative per-100g nutrient snapshots. Users may edit those snapshot fields later.

Daily totals must be computed from `grams / 100 * snapshot_*`, never from the live `foods` row.
The read-only calories-in/out balance on daily intake screens uses those logged snapshot kcal
totals for "in" and the same date's `daily_energy.active_kcal + daily_energy.resting_kcal`
for "out". If no `daily_energy` row exists, clients show intake-only rather than treating
output as zero; a missing component on an existing energy row counts as zero. Hasura `numeric`
values may arrive in clients as strings, so frontend helpers should normalize before doing
macro math. On iOS, Today replaced the native Nutrition overview and keeps its
duties; the Nutrition area's sections are Log · Plans · Foods · Meals. On open,
tab return, foreground and pull-to-refresh Today reads the cached nutrition
overview (energy included) from the backend and starts its Body chart read
alongside the read-only Body Apple Health sync. Cached data stays visible while
a first-time HealthKit scan continues. A refresh or Retry during that scan
keeps the loading indicator visible and queues another backend read; after Body
sync the overview and Body reads revalidate if backend Body rows changed or a
request was queued. The iPhone does not import HealthKit energy; only the watch
app does.
On a cold launch after the default range has moved to a new local day, each
iOS chart (Today's Body card and the Progress › Energy Calories chart)
checks the SDK's protected cache for today's exact range and up to seven earlier
daily ranges without network calls, shows the newest eligible result marked as
possibly missing newer dates, then replaces it with the fresh current-range
result. If offline, the prior result stays visible within the cache's 7-day
stale window; if there is no eligible entry, the chart shows the normal error.
The SDK (not app-owned storage) enforces user scope and cache age. Selected
longer/custom ranges still request their exact dates and retain in-memory data
while refreshing; the fallback scan is only for the initial default range.
Today has no recent daily-log list; Nutrition › Log's week strip and date picker
replace it. Its Balance card summarizes today so far with logged kcal,
active+resting energy and net, then the end-of-day estimate (see `energy.md`).
On iOS and the web the Calories card (Progress › Energy)
stacks a Consumed chart and a Net (`consumed - energy`) chart, each with daily
values and a 7-day average over full days with food logged; today's partial
intake is an open dot after a dashed segment, left out of averages and net,
and the card opens on the last 30 local days. On the web its period is
30 d · 90 d · 1 y; each window requests its visible local dates plus six
preceding days for the rolling averages through a separate, date-bounded,
user-scoped snapshot kcal/grams + daily-energy query (`useCalorieHistory`), so
longer periods load on demand without fetching plans, and Progress › Overview's
Energy card shares the 30-day cache entry. Web Progress › Body reads the user's
measurement list once and charts 30 d · 90 d · 1 y · All windows from it
(default 30).
Body HealthKit reconciliation scans historical samples once per app user and
local timezone, then saves per-type HealthKit anchors only after backend writes
succeed. A metric whose first read is empty keeps a nil anchor and retries its
history on later visits, even when the other metric was imported; HealthKit
cannot distinguish read denial from no samples. Cursors live under
`body-health.anchor.v2.<userId>`; the previous `body-health.anchor.v1.*` paired
key is ignored if present so a previously unreadable type starts from history.
Later visits inspect added samples and re-query affected local dates (both
weight and fat to retain the latest value per metric). Reported deletions also
re-read the last seven local dates, correcting recent imported-note rows when
another sample remains; older dates are not reconciled, and a day with no
remaining samples keeps its row. On any sync with one type unanchored and
affected dates, one bounded range query per metric re-reads both values for
those dates; an anchored type with no events keeps its previous cursor, since
an empty read can also mean revoked permission. This is independent of the
selected chart period. No-change reads skip the backend measurement list and
the duplicate dashboard revalidation. Watch energy sync covers seven local
dates and is independent of the iPhone chart period.
The 7-day rolling net average is computed from calendar days in the window
that have both a nutrition log day and a `daily_energy` row, so missing
energy/intake data is not silently treated as a zero-output day. Body
charts draw each metric's readings with an independent 7-day rolling average;
each rolling body point uses available measurements from that point's date plus
the previous 6 local calendar days.

## Missing log receipts

A missing update or delete receipt for a logged row (or a missing day-plan
update receipt) is not success. On iPhone the log reloads once, reports that
the change could not be confirmed, and closes editors for rows that disappeared.
If the read fails, refresh manually before retrying. The watch instead asks
for an explicit check. Neither client repeats the write.

## Watch day log

The signed-in watch's **Nutrition** page shows logged kcal and protein, carbs and
fat (three compact columns) for the selected local day, alongside plan totals
when present. The summary fits one screen at the default text size on 40 and
46 mm; the smaller watch puts P, C and F beside the values and keeps full
VoiceOver names. Log, Day log and **+** have separate hit areas at least
44 pt tall. With a selected plan, a card offers one planned slot with nothing
logged at its time and a one-tap **Log** at the plan's slot time: today, the open
slot nearest the current local time (so a late lunch is still offered, the
earlier slot winning a tie); on another date, the first open slot. This is
nearest-time, unlike iPhone Today's later-only **Next in plan**. **Day log**
pushes the scrollable timeline; arrows change dates, and tapping a non-today
date returns to today. The date selection also applies to **+** and one-tap
Log after leaving Day log. A non-today date appears beside the calories and
in the planned card; VoiceOver names the day on both actions. Choose an active
plan or clear the link below the timeline. Already-linked archived plans still
supply targets and slots. A dashed planned slot logs all its items at once.
Planned slots that share a time with logged food collapse to one "Also planned"
line under the logged card and ask before appending. Planned outlines use a
dashed strong border (3.9:1 on black). Collapsed headers list the slot's item
names under the time and kcal; logged headers carry a check glyph. The watch does not edit templates or clear an entire day.

On opening a date, only the **Logged** slot nearest the watch's local time of
day starts expanded. The earlier time wins a tie; untimed entries start collapsed.
Tap any logged header to show or hide its foods and meals independently. The
time and kcal stay visible. The clock does not move the selection while browsing,
and manual choices survive edits and successful same-day refreshes. Changing
dates or reopening Day log resets the choices.

**+** opens searchable saved foods and meals behind a Foods/Meals segmented
track. Up to five **Recent** items of the selected kind sit above Search: the
`WatchRecentLogs` query reads only the IDs of recent standalone food entries and
logged meal groups, resolved against the current library (deleted or empty
meals drop out); a failed read leaves just the full list. Successful logs, saves
and deletes play a success haptic; failures play an error haptic with the alert. Time defaults to now. Use −/+
for 10 g steps, or tap the amount for the Digital Crown and exact text input.
Tap the time beside Log or Save to open the time picker. Tap a logged food
to edit grams/time or delete it. A meal's editor changes its display name
and time and lists its individual food snapshots; child edits
preserve the parent's time. Removing the meal removes all its foods; removing
one food does not remove its meal. Both require confirmation. Ad-hoc entries
can be resized, retimed or deleted; create them or edit their per-100 g values
on the phone or web.

`WatchNutritionModel` uses the watch's managed SDK session, not a phone relay.
`WatchNutritionDay` reads one date with its linked plan; catalogs load on demand.
The stack is scoped to the signed-in owner. Requests check eligibility before
and after execution. Foreground account checks pause day reads without a
connection error or loss of the previous same-day view. Leaving the page or
entering the background cancels a standalone read. A new eligible trigger
replaces a read that is at least 30 seconds old and ignores late results.
Neither cancellation nor replacement applies to a write or its read-back.
The day, libraries and drafts are in memory only. There
is no offline write queue. The shared `DailyIntakeViewModel` handles missing-day
creation, provenance, slot materialization and reload. A failed write confirmation
requires checking the log again, not a blind retry. Confirmed writes request a
fresh watch balance read after any in-flight refresh, even if reloading the day
fails. Complication display remains subject to WidgetKit scheduling.

[Watch gallery](../ios/widgets-watch/gallery.html#watch-nutrition) ·
[Energy and complication](energy.md#watch-energy-and-complication)

## Logging from templates

Meal-template and individual plan-meal logging use a nested insert of one `nutritionLogMeal` with child `nutritionLogEntries`. Each child entry must explicitly include the same `nutritionDayId` as the group; Hasura/Nhost nested inserts populate `nutritionLogMealId`, but not the direct day FK used by permissions and the composite same-day FK. The parent group and child entries should all carry the user-selected logged `slotTime` (default now for individual logging), while `nutritionPlanMealId` preserves which plan slot was used. `backend/tests/nutrition.test.ts` proves this shape early.

Direct individual plan-food logging uses a standalone food-backed `insertNutritionLogEntry` with `source` omitted/defaulted to `food`, matching `nutritionPlanFoodId` + `foodId`, grams, position, and the user-selected actual `slotTime`. The plan food's template `slot_time` is suggestion/provenance only and must not be blindly copied as the logged time for individual entry logging. Deleting the plan or direct plan-food row nulls `nutrition_plan_food_id` on historical rows; snapshots and the consumed grams remain. Ad-hoc logging uses a standalone `source: "ad_hoc"` insert with snapshot fields and no catalog/template provenance, so it never appears in reusable food lists or pickers.

Daily plan logging only uses the `nutrition_days.nutrition_plan_id` selected for that day. If no
plan is selected, clients hide plan-entry logging tabs/segments and suggestions entirely. If a plan
is selected, clients show its meal and direct-food suggestions grouped by normalized plan time slot.
Each time slot keeps its own card and Log action regardless of existing intake, including unrelated
items, partial slot logs, or a fully logged slot at the same time, on both web and iOS; when food is
already logged at the slot's normalized time, the action is quieter and asks first (below). Clients
no longer expose a whole-plan
**Log selected plan** action; each slot action materializes every planned meal/food in that slot in
one combined request. Normal slots use their plan slot time as the logged time, legacy no-time slots
default to the current time, and every entry in that slot receives the same actual logged time. Empty
planned meals fail the slot action before sending so the operation stays all-or-nothing from the
client perspective. Re-running slot logging appends duplicate logged meals/entries, matching existing
planned-entry logging; v1 intentionally performs no duplicate detection or skip behavior.

On the web, the day log is an always-expanded timeline: solid **Logged** cards contain actual intake,
and dashed **Planned** cards (a strong dashed border, solid row separators) retain their **Log slot**
action and full entry list. Each card shows its P · C · F grams under the header, and each row its own
P | C | F columns from 760 px wide (one decimal below 10 g). **Clear day log** sits at the end of the
timeline and confirms in an alert dialog. Individual-entry and
logged-meal delete controls have a non-shrinking 44 px target and require confirmation naming the
entry or meal; meal confirmations also name the number of entries that cascade with it. Cancelling
leaves the log unchanged. Confirmations close after a successful delete and stay open on failure for
retry, preserving the original snapshots until deletion succeeds. The inline grams-edit trigger is
also at least 44 px tall and wide. A planned card follows the logged card when their
normalized times match, including legacy no-time slots. In that case its **Log slot** is an outline
button rather than the primary one, and it asks first: the confirmation says food is already logged at
that time (or without a time) and how many planned items will be added where ("This adds 3 planned
items at 07:15; nothing already logged changes."); cancelling writes
nothing. A matching time does not prove the plan was followed, so neither the card nor the dialog
claims the slot is done. Slots with nothing logged at their time keep the primary one-tap action. The plan
picker lives in the day summary rail; **No plan** clears the selection. Today's **Next in plan** links
to the day log and names the first timed selected-plan slot after the current local minute,
regardless of existing intake. It resamples local time once a minute and on focus/visibility changes;
it is a clock-based suggestion, not a claim that a slot remains unlogged.

Both clients show a dated Monday–Sunday strip. Tap a date to select it, or use **Previous week** /
**Next week** to move seven local dates and keep the selected weekday. On iPhone and touch web, a
horizontal swipe over the date cells does the same; vertical scrolling, browser/system edge gestures,
and the calendar picker keep their usual behavior. The iPhone week strip's VoiceOver adjustable
action also changes by one week.

The iOS Log puts the week strip and date picker above a day summary card that holds the
plan menu, then the same time-slot timeline (`NutritionTimeline.items`): solid logged cards and dashed
planned cards with one **Log** each; cards collapse. A planned card stays after a logged card at the
same normalized time, including legacy no-time slots. Its **Log** then drops from the accent fill to
the quieter accent-soft button and opens a confirmation with the web dialog's wording
(`NutritionTimeline.plannedSlotConfirmationMessage`); **Cancel** writes nothing. Only the first
planned slot with nothing logged at its time opens by default and keeps the accent **Log**. The iOS
Today card's **Next in plan** has its own **Log**, which logs that slot without the confirmation.

On iPhone, tap a logged food to edit it or swipe its row to reveal **Delete
entry**. Both standalone and meal-child rows support this shortcut; tapping the
revealed action asks to confirm the named food. It never removes the meal group,
and whole-meal deletion stays in the meal editor. On the web, the food name and
grams share a single edit button (inline grams for food snapshots, the custom
food dialog for one-off entries); delete stays a separate button.

Metadata footgun: `nutrition_log_entries.nutrition_day_id` participates in both the direct day FK and the composite same-day group FK. Nhost GraphQL/Constellation can choose the wrong FK or generate ambiguous SQL if those relationships are auto-tracked from constraints. The metadata therefore uses manual relationships for `nutritionLogEntry.nutritionDay`, `nutritionLogEntry.nutritionLogMeal`, `nutritionDay.nutritionLogEntries`, and `nutritionLogMeal.nutritionLogEntries`; keep that explicit mapping if you regenerate or edit metadata. The `nutritionLogEntry.nutritionPlanFood` relationship is an additional simple FK relationship and does not replace those manual mappings.

## Operations caveat

`meal_ingredients.food_id` and `nutrition_plan_foods.food_id` are `ON DELETE RESTRICT`. This means deleting a public food can be blocked by any user's private meal or nutrition-plan template once that food is referenced. Curated public foods should usually be edited, renamed/deprecated, or hidden by an admin migration rather than deleted after release.
