import 'package:flutter/foundation.dart';

/// One part of a listenable that notifies only when that part changes: [pick] reads it from
/// [source] (a record of plain fields compares by value), and a notification of [source] that
/// leaves it as it was goes no further. The telemetry notifies ten times a second; a widget that
/// shows two of its fields listens to a [Selected] of them and is built when they change.
class Selected<T> extends ChangeNotifier implements ValueListenable<T> {
  Selected(this.source, this.pick) : _value = pick() {
    source.addListener(_check);
  }

  final Listenable source;
  final T Function() pick;
  T _value;

  @override
  T get value => _value;

  void _check() {
    final next = pick();
    if (next == _value) return;
    _value = next;
    notifyListeners();
  }

  @override
  void dispose() {
    source.removeListener(_check);
    super.dispose();
  }
}
