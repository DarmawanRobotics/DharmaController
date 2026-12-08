import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A key or switch of the Skydroid handheld that the drive screen acts on.
enum SkydroidKey { a, b, c, d }

/// The Skydroid H12's own sticks, keys and switches (Skydroid's RC SDK, android/app/libs), as
/// channel values about 1050..1950 with 1500 in the middle. The H12 sends them over its radio,
/// not as a gamepad, so only the SDK reads them; a build without it reports [available] false.
class SkydroidInput extends ChangeNotifier {
  SkydroidInput({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('robot/skydroid'),
      _events = events ?? const EventChannel('robot/skydroid/channels');

  static const center = 1500.0;
  static const span = 450.0; // 1050..1950
  static const pressedAbove = 1700; // a key down reads about 1950

  /// The keys on the channels of the H12 (1-based): A 5, B 6, C 9, D 10.
  static const keyChannels = {
    SkydroidKey.a: 5,
    SkydroidKey.b: 6,
    SkydroidKey.c: 9,
    SkydroidKey.d: 10,
  };

  /// The three-position switch E (channel 7): the speed level.
  static const levelChannel = 7;

  /// How often the SDK's answer times are logged while the sticks are read: the `[timing] sdk`
  /// line, a 10 s summary.
  static const sdkTimingEvery = Duration(seconds: 10);

  final MethodChannel _methods;
  final EventChannel _events;
  StreamSubscription<Object?>? _subscription;
  Timer? _sdkTiming; // runs while _subscription reads the sticks
  final _presses = StreamController<SkydroidKey>.broadcast();
  final _levels = StreamController<int>.broadcast();
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  /// This build has Skydroid's SDK and runs on a Skydroid handheld.
  bool available = false;

  /// The handheld the SDK found: H12, H12Pro, H16, ...; UNKNOWN on any other device (a phone, a
  /// tablet); none without the SDK in the build.
  String device = 'none';

  /// Manufacturer and model of this device as Android names it; empty off Android.
  String model = '';

  /// Asks Android which device this is (no SDK started): [device] and [model].
  Future<void> probe() async {
    try {
      device = await _methods.invokeMethod<String>('device') ?? 'none';
      model = await _methods.invokeMethod<String>('model') ?? '';
    } on PlatformException {
      // keep the defaults
    } on MissingPluginException {
      // tests, desktop: no Android side
    }
  }

  /// The SDK's link to the handheld's controls: connecting, connected, failed: ..., disconnected.
  String state = '';

  /// The newest channel values (empty before the first).
  List<int> channels = const [];

  /// Key presses (down edges only).
  Stream<SkydroidKey> get presses => _presses.stream;

  /// The speed level the E switch was moved to (1..3).
  Stream<int> get levels => _levels.stream;

  /// Channel values arrived in the last half second.
  bool get live => DateTime.now().difference(_last) < const Duration(milliseconds: 500);

  bool _forced = false;
  bool _starting = false;

  /// Read the handheld's sticks when this is a Skydroid handheld. [force]: also when the SDK does
  /// not recognize the model (the H12's sticks chosen in the settings); never without the SDK.
  Future<void> start({bool force = false}) async {
    // every settings change calls this: two calls at once must not both subscribe
    if (_starting) return;
    _starting = true;
    try {
      await _start(force);
    } finally {
      _starting = false;
    }
  }

  Future<void> _start(bool force) async {
    try {
      available = await _methods.invokeMethod<bool>('available') ?? false;
      device = await _methods.invokeMethod<String>('device') ?? 'none';
    } on PlatformException {
      available = false;
    } on MissingPluginException {
      available = false; // tests, desktop: no Android side
    }
    if (!available && !(force && device != 'none')) return;
    if (_subscription != null && (_forced || !force)) return;
    await _subscription?.cancel();
    _forced = force;
    _subscription = _events
        .receiveBroadcastStream({'force': force})
        .listen(
          onEvent,
          onError: (Object error) {
            state = 'error: $error';
            notifyListeners();
          },
        );
    // one poller from the first subscription on, also when it is replaced (forced)
    _sdkTiming ??= Timer.periodic(sdkTimingEvery, (_) => unawaited(_logSdkTiming()));
  }

  /// Logs how fast the SDK answered since the last ask (SkydroidSticks.stats() on the Android
  /// side). Quiet without an Android side, and for the empty answer of a build without the SDK.
  Future<void> _logSdkTiming() async {
    final Map<String, Object?>? stats;
    try {
      stats = await _methods.invokeMapMethod<String, Object?>('sdkStats');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return; // tests, desktop: no Android side
    }
    final line = _sdkTimingLine(stats);
    if (line != null) debugPrint(line);
  }

  /// The `[timing] sdk` line of one window: n answers, their 50th, 95th and 99th percentile and
  /// the slowest in ms, and the turns the poller skipped while an answer was still coming. Null
  /// for no window (no answer, or the empty one of a build without the SDK).
  static String? _sdkTimingLine(Map<String, Object?>? stats) {
    if (stats == null || stats.isEmpty) return null;
    num value(String key) => switch (stats[key]) {
      final num n => n,
      _ => 0,
    };
    String ms(String key) => value(key).toStringAsFixed(1);
    return '[timing] sdk 10s n=${value('n').toInt()} p50_ms=${ms('p50_ms')} '
        'p95_ms=${ms('p95_ms')} p99_ms=${ms('p99_ms')} max_ms=${ms('max_ms')} '
        'skipped=${value('skipped').toInt()}';
  }

  /// One event of the Android side: the channel values, or the link state as text.
  @visibleForTesting
  void onEvent(Object? event) {
    if (event is String) {
      state = event;
      notifyListeners();
      return;
    }
    if (event is! List) return;
    final values = event.whereType<int>().toList(growable: false);
    if (values.isEmpty) return;
    final before = channels;
    channels = values;
    _last = DateTime.now();
    for (final MapEntry(key: key, value: channel) in keyChannels.entries) {
      if (_down(values, channel) && !_down(before, channel)) _presses.add(key);
    }
    final level = levelOf(values);
    if (level != null && level != levelOf(before)) _levels.add(level);
    notifyListeners();
  }

  static bool _down(List<int> values, int channel) =>
      values.length >= channel && values[channel - 1] > pressedAbove;

  /// The speed level of the E switch: up 1, middle 2, down 3 (null without the channel).
  static int? levelOf(List<int> values) {
    if (values.length < levelChannel) return null;
    final value = values[levelChannel - 1];
    return value < 1300 ? 1 : (value > 1700 ? 3 : 2);
  }

  /// A channel (1-based) as -1..1, inverted when asked; 0 when missing.
  double axis(int channel, {bool invert = false}) {
    if (channel < 1 || channels.length < channel) return 0;
    final value = ((channels[channel - 1] - center) / span).clamp(-1.0, 1.0);
    return invert ? -value : value;
  }

  @override
  void dispose() {
    _sdkTiming?.cancel();
    _subscription?.cancel();
    _presses.close();
    _levels.close();
    super.dispose();
  }
}
