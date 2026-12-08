import 'package:flutter_teleop/protocol/messages.dart';

import 'loop_robot.dart';

/// A client without a robot whose telemetry the test sends: each state is set and announced as
/// the robot's state message would be.
class PushClient extends CommandClient {
  /// [next] arrives as the robot's newest state.
  void pushState(RobotState next) {
    state = next;
    notifyListeners();
  }
}

/// Sends [n] states to [client] as the robot's 10 Hz telemetry would: the fields of [json] each
/// time, with only the pose and the sequence number moving; the robot is [from] steps of 5 cm
/// along before the first.
void push(PushClient client, Map<String, Object?> json, int n, {int from = 0}) {
  for (var i = from; i < from + n; i++) {
    client.pushState(
      RobotState.fromJson({
        ...json,
        'seq': client.state.seq + 1,
        'pose': [1.0 + 0.05 * i, 2.0, 0.1],
      }),
    );
  }
}
