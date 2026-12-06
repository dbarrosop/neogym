# NeoGym web app guide

[Open the visual gallery](gallery.html) · [Recorded walkthroughs](workflows.md) ·
[Capture and refresh instructions](capture.md) · [Capture manifest](capture-manifest.json)

The gallery shows the **real frontend running in Chromium against local Nhost**,
with fictional private data. It is static documentation, separate from the deployed
app: open `gallery.html` directly in a browser, keeping `screenshots/` beside it.
Viewing needs no backend, dev server, Playwright or internet connection.

The catalog contains **157 original viewport screenshots**, **64 recorded
walkthroughs** and **68 visual rows**. Rows such as the desktop Today summary,
Body charts and Journal create/edit/delete reuse context frames instead of
duplicating screenshots. Each row reads left to right; search filters by words,
and Screen size changes the display size without changing the original PNGs.

## Layouts and capture conditions

| Profile | Viewport | What it shows |
|---|---|---|
| Desktop | 1440 × 1000, scale 1 | Sidebar, split lists/details and nutrition side panels |
| Mobile | 390 × 844, scale 1, touch/mobile emulation | Bottom tabs, full-page details and sticky form actions |

These are separate runs through real controls, **not resized copies**. Mobile
means Chromium viewport emulation, not an iPhone/Safari or physical-device test.
Both start in Dark appearance, use en-US/UTC and reduced motion, and load pinned
Inter locally. The Appearance walkthrough also captures Light.

The capture profile fixes the browser date at **15 January 2025, 09:41 UTC** and
resets the same reserved fictional account and private history before each layout.
Auth and the database still use real time. The manifest records the fixed profile,
browser/tool/font versions, viewport settings, and each image’s actual capture
time, hash, and Git source. Identical reruns on the same render environment leave
the published evidence unchanged. A dirty source identifies an uncommitted
worktree, not a released build.

## Coverage

Every implemented web section root appears in both layouts:

| Area | Sections |
|---|---|
| Today | Today |
| Train | Sessions, Workouts, Exercises |
| Nutrition | Log, Plans, Foods, Meals |
| Progress | Overview, Muscles, Strength, Body, Energy |
| Me | Journal, Account |

To put a private workout or nutrition plan away, open it and choose **Archive
workout** or **Archive plan**. Enable **Show archived** in the corresponding
library, then open the item and choose **Restore** to bring it back. Existing
sessions and day logs stay linked. See the recorded walkthroughs for
workouts ([desktop](workflows.md#desktop-workout-archive) · [mobile](workflows.md#mobile-workout-archive))
and plans ([desktop](workflows.md#desktop-plan-archive) · [mobile](workflows.md#mobile-plan-archive)).

The following representative workflows add intermediate states and assertions:

- **Email verification:** browse sign-in and sign-up, then request a code for the
  seeded account on Sign in. Inspect the empty code step (Change, Verify and the
  resend countdown), then enter the fresh local MailHog code and verify automatic
  navigation to Today. No screenshot shows a code or session credentials.
- **Today: Balance and Body:** distinguish recorded energy from the end-of-day
  estimate, inspect weight and body-fat trends, and follow Trend to Progress.
- **Strength logging and rest:** log a prefilled second set, extend rest, switch
  to Today, then return through the timer link and Skip. Open the saved row,
  edit its reps, and verify the two sets and updated count on the backend.
- **Workout creation:** save a named template without labels or exercises; the
  detail keeps Start session disabled until exercises are added.
- **Exercise details:** inspect recent sets, open the exercise from its session
  Options menu, and read its strength chart. Mobile checks that instructions
  come before Progress.
- **Exercise editor:** create a private strength exercise, then change its name
  and secondary muscle. Upload and remove a generated illustration, archive
  and restore the exercise, then confirm deletion. Fresh owner-role reads verify
  the changes. Built-in details have no Edit action; a new cardio draft offers
  three logging presets.
  [Desktop](workflows.md#desktop-exercise-editor) · [Mobile](workflows.md#mobile-exercise-editor)
- **Planned nutrition logging:** an occupied breakfast slot asks before appending
  its planned meal. Backend reads verify three new food snapshots and one meal
  group, and the planned slot remains available.
- **Nutrition editors:** create both a food-only and a meal-only plan. Move a food
  into an existing plan slot and verify both items' saved time and position. Change
  a meal ingredient, inspect live totals, and check that the plan reference
  prevents deletion.
- **Progress Overview and Calories:** inspect **Weight change & logged Net**,
  then follow the Energy shortcut and change only the Calories period.
- **Body charts:** switch between **Trend** (kg and % on separate axes) and
  **Weekly change** (kg and percentage points with a shared zero line) without
  changing the selected period.
- **Private progress photos:** open the gallery from the Body photo card, check
  in generated Front A and Back A illustrations on an earlier date, then a later
  Front A, and read the contact sheet with its Add slot. Step between the Front A
  photos, correct a date in the edit dialog, compare the two, filter by label and
  confirm deletion. Fresh owner-role reads verify the files and dates, and Body
  shows the count, latest date and its photo. All pictured images are synthetic,
  not photos of real people.
- **Journal create/edit/delete:** save Markdown, edit the title, confirm deletion
  and return to the list. Fresh backend reads confirm each outcome.
- **Appearance:** select Light, navigate to Today, then restore Dark.

A section-root screenshot is a visible-viewport overview, not proof of every
control or everything below the fold. Recorded checks prove only their stated
outcomes. File validation verifies retained evidence; it does not rerun workflows.

## Boundaries

This catalog does **not** cover exhaustive CRUD, cardio entry, every
empty/loading/error state, tablet breakpoints, all themes, keyboard/screen-reader
behavior, production deployment or cross-browser compatibility. It does not
exercise account creation, OTP resend, or PKCE email changes, or claim cloud
email delivery.

Apple Health tags come from fictional fixture notes and demonstrate read-only
presentation. The web cannot import Apple Health or connect an Apple Watch;
native integration workflows belong in the [iPhone guide](../ios/README.md).
The browser runs do not replace backend permission/integrity tests.

## How it is built

```text
Normal local frontend + local Nhost
    ↓ Reset the gallery fixture; Playwright signs in and drives actual controls
PNG files + capture-manifest.json
    ↓ Python validates coverage, results, profiles, hashes and dimensions
Offline gallery.html + workflows.md
```

[`frontend/scripts/gallery/catalog.json`](../../frontend/scripts/gallery/catalog.json)
is the canonical web coverage/frame registry. Browser workflows and fixture
mutations live beside it. [`tools/gallery.py`](../../tools/gallery.py) provides the
shared renderer also used by iOS; [`tools/web-gallery.py`](../../tools/web-gallery.py)
adds web ordering, validation and page copy. Neither gallery requires a React
route or any production demo/authentication bypass.
