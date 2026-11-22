# LiftWatch

Live powerlifting meet tracker. It follows every attempt, all three referee
lights and the red / blue / yellow failure cards. It tells you **how many
lifters out** the lifters you watch are, and the total they need to beat a
rival or hit a national qualifying total. The same status is mirrored onto
the lock screen.

Planned with ECC (`/plan` + Plan Canvas): see [docs/liftwatch.plan.md](docs/liftwatch.plan.md)
and [docs/liftwatch-planning-session.png](docs/liftwatch-planning-session.png).

## Features

| Tab | What it shows |
|---|---|
| **Live** | Lifter on the platform, bar weight and plate loading, clock, left / head / right lights with cards and the reason ("Red card: Depth"), jury overrides, on deck / in the hole, and "N out" for every watched lifter. Each result stays on the card for 3 seconds with its lights flashing before the next lifter comes up |
| **Order** | Full lifting order (weight → lot, round by round, flight by flight) with lifters-out positions, plus a scoreboard of every attempt, totals, places and Best Lifter points |
| **Watch** | Your lifter (lifters out, next attempt, wait estimate, QT progress, Best Lifter chance) and rivals: the deadlift (or bench + deadlift) needed to pass each one. Ties go to the lighter lifter |
| **Best** | Best Lifter race by the meet's formula (DOTS, IPF GL points, or % of world record for the Sheffield): each lifter's forecast, range (banked → every attempt good), win chance and status (clinched / leading / in the running / long shot / out of reach), plus the total each contender needs to pass the favourite. Split by gender, and by raw / equipped when a meet has both |
| **Teams** | Team points in the meet (12-9-8-…), and a directory of 293 teams seen on LiftingCast (LSU Powerlifting, Team Challenge, Flexx Training Systems, …) |
| **QTs** | USAPL 2027 Nationals (open / junior / teen / youth / masters, raw and equipped), Collegiate Nationals (team-roster and independent), High School, Regionals, Bench & special nationals. Powerlifting America Age Division, Collegiate and Bench Nationals. Can be set as the target for watched lifters |
| **Lock screen** | Android home / lock-screen widget + ongoing notification (foreground service keeps polling while locked). iOS lock-screen widget + Live Activity. An in-app preview shows both |

The lifter sheet adds every attempt with lights and card reasons, an attempt
chart, Best Lifter points, the forecast (total, range, bomb risk), the
scouted OpenPowerlifting history, the QT gap and an OpenPowerlifting lookup
(with **Use … for the forecast** to link the right lifter by hand).

### Results that stay readable

Scoring tables move to the next lifter the moment a result is saved, so the
lights used to vanish before the cards could be read. Now the decided
attempt stays on the platform card for **3 seconds** (`MeetController.resultHold`):
its three lights flash, the GOOD LIFT / NO LIFT banner lists each card's
reason, a bar counts down, and "Next: …" names who is up (the cards below
shift to UP NEXT / ON DECK). The hold ends early if the next attempt's first
light comes in, so it never hides new lights. Lights seen live are kept for
results saved without them.

### Verification

The line under the header on the Live tab (and the sheet it opens) shows how
far the results on screen can be trusted:

- **LiftingCast checked every second**: besides the live long poll, the app
  asks LiftingCast every second for anything changed since the last update it
  has (`_changes?since=…`). With nothing new the answer is a few bytes, and a
  live connection that stalls silently (common on mobile networks) costs at
  most a second. The line under the header turns yellow if LiftingCast stops
  answering for 5 seconds.
- **Full LiftingCast check**: every minute the whole meet is downloaded again
  and compared with what the app has, by CouchDB revision. Missed updates are
  applied and counted; older revisions never overwrite newer ones, whichever
  path delivers them. (Not every second: a full download is 0.1–1.5 MB per
  meet.)
- **Scoring checks** (`lib/engine/scoring_checks.dart`): a saved result that
  disagrees with its lights (unless the jury overturned it), a card on a white
  light, an attempt lower than the one before, a weight that cannot be loaded,
  a bodyweight over its class. Warnings also show on the held result and in
  the lifter sheet.
