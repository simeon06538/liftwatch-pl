import 'meet_models.dart';

/// What each referee card means, per lift.
///
/// Summarised from the IPF Technical Rules card system, which USAPL and
/// Powerlifting America referees also use. A red light is always shown with
/// at least one card that names the reason.
class CardRules {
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
        (Lift.squat, CardColor.red) => 'Depth',
        (Lift.squat, CardColor.blue) => 'Lockout / downward movement',
        (Lift.squat, CardColor.yellow) => 'Signals, feet or spotters',
        (Lift.bench, CardColor.red) => 'Bar not to chest',
        (Lift.bench, CardColor.blue) => 'Downward movement / lockout',
        (Lift.bench, CardColor.yellow) => 'Signals, position or heave',
        (Lift.deadlift, CardColor.red) => 'Lockout',
        (Lift.deadlift, CardColor.blue) => 'Downward movement / hitching',
        (Lift.deadlift, CardColor.yellow) => 'Early down / control / feet',
      };

  static String colorName(CardColor card) => switch (card) {
        CardColor.red => 'Red card',
        CardColor.blue => 'Blue card',
        CardColor.yellow => 'Yellow card',
      };
}
