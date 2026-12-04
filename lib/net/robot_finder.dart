import 'dart:io';

import '../robots/robots.dart';

/// The handheld's own IPv4 addresses (Wi-Fi, Ethernet), without loopback.
Future<List<String>> localAddresses() async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
    return [
      for (final i in interfaces)
        for (final a in i.addresses)
          if (!a.isLoopback && !a.isLinkLocal) a.address,
    ];
  } on SocketException {
    return const [];
  }
}

/// The first three parts of an IPv4 address ('192.168.234'), or null.
String? subnetOf(String address) {
  final parts = address.split('.');
  if (parts.length != 4 || parts.any((p) => int.tryParse(p) == null)) return null;
  return parts.take(3).join('.');
}

/// The robots whose address is on a network this handheld is on (the same /24), in the order of
/// [robots].
List<RobotProfile> robotsOnNetwork(List<String> local, String Function(RobotProfile) hostOf) {
  final mine = {for (final a in local) subnetOf(a)}..remove(null);
  return [
    for (final robot in robots)
      if (mine.contains(subnetOf(hostOf(robot)))) robot,
  ];
}

/// The robot to drive: the one set by hand; else the only one on this network; else, of several
/// there, the one that answers (or was driven last); else the one driven last.
RobotProfile pickRobot({
  required RobotProfile? chosen,
  required List<RobotProfile> onNetwork,
  required Set<String> answering,
  required RobotProfile last,
}) {
  if (chosen != null) return chosen;
  if (onNetwork.length == 1) return onNetwork.single;
  final candidates = onNetwork.isEmpty ? robots : onNetwork;
  for (final robot in candidates) {
    if (answering.contains(robot.id)) return robot;
  }
  return onNetwork.contains(last) || onNetwork.isEmpty ? last : onNetwork.first;
}
