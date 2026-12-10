import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class HyperTapGame extends ConsumerStatefulWidget {
  final String? uid;
  const HyperTapGame({super.key, this.uid});

  @visibleForTesting
  static int selectBestTargetIndex(Offset position, List<TapTarget> targets) {
    int bestIndex = -1;
    double bestDist = double.infinity;
    double bestProgress = -1.0;

    for (int i = 0; i < targets.length; i++) {
      final t = targets[i];
      final double hitRadius = max(t.baseRadius + 12, 44.0);
      final double dist = (position - t.pos).distance;
      if (dist <= hitRadius) {
        if (dist < bestDist - 4.0 ||
            ((dist - bestDist).abs() <= 4.0 && t.progress > bestProgress)) {
          bestIndex = i;
          bestDist = dist;
          bestProgress = t.progress;
        }
      }
    }
    return bestIndex;
  }

  @override
  ConsumerState<HyperTapGame> createState() => _HyperTapGameState();
}

class _HyperTapGameState extends ConsumerState<HyperTapGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<HyperTapGame> {
  // ── Cached screen size & safe insets ──────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;
  double _safeTop = 0;
  double _safeBottom = 0;

  // ── Game constants ────────────────────────────────────────────────────────
  static const int maxLives = 3;
  static const double _initialLifespanMs = 2200;
  static const double _minLifespanMs = 850;
  static const double _initialSpawnIntervalMs = 1100;
  static const double _minSpawnIntervalMs = 420;

  // ── Game state ────────────────────────────────────────────────────────────
  List<TapTarget> _targets = [];
  List<TapRipple> _ripples = [];
  int _lives = maxLives;
  double _spawnIntervalMs = _initialSpawnIntervalMs;
  double _spawnTimerMs = 0;

  final ValueNotifier<int> _livesNotifier = ValueNotifier(maxLives);
  final ValueNotifier<int> _comboNotifier = ValueNotifier(0);

  final Random _random = Random();

  @override
  String get gameId => 'hyper_tap';

