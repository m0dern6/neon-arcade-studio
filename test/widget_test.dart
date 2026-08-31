import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neon_arcade_cyber_mini_games/models/game_data.dart';
import 'package:neon_arcade_cyber_mini_games/services/settings_manager.dart';
import 'package:neon_arcade_cyber_mini_games/widgets/pause_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GameMetadata medal calculation test', () {
    final game = GameMetadata(
      id: 'test_game',
      title: 'Test Game',
      description: 'A test game',
      icon: Icons.games,
      themeColor: Colors.cyan,
      gameWidget: const SizedBox(),
    );

    expect(game.getMedalTier(0), MedalTier.none);
    expect(game.getMedalTier(15), MedalTier.bronze);
    expect(game.getMedalTier(35), MedalTier.silver);
    expect(game.getMedalTier(75), MedalTier.gold);
    expect(game.getMedalTier(150), MedalTier.cyber);
  });

  test('SettingsManager defaults test', () {
    final manager = SettingsManager();
    expect(manager.isMusicEnabled, true);
    expect(manager.isSfxEnabled, true);
    expect(manager.isHapticsEnabled, true);
  });

  testWidgets('PauseOverlay renders controls properly', (WidgetTester tester) async {
    bool resumed = false;
    bool homePressed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PauseOverlay(
            onResume: () => resumed = true,
            onHome: () => homePressed = true,
            onToggleMusic: () {},
            onToggleSfx: () {},
            onToggleGraphics: () {},
            onToggleHaptics: () {},
            isMusicEnabled: true,
            isSfxEnabled: true,
            isHapticsEnabled: true,
            graphicsQuality: GraphicsQuality.medium,
          ),
        ),
      ),
    );

    expect(find.text('PAUSED'), findsOneWidget);
    expect(find.text('RESUME'), findsOneWidget);
    expect(find.text('MUSIC: ON'), findsOneWidget);
    expect(find.text('SFX: ON'), findsOneWidget);
    expect(find.text('HAPTICS: ON'), findsOneWidget);
    expect(find.text('GFX: MEDIUM'), findsOneWidget);
    expect(find.text('EXIT TO STUDIO'), findsOneWidget);

    await tester.tap(find.text('RESUME'));
    expect(resumed, true);

    await tester.tap(find.text('EXIT TO STUDIO'));
    expect(homePressed, true);
  });
}
