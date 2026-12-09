# Security policy

## Reporting a vulnerability

Please report security problems privately, not in a public issue:
**Security › Advisories › Report a vulnerability** on this repository
(https://github.com/simeon06538/liftwatch-pl/security/advisories/new).

Include what you found, how to reproduce it, and what an attacker could do
with it. You will get a reply within a week. Please give a fix time to ship
before you publish details.

## What is in scope

- The LiftWatch app (`lib/`, `ios/`, `android/`).
- Handling of data from LiftingCast, OpenPowerlifting and imported rosters:
  anything that can crash a meet, disguise a lifter or change what the app
  shows.
- The developer tools in `tool/` (for example the web preview server).

LiftingCast, OpenPowerlifting and other services the app reads from are
outside this project; report problems in them to their owners.

## How the project protects itself

- No secrets in the repository: sign-in client ids are passed at build time
  (`--dart-define`), and there are no API keys.
- Outside data is read by type, never cast, and text is cleaned of control
  and hidden text-direction characters (`lib/data/safe_text.dart`), with
  tests that throw malformed documents at the parser
  (`test/hostile_data_test.dart`).
- CI runs analysis, every test and the translation check on each push, with
  actions pinned to commit hashes; Dependabot proposes dependency updates.