  @override
  String? get playerUid => widget.uid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mq = MediaQuery.of(context);
    _screenWidth = mq.size.width;
    _screenHeight = mq.size.height;
    _safeTop = mq.padding.top;
    _safeBottom = mq.padding.bottom;
  }

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
  }

  void _startGame() {
    _lives = maxLives;
    _livesNotifier.value = maxLives;
    _comboNotifier.value = 0;
    _targets = [];
    _ripples = [];
    _spawnIntervalMs = _initialSpawnIntervalMs;
    _spawnTimerMs = _initialSpawnIntervalMs * 0.7; // Spawn first target quickly
    beginGameLoop();
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0) return;

    final double dtMs = dt * 1000.0;

    // Update ripples
    for (final r in _ripples) {
      r.update(dt);
    }
    _ripples.removeWhere((r) => r.isDead);

    // Update active target lifespans using accumulated active time (pause-safe)
    int expiredCount = 0;
    _targets.removeWhere((t) {
      t.elapsedMs += dtMs;
      t.progress = (t.elapsedMs / t.lifespan).clamp(0.0, 1.0);
      if (t.elapsedMs >= t.lifespan) {
        expiredCount++;
        _ripples.add(TapRipple(pos: t.pos, color: Colors.redAccent));
        return true;
      }
      return false;
    });

    if (expiredCount > 0) {
      _lives = (_lives - expiredCount).clamp(0, maxLives);
      _comboNotifier.value = 0;
      _livesNotifier.value = _lives;
      SettingsManager().triggerMediumHaptic();
      if (_lives <= 0) {
        triggerGameOver();
        return;
      }
    }

    // Spawn new target without overlapping existing targets
    _spawnTimerMs += dtMs;
    if (_spawnTimerMs >= _spawnIntervalMs) {
      _spawnTarget();
      _spawnTimerMs = 0;
      _spawnIntervalMs = (_spawnIntervalMs - 10)
          .clamp(_minSpawnIntervalMs, _initialSpawnIntervalMs);
    }
  }

  void _spawnTarget() {
    if (_screenWidth <= 0 || _screenHeight <= 0) return;

    const double paddingX = 56;
    final double topPadding = max(175.0, _safeTop + 145.0);
    final double bottomPadding = max(85.0, _safeBottom + 55.0);
    final double usableWidth = max(20.0, _screenWidth - paddingX * 2);
    final double usableHeight =
        max(20.0, _screenHeight - topPadding - bottomPadding);

    final double lifespan = (_initialLifespanMs - scoreNotifier.value * 4.5)
        .clamp(_minLifespanMs, _initialLifespanMs);

    Offset candidatePos = Offset.zero;
    bool foundValid = false;

    for (int attempt = 0; attempt < 12; attempt++) {
      final x = paddingX + _random.nextDouble() * usableWidth;
      final y = topPadding + _random.nextDouble() * usableHeight;
      candidatePos = Offset(x, y);

      bool tooClose = false;
      for (final t in _targets) {
        if ((t.pos - candidatePos).distance < 96) {
          tooClose = true;
          break;
        }
      }

      if (!tooClose) {
        foundValid = true;
        break;
      }
    }

    if (!foundValid && _targets.isNotEmpty) {
      return;
    }

    const colors = [
      Colors.amberAccent,
      Colors.cyanAccent,
      Colors.pinkAccent,
      Colors.limeAccent,
      Colors.purpleAccent,
    ];

    _targets.add(TapTarget(
      pos: candidatePos,
      lifespan: lifespan,
      baseRadius: 30 + _random.nextDouble() * 10,
      color: colors[_random.nextInt(colors.length)],
    ));
  }

  void _handleTap(Offset position) {
    if (!isActivelyPlaying) return;

    final int bestIndex =
        HyperTapGame.selectBestTargetIndex(position, _targets);

    if (bestIndex >= 0) {
      final t = _targets.removeAt(bestIndex);
      final nextCombo = _comboNotifier.value + 1;
      _comboNotifier.value = nextCombo;
      final multiplier = 1 + (nextCombo ~/ 5);
      final scoreGained =
          ((15 * (1.0 - t.progress * 0.5)) * multiplier).round();
      addScore(scoreGained);

      _ripples.add(TapRipple(pos: t.pos, color: t.color));
      SettingsManager().triggerLightHaptic();
      AudioManager().playSfx('hit.mp3');
    } else {
      _comboNotifier.value = 0;
    }
  }

  @override
  void dispose() {
    _livesNotifier.dispose();
    _comboNotifier.dispose();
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
          onTapDown: (details) {
            if (!isStartedNotifier.value || isGameOverNotifier.value) {
              if (canStartOrRetry) _startGame();
            } else {
              _handleTap(details.localPosition);
            }
          },
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: Listenable.merge([
                  arcadeController,
                  isStartedNotifier,
                  isGameOverNotifier,
                ]),
                builder: (context, _) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      painter: TapPainter(
                        targets: _targets,
                        ripples: _ripples,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Top Header (Score + Lives + Combo) ────────────────────────
              Positioned(
                top: 46,
                left: 0,
                right: 0,
                child: Column(
                  children: [
                    ValueListenableBuilder<int>(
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
                                Shadow(color: Colors.amberAccent, blurRadius: 15),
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
                                  color: Colors.amberAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.amberAccent),
                                ),
                                child: const Text(
                                  '★ NEW RECORD ★',
                                  style: TextStyle(
                                    color: Colors.amberAccent,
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
                    const SizedBox(height: 6),
                    ValueListenableBuilder<int>(
                      valueListenable: _livesNotifier,
                      builder: (context, lives, _) => Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          maxLives,
                          (i) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              i < lives
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: i < lives
                                  ? Colors.redAccent
                                  : Colors.white24,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: _comboNotifier,
                      builder: (context, combo, _) {
                        if (combo < 2) return const SizedBox.shrink();
                        final mult = 1 + (combo ~/ 5);
                        return Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.amberAccent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.amberAccent),
                          ),
                          child: Text(
                            'STREAK $combo · X$mult',
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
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
                            color: Colors.black.withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Colors.amberAccent.withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.amberAccent.withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? 'OUT OF LIVES' : 'HYPER TAP',
                                style: const TextStyle(
                                  color: Colors.amberAccent,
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
                                'Tap glowing target rings before they expire!\nBuild combo streaks for massive score multipliers.',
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
                                  color: Colors.amberAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.amberAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: const TextStyle(
                                    color: Colors.amberAccent,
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

class TapTarget {
  final Offset pos;
  final double lifespan;
  final double baseRadius;
  final Color color;
  double elapsedMs = 0.0;
  double progress = 0.0;

  TapTarget({
    required this.pos,
    required this.lifespan,
    required this.baseRadius,
    required this.color,
  });
}

class TapRipple {
  final Offset pos;
  final Color color;
  double radius = 10.0;
  double opacity = 1.0;

  TapRipple({required this.pos, required this.color});

  void update(double dt) {
    radius += 210.0 * dt;
    opacity = (opacity - 3.6 * dt).clamp(0.0, 1.0);
  }

  bool get isDead => opacity <= 0.0;
}

class TapPainter extends CustomPainter {
  final List<TapTarget> targets;
  final List<TapRipple> ripples;
  final GraphicsQuality graphicsQuality;

  TapPainter({
    required this.targets,
    required this.ripples,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final r in ripples) {
      final ripplePaint = Paint()
        ..color = r.color.withValues(alpha: r.opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawCircle(r.pos, r.radius, ripplePaint);
    }

    for (final t in targets) {
      final double countdownRadius = t.baseRadius + (35.0 * (1.0 - t.progress));

      if (graphicsQuality != GraphicsQuality.low) {
        canvas.drawCircle(
          t.pos,
          t.baseRadius + 6,
          Paint()
            ..color = t.color.withValues(alpha: 0.35)
            ..maskFilter = MaskFilter.blur(
                BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 12 : 6),
        );
      }

      canvas.drawCircle(
        t.pos,
        t.baseRadius,
        Paint()
          ..color = t.color.withValues(alpha: 0.25)
          ..style = PaintingStyle.fill,
      );

      canvas.drawCircle(
        t.pos,
        t.baseRadius,
        Paint()
          ..color = t.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );

      canvas.drawCircle(t.pos, 8, Paint()..color = Colors.white);

      canvas.drawCircle(
        t.pos,
        countdownRadius,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant TapPainter oldDelegate) => true;
}