- **OpenPowerlifting cross-check** (`lib/data/opl_cross_check.dart`): an
  independent record entered from the official results. Compares every
  lifter's best lifts and total; lifters whose lifts match under another name
  are paired ("listed as … on OpenPowerlifting"). Checked on the 2026 USAPL MD
  Death by Iron: 56 of 56 lifters match.

That check found a real bug: LiftWatch used the class a lifter declared at
entry, but the weigh-in decides the class (OpenPowerlifting lists a lifter who
declared 82.5 and weighed 86.1 in the 90s). Classes now come from bodyweight
once lifters have weighed in, which also fixes places, rivals and QTs.

Other live sources: IPF and EPF championships publish live scoresheets on
[goodlift.info](https://goodlift.info/live.php) (20 s to 1 min behind); USAPL
and Powerlifting America publish official results on their Lifting Database
after a meet. Neither is read yet: GoodLift had no event running to test
against, and the Sheffield and US meets run on LiftingCast.

### Multi-day meets, sessions and flights

LiftingCast runs a multi-day meet one of two ways, and both are handled:

- **One LiftingCast meet per day** ("IPL World Championship Day 1 / Day 2 /
  Day 3", "Texas Collegiate State Championships" + "… - Day 2"): the list shows
  one row ("3 DAYS · Nov 20–22") and opens every day as **one meet**
  (`lib/state/multi_day_feed.dart`). Lifters are tagged with their day and
  platforms are named "Day 2 · Platform 1", so Best Lifter, team points, rivals
  and head to head cover the whole event. Today's day is followed live (with
  the every-second check); the other days are re-checked every 30 s. The ⋮ menu
  replays any single day.
- **One LiftingCast meet spanning days** (Atlanta Open 2026: Saturday sessions
  1 and Primetime, Sunday sessions 3 and 4, but dated Saturday only):
  LiftingCast stores no dates per session, so the days and each session's
  start time are read from the meet's published schedule
  (`lib/data/meet_schedule.dart`). Recent meets in the list are looked up once
  each, so a two-day meet stays under **Today** on its second day.

A multi-day meet is "today" on every one of its days. Sessions and flights:

- The platform card and the Order headers show "Day 2 · Session 4 · Flight A"
  (or "Session 3 · Flight B", or the schedule's own name, e.g. "Primetime").
- A lifter whose next attempt is in a later session or on a later day shows
  **SESSION 4 · Starts Sun 2:00 PM** (or "After session 3") instead of a
  lifters-out count that would run across the break.
- With nothing lifting, a multi-day meet opens on today's platforms.

### Best Lifter formulas

Each meet is scored the way it is decided (`ScoringFormulaX.forMeet`), and the
Roster sheet can switch formula:

- **DOTS**: USAPL, USPA and most other meets
- **IPF GL points**: IPF meets and affiliates (Powerlifting America, …)
- **% of world record**: the Sheffield. Each total is divided by the IPF
  classic world record total for the lifter's class, read from the meet's
  own LiftingCast record table (`crecords`). Before weigh-ins the class comes
  from the lifter's latest meet on OpenPowerlifting

### Head to head (for handlers)

**Compare head to head** (Watch tab, any rival, any lifter sheet, the lifter on
the platform, or a Best Lifter row) puts your lifter against anyone in the meet:

- One big number: the weight you need on your next lift to beat them, for
  placing (total, tie to the lighter lifter) or Best Lifter (the meet's
  formula). Before anyone declares, it starts from their forecast
- Four cases for the other lifter: **Banked** (every attempt left misses),
  **Declared** (they make what is on their card), **Forecast** (likely finish)
  and **Max** (every attempt left is good)
- Whether your declared attempt is enough, how big the jump is, and this
  meet's make rate for that attempt
- Who lifts first, so you know who can react to whom
- A what-if stepper: dial in a weight and see WIN / LOSE against all four cases

### How forecasts work

`lib/engine/forecast.dart`. Declared attempts are used as they are. Attempts
not declared yet follow the meet's own make rate for that lift and attempt
number and its usual jump after a good lift (repeat the weight after a miss),
blended with typical meet numbers until enough attempts are in. Every branch
of the remaining attempts is counted (at most 2⁹ per lifter), so the forecast
is exact for that model, with no random sampling. Attempts the lifting order
has moved past are forfeited. Win chances come from one sweep over every
outcome score and add up to 100%.

Before a meet starts (no openers, no weigh-in), scouted lifters forecast from
their OpenPowerlifting history: each opener starts at 91% of their best lift
from the two years before the meet, and bodyweight comes from their latest
meet. Declared attempts and weigh-ins replace those estimates as they come in.

### Rosters and scouting

Meets that have not started rarely have more than names on LiftingCast (the
Sheffield V has its 24 lifters with no classes, bodyweights or openers).
LiftWatch scouts each name on OpenPowerlifting
(`lib/data/roster_scout.dart`):

- One request per lifter for their public profile page, `/u/{username}`. A name
  several lifters share opens OpenPowerlifting's disambiguation page; the one
  of the right sex with the latest meet is used and the row warns
  "⚠ 2 share this name". Nicknames are tried too: "Mike Slabic" is
  **Michael Slabic**, "Will Ball" is **William Ball**
- Best squat, bench, deadlift and total from the two years before the meet
  (same equipment first), class and bodyweight from the latest meet
- Rosters of up to 40 lifters are scouted as soon as they open; bigger meets
  scout watched lifters, or everyone with **Scout all**
- Results are cached on the device for 3 days (public results only)

Sheffield V: 22 of 24 found. Aimene Nouari is not on OpenPowerlifting under
that name, and Kjell Bakkelund is listed as "Kjell Egil Bakkelund": link them
by hand from the lifter sheet's lookup.

**Not on LiftingCast at all?** "Scout a roster" (start screen) or **Add from a
list or link** (Roster sheet) takes a pasted line-up (one lifter per line, with
optional class, sex and team: `Will Ball, 93, M, USA`, `Cranon Worford 76kg`,
CSV with a Name column) or a link to a page or CSV with the line-up, and opens
it as a roster with the same scouting, forecasts, Best Lifter race and head to
head. PDFs are not read: copy the names and paste them.

UI libraries used: `flutter_animate`, `mesh_gradient`, `google_nav_bar`,
`toastification`, `flutter_slidable`, `confetti`, `skeletonizer`, `fl_chart`.

## Data sources

| Source | How |
|---|---|
| LiftingCast meet list | `GET https://liftingcast.com/api/meets` |
| LiftingCast live meet | Public read-only CouchDB `https://couchdb.liftingcast.com/{meetId}_readonly`: `_all_docs?include_docs=true`, then the `_changes?feed=longpoll` feed, a `_changes?since=` check every second and a full re-check every minute (lib/state/meet_feed.dart). Undocumented, so it is isolated in `lib/data/liftingcast_*.dart` |
| OpenPowerlifting meets | `assets/opl_meets.tsv`: every meet since 2016 (40,986 at the 2026-11-14 export), built by `tool/build_meet_index.py` from the public-domain [bulk CSV](https://openpowerlifting.gitlab.io/opl-csv/bulk-csv.html). Topped up from `/mlist` (latest meets) every 6 hours. Meet pages `/m/{fed}/{id}/by-division` for results and attempts, found from `/mlist/{fed}/{year}` |
| OpenPowerlifting lifters | Profile pages `/u/{username}` for scouting. The manual lookup tries the profile page first, then the site search (`/api/search/rankings`, `/api/rankings`, `/api/liftercsv`). No CORS, so the web build goes through the `/opl` proxy in `tool/serve_web.mjs` |
| Roster links | Fetched directly on Android / iOS; the web build goes through `/fetch?url=` in `tool/serve_web.mjs` (answered only for requests from the same machine) |
| USAPL qualifying totals | The Google Sheet embedded on usapowerlifting.com/national-qualifying-totals, as CSV. A snapshot is bundled (`assets/usapl_qt_snapshot.csv`) and **Refresh from USAPL** fetches the live sheet |
| Powerlifting America | Rules from powerlifting-america.com event pages (2026-11-17) |
| Teams | `assets/teams.json`, scanned from 40 recent LiftingCast meets |

Personal fields in LiftingCast documents (birth dates, emails) are ignored.
The demo meet's lifters are fictional.

## Run

```bash
flutter pub get
flutter test
flutter run            # Android / iOS
```

Web with the OpenPowerlifting proxy:

```bash
flutter build web --release
node tool/serve_web.mjs 8790
```

Then open one of:

- `http://localhost:8790/?demo=1`: offline demo meet with fictional lifters
- `http://localhost:8790/?replay=mruu3pp3amjo`: **replay of the 2026 USA Powerlifting
  Collegiate Cup Series – Lafayette (LA-2026-07)** built from its real LiftingCast data
  (88 lifters, 789 attempts, 2 platforms). Add `&from=deadlift` to start at the
  deadlifts and `&speed=2` to run faster
- `http://localhost:8790/?meet=<liftingcast meet id>`: follow a meet live

## Meet list

The start screen lists **every meet of the last decade** in **Today / Past /
Upcoming** tabs with search (name, federation, location), a year picker
(2016 → today) and quick filters (Collegiate, USAPL, Powerlifting America, IPF,
USPA, WRPF):

- **LiftingCast** (live and upcoming meets): refreshed every minute and on
  pull to refresh. Its public list only covers about five weeks back, so every
  list is merged into an archive on the device (SAVED meets stay replayable).
- **OpenPowerlifting** (past meets, tagged OPL): ~41,000 meets since January
  2016 bundled with the app, plus whatever OpenPowerlifting has published
  since, fetched every 6 hours. Meets on both are listed once.

Meets that appeared in the last 24 hours are marked NEW. Any LiftingCast meet
also opens from a pasted link or ID.

To refresh the bundled index, download the bulk CSV and run
`python -I tool/build_meet_index.py openpowerlifting-latest.zip`.

## Replays

Any past LiftingCast meet can be replayed: the **Replay** button on each past
meet, or the menu next to it to start from the bench or deadlift (the UL
Lafayette Collegiate Cup has its own card). `lib/state/replay_feed.dart`
starts from the real openers. On each platform the next lifter is whoever the
lifting-order engine says is up; their real weight, referee decisions, cards and
result are revealed, then their real next attempt is declared. Scorer-PC
timestamps are not used (this meet has 58 results stamped 2024). Checked
against the meet's real timestamps, the replayed order matched on both
platforms except one adjacent pair each. The watchlist starts on a UL
Lafayette lifter and the two rivals who finished closest to them.
Results with no weight (passes and scratches) are skipped, not lifted.
Checked on 30 past meets from the list (1 to 3 platforms, kg and lb, up to
224 lifters, bench-only included): every lifted attempt replayed. A meet
with no results yet says so instead of opening an empty replay.

### Past meets from OpenPowerlifting

Meets older than LiftingCast's list replay from OpenPowerlifting: **Replay**
(or the menu: from bench / deadlift / **Results**) on any OPL meet with
attempts. Results-only meets (marked RESULTS) open their standings by
division. OpenPowerlifting records every attempt (good or missed) but not
flights, platforms, lot numbers or referee lights, so lifters are grouped
into flights of up to 14 by sex, equipment and class (more than 60 lifters
share 2 platforms, more than 160 share 3) and each result shows as three
lights; the meet says so on the Live tab. Checked on 16 real meets
(2018–2026, 8 to 159 lifters, the four Sheffield editions, US, Chinese,
Norwegian and Romanian federations): every attempt replayed.

- **Android:** `flutter build apk --debug`. Add the **LiftWatch** widget from the
  widget picker. The ongoing notification appears once you pick "My lifter".
- **iOS:** add the widget extension once in Xcode, following
  [docs/ios-widget-setup.md](docs/ios-widget-setup.md).

## Layout

```
lib/models      meet model, referee card rules
lib/engine      lifting order / lifters out, scoring (totals, places, DOTS, GL, % of WR,
                needed-to-beat), forecast (Best Lifter race), head to head
lib/data        LiftingCast client + mapper, meet directory (LiftingCast + OpenPowerlifting,
                auto-refresh + archive), OpenPowerlifting meets and lifters, roster
                scouting and import, qualifying totals, demo simulator
assets/opl_meets.tsv   OpenPowerlifting meet index since 2016 (tool/build_meet_index.py)
lib/state       MeetController, live feeds
lib/lockscreen  widget snapshot + Android/iOS bridge
lib/ui          screens
android/…/LiftWatchWidgetProvider.kt   Android widget
ios/LiftWatchWidget/                   WidgetKit widget + Live Activity
tool/serve_web.mjs, tool/video/        web server and demo-video scripts
```
