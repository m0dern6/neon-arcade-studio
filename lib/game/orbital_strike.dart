import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class OrbitalStrikeGame extends ConsumerStatefulWidget {
  final String? uid;
  const OrbitalStrikeGame({super.key, this.uid});

  static const double coreHitRadius = 29.0;
  static const double shieldInterceptMin = 36.0;
  static const double shieldInterceptMax = 52.0;

  /// Angular shortest distance between two angles in `[0, pi]`.
  @visibleForTesting
  static double angularDistance(double a, double b) =>
      atan2(sin(a - b), cos(a - b)).abs();

  @visibleForTesting
  static EnemyOutcome evaluateEnemyStep({
    required double prevDistance,
    required double nextDistance,
    required double enemyAngle,
    required double shieldAngle,
    required double shieldWidth,
    required bool alreadyPassedShield,
  }) {
    if (!alreadyPassedShield &&
        prevDistance >= shieldInterceptMin &&
        nextDistance <= shieldInterceptMax) {
      final diff = angularDistance(shieldAngle, enemyAngle);
      if (diff <= (shieldWidth / 2) + 0.14) {
        return EnemyOutcome.blocked;
      }
    }

    if (nextDistance <= coreHitRadius) {
      return EnemyOutcome.coreBreached;
    }

    return EnemyOutcome.approaching;
  }

  @override
  ConsumerState<OrbitalStrikeGame> createState() => _OrbitalStrikeGameState();
}

class _OrbitalStrikeGameState extends ConsumerState<OrbitalStrikeGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<OrbitalStrikeGame> {
  // ── Game constants ────────────────────────────────────────────────────────
  static const double shieldInterceptMin =
      OrbitalStrikeGame.shieldInterceptMin;

  // ── Game state ────────────────────────────────────────────────────────────
  double shieldAngle = 0;
  double shieldRotationDirection = 1.0;
  double shieldWidth = pi / 2;
  List<Enemy> enemies = [];
  double _spawnIntervalSec = 1.8;
  double _spawnTimerSec = 0.0;

  final Random random = Random();

  @override
  String get gameId => 'orbital';

