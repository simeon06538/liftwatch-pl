import 'meet_models.dart';

import '../l10n/l10n.dart';
/// What each referee card means, per lift.
///
/// Summarised from the IPF Technical Rules card system, which USAPL and
/// Powerlifting America referees also use. A red light is always shown with
/// at least one card that names the reason.
class CardRules {
  // l10n: keys (shown through tr() in rules_sheet.dart)
  static const Map<Lift, Map<CardColor, List<String>>> reasons = {
    Lift.squat: {
      CardColor.red: [
        'Depth: hip crease not below the top of the knee',
      ],
      CardColor.blue: [
        'No upright, knees-locked position at start or finish',
        'Double bounce or downward movement during the ascent',
      ],
      CardColor.yellow: [
        'Missed a referee signal (start / rack)',
        'Stepped or moved the feet',
        'Spotter contact with the bar or lifter',
        'Elbows or upper arms touched the legs',
        'Dropped or dumped the bar',
      ],
    },
    Lift.bench: {
      CardColor.red: [
        'Bar not lowered to the chest or abdomen, or touched the belt',
      ],
      CardColor.blue: [
        'Downward movement of the bar during the press',
        'Arms not locked out at the finish',
      ],
      CardColor.yellow: [
        'Missed a referee signal (start / press / rack)',
        'Head, shoulders or buttocks left the bench, or feet moved',
        'Heaved or sank the bar after it was motionless',
        'Spotter contact or bar touched the uprights',
      ],
    },
    Lift.deadlift: {
      CardColor.red: [
        'Knees not locked or not standing erect with shoulders back',
      ],
      CardColor.blue: [
        'Downward movement of the bar before lockout',
        'Supported the bar on the thighs (hitching)',
      ],
      CardColor.yellow: [
        'Lowered the bar before the "down" signal',
        'Let the bar fall without control with both hands',
        'Stepped or moved the feet',
      ],
    },
  };

  /// Short headline for a card on a lift, used on chips and toasts.
  static String headline(Lift lift, CardColor card) =>
      switch ((lift, card)) {
        (Lift.squat, CardColor.red) => tr('Depth'),
        (Lift.squat, CardColor.blue) => tr('Lockout / downward movement'),
        (Lift.squat, CardColor.yellow) => tr('Signals, feet or spotters'),
        (Lift.bench, CardColor.red) => tr('Bar not to chest'),
        (Lift.bench, CardColor.blue) => tr('Downward movement / lockout'),
        (Lift.bench, CardColor.yellow) => tr('Signals, position or heave'),
        (Lift.deadlift, CardColor.red) => tr('Lockout'),
        (Lift.deadlift, CardColor.blue) => tr('Downward movement / hitching'),
        (Lift.deadlift, CardColor.yellow) => tr('Early down / control / feet'),
      };

  /// Federations that judge with the IPF card system, where a card's colour
  /// names the reason (USAPL and Powerlifting America use IPF technical
  /// rules). Elsewhere a card may mean something else, so the IPF meaning
  /// is shown as such and never as that meet's official reason.
  static bool usesIpfCards(String federation) => _ipfCards.hasMatch(federation.toUpperCase());

  static final _ipfCards = RegExp(
    r'\b(IPF|USAPL|USA POWERLIFTING|POWERLIFTING AMERICA|AMP|NAPF|EPF|CPU|BRITISH POWERLIFTING|POWERLIFTING AUSTRALIA)\b',
  );

  /// The reason [card] gives on [lift] at a meet of [federation]: the rule
  /// itself under IPF cards, otherwise labelled as the IPF meaning.
  static String reasonIn(String federation, Lift lift, CardColor card) =>
      usesIpfCards(federation) ? headline(lift, card) : tr('{0} (IPF meaning)', [headline(lift, card)]);

  static String colorName(CardColor card) => switch (card) {
        CardColor.red => tr('Red card'),
        CardColor.blue => tr('Blue card'),
        CardColor.yellow => tr('Yellow card'),
      };
}
