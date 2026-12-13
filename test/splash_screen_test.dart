import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:neon_arcade_cyber_mini_games/screens/splash_screen.dart';
import 'package:neon_arcade_cyber_mini_games/screens/studio_home.dart';
import 'package:neon_arcade_cyber_mini_games/services/ad_service.dart';

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Neon Arcade Studio',
      packageName: 'com.neon.arcade.studio',
      version: '1.2.0',
      buildNumber: '11',
      buildSignature: '',
    );
    AdService.testPlaceholderMode = true;
  });

  tearDown(() {
    AdService.testPlaceholderMode = false;
  });

  testWidgets(
    'SplashScreen renders advanced cyber HUD across portrait and compact viewports',
    (tester) async {
      for (final viewport in const [
        Size(412, 915),
        Size(360, 640),
        Size(640, 420),
      ]) {
        _setViewport(tester, viewport);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: SplashScreen(
                key: ValueKey(viewport),
                stageDelay: const Duration(milliseconds: 20),
                autoNavigate: false,
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 10));

        expect(find.text('ENGINE // ONLINE'), findsOneWidget);
        expect(find.text('9 MINI-GAMES'), findsOneWidget);
        expect(find.text('CYBER ARCADE COLLECTION'), findsOneWidget);
        expect(find.text('STUDIO EDITION'), findsOneWidget);
        expect(find.text('SHADERS'), findsOneWidget);
        expect(find.text('AUDIO'), findsOneWidget);
        expect(find.text('PROFILES'), findsOneWidget);
        expect(find.text('ARENA'), findsOneWidget);
        expect(find.text('NEON BOUNCE'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap anywhere to emit a neon ripple & advance to next game tip.
        await tester.tapAt(Offset(viewport.width / 2, viewport.height * 0.4));
        await tester.pump(const Duration(milliseconds: 320));
        expect(find.text('NEON GRAVITY'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Complete all boot stages cleanly without pending timers or overflow.
        for (int i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(find.text('100%'), findsOneWidget);
        expect(find.text('SYSTEMS ARMED // READY'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'SplashScreen transitions smoothly to StudioHomeScreen when boot finishes',
    (tester) async {
      _setViewport(tester, const Size(412, 915));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: SplashScreen(
              stageDelay: Duration(milliseconds: 15),
              autoNavigate: true,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(StudioHomeScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
