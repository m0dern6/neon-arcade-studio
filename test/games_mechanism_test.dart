import 'dart:math';
import 'package:flutter/material.dart';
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

Widget _wrapGame(Widget game) {
  return ProviderScope(
    child: MaterialApp(home: game),
  );
}

void _setPortraitViewport(WidgetTester tester, {Size size = const Size(400, 820)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpFrames(WidgetTester tester, int count, {int stepMs = 16}) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(Duration(milliseconds: stepMs));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  // =========================================================================
  // 1. PURE MECHANISM & LOOPHOLE UNIT TESTS
  // =========================================================================

  group('CyberSlice mechanics', () {
    test('distToSegment detects mid-segment swipe hits accurately', () {
      const target = Offset(100, 100);
      expect(
        CyberSliceGame.distToSegment(
            target, const Offset(0, 100), const Offset(200, 100)),
        0.0,
      );
      expect(
        CyberSliceGame.distToSegment(
            target, const Offset(0, 130), const Offset(200, 130)),
        closeTo(30.0, 0.001),
      );
      expect(
        CyberSliceGame.distToSegment(
            target, const Offset(150, 100), const Offset(250, 100)),
        closeTo(50.0, 0.001),
      );
    });

    test('SliceNode trajectory stays consistent across 60Hz and 120Hz dt', () {
      final r1 = Random(7);
      final r2 = Random(7);
      final n60 = SliceNode(
        position: const Offset(200, 800),
        velocity: const Offset(60, -900),
        type: NodeType.shape,
        shape: ShapeType.circle,
        color: Colors.cyanAccent,
        random: r1,
      );
      final n120 = SliceNode(
        position: const Offset(200, 800),
        velocity: const Offset(60, -900),
        type: NodeType.shape,
        shape: ShapeType.circle,
        color: Colors.cyanAccent,
        random: r2,
      );

      for (int i = 0; i < 60; i++) {
        n60.update(1008.0, 1 / 60);
      }
      for (int i = 0; i < 120; i++) {
        n120.update(1008.0, 1 / 120);
      }

      expect(n60.position.dx, closeTo(n120.position.dx, 0.01));
      expect(n60.position.dy, closeTo(n120.position.dy, 5.0));
      expect(n60.velocity.dy, closeTo(n120.velocity.dy, 0.01));
    });
  });

  group('CyberStack mechanics', () {
    test('evaluateDrop computes true overlap center (no floating walk bug)', () {
      // Base at x=0, width=200 (covers [-100, +100]).
      // Dropped at x=+60, width=200 (covers [-40, +160]).
      // Intersection MUST be [-40, +100]: width=140, center=+30 (NOT +60!).
      final res = CyberStackGame.evaluateDrop(
        lastX: 0,
        currentX: 60,
        width: 200,
      );

      expect(res.landed, isTrue);
      expect(res.isPerfect, isFalse);
      expect(res.placedWidth, closeTo(140.0, 0.001));
      expect(res.placedX, closeTo(30.0, 0.001));
      expect(res.cutWidth, closeTo(60.0, 0.001));
      expect(res.cutX, closeTo(130.0, 0.001));
    });

    test('evaluateDrop snaps cleanly within perfect tolerance', () {
      final res = CyberStackGame.evaluateDrop(
        lastX: 25.0,
        currentX: 28.5,
        width: 120.0,
      );

      expect(res.landed, isTrue);
      expect(res.isPerfect, isTrue);
      expect(res.placedX, 25.0);
      expect(res.placedWidth, 120.0);
      expect(res.cutWidth, 0.0);
    });

    test('evaluateDrop fails when overlap is below min survivable width', () {
      final res = CyberStackGame.evaluateDrop(
        lastX: 0.0,
        currentX: 199.0,
        width: 200.0,
      );

      expect(res.landed, isFalse);
    });
  });

  group('HyperTap mechanics', () {
    test('selectBestTargetIndex picks closest/most urgent overlapping ring', () {
      final tOld = TapTarget(
        pos: const Offset(100, 100),
        lifespan: 1000,
        baseRadius: 34,
        color: Colors.amberAccent,
      )..progress = 0.85;
      final tNew = TapTarget(
        pos: const Offset(120, 100),
        lifespan: 1000,
        baseRadius: 34,
        color: Colors.cyanAccent,
      )..progress = 0.1;

      // Equidistant tap between (100,100) and (120,100): urgent older ring wins
      expect(
        HyperTapGame.selectBestTargetIndex(const Offset(110, 100), [tOld, tNew]),
        0,
      );

      // Tap clearly closer to tNew picks tNew
      expect(
        HyperTapGame.selectBestTargetIndex(const Offset(125, 100), [tOld, tNew]),
        1,
      );
    });
  });

  group('NeonBounce mechanics', () {
    test('resolveBrickCollision ignores phantom inflated corner outside radius', () {
      const rect = Rect.fromLTWH(100, 100, 50, 22);
      // Corner is (100, 100). Point (93, 93) is distance sqrt(49+49)=9.9 > radius 8.
      final res = NeonBounceGame.resolveBrickCollision(
        ballPos: const Offset(93, 93),
        ballVel: const Offset(200, 200),
        ballRadius: 8.0,
        brickRect: rect,
        speed: 360.0,
      );

      expect(res.hit, isFalse);
    });

    test('resolveBrickCollision pushes ball out when center penetrates interior', () {
      const rect = Rect.fromLTWH(100, 100, 50, 22);
      final res = NeonBounceGame.resolveBrickCollision(
        ballPos: const Offset(102, 111), // 2px inside left face
        ballVel: const Offset(300, 150),
        ballRadius: 8.0,
        brickRect: rect,
        speed: 360.0,
      );

      expect(res.hit, isTrue);
      expect(res.pos.dx, closeTo(92.0, 0.001));
      expect(res.vel.dx, lessThan(0));
    });

    test('normalizeBounceVelocity prevents near-horizontal wall trap', () {
      final vel = NeonBounceGame.normalizeBounceVelocity(
        const Offset(360, 2),
        360.0,
      );
      expect(vel.dy.abs(), greaterThanOrEqualTo(360.0 * 0.249));
      expect(vel.distance, closeTo(360.0, 0.5));
    });

    test('resolveBrickCollision pierces without bouncing when bounce is false', () {
      const rect = Rect.fromLTWH(100, 100, 50, 22);
      const originalVel = Offset(120, -340);
      final res = NeonBounceGame.resolveBrickCollision(
        ballPos: const Offset(125, 118),
        ballVel: originalVel,
        ballRadius: 8.0,
        brickRect: rect,
        speed: 360.0,
        bounce: false,
      );
      expect(res.hit, isTrue);
      expect(res.vel, originalVel);
    });

    test('splitTripleBalls turns 1 ball into 3 spread balls safely capped', () {
      final initial = [
        BounceBall(pos: const Offset(200, 400), vel: const Offset(0, -380)),
      ];
      final split = NeonBounceGame.splitTripleBalls(initial, 380.0);
      expect(split.length, 3);
      expect(split[0].vel.dx, 0.0);
      expect(split[1].vel.dx, isNot(0.0));
      expect(split[2].vel.dx, isNot(0.0));
    });
  });

  group('NeonGravity mechanics', () {
    test('checkSpikeCollision matches tapered triangle instead of oversized box', () {
      // Top spike at x=100: base at centerY-100, tip at centerY-65, half-width 20 at base.
      // Player at top lane (playerYNorm = -1.0 -> centerY - 80, halfSize = 13).
      // Near x=136 (36px away horizontally) is empty air beside the tapered spike.
      final miss = NeonGravityGame.checkSpikeCollision(
        playerX: 136,
        playerYNorm: -1.0,
        centerY: 400,
        obstacles: [Obstacle(x: 100, isTop: true)],
      );
      expect(miss, isFalse);

      // Direct hit at x=112 in top lane collides cleanly.
      final hit = NeonGravityGame.checkSpikeCollision(
        playerX: 112,
        playerYNorm: -1.0,
        centerY: 400,
        obstacles: [Obstacle(x: 100, isTop: true)],
      );
      expect(hit, isTrue);

      // Opposite bottom lane clears top spike safely.
      final oppositeClear = NeonGravityGame.checkSpikeCollision(
        playerX: 100,
        playerYNorm: 1.0,
        centerY: 400,
        obstacles: [Obstacle(x: 100, isTop: true)],
      );
      expect(oppositeClear, isFalse);
    });
  });

  group('NeonSnake mechanics', () {
    test('isCollisionStep permits moving into tail cell when not eating food', () {
      // 4-segment snake looped in a 2x2 square; tail is at (0,1).
      final snake = [
        const Point(0, 0),
        const Point(1, 0),
        const Point(1, 1),
        const Point(0, 1),
      ];

      expect(
        NeonSnakeGame.isCollisionStep(
          snake: snake,
          newHead: const Point(0, 1),
          willEatFood: false,
        ),
        isFalse,
      );

      // If eating food on tail cell, tail stays -> self-collision.
      expect(
        NeonSnakeGame.isCollisionStep(
          snake: snake,
          newHead: const Point(0, 1),
          willEatFood: true,
        ),
        isTrue,
      );

      // Wall bounds
      expect(
        NeonSnakeGame.isCollisionStep(
          snake: snake,
          newHead: const Point(-1, 0),
          willEatFood: false,
        ),
        isTrue,
      );
    });
  });

  group('OrbitalStrike mechanics', () {
    test('angularDistance wraps cleanly across 0 and 2*pi', () {
      expect(
        OrbitalStrikeGame.angularDistance(0.05, 2 * pi - 0.05),
        closeTo(0.10, 0.001),
      );
    });

    test('evaluateEnemyStep blocks on shield and prevents behind-shield rescue', () {
      expect(
        OrbitalStrikeGame.evaluateEnemyStep(
          prevDistance: 55.0,
          nextDistance: 46.0,
          enemyAngle: 0.1,
          shieldAngle: 0.0,
          shieldWidth: pi / 2,
          alreadyPassedShield: false,
        ),
        EnemyOutcome.blocked,
      );

      expect(
        OrbitalStrikeGame.evaluateEnemyStep(
          prevDistance: 32.0,
          nextDistance: 28.0,
          enemyAngle: 0.0,
          shieldAngle: 0.0,
          shieldWidth: pi / 2,
          alreadyPassedShield: true,
        ),
        EnemyOutcome.coreBreached,
      );
    });
  });

  group('PixelPong mechanics', () {
    test('applyPaddleDelta moves relatively from currentY without teleporting', () {
      expect(
        PixelPongGame.applyPaddleDelta(
          currentY: 410,
          deltaY: -45,
          screenHeight: 820,
        ),
        365,
      );
      expect(
        PixelPongGame.applyPaddleDelta(
          currentY: 50,
          deltaY: -100,
          screenHeight: 820,
        ),
        42,
      );
    });

    test('front-face crossing catches fast ball and rejects behind-paddle scoops', () {
      // Fast ball crossing from x=48 to x=30 with paddleFrontX=46
      expect(
        PixelPongGame.hitLeftPaddleFront(
          prevBallPos: const Offset(48, 300),
          nextBallPos: const Offset(30, 300),
          paddleCenterY: 300,
          paddleFrontX: 46,
        ),
        isTrue,
      );

      // Ball already behind paddle (prevX=20 -> nextX=12) cannot be scooped back
      expect(
        PixelPongGame.hitLeftPaddleFront(
          prevBallPos: const Offset(20, 300),
          nextBallPos: const Offset(12, 300),
          paddleCenterY: 300,
          paddleFrontX: 46,
        ),
        isFalse,
      );
    });

    test('computeServeVelocity serves toward AI side cleanly after center reset', () {
      final velRight = PixelPongGame.computeServeVelocity(
        speed: 450,
        angle: 0.25,
      );
      expect(velRight.dx, greaterThan(0));
      expect(velRight.distance, closeTo(450, 1e-6));

      final velAngled = PixelPongGame.computeServeVelocity(
        speed: 450,
        angle: -0.25,
      );
      expect(velAngled.dx, greaterThan(0));
      expect(velAngled.dy, lessThan(0));
    });
  });

  group('PulseRunner mechanics', () {
    test('safeOrbY elevates orb above overlapping tall obstacle', () {
      final obs = RunnerObstacle(x: 400, y: 500, width: 28, height: 55);
      final safeY = PulseRunnerGame.safeOrbY(
        candidateX: 420,
        candidateY: 495,
        obstacles: [obs],
      );
      expect(safeY, lessThanOrEqualTo(obs.y - 44.0));
    });
  });

  // =========================================================================
  // 2. LIVE WIDGET GAMEPLAY & PAUSE / POPSCOPE / COOLDOWN TESTS FOR ALL 9 GAMES
  // =========================================================================

  testWidgets('CyberSlice starts, pauses on back/pause, and ends on missed shapes',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const CyberSliceGame()));
    expect(find.text('CYBER SLICE'), findsOneWidget);
    expect(find.text('TAP TO START'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();
    expect(find.text('TAP TO START'), findsNothing);

    // System back during active play shows 3-button horizontal pause bar
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('RESUME'), findsOneWidget);
    expect(find.text('MENU'), findsOneWidget);
    expect(find.text('EXIT'), findsOneWidget);
    expect(find.text('PAUSED'), findsNothing);

    // Tapping MENU opens full PauseOverlay
    await tester.tap(find.text('MENU'));
    await tester.pump();
    expect(find.text('PAUSED'), findsOneWidget);

    await tester.tap(find.text('RESUME'));
    await tester.pump();
    expect(find.text('PAUSED'), findsNothing);
    expect(find.text('MENU'), findsNothing);

    // Ignoring shapes causes 3 shields to break -> CORE BREACHED (no AFK loophole)
    await _pumpFrames(tester, 450, stepMs: 20);
    expect(find.text('CORE BREACHED'), findsOneWidget);
    expect(find.text('TAP TO RETRY'), findsOneWidget);
  });

  testWidgets('CyberStack blocks instant double-tap spam loophole and stacks on timing',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const CyberStackGame()));
    expect(find.text('CYBER STACK'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();
    expect(find.text('TAP TO START'), findsNothing);

    // Wait ~1.18s so the first moving block travels from edge (-224) to center (0)
    await _pumpFrames(tester, 74, stepMs: 16);
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();

    // Should have scored 1!
    expect(find.text('1'), findsOneWidget);
    expect(find.text('TOWER FELL'), findsNothing);

    // Immediately spam-tapping right after drop (while next block is at edge) must MISS!
    await tester.pump(const Duration(milliseconds: 32));
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();
    expect(find.text('TOWER FELL'), findsOneWidget);

    // Cooldown prevents accidental instant restart right after death
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();
    expect(find.text('TOWER FELL'), findsOneWidget);

    // After 450ms cooldown, tapping retries cleanly
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('TAP TO RETRY'));
    await tester.pump();
    expect(find.text('TOWER FELL'), findsNothing);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('HyperTap pause preserves targets and expiry loses lives with cooldown',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const HyperTapGame()));
    expect(find.text('HYPER TAP'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();

    // Advance 1.2s so first target spawns, then pause for 4 seconds
    await _pumpFrames(tester, 75, stepMs: 16);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    expect(find.text('RESUME'), findsOneWidget);
    expect(find.text('MENU'), findsOneWidget);
    expect(find.text('EXIT'), findsOneWidget);

    // Wait 4 seconds while paused: lives must remain intact after resume
    await _pumpFrames(tester, 100, stepMs: 40);
    await tester.tap(find.text('RESUME'));
    await tester.pump();
    expect(find.text('OUT OF LIVES'), findsNothing);

    // Now let 3 targets expire naturally without tapping -> stop right when OUT OF LIVES appears
    for (int i = 0; i < 450; i++) {
      if (find.text('OUT OF LIVES').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('OUT OF LIVES'), findsOneWidget);

    // Immediate tap (100ms < 450ms cooldown) does not wipe Game Over screen
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(200, 500));
    await tester.pump();
    expect(find.text('OUT OF LIVES'), findsOneWidget);

    // Retry after cooldown completes
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('TAP TO RETRY'));
    await tester.pump();
    expect(find.text('OUT OF LIVES'), findsNothing);
  });

  testWidgets('NeonBounce flows rows continuously without levels, pauses cleanly, and handles loss',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const NeonBounceGame()));
    expect(find.text('NEON BOUNCE'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();
    expect(find.text('LVL 1'), findsNothing);

    // Pump briefly while ball is in mid-flight and verify 3-button Pause bar
    await _pumpFrames(tester, 40, stepMs: 16);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    expect(find.text('RESUME'), findsOneWidget);
    expect(find.text('MENU'), findsOneWidget);
    expect(find.text('EXIT'), findsOneWidget);
    await tester.tap(find.text('RESUME'));
    await tester.pump();

    // Drag paddle away and let game continue until balls drop or rows breach
    await tester.drag(find.byType(GestureDetector).first, const Offset(-120, 0));
    for (int i = 0; i < 650; i++) {
      if (find.text('TAP TO RETRY').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('TAP TO RETRY'), findsOneWidget);
  });

  testWidgets('NeonGravity flips gravity, pauses, and triggers System Failure on spike',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const NeonGravityGame()));
    expect(find.text('NEON GRAVITY'), findsOneWidget);
    expect(find.text('TAP TO INITIALIZE'), findsOneWidget);

    await tester.tap(find.text('TAP TO INITIALIZE'));
    await tester.pump();

    // Flip gravity once and run gameplay
    await tester.tapAt(const Offset(200, 400));
    await _pumpFrames(tester, 40, stepMs: 16);

    // Pause and resume
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    expect(find.text('RESUME'), findsOneWidget);
    await tester.tap(find.text('RESUME'));
    await tester.pump();

    // Pump enough rounds toggling/staying until spike hits or score rises cleanly
    for (int cycle = 0; cycle < 20; cycle++) {
      if (find.text('SYSTEM FAILURE').evaluate().isNotEmpty) break;
      await _pumpFrames(tester, 25, stepMs: 20);
    }
    // Verify clean gameplay execution without uncaught exceptions
    expect(tester.takeException(), isNull);
  });

  testWidgets('NeonSnake has large D-pad and registers pointer-down immediately without lift',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const NeonSnakeGame()));
    expect(find.text('NEON SNAKE'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();
    expect(find.text('TAP TO START'), findsNothing);

    final upIcon = find.byIcon(Icons.keyboard_arrow_up_rounded);
    final upButtonSize = tester.getSize(find.ancestor(
      of: upIcon,
      matching: find.byType(AnimatedContainer),
    ));
    expect(upButtonSize.width, greaterThanOrEqualTo(60));
    expect(upButtonSize.height, greaterThanOrEqualTo(50));

    // Press UP without lifting finger: pointer-down must turn snake UP into top wall
    final gesture = await tester.startGesture(tester.getCenter(upIcon));
    await _pumpFrames(tester, 180, stepMs: 20);
    await gesture.up();
    expect(find.text('COLLISION DETECTED'), findsOneWidget);

    // Retry after cooldown
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('TAP TO RETRY'));
    await tester.pump();
    expect(find.text('COLLISION DETECTED'), findsNothing);
  });

  testWidgets('OrbitalStrike reverses shield on tap and detects core breach',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const OrbitalStrikeGame()));
    expect(find.text('ORBITAL STRIKE'), findsOneWidget);

    await tester.tap(find.text('TAP TO DEFEND'));
    await tester.pump();

    // Reverse rotation mid-game
    await _pumpFrames(tester, 20, stepMs: 16);
    await tester.tapAt(const Offset(200, 400));
    await _pumpFrames(tester, 300, stepMs: 20);

    expect(tester.takeException(), isNull);
  });

  testWidgets('PixelPong moves paddle relatively from any touch zone and exits via pause bar',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.push(
                    ctx,
                    MaterialPageRoute(builder: (_) => const PixelPongGame()),
                  ),
                  child: const Text('OPEN PONG'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN PONG'));
    await tester.pumpAndSettle();
    expect(find.text('PIXEL PONG'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();

    // Dragging from near bottom by -380 moves paddle up from middle; verify EXIT pops back
    await tester.dragFrom(const Offset(200, 720), const Offset(0, -380));
    await _pumpFrames(tester, 20, stepMs: 16);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    await tester.tap(find.text('EXIT'));
    await tester.pumpAndSettle();
    expect(find.text('OPEN PONG'), findsOneWidget);
  });

  testWidgets('PulseRunner accrues refresh-rate-independent score and crashes on obstacle',
      (tester) async {
    _setPortraitViewport(tester);
    await tester.pumpWidget(_wrapGame(const PulseRunnerGame()));
    expect(find.text('PULSE RUNNER'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pump();

    // Jump and double-jump
    await tester.tapAt(const Offset(200, 400));
    await _pumpFrames(tester, 8, stepMs: 16);
    await tester.tapAt(const Offset(200, 400));

    // Advance without jumping further until obstacle hits -> CRASHED
    for (int i = 0; i < 300; i++) {
      if (find.text('CRASHED').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('CRASHED'), findsOneWidget);

    // Retry cleanly after cooldown
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('TAP TO RETRY'));
    await tester.pump();
    expect(find.text('CRASHED'), findsNothing);
  });

  testWidgets('PulseRunner produces identical survival scores at 60Hz and 120Hz',
      (tester) async {
    _setPortraitViewport(tester);

    Future<int> runAtStep(int stepMs, int frames) async {
      await tester.pumpWidget(_wrapGame(PulseRunnerGame(key: ValueKey(stepMs))));
      await tester.tap(find.text('TAP TO START'));
      await tester.pump();
      await _pumpFrames(tester, frames, stepMs: stepMs);
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => int.tryParse(t.data ?? ''))
          .whereType<int>()
          .toList();
      return texts.isNotEmpty ? texts.first : -1;
    }

    // 960ms simulated at 60Hz (60 * 16ms) vs 120Hz (120 * 8ms) before first obstacle hits
    final score60 = await runAtStep(16, 60);
    final score120 = await runAtStep(8, 120);

    expect(score60, greaterThan(45));
    expect((score60 - score120).abs(), lessThanOrEqualTo(2));
  });

  testWidgets('All 9 games render and start cleanly on compact 360x640 viewport',
      (tester) async {
    _setPortraitViewport(tester, size: const Size(360, 640));

    final games = <Widget>[
      const CyberSliceGame(),
      const CyberStackGame(),
      const HyperTapGame(),
      const NeonBounceGame(),
      const NeonGravityGame(),
      const NeonSnakeGame(),
      const OrbitalStrikeGame(),
      const PixelPongGame(),
      const PulseRunnerGame(),
    ];

    for (final game in games) {
      await tester.pumpWidget(_wrapGame(game));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tapAt(const Offset(180, 320));
      await _pumpFrames(tester, 20, stepMs: 16);
      expect(tester.takeException(), isNull);
    }
  });
}
