import 'package:flutter/services.dart';

import '../protocol/layers.dart';
import 'services.dart';

/// The layers of the map the connected robot offers, and which of them the driver wants: display
/// switches only (Settings > Display), never anything switched on the robot itself.
abstract final class MapLayers {
  /// The layers the robot offers in its welcome, in their order (Peta, LiDAR, Field, then the
  /// side camera's); none from an older bridge, nor in a v1 session or without a session.
  static List<String> offered(Services s) {
    final client = s.client;
    final layers = client.welcome == null ? null : client.layers;
    if (layers == null) return const [];
    return [
      for (final layer in Layers.all)
        if (layers.contains(layer)) layer,
      // the side cameras' points, last; off at the start of every session
      if (layers.contains(Layers.sideCamera)) Layers.sideCamera,
    ];
  }

  /// The map of this robot shows [layer] ([AppSettings.layerOn]); the side camera's as this
  /// session asks for it. The live scan also needs the display setting's lidar.
  static bool on(Services s, String layer) => switch (layer) {
    Layers.sideCamera => s.client.sideCameraEnabled,
    Layers.lidar => s.settings.lidar && s.settings.layerOn(s.settings.robot.id, layer),
    _ => s.settings.layerOn(s.settings.robot.id, layer),
  };

  /// Switches [layer] on or off on this robot's map (the side camera's for this session only);
  /// the robot hears of it at once. Switching the live scan on also turns the display setting's
  /// lidar on, so that the one switch is all it takes.
  static void set(Services s, String layer, bool value) {
    HapticFeedback.selectionClick();
    if (layer == Layers.sideCamera) {
      s.client.setStreams(sideCamera: value);
      return;
    }
    if (layer == Layers.lidar && value && !s.settings.lidar) s.settings.update(lidar: true);
    s.settings.setLayer(s.settings.robot.id, layer, value);
  }
}
