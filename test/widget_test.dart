import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/demo_meet.dart';
import 'package:liftwatch/engine/lifting_order.dart';
import 'package:liftwatch/lockscreen/widget_snapshot.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('demo meet starts with a lifter on the platform', () {
    final sim = DemoMeetSimulator();
    final order = LiftingOrder.build(sim.state, DemoMeetSimulator.platformId);
    expect(order.current, isNotNull);
    expect(order.current!.lift, Lift.deadlift);
    sim.dispose();
  });

  test('controller watches the demo lifter and feeds the lock screen', () async {
    SharedPreferences.setMockInitialValues({});
    final c = MeetController();
    await c.init();
    await c.openDemo();
    expect(c.primary?.name, 'Maya Thibodeaux');
    expect(c.rivalNeeds, hasLength(2));
    expect(c.qtFor(c.primary!), 405); // 2027 Nationals, women's raw open 70 kg
    final snap = WidgetSnapshot.fromController(c)!;
    expect(snap.lifterName, 'Maya T.');
    expect(snap.out, c.liftersOut(c.primary!));
    expect(snap.lights.length, 3);
    c.dispose();
  });

  testWidgets('lights show white, red and cards', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: LightsRow(decisions: {
          RefPosition.left: RefDecision(good: true),
          RefPosition.head: RefDecision(good: false, cards: {CardColor.blue}),
          RefPosition.right: RefDecision(good: false, cards: {CardColor.red}),
        }),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(RefLight), findsNWidgets(3));
    expect(find.byType(CardChip), findsNWidgets(2));
    expect(find.text('HEAD'), findsOneWidget);
  });
}
