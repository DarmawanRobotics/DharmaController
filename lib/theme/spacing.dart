/// Room between things, one scale for every screen: [xs] inside a control, [s] between the parts
/// of a row, [m] between rows, [l] around a page's body, [xl] and [xxl] between groups.
abstract final class Gap {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// How big a control is, at least: [min] for anything tapped (Android's 48 dp), [glove] for what
/// is pressed while driving or with gloves on (a page's main button, a dialog's answers, a row).
abstract final class Hit {
  static const min = 48.0;
  static const glove = 56.0;
}
