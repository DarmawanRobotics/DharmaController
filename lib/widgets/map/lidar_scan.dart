import 'package:flutter/foundation.dart';

import '../../protocol/messages.dart';

/// One lidar scan and where the robot stood when it arrived.
class LidarScan {
  const LidarScan(this.points, this.pose);

  /// x, y, z per point in metres, robot frame.
  final Float32List points;
  final Pose? pose;
}
