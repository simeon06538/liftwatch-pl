import 'package:flutter/material.dart';

import 'app.dart';

import '../models/card_rules.dart';
import '../models/meet_models.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

/// Reference for the referee light and card system.
void showRulesSheet(BuildContext context) {
  // Card meanings are the IPF rules; a meet of another federation says so.
  final federation = MeetScope.read(context).meet?.federation ?? '';
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text(tr('Lights & cards'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(
            tr(
              'Three referees (left, head, right) judge every attempt. A white light is a good lift, a red light is a no lift. Two or more whites make the attempt good. Every red light comes with a card that names the reason. The jury can overturn a decision.',
            ),
            style: TextStyle(color: LW.text2),
          ),
          if (federation.isNotEmpty && !CardRules.usesIpfCards(federation)) ...[
            const SizedBox(height: 8),
            Text(
              tr('{0} may not judge with these cards. The meanings below are the IPF rules, shown for reference.', [federation]),
              style: TextStyle(color: LW.yellow, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _Legend(good: true, text: tr('Good lift')),
              _Legend(good: false, text: tr('No lift')),
            ],
          ),
          for (final lift in Lift.values) ...[
            SectionTitle(lift.label),
            for (final card in CardColor.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Glass(
                  padding: const EdgeInsets.all(12),
                  radius: 14,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 10),
                        child: CardChip(card: card, width: 14, height: 20),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              CardRules.colorName(card),
                              style: TextStyle(color: LW.card(card), fontWeight: FontWeight.w800),
                            ),
                            for (final r in CardRules.reasons[lift]![card]!) Text('• ${tr(r)}', style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 8),
          Text(
            tr('Summarised from the IPF Technical Rules, which USAPL and Powerlifting America also use.'),
            style: TextStyle(color: LW.text3, fontSize: 11.5),
          ),
        ],
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.good, required this.text});
  final bool good;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      RefLight(decision: RefDecision(good: good), size: 36),
      const SizedBox(height: 6),
      Text(text, style: TextStyle(color: LW.text2)),
    ],
  );
}
