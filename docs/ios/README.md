# NeoGym iPhone — illustrated demo guide

**262 actual simulator screenshots · all 15 section roots · 49 verified walkthroughs.**

This is a tour of the current iPhone app, driven through its normal SwiftUI screens
with the isolated, interactive demo dataset. It is useful both for agents checking
UI changes and for people learning what an App Review visitor can explore without
an account. It is **not** evidence that Apple has approved demo-only review access.

## Start here

- **[Widgets & Watch visual fixtures](widgets-watch/gallery.html)** — a separate
  63-image companion catalog for the redesigned iPhone Balance widgets, rest Live
  Activity regions, watch pages (including 40 mm and 46 mm nutrition views) and complications. It renders production views
  with fictional inputs in isolated simulator apps, **not system-hosted surfaces
  or verified interactive workflows**. See its [scope and reproduction guide](widgets-watch/README.md).
  These fixtures are not included in the iPhone screenshot or walkthrough counts.
- **[All workflows on one HTML page](gallery.html)** — 103 visual workflow rows,
  grouped into Getting started, Today, Train, Nutrition, Progress and Me. Each row
  shows its screenshots left to right, reusing list/detail/editor views where
  useful. Create, edit and delete have separate rows. Use section links, workflow
  search and Small/Medium/Large screenshot sizing; scroll long rows horizontally
  and click a screenshot for its original PNG. The page includes the recorded
  actions and checks. Open it with `open docs/ios/gallery.html` from
  the repository root; no server is needed. Keep the adjacent `screenshots/`
  folder when sharing the page.
- **[Step-by-step walkthroughs](workflows.md)** — the recorded actions, verified
  outcomes and screenshots for every captured workflow.
- **[Capture / refresh instructions](capture.md)** — reproduce the walkthroughs on
  a fresh, dedicated simulator and validate a replacement catalog.
- **[Demo implementation and isolation contract](../developers/ios-demo.md)** —
  build/install commands, launch arguments, data behavior and App Review caveats.
- **[Capture manifest](capture-manifest.json)** — machine-readable coverage,
  per-image timestamps/dimensions/hashes, recorded workflow outcomes and offline
  catalog/tooling verification. Later group refreshes can span app/tooling
  revisions, so provenance is tracked per image.

The 103 visual rows are curated from the 49 recorded walkthroughs, not 103 new
independent capture runs. Shared images retain their original provenance and are
marked **Reused view**. Every one of the 262 original captures appears on the page.

The images were captured on **iPhone 17, iOS 27.0, English, portrait**. Dark is
used unless the walkthrough shows a Light or System preference. The capture
profile fixes app dates at **15 January 2025, 09:41 UTC** and sets the simulator
status bar to 9:41 with full Wi-Fi, cellular signal and battery. Capture timestamps
record the actual run. All records are fictional. Screenshots are original
**1206 × 2622** PNGs with lossless recompression.

## Enter and leave demo

1. On the normal signed-out **Sign in** screen, tap **Try demo**. No email or code
   is required. From Sign up, use **Sign in** first.
2. Confirm the persistent **Demo · fictional data** banner and the sample profile
   **Alex Morgan · Demo** under Me → Account.
3. Explore the five tabs. Records can be created, edited, logged and deleted locally.
4. **Demo controls** in the banner, or **Me → Account**, offers **Reset demo data**.
   Reset replaces the fictional data and demo preferences, running rest and drafts.
5. **Exit demo** returns to normal sign-in/session restoration. It preserves the
   demo dataset for re-entry and does not sign out or replace an existing real session.

