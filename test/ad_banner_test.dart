import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:neon_arcade_cyber_mini_games/game/cyber_slice.dart';
import 'package:neon_arcade_cyber_mini_games/game/cyber_stack.dart';
import 'package:neon_arcade_cyber_mini_games/game/hyper_tap.dart';
import 'package:neon_arcade_cyber_mini_games/game/neon_bounce.dart';
import 'package:neon_arcade_cyber_mini_games/game/neon_gravity.dart';
import 'package:neon_arcade_cyber_mini_games/game/neon_snake.dart';
import 'package:neon_arcade_cyber_mini_games/game/orbital_strike.dart';
import 'package:neon_arcade_cyber_mini_games/game/pixel_pong.dart';
import 'package:neon_arcade_cyber_mini_games/game/pulse_runner.dart';
import 'package:neon_arcade_cyber_mini_games/screens/studio_home.dart';
import 'package:neon_arcade_cyber_mini_games/services/ad_service.dart';
import 'package:neon_arcade_cyber_mini_games/widgets/neon_banner_ad.dart';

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
    AdService.testPlaceholderMode = false;
  });

  tearDown(() {
    AdService.testPlaceholderMode = false;
    AdService.testUseProductionAdIds = null;
    debugDefaultTargetPlatformOverride = null;
  });

  group('AdService configuration & safety', () {
    test('uses anchored adaptive test IDs across all banner placements', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.studioHome),
        'ca-app-pub-3940256099942544/9214589741',
      );
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.settingsModal),
        'ca-app-pub-3940256099942544/9214589741',
      );
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.pauseMenuBottom),
        'ca-app-pub-3940256099942544/9214589741',
      );
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.gameTop),
        'ca-app-pub-3940256099942544/9214589741',
      );
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.gameBottom),
        'ca-app-pub-3940256099942544/9214589741',
      );
      expect(
        AdService.instance.nativeAdUnitId(),
        'ca-app-pub-3940256099942544/2247696110',
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.pauseMenuBottom),
        'ca-app-pub-3940256099942544/2435281174',
      );
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.gameTop),
        'ca-app-pub-3940256099942544/2435281174',
      );
      expect(
        AdService.instance.nativeAdUnitId(),
        'ca-app-pub-3940256099942544/3986624511',
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        AdService.instance.bannerAdUnitId(AdPlacement.studioHome),
        isNull,
      );
      expect(AdService.instance.nativeAdUnitId(), isNull);
    });

    test('uses production Google Play IDs on Android when production mode enabled',
        () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AdService.testUseProductionAdIds = true;

      for (final placement in AdPlacement.values) {
        expect(
          AdService.instance.bannerAdUnitId(placement),
          'ca-app-pub-1602613381853693/1247096385',
        );
      }
      expect(
        AdService.instance.inlineAdaptiveAdUnitId(),
        'ca-app-pub-1602613381853693/1247096385',
      );
      expect(
        AdService.instance.nativeAdUnitId(),
        'ca-app-pub-1602613381853693/9195924506',
      );
    });

    testWidgets('ensureInitialized returns false cleanly inside test binding',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        expect(AdService.instance.isMobileAdsSupported, isFalse);
        final ready = await AdService.instance.ensureInitialized();
        expect(ready, isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('Slim NeonBannerAd & screen placements', () {
    testWidgets('has no SPONSORED label and enforces compact heights',
        (tester) async {
      AdService.testPlaceholderMode = true;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NeonBannerAd(
              placement: AdPlacement.gameTop,
              useSafeAreaBottom: false,
            ),
            bottomNavigationBar: NeonBannerAd(placement: AdPlacement.studioHome),
          ),
        ),
      );

      expect(find.text('SPONSORED'), findsNothing);
      final dockFinder = find.byKey(const Key('neon_banner_ad_studioHome'));
      final floatingFinder = find.byKey(const Key('neon_banner_ad_gameTop'));
      expect(dockFinder, findsOneWidget);
      expect(floatingFinder, findsOneWidget);
      expect(tester.getSize(dockFinder).height, 56.0);
      expect(tester.getSize(floatingFinder).height, 56.0);
    });

    testWidgets('collapses when hidden or outside placeholder/mobile mode',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomNavigationBar: NeonBannerAd(placement: AdPlacement.studioHome),
          ),
        ),
      );
      expect(find.byKey(const Key('neon_banner_ad_studioHome')), findsNothing);

      AdService.testPlaceholderMode = true;
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomNavigationBar: NeonBannerAd(
              placement: AdPlacement.studioHome,
              visible: false,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('neon_banner_ad_studioHome')), findsNothing);
    });

    testWidgets(
        'StudioHomeScreen shows bottom bar, grid card matching GameCard size at bottom, and settings sheet banner',
        (tester) async {
      _setViewport(tester, const Size(412, 915));
      AdService.testPlaceholderMode = true;

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: StudioHomeScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1000));

      expect(find.byKey(const Key('neon_banner_ad_studioHome')), findsOneWidget);

      // All 9 games and slot-10 ad card are preloaded before scrolling.
      expect(find.byType(GameCard, skipOffstage: false), findsNWidgets(9));
      final offstageGridAdFinder =
          find.byKey(const Key('neon_grid_native_ad'), skipOffstage: false);
      expect(offstageGridAdFinder, findsOneWidget);

      // Scroll down to bottom of game grid to inspect the 10th grid slot ad tile.
      final gridAdFinder = find.byKey(const Key('neon_grid_native_ad'));
      await tester.ensureVisible(offstageGridAdFinder);
      await tester.pump(const Duration(milliseconds: 300));
      expect(gridAdFinder, findsOneWidget);
      expect(find.byType(GameCard, skipOffstage: false), findsNWidgets(9));

      // Verify grid ad tile matches GameCard size accurately.
      final firstGameCardSize =
          tester.getSize(find.byType(GameCard).last);
      final gridAdSize = tester.getSize(gridAdFinder);
      expect((gridAdSize.width - firstGameCardSize.width).abs(), lessThan(1.0));
      expect(
        (gridAdSize.height - firstGameCardSize.height).abs(),
        lessThan(1.0),
      );

      // Scroll back up to tap Settings icon; bottom cards stay kept alive.
      final settingsIcon =
          find.byIcon(Icons.settings_rounded, skipOffstage: false);
      await tester.ensureVisible(settingsIcon);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(GameCard, skipOffstage: false), findsNWidgets(9));
      expect(offstageGridAdFinder, findsOneWidget);
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      expect(find.text('STUDIO SETTINGS'), findsOneWidget);
      expect(
        find.byKey(const Key('neon_banner_ad_settingsModal')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'NeonGravity shows top+bottom ads on start, hides on play, fixes 3-option pause box dead-center with top+bottom ads, and shows pause menu bottom ad',
        (tester) async {
      _setViewport(tester, const Size(412, 915));
      AdService.testPlaceholderMode = true;

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: NeonGravityGame()),
        ),
      );
      await tester.pump();

      // Start screen: both top and bottom banners visible without touching centered card.
      final topBanner = find.byKey(const Key('neon_banner_ad_gameTop'));
      final bottomBanner = find.byKey(const Key('neon_banner_ad_gameBottom'));
      final menuBanner = find.byKey(const Key('neon_banner_ad_pauseMenuBottom'));
      expect(topBanner, findsOneWidget);
      expect(bottomBanner, findsOneWidget);
      expect(find.text('SPONSORED'), findsNothing);
      expect(
        tester.getRect(find.text('NEON GRAVITY')).overlaps(tester.getRect(topBanner)),
        isFalse,
      );
      expect(
        tester
            .getRect(find.text('TAP TO INITIALIZE'))
            .overlaps(tester.getRect(bottomBanner)),
        isFalse,
      );

      // Start playing: both banners vanish immediately.
      await tester.tap(find.text('TAP TO INITIALIZE'));
      await tester.pump(const Duration(milliseconds: 32));
      expect(topBanner, findsNothing);
      expect(bottomBanner, findsNothing);

      // Pause: 3-option box sits fixed in exact screen center, with top & bottom ads.
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pump();
      expect(topBanner, findsOneWidget);
      expect(bottomBanner, findsOneWidget);
      expect(menuBanner, findsNothing);

      final resumeCenter = tester.getCenter(find.text('RESUME'));
      final menuCenter = tester.getCenter(find.text('MENU'));
      final exitCenter = tester.getCenter(find.text('EXIT'));
      final avgY = (resumeCenter.dy + menuCenter.dy + exitCenter.dy) / 3.0;
      expect((avgY - 457.5).abs(), lessThan(20.0));
      expect(
        tester.getRect(find.text('MENU')).overlaps(tester.getRect(topBanner)),
        isFalse,
      );
      expect(
        tester.getRect(find.text('MENU')).overlaps(tester.getRect(bottomBanner)),
        isFalse,
      );

      // Open MENU from 3-option pause bar: bottom-only banner under PauseOverlay.
      await tester.tap(find.text('MENU'));
      await tester.pump();
      expect(find.text('PAUSED'), findsOneWidget);
      expect(topBanner, findsNothing);
      expect(bottomBanner, findsNothing);
      expect(menuBanner, findsOneWidget);
      expect(
        tester
            .getRect(find.text('EXIT TO STUDIO'))
            .overlaps(tester.getRect(menuBanner)),
        isFalse,
      );

      // Resume -> ads vanish cleanly again.
      await tester.tap(find.text('RESUME'));
      await tester.pump(const Duration(milliseconds: 32));
      expect(topBanner, findsNothing);
      expect(bottomBanner, findsNothing);
      expect(menuBanner, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'All 9 mini-games render start/pause/menu ads with fixed centered pause box and zero overlap on 412x915 & 360x640',
        (tester) async {
      for (final viewport in const [Size(412, 915), Size(360, 640)]) {
        _setViewport(tester, viewport);
        AdService.testPlaceholderMode = true;

        final games = <(String, Widget Function(), String)>[
          ('CyberSlice', () => const CyberSliceGame(), 'TAP TO START'),
          ('CyberStack', () => const CyberStackGame(), 'TAP TO START'),
          ('HyperTap', () => const HyperTapGame(), 'TAP TO START'),
          ('NeonBounce', () => const NeonBounceGame(), 'TAP TO START'),
          ('NeonGravity', () => const NeonGravityGame(), 'TAP TO INITIALIZE'),
          ('NeonSnake', () => const NeonSnakeGame(), 'TAP TO START'),
          ('OrbitalStrike', () => const OrbitalStrikeGame(), 'TAP TO DEFEND'),
          ('PixelPong', () => const PixelPongGame(), 'TAP TO START'),
          ('PulseRunner', () => const PulseRunnerGame(), 'TAP TO START'),
        ];

        for (final (name, builder, startLabel) in games) {
          await tester.pumpWidget(
            ProviderScope(child: MaterialApp(home: builder())),
          );
          await tester.pump();

          final topBanner = find.byKey(const Key('neon_banner_ad_gameTop'));
          final bottomBanner =
              find.byKey(const Key('neon_banner_ad_gameBottom'));
          final menuBanner =
              find.byKey(const Key('neon_banner_ad_pauseMenuBottom'));

          expect(
            bottomBanner,
            findsOneWidget,
            reason: '$name should display bottom start banner on $viewport',
          );
          if (viewport.height >= 720) {
            expect(
              topBanner,
              findsOneWidget,
              reason: '$name should display top start banner on $viewport',
            );
          }

          await tester.tap(find.text(startLabel));
          await tester.pump(const Duration(milliseconds: 32));
          expect(topBanner, findsNothing);
          expect(bottomBanner, findsNothing);

          await tester.tap(find.byIcon(Icons.pause_rounded));
          await tester.pump();
          expect(topBanner, findsOneWidget);
          expect(bottomBanner, findsOneWidget);
          expect(
            (tester.getCenter(find.text('MENU')).dy - viewport.height / 2)
                .abs(),
            lessThan(20.0),
            reason: '$name quick pause should stay centered on $viewport',
          );

          await tester.tap(find.text('MENU'));
          await tester.pump();
          expect(menuBanner, findsOneWidget);
          expect(
            tester
                .getRect(find.text('EXIT TO STUDIO'))
                .overlaps(tester.getRect(menuBanner)),
            isFalse,
            reason: '$name Pause menu should clear bottom ad on $viewport',
          );
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets(
      'StudioHomeScreen shows game-themed Exit/Cancel dialog on system back',
      (tester) async {
        _setViewport(tester, const Size(360, 640));

        var systemPopCount = 0;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'SystemNavigator.pop') {
              systemPopCount++;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: StudioHomeScreen())),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // First system Back opens the exit confirmation dialog instead of exiting.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('EXIT STUDIO?'), findsOneWidget);
        expect(find.text('CANCEL'), findsOneWidget);
        expect(find.text('EXIT'), findsOneWidget);
        expect(systemPopCount, 0);
        expect(tester.takeException(), isNull);

        // Tapping CANCEL dismisses the dialog and keeps the user in the studio.
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();

        expect(find.text('EXIT STUDIO?'), findsNothing);
        expect(systemPopCount, 0);
        expect(tester.takeException(), isNull);

        // Triggering Back again and tapping EXIT invokes SystemNavigator.pop.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('EXIT STUDIO?'), findsOneWidget);

        await tester.tap(find.text('EXIT'));
        await tester.pumpAndSettle();

        expect(systemPopCount, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'STUDIO SETTINGS box shows EXIT GAME button that opens Exit dialog',
      (tester) async {
        _setViewport(tester, const Size(360, 640));
        AdService.testPlaceholderMode = true;

        var systemPopCount = 0;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'SystemNavigator.pop') {
              systemPopCount++;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: StudioHomeScreen())),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byIcon(Icons.settings_rounded));
        await tester.pumpAndSettle();

        expect(find.text('STUDIO SETTINGS'), findsOneWidget);
        final exitBtn = find.text('EXIT GAME');
        await tester.ensureVisible(exitBtn);
        await tester.pumpAndSettle();
        expect(exitBtn, findsOneWidget);

        final settingsBanner =
            find.byKey(const Key('neon_banner_ad_settingsModal'));
        expect(settingsBanner, findsOneWidget);
        expect(
          tester.getRect(exitBtn).overlaps(tester.getRect(settingsBanner)),
          isFalse,
        );

        await tester.tap(exitBtn);
        await tester.pumpAndSettle();

        expect(find.text('STUDIO SETTINGS'), findsNothing);
        expect(find.text('EXIT STUDIO?'), findsOneWidget);
        expect(systemPopCount, 0);

        await tester.tap(find.text('EXIT'));
        await tester.pumpAndSettle();

        expect(systemPopCount, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
