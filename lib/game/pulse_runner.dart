import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class PulseRunnerGame extends ConsumerStatefulWidget {
  final String? uid;
  const PulseRunnerGame({super.key, this.uid});

  /// Picks a safe orb Y coordinate clear of any horizontally overlapping obstacles.
  @visibleForTesting
  static double safeOrbY({
    required double candidateX,
    required double candidateY,
    required List<RunnerObstacle> obstacles,
  }) {
    double y = candidateY;
    for (final obs in obstacles) {
      final obsCenter = obs.x + obs.width / 2;
      if ((candidateX - obsCenter).abs() < 60.0) {
        y = min(y, obs.y - 44.0);
      }
    }
    return y;
  }

  @override
  ConsumerState<PulseRunnerGame> createState() => _PulseRunnerGameState();
}

class _PulseRunnerGameState extends ConsumerState<PulseRunnerGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<PulseRunnerGame> {
  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  // ── Game constants (60fps-normalized units in seconds) ────────────────────
  static const double _playerX = 80;
  static const double _playerSize = 26;
  static const double _gravity = 2340.0; // 0.65 * 3600 px/s^2
  static const double _jumpVelocity = -750.0; // -12.5 * 60 px/s
  static const double _baseSpeed = 360.0; // 6.0 * 60 px/s
  static const double _maxSpeed = 960.0; // 16.0 * 60 px/s
  static const double _groundFraction = 0.72;

  // ── Game state ────────────────────────────────────────────────────────────
  double _playerY = 0;
  double _playerVelY = 0;
  int _jumpsRemaining = 2;
  double _jumpBufferTimer = 0.0;
  double _rotation = 0;
  List<RunnerObstacle> _obstacles = [];
  List<RunnerOrb> _orbs = [];
  double _speed = _baseSpeed;
  double _spawnTimer = 0.0;
  double _nextSpawnInterval = 0.9;
  double _orbTimer = 0.0;
  double _scoreAccumulator = 0.0;

  final Random _random = Random();

  double get _groundY => _screenHeight * _groundFraction;

  @override
  String get gameId => 'pulse_runner';

