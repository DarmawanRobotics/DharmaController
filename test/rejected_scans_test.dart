import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/screens/drive/rejected_scans.dart';
import 'package:flutter_test/flutter_test.dart';

final _t0 = DateTime(2026, 12, 9, 10);

DateTime _at(int seconds) => _t0.add(Duration(seconds: seconds));

MappingState _mall(int? rejected, [String site = 'mall_b']) =>
    MappingState(site: site, scans: 100, rejected: rejected);

void main() {
  test('a rise is news for five seconds, then the count is calm again', () {
    final scans = RejectedScans()..see(_mall(0), _at(0));
    expect(scans.recent(_at(0)), isFalse);
    scans.see(_mall(2), _at(10));
    expect(scans.recent(_at(10)), isTrue);
    expect(scans.recent(_at(14)), isTrue);
    scans.see(_mall(2), _at(14)); // the same count again is no news
    expect(scans.recent(_at(15)), isFalse);
    scans.see(_mall(3), _at(20)); // another rise starts over
    expect(scans.recent(_at(24)), isTrue);
  });

  test('the count a mapping has when first seen is not news', () {
    final scans = RejectedScans()..see(_mall(40), _at(0)); // connected while it maps
    expect(scans.recent(_at(0)), isFalse);
    scans.see(_mall(null), _at(1)); // a state without the figure changes nothing
    scans.see(_mall(40), _at(2));
    expect(scans.recent(_at(2)), isFalse);
  });

  test('another mapping, no mapping or a new link starts from its own count', () {
    final scans = RejectedScans()
      ..see(_mall(5), _at(0))
      ..see(_mall(8), _at(1));
    expect(scans.recent(_at(1)), isTrue);
    scans.see(_mall(9, 'mall_c'), _at(2)); // another site mapped: its count is its own
    expect(scans.recent(_at(2)), isFalse);
    scans
      ..see(null, _at(3))
      ..see(_mall(1, 'mall_c'), _at(4));
    expect(scans.recent(_at(4)), isFalse);
    scans
      ..reset()
      ..see(_mall(30, 'mall_c'), _at(5));
    expect(scans.recent(_at(5)), isFalse);
  });
}
