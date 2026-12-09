import '../../net/teleop_client.dart';
import '../../widgets/select.dart';

/// Forgets what the map drew of the old site when the robot's active site changes (this handheld
/// used another one, another handheld did, a mapping of a new site started): the trail, the
/// lidar scans, the loaded route, the map of the registered clouds and NeuPAN's plan are in the
/// old map's frame. The first site the state names after connecting forgets nothing, and neither
/// does a robot without sites (no `site`).
class SiteWatch {
  SiteWatch(this.client) : _site = Selected(client, () => client.state.site) {
    _last = _site.value;
    _site.addListener(_changed);
  }

  final TeleopClient client;
  final Selected<String?> _site;

  /// The site the state named last; null before one did.
  String? _last;

  void _changed() {
    final site = _site.value;
    final was = _last;
    _last = site;
    if (site == null || was == null || site == was) return;
    client.clearTrail();
    client.lidarPoints.value = null;
    client.routePoints.value = const [];
    client.mapPoints.value = null;
    client.planPoints.value = null;
  }

  void dispose() => _site.dispose();
}
