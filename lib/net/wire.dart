/// What a handheld and a robot say to each other, apart from how a protocol version puts it on
/// the network. The client speaks in these messages; a [Wire] turns them into datagrams and
/// back: v1 as JSON with the token in each (wire_v1.dart), v2 as sealed APDUs after a handshake
/// (wire_v2.dart).
library;

import 'dart:typed_data';

import '../protocol/streams.dart';

/// What the handheld says to the robot.
sealed class ToRobot {
  const ToRobot();
}

/// Opens the session, or asks for it again while the robot does not answer.
final class Hello extends ToRobot {
  const Hello({required this.name, required this.streams});

  /// The handheld's name, shown on other handhelds as who drives.
  final String name;
  final Map<String, Object?> streams;
}

/// The sticks: m/s forward, m/s to the left, rad/s.
final class Joy extends ToRobot {
  const Joy(this.vx, this.vy, this.wz);

  final double vx, vy, wz;
}

/// The pan-tilt-zoom camera's speeds, each -1..1.
final class PtzSpeeds extends ToRobot {
  const PtzSpeeds(this.pan, this.tilt, this.zoom);

  final double pan, tilt, zoom;
}

/// The handheld's clock in milliseconds; the robot sends it back.
final class Ping extends ToRobot {
  const Ping(this.time);

  final int time;
}

/// Which streams the handheld wants from now on.
final class StreamsWanted extends ToRobot {
  const StreamsWanted(this.streams);

  final Map<String, Object?> streams;
}

/// A command by name; [id] comes back with the robot's answer.
final class Command extends ToRobot {
  const Command(this.id, this.name, this.args);

  final int id;
  final String name;
  final Map<String, Object?> args;
}

/// The handheld leaves.
final class Bye extends ToRobot {
  const Bye();
}

/// What the robot says to the handheld.
sealed class FromRobot {
  const FromRobot();
}

/// The session is open: the fields of the robot's welcome.
final class Welcomed extends FromRobot {
  const Welcomed(this.fields);

  final Map<String, dynamic> fields;
}

/// The robot's state, ten times a second: its fields.
final class StateReport extends FromRobot {
  const StateReport(this.fields);

  final Map<String, dynamic> fields;
}

/// The robot's answer to the command [id].
final class CommandAnswer extends FromRobot {
  const CommandAnswer(this.id, {required this.ok, this.message = '', this.data});

  final Object? id;

  /// Null: the robot took the command and is running it. Else how it ended.
  final bool? ok;
  final String message;
  final Object? data;
}

/// The time of a [Ping], back.
final class Pong extends FromRobot {
  const Pong(this.time);

  final int time;
}

/// Another handheld drives.
final class Busy extends FromRobot {
  const Busy(this.who);

  final String who;
}

/// The robot refuses this handheld.
final class Refused extends FromRobot {
  const Refused([this.why = '']);

  /// What was wrong, when the robot says: [key], [password] or [version].
  final String why;

  static const key = 'key';
  static const password = 'password';
  static const version = 'version';
}

/// The robot ends the session.
final class Left extends FromRobot {
  const Left();
}

/// One piece of a camera frame, a lidar scan or the route; over v2 also of the map, a field view
/// or NeuPAN's plan.
final class Piece extends FromRobot {
  const Piece(this.chunk);

  final StreamChunk chunk;
}

/// One protocol version between the client and the socket.
abstract class Wire {
  Wire({required this.transmit, required this.deliver});

  /// Puts one datagram on the network, to the robot.
  final void Function(Uint8List datagram) transmit;

  /// Hands the client what the robot said.
  final void Function(FromRobot message) deliver;

  /// The protocol version it speaks: 1 or 2.
  int get version;

  /// Says [message] to the robot. Before the session is open only [Hello] goes out.
  void send(ToRobot message);

  /// Takes one datagram that came from the robot's address.
  void receive(Uint8List datagram);
}
