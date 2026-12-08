import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/screens/patrol/patrol_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/build_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'patrol_screen_test.dart' show FakeRobot;
import 'support/state_pusher.dart';

/// What the robot says in every state, apart from where it is.
const _state = <String, Object?>{
  'mode': 'auto',
  'nav': 'FOLLOWING',
  'inspection': {
    'on': true,
    'state': 'running',
    'model': 'qwen3-vl:2b-instruct',
    'interval': 0,
    'count': 12,
    'reports': 1,
    'last': {'cat': 'trash', 'reported': true, 'ms': 1800, 'age': 3},
  },
  'people': {'on': true, 'state': 'running', 'count': 3, 'ms': 80, 'backend': 'onnxruntime-cpu'},
};

void main() {
  testWidgets('a state that only moves the robot does not build the patrol page', (tester) async {
    tester.view.physicalSize = const Size(1334, 750);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final client = PushClient()
      ..welcome = Welcome.fromJson({
        'commands': ['inspection_set', 'inspection_models', 'inspection_categories', 'people_set'],
      });
    addTearDown(client.dispose);
    push(client, _state, 1);
    final robot = FakeRobot();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: PatrolScreen(client: client, language: 'en', onRun: robot.run),
      ),
    );
    await tester.pumpAndSettle();

    BuildProbe.reset();
    for (var i = 1; i <= 30; i++) {
      push(client, _state, 1, from: i);
      await tester.pump();
    }
    debugPrint(
      'perf: 30 pose-only states built patrol.page ${BuildProbe.count('patrol.page')} times',
    );
    expect(BuildProbe.count('patrol.page'), 0);

    // what the page shows changed: built once, and it shows
    final inspection = {...(_state['inspection']! as Map<String, Object?>), 'count': 13};
    push(client, {..._state, 'inspection': inspection}, 1, from: 31);
    await tester.pump();
    expect(BuildProbe.count('patrol.page'), 1);
    expect(find.textContaining('13'), findsWidgets);

    // the last finding's age, a second later
    final older = {
      ...inspection,
      'last': {'cat': 'trash', 'reported': true, 'ms': 1800, 'age': 4},
    };
    push(client, {..._state, 'inspection': older}, 1, from: 32);
    await tester.pump();
    expect(BuildProbe.count('patrol.page'), 2);

    // the person detection stops
    push(
      client,
      {
        ..._state,
        'inspection': older,
        'people': {'on': false, 'state': 'off'},
      },
      1,
      from: 33,
    );
    await tester.pump();
    expect(BuildProbe.count('patrol.page'), 3);
  });
}
