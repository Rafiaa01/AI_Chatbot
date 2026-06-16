import 'package:flutter/material.dart';
import 'screens/dashboard_screen.dart';

void main() => runApp(const ChatbotApp());

class ChatbotApp extends StatefulWidget {
  const ChatbotApp({super.key});

  // ignore: library_private_types_in_public_api
  static _ChatbotAppState of(BuildContext context) =>
      context.findAncestorStateOfType<_ChatbotAppState>()!;

  @override
  State<ChatbotApp> createState() => _ChatbotAppState();
}

class _ChatbotAppState extends State<ChatbotApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  bool get isDark => _themeMode == ThemeMode.dark;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Chatbot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6C63FF)),
        fontFamily: 'Roboto',
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C63FF),
          brightness: Brightness.dark,
        ),
      ),
      themeMode: _themeMode,
      home: const DashboardScreen(),
    );
  }
}
