import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import 'audio_manager.dart';
import '../widgets/pause_overlay.dart';

class OrbitalStrikeGame extends ConsumerStatefulWidget {
  final String? uid;
  const OrbitalStrikeGame({super.key, this.uid});

  @override
  ConsumerState<OrbitalStrikeGame> createState() => _OrbitalStrikeGameState();
}

class _OrbitalStrikeGameState extends ConsumerState<OrbitalStrikeGame>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // ── Game state ────────────────────────────────────────────────────────────
  double shieldAngle = 0;
  double shieldRotationDirection = 1.0;
  double shieldWidth = pi / 2;
  List<Enemy> enemies = [];
  double spawnRate = 2000;
  int _lastSpawnMs = 0;
  int _bestScore = 0;

  final ValueNotifier<int> _score = ValueNotifier(0);
  final ValueNotifier<bool> _isGameOver = ValueNotifier(false);
  final ValueNotifier<bool> _isStarted = ValueNotifier(false);
  final ValueNotifier<bool> _isPaused = ValueNotifier(false);
  final ValueNotifier<bool> _isNewBest = ValueNotifier(false);

  final Random random = Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_update);
    _loadBestScore();
  }

  Future<void> _loadBestScore() async {
    _bestScore = await DatabaseService(uid: widget.uid).getBestScore('orbital');
  }

  void _startGame() {
    _score.value = 0;
    _isGameOver.value = false;
    _isStarted.value = true;
    _isNewBest.value = false;
    enemies = [];
    shieldAngle = 0;
    spawnRate = 2000;
    _lastSpawnMs = DateTime.now().millisecondsSinceEpoch;
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    _controller.repeat();
  }

  void _update() {
    if (_isGameOver.value || !_isStarted.value || _isPaused.value) return;

    final int score = _score.value;

    // Rotate shield
    final double rotationSpeed = 0.08 + (score * 0.002);
    shieldAngle += rotationSpeed * shieldRotationDirection;

    // Dynamic shield width
    shieldWidth = (pi / 2) - (score * 0.01).clamp(0, pi / 4);

    // Move enemies
    for (final enemy in enemies) {
      enemy.distance -= (2.0 + (score / 8) + (random.nextDouble() * (score / 20)));
    }

    _checkCollisions();

    // Spawn enemies
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastSpawnMs > spawnRate) {
      enemies.add(Enemy(angle: random.nextDouble() * 2 * pi, distance: 400));

      if (score >= 15 && random.nextDouble() < 0.2) {
        enemies.add(Enemy(
          angle: (enemies.last.angle + pi) % (2 * pi),
          distance: 450,
        ));
      }

      _lastSpawnMs = nowMs;
      if (spawnRate > 450) spawnRate -= 35;
    }
  }

  void _checkCollisions() {
    final List<Enemy> toRemove = [];
    for (final enemy in enemies) {
      if (enemy.distance < 45) {
        double normShield = shieldAngle % (2 * pi);
        double normEnemy = enemy.angle % (2 * pi);
        double diff = (normShield - normEnemy).abs();
        if (diff > pi) diff = 2 * pi - diff;

        if (diff < shieldWidth / 2) {
          _score.value++;
          if (_score.value > _bestScore && _bestScore > 0) {
            _isNewBest.value = true;
          }
          toRemove.add(enemy);
          AudioManager().playSfx('hit.mp3');
          SettingsManager().triggerLightHaptic();
        } else {
          _gameOver();
          return;
        }
      }
    }
    enemies.removeWhere(toRemove.contains);
  }

  void _gameOver() {
    _isGameOver.value = true;
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();
    _controller.stop();
    DatabaseService(uid: widget.uid).updateScore('orbital', _score.value);
    if (_score.value > _bestScore) {
      _bestScore = _score.value;
      _isNewBest.value = true;
    }
  }

  void _onTap() {
    if (_isPaused.value) return;
    if (!_isStarted.value || _isGameOver.value) {
      _startGame();
    } else {
      shieldRotationDirection = -shieldRotationDirection;
      AudioManager().playSfx('jump.mp3');
      SettingsManager().triggerLightHaptic();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _score.dispose();
    _isGameOver.dispose();
    _isStarted.dispose();
    _isPaused.dispose();
    _isNewBest.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final graphicsQuality = ref.watch(graphicsQualityProvider);
    final isMusicEnabled = ref.watch(musicEnabledProvider);
    final isSfxEnabled = ref.watch(sfxEnabledProvider);
    final isHapticsEnabled = ref.watch(hapticsEnabledProvider);

    return PopScope(
      canPop: _isGameOver.value || !_isStarted.value,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_isStarted.value && !_isGameOver.value) {
          _isPaused.value = true;
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0D0D2B),
        body: GestureDetector(
          onTap: _onTap,
          child: Stack(
            children: [
              // ── Game Canvas ───────────────────────────────────────────────
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      painter: OrbitalPainter(
                        shieldAngle: shieldAngle,
                        shieldWidth: shieldWidth,
                        enemies: enemies,
                        isGameOver: _isGameOver.value,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score ─────────────────────────────────────────────────────
              Positioned(
                top: 60,
                left: 0,
                right: 0,
                child: Center(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _score,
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
                            shadows: [Shadow(color: Colors.pinkAccent, blurRadius: 15)],
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _isNewBest,
                          builder: (context, isNew, _) {
                            if (!isNew) return const SizedBox.shrink();
                            return Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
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
                valueListenable: _isStarted,
                builder: (context, started, _) {
                  return ValueListenableBuilder<bool>(
                    valueListenable: _isGameOver,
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
                                color: Colors.pinkAccent.withValues(alpha: 0.8), width: 2),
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
                                  valueListenable: _score,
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
                                      if (_bestScore > 0)
                                        Text(
                                          'Best: $_bestScore',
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
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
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

              // ── Back Button ───────────────────────────────────────────────
              Positioned(
                top: 48,
                left: 16,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
                  onPressed: () {
                    if (_isStarted.value && !_isGameOver.value) {
                      _isPaused.value = true;
                    } else {
                      Navigator.pop(context);
                    }
                  },
                ),
              ),

              // ── Top-Right Pause Button ────────────────────────────────────
              Positioned(
                top: 48,
                right: 16,
                child: IconButton(
                  icon: const Icon(Icons.pause_rounded, color: Colors.white, size: 28),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    if (_isStarted.value && !_isGameOver.value) {
                      SettingsManager().triggerLightHaptic();
                      _isPaused.value = true;
                    }
                  },
                ),
              ),

              // ── Pause overlay ─────────────────────────────────────────────
              ValueListenableBuilder<bool>(
                valueListenable: _isPaused,
                builder: (context, paused, _) {
                  if (!paused) return const SizedBox.shrink();
                  return PauseOverlay(
                    onResume: () => _isPaused.value = false,
                    onHome: () => Navigator.pop(context),
                    onToggleMusic: () => ref.read(musicEnabledProvider.notifier).toggle(),
                    onToggleSfx: () => ref.read(sfxEnabledProvider.notifier).toggle(),
                    onToggleHaptics: () => ref.read(hapticsEnabledProvider.notifier).toggle(),
                    onToggleGraphics: () => ref.read(graphicsQualityProvider.notifier).cycle(),
                    isMusicEnabled: isMusicEnabled,
                    isSfxEnabled: isSfxEnabled,
                    isHapticsEnabled: isHapticsEnabled,
                    graphicsQuality: graphicsQuality,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Enemy {
  double angle;
  double distance;
  Enemy({required this.angle, required this.distance});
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
            ..color = (isGameOver ? Colors.red : Colors.pink).withValues(alpha: 0.4)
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

    // Shield inner line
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

    // Enemies
    final enemyPaint = Paint()..color = Colors.amberAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      enemyPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 6 : 4);
    }

    for (final enemy in enemies) {
      final ex = center.dx + cos(enemy.angle) * enemy.distance;
      final ey = center.dy + sin(enemy.angle) * enemy.distance;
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
  bool shouldRepaint(covariant OrbitalPainter old) {
    return old.shieldAngle != shieldAngle ||
        old.shieldWidth != shieldWidth ||
        old.isGameOver != isGameOver ||
        old.graphicsQuality != graphicsQuality ||
        old.enemies.length != enemies.length;
  }
}
