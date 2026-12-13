import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/splash_screen.dart';
import 'services/ad_service.dart';
import 'services/database_service.dart';
import 'services/settings_manager.dart';
import 'services/telemetry_service.dart';

import 'game/audio_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Use immersive sticky mode: system bars hide and auto-show on edge scroll,
  // like in most modern games. This provides the full-screen experience the user wants.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarIconBrightness: Brightness.light,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
  );
  await DatabaseService.initializeSync();
  await SettingsManager().init();
  unawaited(AdService.instance.ensureInitialized());
  unawaited(TelemetryService.instance.initOnAppLaunch());
  runApp(const ProviderScope(child: NeonApp()));
}

class NeonApp extends StatefulWidget {
  const NeonApp({super.key});

  @override
  State<NeonApp> createState() => _NeonAppState();
}

class _NeonAppState extends State<NeonApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    TelemetryService.instance.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      AudioManager().pauseMusic();
      TelemetryService.instance.onAppLifecycleChanged(false);
    } else if (state == AppLifecycleState.inactive) {
      AudioManager().pauseMusic();
    } else if (state == AppLifecycleState.resumed) {
      AudioManager().resumeMusic();
      TelemetryService.instance.onAppLifecycleChanged(true, isResume: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Neon Arcade Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0D0D2B),
        useMaterial3: true,
        fontFamily: 'monospace', // Gives a tech/arcade feel
      ),
      home: const SplashScreen(),
    );
  }
}
