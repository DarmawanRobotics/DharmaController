import 'package:flutter/material.dart';

import '../screens/connect/connect_screen.dart';
import '../theme/theme.dart';
import 'services.dart';

class TeleopApp extends StatelessWidget {
  const TeleopApp({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pashupati Controller',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ConnectScreen(services: services),
    );
  }
}