  @override
  String? get playerUid => widget.uid;

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
  }

  void _startGame() {
    enemies = [];
    shieldAngle = 0;
    shieldRotationDirection = 1.0;
    shieldWidth = pi / 2;
    _spawnIntervalSec = 1.8;
    _spawnTimerSec = 1.35; // First threat arrives promptly
    beginGameLoop();
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0) return;

    final int score = scoreNotifier.value;

    // Rotate shield with smooth, readable speed cap
    final double rotationSpeed = (3.8 + score * 0.045).clamp(3.8, 6.4); // rad/s
    shieldAngle += rotationSpeed * shieldRotationDirection * dt;

    // Dynamic shield width (90 deg down to 50 deg)
    shieldWidth = ((pi / 2) - (score * 0.008)).clamp(pi / 3.6, pi / 2);

    // Move enemies deterministically and evaluate intercept/breach
    final List<Enemy> toRemove = [];
    for (final enemy in enemies) {
      final prevDist = enemy.distance;
      enemy.distance -= enemy.speed * dt;

      final outcome = OrbitalStrikeGame.evaluateEnemyStep(
        prevDistance: prevDist,
        nextDistance: enemy.distance,
        enemyAngle: enemy.angle,
        shieldAngle: shieldAngle,
        shieldWidth: shieldWidth,
        alreadyPassedShield: enemy.passedShield,
      );

      if (outcome == EnemyOutcome.blocked) {
        addScore(1);
        toRemove.add(enemy);
        AudioManager().playSfx('hit.mp3');
        SettingsManager().triggerLightHaptic();
      } else if (outcome == EnemyOutcome.coreBreached) {
        triggerGameOver();
        return;
      } else if (enemy.distance < shieldInterceptMin) {
        enemy.passedShield = true;
      }
    }
    enemies.removeWhere(toRemove.contains);

    // Spawn enemies on pausable dt timer
    _spawnTimerSec += dt;
    if (_spawnTimerSec >= _spawnIntervalSec) {
      final double baseAngle = random.nextDouble() * 2 * pi;
      final double enemySpeed =
          (120.0 + score * 2.4 + random.nextDouble() * 18.0).clamp(120.0, 285.0);
      const double spawnDist = 390.0;

      enemies.add(Enemy(
        angle: baseAngle,
        distance: spawnDist,
        speed: enemySpeed,
      ));

      // Opposite-angle pair spaced so 180-deg shield rotation is always physically possible
      if (score >= 15 && random.nextDouble() < 0.22) {
        final double rotationTimeForPi = pi / rotationSpeed;
        final double extraDist = enemySpeed * rotationTimeForPi * 1.25;
        enemies.add(Enemy(
          angle: (baseAngle + pi) % (2 * pi),
          distance: spawnDist + extraDist,
          speed: enemySpeed,
        ));
      }

      _spawnTimerSec = 0.0;
      _spawnIntervalSec = (_spawnIntervalSec - 0.032).clamp(0.55, 1.8);
    }
  }

  void _onTap() {
    if (isPausedNotifier.value) return;
    if (!isStartedNotifier.value || isGameOverNotifier.value) {
      if (canStartOrRetry) _startGame();
    } else {
      shieldRotationDirection = -shieldRotationDirection;
      AudioManager().playSfx('jump.mp3');
      SettingsManager().triggerLightHaptic();
    }
  }

  @override
  void dispose() {
    disposeArcadeLoop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final graphicsQuality = ref.watch(graphicsQualityProvider);

    return buildArcadePopScope(
      child: Scaffold(
        backgroundColor: const Color(0xFF0D0D2B),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _onTap(),
          child: Stack(
            children: [
              // ── Game Canvas ───────────────────────────────────────────────
              AnimatedBuilder(
                animation: Listenable.merge([
                  arcadeController,
                  isStartedNotifier,
                  isGameOverNotifier,
                ]),
                builder: (context, _) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      painter: OrbitalPainter(
                        shieldAngle: shieldAngle,
                        shieldWidth: shieldWidth,
                        enemies: enemies,
                        isGameOver: isGameOverNotifier.value,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score ─────────────────────────────────────────────────────
              Positioned(
                top: 52,
                left: 0,
                right: 0,
                child: Center(
                  child: ValueListenableBuilder<int>(
                    valueListenable: scoreNotifier,
                    builder: (context, score, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$score',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                            shadows: [
                              Shadow(color: Colors.pinkAccent, blurRadius: 15)
                            ],
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: isNewBestNotifier,
                          builder: (context, isNew, _) {
                            if (!isNew) return const SizedBox.shrink();
                            return Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.pinkAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.pinkAccent),
                              ),
                              child: const Text(
                                '★ NEW RECORD ★',
                                style: TextStyle(
                                  color: Colors.pinkAccent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // ── Start / Game-over overlay ─────────────────────────────────
              ValueListenableBuilder<bool>(
                valueListenable: isStartedNotifier,
                builder: (context, started, _) {
                  return ValueListenableBuilder<bool>(
                    valueListenable: isGameOverNotifier,
                    builder: (context, gameOver, _) {
                      if (started && !gameOver) return const SizedBox.shrink();
                      return Center(
                        child: Container(
                          padding: const EdgeInsets.all(30),
                          margin: const EdgeInsets.symmetric(horizontal: 30),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: Colors.pinkAccent.withValues(alpha: 0.8),
                                width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.pinkAccent.withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? 'CORE BREACHED' : 'ORBITAL STRIKE',
                                style: const TextStyle(
                                  color: Colors.pinkAccent,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 3,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (gameOver)
                                ValueListenableBuilder<int>(
                                  valueListenable: scoreNotifier,
                                  builder: (context, score, _) => Column(
                                    children: [
                                      Text(
                                        'Score: $score',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 22,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      if (bestScore > 0)
                                        Text(
                                          'Best: $bestScore',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 14,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 20),
                              const Text(
                                'Tap to reverse shield rotation.\nBlock incoming threats from entering the core!',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 24),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.pinkAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.pinkAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO DEFEND',
                                  style: const TextStyle(
                                    color: Colors.pinkAccent,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),

              ...buildTopControls(context),
              buildPauseOverlayLayer(),
            ],
          ),
        ),
      ),
    );
  }
}

enum EnemyOutcome { approaching, blocked, coreBreached }

class Enemy {
  final double angle;
  final double speed;
  double distance;
  bool passedShield = false;

  Enemy({
    required this.angle,
    required this.distance,
    this.speed = 120.0,
  });
}

class OrbitalPainter extends CustomPainter {
  final double shieldAngle;
  final double shieldWidth;
  final List<Enemy> enemies;
  final bool isGameOver;
  final GraphicsQuality graphicsQuality;

  static final Paint _coreWhite = Paint()..color = Colors.white;
  static final Paint _enemyCore = Paint()..color = Colors.white;

  OrbitalPainter({
    required this.shieldAngle,
    required this.shieldWidth,
    required this.enemies,
    required this.isGameOver,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Background rings
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (int i = 1; i <= 4; i++) {
      canvas.drawCircle(center, i * 100.0, ringPaint);
    }

    // Core
    final corePaint = Paint()..color = isGameOver ? Colors.red : Colors.pinkAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      corePaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 15 : 10);
      if (graphicsQuality == GraphicsQuality.high) {
        canvas.drawCircle(
          center,
          30,
          Paint()
            ..color =
                (isGameOver ? Colors.red : Colors.pink).withValues(alpha: 0.4)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
        );
      }
    }
    canvas.drawCircle(center, 25, corePaint);
    canvas.drawCircle(center, 15, _coreWhite);

    // Shield
    final shieldPaint = Paint()
      ..color = Colors.cyanAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    if (graphicsQuality != GraphicsQuality.low) {
      shieldPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 8 : 5);
      if (graphicsQuality == GraphicsQuality.high) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 45),
          shieldAngle - shieldWidth / 2,
          shieldWidth,
          false,
          Paint()
            ..color = Colors.cyanAccent.withValues(alpha: 0.4)
            ..strokeWidth = 12
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15),
        );
      }
    }

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 45),
      shieldAngle - shieldWidth / 2,
      shieldWidth,
      false,
      shieldPaint,
    );

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 45),
      shieldAngle - shieldWidth / 2,
      shieldWidth,
      false,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );

    // Enemies + off-screen edge warning indicators
    final enemyPaint = Paint()..color = Colors.amberAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      enemyPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 6 : 4);
    }

    for (final enemy in enemies) {
      final ex = center.dx + cos(enemy.angle) * enemy.distance;
      final ey = center.dy + sin(enemy.angle) * enemy.distance;

      if (ex < 12 || ex > size.width - 12 || ey < 12 || ey > size.height - 12) {
        final ix = ex.clamp(14.0, max(14.0, size.width - 14.0)).toDouble();
        final iy = ey.clamp(14.0, max(14.0, size.height - 14.0)).toDouble();
        canvas.drawCircle(
          Offset(ix, iy),
          5,
          Paint()..color = Colors.amberAccent.withValues(alpha: 0.55),
        );
      }

      canvas.drawCircle(Offset(ex, ey), 8, enemyPaint);
      canvas.drawCircle(Offset(ex, ey), 4, _enemyCore);

      canvas.drawLine(
        Offset(ex, ey),
        Offset(
          center.dx + cos(enemy.angle) * (enemy.distance + 20),
          center.dy + sin(enemy.angle) * (enemy.distance + 20),
        ),
        Paint()
          ..color = Colors.amber.withValues(alpha: 0.4)
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant OrbitalPainter old) => true;
}
