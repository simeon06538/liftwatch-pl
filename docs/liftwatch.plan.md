# Implementation Plan: LiftWatch — Live Powerlifting Meet Tracker

**Planner**: ECC `/plan` + `planner` agent format (ECC v2.2.3)
**Complexity**: HIGH
**Target**: new Flutter app in `liftwatch/` (Android + iOS + web emulation)

## Overview
LiftWatch follows a powerlifting meet live: every attempt, all three referee lights,
the red / blue / yellow failure cards, the platform clock and the lifting order.
You pick lifters to watch; the app shows how many lifters out each one is, what
total they need to beat a rival or hit a national qualifying total, and mirrors the
key numbers onto the lock screen.

## Requirements Restatement
- Track the whole sport: lifts (squat / bench / deadlift), attempts 1–3 (+4th for records), weights, good / no lift, three refs (left, head, right), white / red lights, red / blue / yellow cards with the reason, jury overrides, clock, flights, sessions, platforms, lot numbers, bodyweights, divisions, weight classes, places and team points.
- **Lifters out**: for any watched lifter, the number of attempts before they are on the platform (0 = lifting, 1 = on deck, 2 = in the hole) plus a time estimate. Shown in the app **and** on the lock-screen widget.
- **Watchlist / rivals**: select specific lifters; show the attempt each needs to pass a rival (bodyweight tie-break, 2.5 kg increments).
- **Live updates** from LiftingCast; lifter history from OpenPowerlifting; national qualifying totals from USAPL / Powerlifting America.
- **Teams** list pulled from LiftingCast (e.g. Team Challenge, Flexx Training Systems, LSU Powerlifting).
- **Lock screen**: Android home widget + lock-screen ongoing notification (foreground service keeps polling while locked); iOS lock-screen widget + Live Activity.
- Use the "unique" UI libraries where they fit; works offline with a simulated meet; web emulation in chat; 10–20 s MP4 demo.

## Research Findings (verified 2026-11-17)
| Source | Access | Notes |
|---|---|---|
| LiftingCast meet list | `GET liftingcast.com/api/meets` | public JSON `{docs:[{_id,name,date}]}` |
| LiftingCast live meet | CouchDB `couchdb.liftingcast.com/{meetId}_readonly` | `_all_docs?include_docs=true`, live via `_changes?feed=longpoll`; CORS open |
| Doc prefixes | `m` meet, `p` platform, `r` ref, `d` division, `l` lifter, `a` attempt | refs: `decision` + `cards{red,blue,yellow}`; attempts: `weight,result,decisions{left,head,right}`, `juryOverride` |
| OpenPowerlifting | `/api/search/rankings?q=`, `/api/rankings?start=&end=`, `/api/liftercsv/{user}` | JSON / CSV, **no CORS** → web needs a dev proxy |
| USAPL QTs | published Google Sheet (CSV export) | 2027 Nationals (Open/Junior/Teen/Youth/Masters, Raw + Equipped), Collegiate (team-roster + independent, 6/18/26), High School (7/6/26), 2026 Regionals |
| Powerlifting America | event pages | Age Division Nationals: 75 kg total; Collegiate: no QT; Bench Nationals: 25 kg bench |
| Teams | scanned 40 recent LiftingCast meets | 301 teams incl. LSU Powerlifting, Team Challenge, Flexx Training Systems |

## Architecture

```mermaid
flowchart LR
  subgraph Sources
    LC[LiftingCast CouchDB<br/>_all_docs + _changes]
    SIM[Offline meet simulator]
    OPL[OpenPowerlifting API]
    QT[USAPL sheet + PA pages<br/>bundled snapshot]
  end
  LC --> MAP[LiftingCast mapper]
  SIM --> CTRL
  MAP --> CTRL[MeetController<br/>ChangeNotifier]
  CTRL --> ENG[Engine: lifting order,<br/>lifters out, places,<br/>needed-to-beat, QT gap]
  ENG --> UI[Screens: Live · Order ·<br/>Watch · Teams · QTs]
  ENG --> SNAP[WidgetSnapshot]
  SNAP --> AW[Android widget +<br/>lock-screen notification]
  SNAP --> IW[iOS lock widget +<br/>Live Activity]
  SNAP --> PREV[In-app lock-screen preview]
  OPL --> UI
  QT --> ENG
```

## Patterns to Mirror
| Category | Source | Pattern |
|---|---|---|
| Naming | `lib/main.dart:7` | `UpperCamel` widgets, `_private` state, `const` constructors |
| State | `lib/main.dart:41` | `StatefulWidget` + `setState`; scale up with a `ChangeNotifier` controller (no new state library) |
| Theme | `lib/main.dart:14` | Material 3 `ThemeData(useMaterial3: true, colorSchemeSeed: …)` |
| Tests | `test/widget_test.dart` | `flutter_test` widget tests; add pure-Dart unit tests for the engine |
| Networking / errors | — | **No existing pattern** — new: typed clients returning results, errors surfaced as toasts, offline fallback |

## Implementation Steps

### Phase 1: Domain + engine (pure Dart, fully unit-tested)
1. **Models** (File: `liftwatch/lib/models/meet_models.dart`)
   - Action: `Lift`, `RefPosition`, `CardColor`, `RefDecision`, `Attempt`, `Lifter`, `Division`, `Platform`, `MeetState`.
   - Why: one shape for simulator + LiftingCast. Risk: Low
