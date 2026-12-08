import 'package:flutter/foundation.dart';
import 'package:flutter_teleop/widgets/build_probe.dart';
import 'package:flutter_teleop/widgets/select.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/state_pusher.dart';

void main() {
  test('Selected notifies only when its part changes, and lets go of the source', () {
    final source = ValueNotifier<(int, String)>((1, 'a'));
    final part = Selected(source, () => source.value.$2);
    var heard = 0;
    part.addListener(() => heard++);

    source.value = (2, 'a'); // another field: nothing
    expect(heard, 0);
    source.value = (3, 'b');
    expect((heard, part.value), (1, 'b'));

    part.dispose();
    source.value = (4, 'c');
    expect(heard, 1);
    source.dispose();
  });

  test('a record of fields compares by value', () {
    final client = PushClient();
    addTearDown(client.dispose);
    final part = Selected(client, () => (client.state.mode, client.state.recording));
    addTearDown(part.dispose);
    var heard = 0;
    part.addListener(() => heard++);
    push(client, {'mode': 'remote'}, 10); // the pose moves, the mode changes once
    expect(heard, 1);
    push(client, {'mode': 'remote', 'recording': true}, 3);
    expect(heard, 2);
  });

  test('the build probe counts in tests (debug), and forgets on reset', () {
    BuildProbe.reset();
    BuildProbe.hit('x');
    BuildProbe.hit('x');
    expect(BuildProbe.count('x'), 2);
    expect(BuildProbe.count('y'), 0);
    BuildProbe.reset();
    expect(BuildProbe.count('x'), 0);
  });
}
