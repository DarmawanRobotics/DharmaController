import 'dart:async';

import 'package:flutter/services.dart';

import 'teleop_client.dart';

/// While a robot is connected (or being reached), Android holds a low-latency Wi-Fi lock
/// (`WIFI_MODE_FULL_LOW_LATENCY`, else `WIFI_MODE_FULL_HIGH_PERF`): Wi-Fi power save would
/// otherwise hold a datagram back by 100 ms and more. The screen stays on all the time
/// (MainActivity).
class LinkLock {
  LinkLock(this.client, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('robot/link') {
    client.addListener(_follow);
    _follow();
  }

  final TeleopClient client;
  final MethodChannel _channel;
  bool? _held;

  void _follow() {
    final hold = client.isLive || client.status == LinkStatus.connecting;
    if (hold == _held) return;
    _held = hold;
    unawaited(_hold(hold));
  }

  Future<void> _hold(bool on) async {
    try {
      await _channel.invokeMethod<void>('hold', on);
    } on PlatformException {
      // the link works without the lock
    } on MissingPluginException {
      // not Android (desktop, tests)
    }
  }

  void dispose() => client.removeListener(_follow);
}