See [entry, persistence, reset and exit](workflows.md#demo-lifecycle),
[recovery](workflows.md#demo-recovery), and [account preferences](workflows.md#account).
The public sign-in/sign-up captures stop before sending an email or requesting OTP.

## Screen index

Every section root has its own full-resolution capture:

| Area | Section | Screenshot |
|---|---|---|
| Today | Today | [Training and nutrition](screenshots/01-today.png) |
| Train | Sessions | [Sessions by week](screenshots/10-sessions.png) |
| Train | Workouts | [Private/public templates](screenshots/12-workouts.png) |
| Train | Exercises | [Catalog](screenshots/13-exercises.png) |
| Nutrition | Log | [Week strip, summary and timeline](screenshots/20-nutrition-log.png) |
| Nutrition | Plans | [Plans](screenshots/21-plans.png) |
| Nutrition | Foods | [Foods](screenshots/22-foods.png) |
| Nutrition | Meals | [Meals](screenshots/23-meals.png) |
| Progress | Overview | [Section summaries](screenshots/30-progress-overview.png) |
| Progress | Muscles | [Weighted sets](screenshots/31-muscles.png) |
| Progress | Strength | [Weekly volume](screenshots/32-strength.png) |
| Progress | Body | [Weight and body fat](screenshots/33-body.png) |
| Progress | Energy | [Recorded energy and estimate](screenshots/34-energy.png) |
| Me | Journal | [Entries and labels](screenshots/40-journal.png) |
| Me | Account | [Sample profile and disconnected integrations](screenshots/41-account.png) |

Tap a workout or plan to open its details. **Press and hold** a library row for
quick actions: **Start session**, **Edit workout**, and **Archive workout** in
Workouts; **Use for today**, **Edit plan**, and **Archive plan** in Plans. Public
workouts only offer Start session. To bring back an archived item, enable
**Show archived**, then press and hold the row and choose **Restore**. Archived
templates can't start sessions or be applied to today until restored; existing
sessions and day logs stay linked. The detail screens still offer these actions.
See the [workout walkthrough](workflows.md#workout-archive) and
[plan walkthrough](workflows.md#plan-archive).

## Today

[Walkthrough](workflows.md#today) · [Root](screenshots/01-today.png) ·
[Light appearance](screenshots/01-today-light.png)

- The Training card opens the current session and links to Sessions.
- Nutrition shows logged intake against the selected plan and the clock-based next
  planned slot. Quick log exposes the available logging shortcuts.
- Balance separates today's recorded intake, burn and net from the
  [end-of-day estimate](../developers/energy.md#todays-energy-estimate).
  The estimate never predicts food. With an Apple Health reading and a recent
  activity profile, it adds typical remaining activity. The demo has no profile,
  so it uses recorded activity only.
- Body shows the paired weight/body-fat trend and recent averages.

The long page is documented in separate [Nutrition](screenshots/01-today-nutrition.png),
[Balance](screenshots/01-today-balance-body.png), and [Body](screenshots/01-today-body.png)
captures rather than a stitched or altered app screenshot.

## Train

| Workflow | What to do / what is shown | Walkthrough |
|---|---|---|
| Find and start a session | Browse weekly history; Start session leads to Workouts; load older sessions | [Sessions](workflows.md#sessions-pagination) |
| Log strength | Open today's partial session; edit its date/time; edit an existing set; add a set with the wheels | [Session logging](workflows.md#session) |
| Use the rest accessory | Log starts rest; add 30 seconds; switch tabs; reopen the session from the accessory; Skip | [Rest across tabs](workflows.md#session) |
| Change a session | Delete a logged set, add an exercise, log cardio, remove an exercise, and delete the session with confirmation | [Session actions](workflows.md#session) |
| Create a workout | Enter name/notes, add labels and exercises, save, then inspect the resulting template | [Create workout](workflows.md#workout-create) |
| Edit and delete a workout | Edit fields, reorder/remove exercises, expand notes and confirm deletion | [Edit workout](workflows.md#workout-edit) |
| Inspect a public template | Read-only public detail and Start session | [Public workout](workflows.md#public-workout) |
| Find an exercise | Search; Mine/Public, muscle and category filters; no-result state | [Catalog](workflows.md#exercise-catalog) |
| Manage an exercise | Create and edit a private strength exercise, archive and restore it, confirm deletion, and inspect the new-cardio presets. Built-in exercises have no Edit action. Uploads are available only in signed-in mode. | [Exercise editor](workflows.md#exercise-editor) |
| Inspect strength history | Instructions, Progress/History, earlier sets and ad-hoc session start | [Exercise detail](workflows.md#exercise-details) |
| Log cardio | Cardio detail/history, schema-driven metrics form, add/edit/delete entries | [Cardio](workflows.md#cardio) |

Swipe an active workout row left to reveal **Start session**, then tap to
start. In a session, tap anywhere on a collapsed exercise card to open it.
Tap the open header to collapse it, or hold the collapsed card or open header
for options. Swipe a logged strength set left to reveal **Delete set**;
the button asks to confirm that specific set. Tapping the set still edits it.
In the workout editor, hold and drag an exercise row or use its **Options**
menu to move it up or down. The red minus button removes the exercise.

Use **New exercise** in Train › Exercises to create a private exercise, or
**Edit** on a private exercise’s detail to update it. Choose a metrics preset
when creating a cardio exercise. Built-in exercises are read-only, and editing
an exercise never switches its logging type. The **Availability** section of Edit
can archive or restore the exercise, and **Delete exercise** sits at the end of
the form. Signed-in users can add two private images under **Exercise images**;
the demo uses illustrations bundled with the app and does not upload.

When no rest is running, the accessory’s **×** button
hides it without closing the session. **Start rest timer** in the session header
or logging another set brings back the running timer. The in-app rest works,
but demo does not request notification permission or create Live Activities.

## Nutrition

The timeline has solid logged slots and dashed selected-plan slots. A planned
slot remains available even when food was already logged at that time; logging
it again appends food after confirmation rather than treating the slot as done.
Swipe the date strip or tap the arrows beside the date range to move a week
while keeping the selected weekday. Swipe an active plan left to reveal **Use for
today**. Swipe an individual logged food left to reveal **Delete entry**, then
tap and confirm. The gesture does not delete a whole meal, and tapping a food
still opens its editor.

| Workflow | What to do / what is shown | Walkthrough |
|---|---|---|
| Navigate dates and plan | Previous/next date, week strip, calendar picker, selected-plan menu, no-plan/empty-day states, clear-day confirmation | [Log navigation](workflows.md#log-navigation) |
| Log a food | Open +, use Food, tap Change to search the two-line food list, set grams and inspect the macro preview; edit/delete the standalone snapshot | [Food logging](workflows.md#log-food) |
| Log a meal | Use Meal; search the meal list with the current choice checked; inspect ingredient amounts; save, edit and delete the logged group | [Meal logging](workflows.md#log-meal) |
| Edit a meal's logged child | Tap a food inside the expanded meal; change grams and compare live nutrition totals with the saved amount; delete only that snapshot | [Grouped food](workflows.md#log-child) |
| Log an ad-hoc item | Use Custom; enter name, amount and per-100g nutrients; edit its snapshot nutrients and inspect the recalculated preview without changing the food catalog | [Custom logging](workflows.md#log-ad-hoc) |
| Log planned intake | From plan supports meals and direct foods; timeline Log acts on a whole slot; an occupied slot asks first | [Plan logging](workflows.md#log-plan) |
| Browse foods | Search, public/owned details and no-result state | [Food library](workflows.md#food-browse) |
| Maintain foods | Create, edit and delete a private food | [Food CRUD](workflows.md#food-crud) |
| Browse meals | Search, ingredient detail and deletion restriction while a plan references the meal | [Meal library](workflows.md#meal-browse) |
| Maintain meals | Create/edit/delete; choose, reorder and remove ingredients; create/edit a food inside the picker | [Meal CRUD](workflows.md#meal-crud) |
| Browse plans | Search, meal/food slot cards, macros and Use for today | [Plan library](workflows.md#plan-browse) |
| Maintain plans | Create mixed slots; create a meal inside its picker; move a row's time; label a meal; merge slots; save to the refreshed detail; delete and return to the list | [Plan CRUD](workflows.md#plan-crud) |

The log and entry editor show kcal and protein/carbs/fat together, with fiber and
sugar below. Changing the amount or custom nutrients recalculates the preview;
the editor compares changed totals with the saved amount. Energy estimates use
whole kcal, not decimal precision.

In the [Choose food](screenshots/20-log-food-search-picker.png) and
[Choose meal](screenshots/20-log-meal-search-picker.png) lists, the current
choice has a checkmark. The editors' Add lists use plus buttons.

Logged food uses its stored nutrient snapshot, not today's edited catalog values.
A grouped child's time belongs to its logged meal; editing that child does not
retime the meal. Direct planned-food logging is standalone and retains plan-food
provenance. The walkthrough checks these outcomes against the isolated demo file.

## Progress

| Workflow | What to do / what is shown | Walkthrough |
|---|---|---|
| Overview | Inspect the section cards and Weight change & logged Net; See all opens the corresponding section | [Overview and charts](workflows.md#progress-charts) |
| Muscles | Inspect direct/half-secondary bars, select Quadriceps and view its history | [Muscle selection](workflows.md#progress-charts) |
| Strength | Weekly volume, exercise volume/e1RM, chart inspection and exercise-detail drill-down | [Strength charts](workflows.md#progress-charts) |
| Shared chart controls | Period presets, Custom From/To dates, calendar popover and series visibility | [Chart controls](workflows.md#progress-charts) |
| Body history | Paired weight/body-fat Trend or one zero-aligned Weekly change chart under one Period; latest-five list, detail and Load more | [Body browsing](workflows.md#body-history) |
| Body entries | Create a manual reading; observe the duplicate-date error; choose a new date; edit/delete | [Body CRUD](workflows.md#body-crud) |
| Progress photos | Browse, open full screen and compare bundled illustrations without signing in | [Demo photo walkthrough](#demo-progress-photos) |
| Energy history | Active/resting chart, today's estimate, consumed/net charts, latest-five list, detail and Load more | [Energy browsing](workflows.md#energy-history) |
| Energy entries | Create a manual entry; observe duplicate-date validation; choose a new date; edit/delete | [Energy CRUD](workflows.md#energy-crud) |

These are fictional recorded measurements and calculated reports. Demo does not
import Apple Health or Watch data. The Account connection disclosure remains
visible even though the ordinary data/chart/editor views are shared with live mode.

Tap a chart or drag sideways across its plot to move the vertical guide and
update the readings below it. A vertical drag still scrolls the page.

In **Progress › Body**, **Trend** shows recorded readings and trailing
seven-day averages on separate kg and % scales. **Weekly change** keeps the
same Period and shows the difference between two seven-day averages in kg and
percentage points. Tap a plotted reading to see how many readings each week
contributed. The [Body section root](screenshots/33-body.png) shows Trend; the
[Weekly change capture](screenshots/33-body-fat-chart.png) shows the comparison.

In **Progress › Overview**, scroll past Energy to
[**Weight change & logged Net**](screenshots/30-overview-weight-net.png). The card
shows one 30-day chart through yesterday, with weekly weight change (left, kg)
and seven-day average logged Net (right, kcal). Weight change compares the latest
seven-day average with the prior seven days. Body and Energy keep their own
summaries and **See all** links.

### Demo progress photos

1. Open **Progress › Body** and scroll below the chart to **Progress photos**.
   Tap **View all** to see five fictional illustrations grouped across three
   check-in dates. Use the **Front A** and **Back A** chips to filter by angle.
2. Tap a **Front A** thumbnail. Use **Older** and **Newer** below the photo,
   or tap the picture to go full screen. Swipe left/right to browse the same
   angle and up/down to return to the current photo's detail. The overlay
   shows the angle, date, available Body measurements and position.
3. Tap **Compare** in the gallery or detail. Choose two dates for the same
   angle and move the comparison slider. The dates and measurements are fictional.

Demo photos are read-only: there is no add, edit, delete, Photos library access,
or backend upload. The gallery documents the Body overview; the viewer and
comparison steps above are a manual walkthrough. For a signed-in web walkthrough
including photo writes, see the [web guide](../web/workflows.md#check-in-browse-compare-correct-and-delete-private-progress-photos--desktop).

## Me and lifecycle

| Workflow | What to do / what is shown | Walkthrough |
|---|---|---|
| Browse Journal | Label filters, rendered Markdown, detail | [Journal browsing](workflows.md#journal-browse) |
| Maintain Journal | Title/Markdown editor, new label, save, edit, confirmed deletion and an empty label filter | [Journal CRUD](workflows.md#journal-crud) |
| Account | Fictional profile; unavailable connections; Dark/Light/System; default rest; Reset confirmation and Exit | [Account](workflows.md#account) |
| Persistence and public entry | Save a note, terminate/relaunch, Exit, inspect public sign-in/sign-up without submitting, Try demo again, Reset | [Demo lifecycle](workflows.md#demo-lifecycle) |
| Recovery | Invalid launch destination and corrupt isolated demo JSON; recover with normal entry/Reset | [Recovery](workflows.md#demo-recovery) |

## Coverage boundaries

This is a catalog of the **currently reachable demo screen families and canonical
workflows**, not every possible combination of record, navigation path, date,
keyboard, chart point, device, accessibility setting or localization. Shared
editors/pickers are exercised in representative contexts. The gallery also
includes intermediate, validation, confirmation, empty-result and recovery states.

The following need separate live/hardware testing and are deliberately **not**
presented as successful demo workflows:

- OTP verification/resend, actual sign-up/sign-in, PKCE change-email callbacks,
  real session recovery and real sign-out/revocation.
- Apple Health permissions/import, real imported-workout detail, Watch pairing/PAT,
  watch screens/complications, iPhone widgets and background delivery.
- Agent/MCP production access, system notification authorization and Live Activities.
- Network/cache/offline-fallback fault scenarios, arbitrary corrupt-state variants,
  backward clock changes, all Dynamic Type/Reduce Motion combinations or all themes.
- Device signing/archive, paired-device acceptance, TestFlight and App Review approval.

The demo itself stays local. After Exit, normal mode may restore a real session;
this is why reproduction requires a **fresh, credential-free simulator**. See the
[full isolation contract](../developers/ios-demo.md) for independently running
watch/widget processes and the [App Review credential caveat](../developers/ios-demo.md#app-review-notes-operator-reviewed-draft).
