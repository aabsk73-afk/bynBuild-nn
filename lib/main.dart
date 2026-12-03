import 'package:flutter/material.dart';

import 'home_page.dart';

/// تُضبط عند البناء: flutter build apk --dart-define=DEV_MODE=true
const bool kDeveloperMode = bool.fromEnvironment('DEV_MODE');

void main() {
  runApp(const FileHubApp());
}

class FileHubApp extends StatelessWidget {
  const FileHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ملفاتي',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5)),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
      home: const HomePage(isDeveloper: kDeveloperMode),
    );
  }
}
