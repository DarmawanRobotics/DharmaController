/// Counts the builds of the widgets that are measured, so a test can tell which parts of a screen
/// a change rebuilt. The count lives inside an assert: a release build does not count at all.
abstract final class BuildProbe {
  static final _hits = <String, int>{};

  /// [name] was built once more; called at the top of a measured build.
  static void hit(String name) {
    assert(() {
      _hits[name] = (_hits[name] ?? 0) + 1;
      return true;
    }());
  }

  /// How often [name] was built since the last [reset] (0 in a release build).
  static int count(String name) => _hits[name] ?? 0;

  /// Forgets every count.
  static void reset() => _hits.clear();
}
