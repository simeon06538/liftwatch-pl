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
| **Live** | Lifter on the platform, bar weight and plate loading, clock, left / head / right lights with cards and the reason ("Red card: Depth"), jury overrides, on deck / in the hole, and "N out" for every watched lifter |
| **Order** | Full lifting order (weight → lot, round by round, flight by flight) with lifters-out positions, plus a scoreboard of every attempt, totals, places and DOTS |
| **Watch** | Your lifter (lifters out, next attempt, wait estimate, QT progress, Best Lifter chance) and rivals: the deadlift (or bench + deadlift) needed to pass each one. Ties go to the lighter lifter |
| **Best** | Best Lifter race by DOTS: each lifter's forecast, range (banked → every attempt good), win chance and status (clinched / leading / in the running / long shot / out of reach), plus the total each contender needs to pass the favourite. Split by gender, and by raw / equipped when a meet has both |
| **Teams** | Team points in the meet (12-9-8-…), and a directory of 293 teams seen on LiftingCast (LSU Powerlifting, Team Challenge, Flexx Training Systems, …) |
| **QTs** | USAPL 2027 Nationals (open / junior / teen / youth / masters, raw and equipped), Collegiate Nationals (team-roster and independent), High School, Regionals, Bench & special nationals. Powerlifting America Age Division, Collegiate and Bench Nationals. Can be set as the target for watched lifters |
| **Lock screen** | Android home / lock-screen widget + ongoing notification (foreground service keeps polling while locked). iOS lock-screen widget + Live Activity. An in-app preview shows both |

The lifter sheet adds every attempt with lights and card reasons, an attempt
chart, DOTS, the forecast (total, range, bomb risk), the QT gap and an
OpenPowerlifting lookup.

### Head to head (for handlers)

**Compare head to head** (Watch tab, any rival, any lifter sheet, the lifter on
the platform, or a Best Lifter row) puts your lifter against anyone in the meet:

- One big number: the weight you need on your next lift to beat them, for
  placing (total, tie to the lighter lifter) or Best Lifter (DOTS)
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

UI libraries used: `flutter_animate`, `mesh_gradient`, `google_nav_bar`,
`toastification`, `flutter_slidable`, `confetti`, `skeletonizer`, `fl_chart`.

## Data sources

| Source | How |
|---|---|
| LiftingCast meet list | `GET https://liftingcast.com/api/meets` |
| LiftingCast live meet | Public read-only CouchDB `https://couchdb.liftingcast.com/{meetId}_readonly`: `_all_docs?include_docs=true`, then the `_changes?feed=longpoll` feed (lib/state/meet_feed.dart). Undocumented, so it is isolated in `lib/data/liftingcast_*.dart` |
| OpenPowerlifting | `/api/search/rankings`, `/api/rankings`, `/api/liftercsv/{username}`. No CORS, so the web build goes through the `/opl` proxy in `tool/serve_web.mjs` |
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

The start screen lists every LiftingCast meet in **Today / Past / Upcoming**
tabs with search and quick filters (Collegiate, USAPL, Powerlifting America,
USPA, WRPF). It refreshes from LiftingCast every minute (and on pull to
refresh) and marks meets that appeared in the last 24 hours as NEW.
LiftingCast's public list only covers about the last five weeks plus upcoming
meets, so every list is merged into an archive saved on the device: meets
that drop off LiftingCast stay listed (SAVED) and replayable, and the list
still shows when offline. Older meets open from a pasted link or ID.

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

- **Android:** `flutter build apk --debug`. Add the **LiftWatch** widget from the
  widget picker. The ongoing notification appears once you pick "My lifter".
- **iOS:** add the widget extension once in Xcode, following
  [docs/ios-widget-setup.md](docs/ios-widget-setup.md).

## Layout

```
lib/models      meet model, referee card rules
lib/engine      lifting order / lifters out, scoring (totals, places, DOTS, needed-to-beat),
                forecast (Best Lifter race), head to head
lib/data        LiftingCast client + mapper, meet directory (auto-refresh + archive),
                OpenPowerlifting, qualifying totals, demo simulator
lib/state       MeetController, live feeds
lib/lockscreen  widget snapshot + Android/iOS bridge
lib/ui          screens
android/…/LiftWatchWidgetProvider.kt   Android widget
ios/LiftWatchWidget/                   WidgetKit widget + Live Activity
tool/serve_web.mjs, tool/video/        web server and demo-video scripts
```