2. **Referee rules** (File: `liftwatch/lib/models/card_rules.dart`)
   - Action: per-lift meaning of red / blue / yellow cards (IPF/USAPL technical rules). Risk: Low
3. **Lifting order + lifters out** (File: `liftwatch/lib/engine/lifting_order.dart`)
   - Action: queue per session → lift → flight → round, sorted by weight then lot; `liftersOut(lifterId)` with `~` when based on undeclared weights; minute estimate.
   - Dependencies: 1. Risk: Medium
4. **Scoring** (File: `liftwatch/lib/engine/scoring.dart`)
   - Action: best lifts, subtotal, total, places per division/class, team points (12-9-8-7-6-5-4-3-2-1), DOTS, `neededToBeat(me, rival)`, `qtGap`. Risk: Medium

### Phase 2: Data sources
5. **Offline simulator** (File: `liftwatch/lib/data/demo_meet.dart`) — fictional lifters, timed attempts, random lights/cards, declarations. Risk: Low
6. **LiftingCast client + mapper** (Files: `liftwatch/lib/data/liftingcast_client.dart`, `liftingcast_mapper.dart`) — meet list, full load, long-poll `_changes`, reconnect/backoff. Risk: High (undocumented API)
7. **OpenPowerlifting client** (File: `liftwatch/lib/data/openpowerlifting_client.dart`) — search → username → CSV history, best total; proxy base URL on web. Risk: Medium
8. **Qualifying totals** (Files: `liftwatch/assets/qualifying_totals.json`, `liftwatch/lib/data/qualifying_totals.dart`) — bundled snapshot + live refresh from the USAPL sheet CSV. Risk: Low
9. **Team directory** (File: `liftwatch/assets/teams.json`) — 301 LiftingCast teams + live meet teams. Risk: Low

### Phase 3: UI (dark glass theme)
10. **Shell + theme** (File: `liftwatch/lib/main.dart`, `lib/ui/theme.dart`) — `mesh_gradient` background, glass cards, `google_nav_bar`, `flutter_animate`, `toastification`. Risk: Low
11. **Live screen** (File: `lib/ui/live_screen.dart`) — current lifter, bar loading, clock, animated 3 lights + cards, on deck / in the hole, watched lifters' "N out" strip. Risk: Medium
12. **Order + scoreboard** (File: `lib/ui/order_screen.dart`) — flight order with lifters-out badges, attempt grid. Risk: Low
13. **Watchlist** (File: `lib/ui/watch_screen.dart`) — `flutter_slidable`, primary lifter, rival "needs X kg", QT gap, `confetti` on a QT hit. Risk: Low
14. **Lifter detail** (File: `lib/ui/lifter_sheet.dart`) — attempts with lights/cards, OPL history. Risk: Low
15. **Teams + QTs + rules** (Files: `lib/ui/teams_screen.dart`, `qt_screen.dart`, `rules_screen.dart`). Risk: Low

### Phase 4: Lock screen
16. **WidgetSnapshot + bridge** (File: `lib/lockscreen/widget_bridge.dart`) — `home_widget` data, Android ongoing notification + foreground service. Risk: Medium
17. **Android widget** (Files: `android/app/src/main/kotlin/.../LiftWatchWidgetProvider.kt`, `res/layout/liftwatch_widget.xml`, `res/xml/liftwatch_widget_info.xml`). Risk: Medium
18. **iOS widget + Live Activity** (Files: `ios/LiftWatchWidget/*.swift`, `docs/ios-widget-setup.md`). Risk: High (cannot compile on Windows)
19. **In-app lock-screen preview** (File: `lib/ui/lock_preview_screen.dart`) — renders the same snapshot for the web emulation. Risk: Low

### Phase 5: Verify + deliver
20. Unit/widget tests, `flutter analyze`, web build served by a local proxy (`.claude/liftwatch/serve.mjs`), Android debug APK build, 10–20 s MP4 via Playwright → `Downloads/liftwatch-demo.mp4`.

## Testing Strategy
- Unit: lifting order (ties by lot, round progression, multiple flights), lifters out, needed-to-beat (bodyweight tie-break), QT gap, LiftingCast mapper (fixture docs), QT CSV parser.
- Widget: Live screen renders lights/cards; watchlist toggling.
- E2E: web build driven by Playwright (demo recording doubles as a smoke test).

## Risks & Mitigations
- **HIGH — LiftingCast API is undocumented** → isolate in mapper, offline simulator fallback, clear "not connected" state.
- **HIGH — iOS extension can't be built on Windows** → ship Swift sources + Xcode steps; Android path is compiled and verified.
- **MEDIUM — OpenPowerlifting has no CORS** → local proxy for web; direct on mobile; cache results.
- **MEDIUM — Android phones have no lock-screen widgets** → ongoing public notification + foreground service; home widget for the home screen.
- **MEDIUM — future attempt weights unknown** → order estimate marked `~`.
- **LOW — personal data in LiftingCast docs (birthdates, emails)** → never stored or shown; demo uses fictional lifters.

## Success Criteria
- [ ] Attempts, 3 lights, red/blue/yellow cards (with reasons), jury overrides tracked
- [ ] "N lifters out" in app and on the lock-screen surfaces
- [ ] Watchlist + rival "needed to beat" + QT gap
- [ ] LiftingCast live, OpenPowerlifting lookup, QTs (USAPL + PA), team list
- [ ] Tests + analyze pass; web emulation in chat; 10–20 s MP4 saved

**WAITING FOR CONFIRMATION**: Proceed with this plan? (Approve in the Plan Canvas, or request changes)
