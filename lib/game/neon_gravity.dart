import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class NeonGravityGame extends ConsumerStatefulWidget {
  final String? uid;
  const NeonGravityGame({super.key, this.uid});

  static const double laneOffset = 80.0;

  /// Tapered triangle-vs-player collision check matching visual spike geometry.
  @visibleForTesting
  static bool checkSpikeCollision({
    required double playerX,
    required double playerYNorm,
    required double centerY,
    required List<Obstacle> obstacles,
  }) {
    final double pY = centerY + (playerYNorm * laneOffset);
    const double playerHalfSize = 13.0; // Forgiving core of 32x32 visual cube
    const double spikeHalfBase = 20.0;
    const double spikeHeight = 35.0;

    for (final obs in obstacles) {
      final double baseY =
          centerY + (obs.isTop ? -laneOffset - 20 : laneOffset + 20);
      final double tipY =
          obs.isTop ? baseY + spikeHeight : baseY - spikeHeight;

      final double minSpikeY = min(baseY, tipY);
      final double maxSpikeY = max(baseY, tipY);

      final double playerTop = pY - playerHalfSize;
      final double playerBottom = pY + playerHalfSize;

      if (playerBottom < minSpikeY || playerTop > maxSpikeY) {
        continue;
      }

      // Compute deepest vertical penetration into the triangle to get spike width
      final double closestToBaseY =
          obs.isTop ? max(playerTop, baseY) : min(playerBottom, baseY);
      final double distFromTip =
          (closestToBaseY - tipY).abs().clamp(0.0, spikeHeight);
      final double spikeHalfWidthAtY =
          spikeHalfBase * (distFromTip / spikeHeight);

      if ((playerX - obs.x).abs() < spikeHalfWidthAtY + playerHalfSize - 2.0) {
        return true;
      }
    }
    return false;
  }

  @override
  ConsumerState<NeonGravityGame> createState() => _NeonGravityGameState();
}

class _NeonGravityGameState extends ConsumerState<NeonGravityGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<NeonGravityGame> {
  // ── Game constants ────────────────────────────────────────────────────────
  static const double _laneOffset = NeonGravityGame.laneOffset;
  static const double _playerX = 50.0;
  static const double _baseSpeed = 300.0; // px/sec (5.0 * 60)
  static const double _maxSpeed = 680.0; // px/sec

  // ── Game state ────────────────────────────────────────────────────────────
  double playerY = 1;
  double playerTargetY = 1;
  List<Offset> trail = [];
  List<Obstacle> obstacles = [];
  double _spawnTimer = 0.0;
  double _nextSpawnDelay = 0.7;
  double _elapsedSeconds = 0.0;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  final Random random = Random();

  @override
  String get gameId => 'neon_gravity';

