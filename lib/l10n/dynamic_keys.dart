/// Text the app keeps (and compares) in English and translates only where it
/// is shown, with `tr(value)`. Listed so `python tool/l10n.py` sees every
/// key; the app itself never reads this list.
// l10n: keys
const dynamicKeys = [
  // Live feed status (meet_feed.dart, replay_feed.dart, multi_day_feed.dart).
  'Live',
  'Simulated',
  'Replaying',
  'Finished',
  'Offline',
  'Connecting…',
  'Reconnecting…',
  'Loading…',
  'Nothing to replay',
  // What a lifter still needs (Scoring.neededToBeat / neededForQt).
  'deadlift',
  'bench + deadlift',
  'total',
  // Qualifying-total reference data (qualifying_totals.dart).
  'On or after Jan 1, 2026, before the entry deadline',
  'Jan 1, 2026 to the entry deadline',
  'From Jan 1 of the previous year',
  'PA, NAPF, IPF or IPF-affiliate meet on or after Jan 1, 2025',
  'Sub-Junior, Junior, Masters I–IV, Youth',
  'Collegiate (age 17–25)',
  'All age divisions',
  '75 kg total in any weight class. Flights are seeded by qualifying total from the same or a lower class.',
  'No qualifying total. Must be a registered degree-seeking student.',
  '25 kg bench press from any weight class.',
  'All',
  'Open',
  'Junior',
  'Sub-Junior',
  'Teen',
  'Master',
  'Varsity',
  'Team roster',
  'Collegiate',
];