  @override
  String? get playerUid => widget.uid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.of(context).size;
    _screenWidth = size.width;
    _screenHeight = size.height;
    if (!isStartedNotifier.value) {
      _playerY = _groundY;
    } else if (_playerY > _groundY) {
      _playerY = _groundY;
    }
  }

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
  }

  void _startGame() {
    _playerY = _groundY;
    _playerVelY = 0;
    _jumpsRemaining = 2;
    _jumpBufferTimer = 0.0;
    _rotation = 0;
    _obstacles = [];
    _orbs = [];
    _speed = _baseSpeed;
    _spawnTimer = 0.0;
    _nextSpawnInterval = 0.75;
    _orbTimer = 0.0;
    _scoreAccumulator = 0.0;
    beginGameLoop();
  }

  void _executeJump() {
    _playerVelY = _jumpVelocity;
    _jumpsRemaining--;
    _jumpBufferTimer = 0.0;
    AudioManager().playSfx('jump.mp3');
    SettingsManager().triggerLightHaptic();
  }

  void _jump() {
    if (!isActivelyPlaying) return;
    if (_jumpsRemaining > 0) {
      _executeJump();
    } else {
      // Buffer slightly early pre-landing taps for responsive feel
      _jumpBufferTimer = 0.11;
    }
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0 || _screenWidth <= 0 || _screenHeight <= 0) return;

    if (_jumpBufferTimer > 0) {
      _jumpBufferTimer = max(0.0, _jumpBufferTimer - dt);
    }

    // Apply dt-normalized jump physics
    _playerVelY += _gravity * dt;
    _playerY += _playerVelY * dt;

    if (_playerY >= _groundY) {
      _playerY = _groundY;
      _playerVelY = 0;
      _jumpsRemaining = 2;
      _rotation = 0;
      if (_jumpBufferTimer > 0) {
        _executeJump();
      }
    } else {
      // Rotates pi/2 per ~0.32s so single jump lands cleanly aligned
      _rotation += 4.9 * dt;
    }

    // Move obstacles & orbs
    for (final obs in _obstacles) {
      obs.x -= _speed * dt;
    }
    _obstacles.removeWhere((o) => o.x < -60);

    for (final orb in _orbs) {
      orb.x -= _speed * dt;
    }
    _orbs.removeWhere((o) => o.x < -40 || o.isCollected);

    // Spawn obstacles with jumpable spacing
    _spawnTimer += dt;
    if (_spawnTimer >= _nextSpawnInterval) {
      final double h = 26 + _random.nextDouble() * 32;
      final double w = 18 + _random.nextDouble() * 14;
      _obstacles.add(RunnerObstacle(
        x: _screenWidth + 30,
        y: _groundY - h,
        width: w,
        height: h,
      ));
      _spawnTimer = 0.0;
      final double minSafeGapSec = 0.62;
      final double baseSec =
          (1.4 / (_speed / _baseSpeed)).clamp(minSafeGapSec, 1.8);
      _nextSpawnInterval = baseSec * (0.88 + _random.nextDouble() * 0.28);
    }

    // Spawn collectible orbs safely clear of obstacles
    _orbTimer += dt;
    if (_orbTimer >= 1.8) {
      final double orbX = _screenWidth + 60;
      final double rawY = _groundY - 50 - _random.nextDouble() * 55;
      final double orbY = PulseRunnerGame.safeOrbY(
        candidateX: orbX,
        candidateY: rawY,
        obstacles: _obstacles,
      );
      _orbs.add(RunnerOrb(x: orbX, y: orbY));
      _orbTimer = 0.0;
    }

    // Orb collection
    final playerRect = Rect.fromCenter(
      center: Offset(_playerX, _playerY - _playerSize / 2),
      width: _playerSize - 4,
      height: _playerSize - 4,
    );

    for (final orb in _orbs) {
      if (!orb.isCollected) {
        final orbRect =
            Rect.fromCircle(center: Offset(orb.x, orb.y), radius: 14);
        if (playerRect.overlaps(orbRect)) {
          orb.isCollected = true;
          addScore(15);
          AudioManager().playSfx('hit.mp3');
          SettingsManager().triggerLightHaptic();
        }
      }
    }

    // Refresh-rate-independent survival distance score (60 pts/sec)
    _scoreAccumulator += 60.0 * dt;
    final int distScore = _scoreAccumulator.floor();
    if (distScore > 0) {
      _scoreAccumulator -= distScore;
      addScore(distScore);
    }

    // Speed progression
    _speed =
        (_baseSpeed + (scoreNotifier.value / 350.0) * 60.0).clamp(_baseSpeed, _maxSpeed);

    // Obstacle collision detection
    for (final obs in _obstacles) {
      final obsRect =
          Rect.fromLTWH(obs.x + 4, obs.y + 4, obs.width - 8, obs.height - 4);
      if (playerRect.overlaps(obsRect)) {
        triggerGameOver();
        return;
      }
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
          onTapDown: (_) {
            if (!isStartedNotifier.value || isGameOverNotifier.value) {
              if (canStartOrRetry) _startGame();
            } else {
              _jump();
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
                      painter: RunnerPainter(
                        playerY: _playerY,
                        playerSize: _playerSize,
                        groundY: _groundY,
                        obstacles: _obstacles,
                        orbs: _orbs,
                        rotation: _rotation,
                        isGameOver: isGameOverNotifier.value,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score Display ─────────────────────────────────────────────
              Positioned(
                top: 50,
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
                              Shadow(color: Colors.orangeAccent, blurRadius: 15),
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
                                color:
                                    Colors.orangeAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.orangeAccent),
                              ),
                              child: const Text(
                                '★ NEW RECORD ★',
                                style: TextStyle(
                                  color: Colors.orangeAccent,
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
                            color: Colors.black.withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Colors.orangeAccent.withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.orangeAccent.withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? 'CRASHED' : 'PULSE RUNNER',
                                style: const TextStyle(
                                  color: Colors.orangeAccent,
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
                                'Tap to jump. Tap again in mid-air to Double Jump!\nCollect glowing orbs and hurdle over obstacles.',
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
                                  color: Colors.orangeAccent
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border:
                                      Border.all(color: Colors.orangeAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: const TextStyle(
                                    color: Colors.orangeAccent,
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

class RunnerObstacle {
  double x, y, width, height;
  RunnerObstacle({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });
}

class RunnerOrb {
  double x, y;
  bool isCollected = false;
  RunnerOrb({required this.x, required this.y});
}

class RunnerPainter extends CustomPainter {
  final double playerY;
  final double playerSize;
  final double groundY;
  final List<RunnerObstacle> obstacles;
  final List<RunnerOrb> orbs;
  final double rotation;
  final bool isGameOver;
  final GraphicsQuality graphicsQuality;

  static const double _playerX = 80;

  RunnerPainter({
    required this.playerY,
    required this.playerSize,
    required this.groundY,
    required this.obstacles,
    required this.orbs,
    required this.rotation,
    required this.isGameOver,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final groundPaint = Paint()
      ..color = Colors.cyanAccent.withValues(alpha: 0.8)
      ..strokeWidth = 3;
    if (graphicsQuality != GraphicsQuality.low) {
      groundPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 8 : 4);
    }
    canvas.drawLine(Offset(0, groundY), Offset(size.width, groundY), groundPaint);
    canvas.drawLine(
        Offset(0, groundY),
        Offset(size.width, groundY),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 1.5);

    for (final orb in orbs) {
      if (orb.isCollected) continue;
      final orbPaint = Paint()..color = Colors.yellowAccent;
      if (graphicsQuality != GraphicsQuality.low) {
        orbPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
            graphicsQuality == GraphicsQuality.high ? 8 : 4);
      }
      canvas.drawCircle(Offset(orb.x, orb.y), 8, orbPaint);
      canvas.drawCircle(
          Offset(orb.x, orb.y), 4, Paint()..color = Colors.white);
    }

    for (final obs in obstacles) {
      final obsPaint = Paint()..color = Colors.redAccent;
      if (graphicsQuality != GraphicsQuality.low) {
        obsPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
            graphicsQuality == GraphicsQuality.high ? 8 : 4);
      }
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(obs.x, obs.y, obs.width, obs.height),
        const Radius.circular(5),
      );
      canvas.drawRRect(rrect, obsPaint);
      canvas.drawRRect(
          rrect,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
    }

    canvas.save();
    canvas.translate(_playerX, playerY - playerSize / 2);
    canvas.rotate(rotation);

    final playerPaint = Paint()
      ..color = isGameOver ? Colors.redAccent : Colors.orangeAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      playerPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 12 : 6);
    }

    final pRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: Offset.zero, width: playerSize, height: playerSize),
      const Radius.circular(6),
    );
    canvas.drawRRect(pRect, playerPaint);
    canvas.drawRRect(
        pRect,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant RunnerPainter oldDelegate) => true;
}
