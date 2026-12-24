import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/video_state_provider.dart';
import 'screens/library_screen.dart';
import 'screens/permission_gate.dart';

void main() {
  runApp(
    ChangeNotifierProvider(
      // Lazy: the first scan happens once PermissionGate shows the library.
      create: (_) => VideoStateProvider(),
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Binge Scroller',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.red,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: Colors.black,
      ),
      home: const PermissionGate(child: LibraryScreen()),
    );
  }
}
