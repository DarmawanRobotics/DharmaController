import 'dart:async';

import 'package:flutter/foundation.dart';

/// The field view's `why` as the field banner shows it, under the state: it changes at most once
/// [every], and the latest text goes when that time ends. The robot's own English, a diagnostic.
class FieldWhy extends ChangeNotifier {
  FieldWhy({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const every = Duration(seconds: 1);

  final DateTime Function() _now;

  /// The text shown now; null for none.
  String? get shown => _shown;
  String? _shown;

  String? _next;
  DateTime? _changed;
  Timer? _timer;

  /// The field view's `why` now (null: none).
  void see(String? why) {
    _next = why;
    if (why == _shown) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return; // the latest goes when it ends
    final changed = _changed;
    final wait = changed == null ? Duration.zero : every - _now().difference(changed);
    if (wait <= Duration.zero) {
      _show();
    } else {
      _timer = Timer(wait, () {
        _timer = null;
        _show();
      });
    }
  }

  void _show() {
    if (_next == _shown) return;
    _shown = _next;
    _changed = _now();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
