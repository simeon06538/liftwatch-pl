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
| **Watch** | Your lifter (lifters out, next attempt, wait estimate, QT progress) and rivals: the deadlift (or bench + deadlift) needed to pass each one. Ties go to the lighter lifter |
| **Teams** | Team points in the meet (12-9-8-…), and a directory of 293 teams seen on LiftingCast (LSU Powerlifting, Team Challenge, Flexx Training Systems, …) |
| **QTs** | USAPL 2027 Nationals (open / junior / teen / youth / masters, raw and equipped), Collegiate Nationals (team-roster and independent), High School, Regionals, Bench & special nationals. Powerlifting America Age Division, Collegiate and Bench Nationals. Can be set as the target for watched lifters |
| **Lock screen** | Android home / lock-screen widget + ongoing notification (foreground service keeps polling while locked). iOS lock-screen widget + Live Activity. An in-app preview shows both |

The lifter sheet adds every attempt with lights and card reasons, an attempt
chart, DOTS, the QT gap and an OpenPowerlifting lookup.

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

## Replays

Any finished LiftingCast meet can be replayed (replay button in the meet list;
the UL Lafayette Collegiate Cup has its own card). `lib/state/replay_feed.dart`
starts from the real openers. On each platform the next lifter is whoever the
lifting-order engine says is up; their real weight, referee decisions, cards and
result are revealed, then their real next attempt is declared. Scorer-PC
timestamps are not used (this meet has 58 results stamped 2024). Checked
against the meet's real timestamps, the replayed order matched on both
platforms except one adjacent pair each. The watchlist starts on a UL
Lafayette lifter and the two rivals who finished closest to them.

- **Android:** `flutter build apk --debug`. Add the **LiftWatch** widget from the
  widget picker. The ongoing notification appears once you pick "My lifter".
- **iOS:** add the widget extension once in Xcode, following
  [docs/ios-widget-setup.md](docs/ios-widget-setup.md).

## Layout

```
lib/models      meet model, referee card rules
lib/engine      lifting order / lifters out, scoring (totals, places, DOTS, needed-to-beat)
lib/data        LiftingCast client + mapper, OpenPowerlifting, qualifying totals, demo simulator
lib/state       MeetController, live feeds
lib/lockscreen  widget snapshot + Android/iOS bridge
lib/ui          screens
android/…/LiftWatchWidgetProvider.kt   Android widget
ios/LiftWatchWidget/                   WidgetKit widget + Live Activity
tool/serve_web.mjs, tool/video/        web server and demo-video scripts
```