  @override
  String? get playerUid => widget.uid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.of(context).size;
    _screenWidth = size.width;
    _screenHeight = size.height;
  }

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
  }

  void _startGame() {
    playerY = 1;
    playerTargetY = 1;
    obstacles = [];
    trail = [];
    _spawnTimer = 0.0;
    _nextSpawnDelay = 0.65;
    _elapsedSeconds = 0.0;
    beginGameLoop();
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0 || _screenWidth <= 0 || _screenHeight <= 0) return;

    _elapsedSeconds += dt;

    // Frame-rate independent smooth lane transition
    playerY += (playerTargetY - playerY) * (1.0 - exp(-14.0 * dt));

    final int level = (scoreNotifier.value / 10).floor();
    final double dynamicSpeed =
        (_baseSpeed + (level * 32.0)).clamp(_baseSpeed, _maxSpeed);

    // Scroll existing trail behind player so it forms a true jet stream
    final double pY = (_screenHeight / 2) + (playerY * _laneOffset);
    for (int i = 0; i < trail.length; i++) {
      trail[i] = Offset(trail[i].dx - dynamicSpeed * dt, trail[i].dy);
    }
    trail.removeWhere((p) => p.dx < -30);
    trail.insert(0, Offset(_playerX, pY));
    if (trail.length > 18) trail.removeLast();

    // Move obstacles
    for (final obs in obstacles) {
      obs.x -= dynamicSpeed * dt;
    }

    // Remove off-screen obstacles and update score
    int scored = 0;
    obstacles.removeWhere((obs) {
      if (obs.x < -40) {
        scored++;
        return true;
      }
      return false;
    });
    if (scored > 0) {
      addScore(scored);
    }

    // Spawn new obstacles with fair double-obstacle spacing
    _spawnTimer += dt;
    if (_spawnTimer >= _nextSpawnDelay) {
      final bool firstIsTop = random.nextBool();
      obstacles.add(Obstacle(x: _screenWidth + 50, isTop: firstIsTop));

      double extraDelay = 0.0;
      if (level >= 2 && random.nextDouble() < (level * 0.08).clamp(0.0, 0.4)) {
        final double doubleGap = max(175.0, dynamicSpeed * 0.35);
        obstacles.add(Obstacle(
          x: _screenWidth + 50 + doubleGap,
          isTop: !firstIsTop,
        ));
        extraDelay = doubleGap / dynamicSpeed;
      }

      _spawnTimer = 0.0;
      final double baseInterval =
          (1.6 / (1 + (level * 0.22))).clamp(0.50, 1.8);
      _nextSpawnDelay = baseInterval + extraDelay;
    }

    if (NeonGravityGame.checkSpikeCollision(
      playerX: _playerX,
      playerYNorm: playerY,
      centerY: _screenHeight / 2,
      obstacles: obstacles,
    )) {
      triggerGameOver();
    }
  }

  void _onTap() {
    if (isPausedNotifier.value) return;
    if (!isStartedNotifier.value || isGameOverNotifier.value) {
      if (canStartOrRetry) _startGame();
    } else {
      playerTargetY = -playerTargetY;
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
                      painter: NeonPainter(
                        playerY: playerY,
                        playerX: _playerX,
                        obstacles: obstacles,
                        graphicsQuality: graphicsQuality,
                        trail: trail,
                        elapsedSeconds: _elapsedSeconds,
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
                              Shadow(color: Colors.cyan, blurRadius: 10)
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
                                color: Colors.cyanAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.cyanAccent),
                              ),
                              child: const Text(
                                '★ NEW RECORD ★',
                                style: TextStyle(
                                  color: Colors.cyanAccent,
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 34, vertical: 30),
                          margin: const EdgeInsets.symmetric(horizontal: 30),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D0D2B).withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: (gameOver
                                      ? Colors.redAccent
                                      : Colors.cyanAccent)
                                  .withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (gameOver
                                        ? Colors.redAccent
                                        : Colors.cyanAccent)
                                    .withValues(alpha: 0.3),
                                blurRadius: 30,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                gameOver ? Icons.error_outline : Icons.bolt,
                                color: gameOver
                                    ? Colors.redAccent
                                    : Colors.cyanAccent,
                                size: 48,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                gameOver ? 'SYSTEM FAILURE' : 'NEON GRAVITY',
                                style: TextStyle(
                                  color: gameOver
                                      ? Colors.redAccent
                                      : Colors.cyanAccent,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2,
                                ),
                              ),
                              if (gameOver) ...[
                                const SizedBox(height: 8),
                                ValueListenableBuilder<int>(
                                  valueListenable: scoreNotifier,
                                  builder: (context, score, _) => Column(
                                    children: [
                                      Text(
                                        'Score: $score',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 32,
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
                              ],
                              const SizedBox(height: 16),
                              const Text(
                                'Tap anywhere to flip gravity between tracks.\nDodge incoming red cyber spikes!',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 22),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 10),
                                decoration: BoxDecoration(
                                  color: (gameOver
                                          ? Colors.redAccent
                                          : Colors.cyanAccent)
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: gameOver
                                          ? Colors.redAccent
                                          : Colors.cyanAccent),
                                ),
                                child: Text(
                                  gameOver
                                      ? 'TAP TO RETRY'
                                      : 'TAP TO INITIALIZE',
                                  style: TextStyle(
                                    color: gameOver
                                        ? Colors.redAccent
                                        : Colors.cyanAccent,
                                    fontSize: 14,
                                    letterSpacing: 3,
                                    fontWeight: FontWeight.w900,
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

class Obstacle {
  double x;
  bool isTop;
  Obstacle({required this.x, required this.isTop});
}

class NeonPainter extends CustomPainter {
  final double playerY;
  final double playerX;
  final List<Obstacle> obstacles;
  final GraphicsQuality graphicsQuality;
  final List<Offset> trail;
  final double elapsedSeconds;

  NeonPainter({
    required this.playerY,
    required this.playerX,
    required this.obstacles,
    required this.graphicsQuality,
    required this.trail,
    required this.elapsedSeconds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    const laneOffset = 80.0;

    // ── 0. Moving Grid Background ─────────────────────────────────────────
    final gridPaint = Paint()
      ..color = Colors.cyan.withValues(alpha: 0.08)
      ..strokeWidth = 1;

    final double offsetX = (elapsedSeconds * 100.0) % 40;
    for (double x = -offsetX; x < size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // ── 1. Lane Glow / Core Lines ─────────────────────────────────────────
    final laneGlowPaint = Paint()
      ..color = Colors.cyan.withValues(alpha: 0.4)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;

    final laneCorePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;

    if (graphicsQuality != GraphicsQuality.low) {
      laneGlowPaint.maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        graphicsQuality == GraphicsQuality.high ? 4 : 2,
      );
      if (graphicsQuality == GraphicsQuality.high) {
        final broadGlow = Paint()
          ..color = Colors.cyan.withValues(alpha: 0.15)
          ..strokeWidth = 12
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
        canvas.drawLine(Offset(0, centerY - laneOffset - 20),
            Offset(size.width, centerY - laneOffset - 20), broadGlow);
        canvas.drawLine(Offset(0, centerY + laneOffset + 20),
            Offset(size.width, centerY + laneOffset + 20), broadGlow);
      }
    }

    canvas.drawLine(Offset(0, centerY - laneOffset - 20),
        Offset(size.width, centerY - laneOffset - 20), laneGlowPaint);
    canvas.drawLine(Offset(0, centerY - laneOffset - 20),
        Offset(size.width, centerY - laneOffset - 20), laneCorePaint);
    canvas.drawLine(Offset(0, centerY + laneOffset + 20),
        Offset(size.width, centerY + laneOffset + 20), laneGlowPaint);
    canvas.drawLine(Offset(0, centerY + laneOffset + 20),
        Offset(size.width, centerY + laneOffset + 20), laneCorePaint);

    // ── 2. Obstacles ──────────────────────────────────────────────────────
    final obsPaint = Paint()
      ..color = Colors.redAccent
      ..style = PaintingStyle.fill;

    final obsCoreStroke = Paint()
      ..color = Colors.white.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    if (graphicsQuality != GraphicsQuality.low) {
      obsPaint.maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        graphicsQuality == GraphicsQuality.high ? 8 : 4,
      );
    }

    for (final obs in obstacles) {
      final oY = centerY + (obs.isTop ? -laneOffset - 20 : laneOffset + 20);
      final path = Path();
      if (obs.isTop) {
        path.moveTo(obs.x - 20, oY);
        path.lineTo(obs.x + 20, oY);
        path.lineTo(obs.x, oY + 35);
      } else {
        path.moveTo(obs.x - 20, oY);
        path.lineTo(obs.x + 20, oY);
        path.lineTo(obs.x, oY - 35);
      }
      path.close();
      canvas.drawPath(path, obsPaint);
      canvas.drawPath(path, obsCoreStroke);

      if (graphicsQuality == GraphicsQuality.high) {
        canvas.drawPath(
          path,
          Paint()
            ..color = Colors.red.withValues(alpha: 0.25)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
        );
      }
    }

    // ── 3. Player Trail ───────────────────────────────────────────────────
    if (graphicsQuality != GraphicsQuality.low) {
      for (int i = 0; i < trail.length; i++) {
        final opacity = (1.0 - (i / trail.length)) * 0.5;
        canvas.drawCircle(
          trail[i],
          15.0 * (1.0 - (i / trail.length)),
          Paint()
            ..color = Colors.cyanAccent.withValues(alpha: opacity)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
      }
    }

    // ── 4. Player ─────────────────────────────────────────────────────────
    final pY = centerY + (playerY * laneOffset);
    final playerRect =
        Rect.fromCenter(center: Offset(playerX, pY), width: 32, height: 32);

    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(playerRect.inflate(4), const Radius.circular(8)),
        Paint()
          ..color = Colors.cyanAccent.withValues(alpha: 0.3)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal,
              graphicsQuality == GraphicsQuality.high ? 15 : 8),
      );
    }

    canvas.drawRRect(
        RRect.fromRectAndRadius(playerRect, const Radius.circular(6)),
        Paint()..color = Colors.cyanAccent);
    canvas.drawRRect(
        RRect.fromRectAndRadius(playerRect.deflate(6), const Radius.circular(4)),
        Paint()..color = Colors.white);

    // ── 5. Speed Lines ────────────────────────────────────────────────────
    final speedLinePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.15)
      ..strokeWidth = 1.2;

    for (int i = 0; i < 8; i++) {
      final double lx = (elapsedSeconds * 400.0 + i * 200) % size.width;
      final double ly =
          (i * size.height / 8 + (sin(elapsedSeconds + i) * 20)) % size.height;
      canvas.drawLine(Offset(size.width - lx, ly),
          Offset(size.width - lx - 40, ly), speedLinePaint);
    }
  }

  @override
  bool shouldRepaint(covariant NeonPainter old) => true;
}
