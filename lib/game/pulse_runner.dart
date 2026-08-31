import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import 'audio_manager.dart';
import '../widgets/pause_overlay.dart';

class PulseRunnerGame extends ConsumerStatefulWidget {
  final String? uid;
  const PulseRunnerGame({super.key, this.uid});

  @override
  ConsumerState<PulseRunnerGame> createState() => _PulseRunnerGameState();
}

class _PulseRunnerGameState extends ConsumerState<PulseRunnerGame>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  // ── Game constants ────────────────────────────────────────────────────────
  static const double _playerX = 80;
  static const double _playerSize = 26;
  static const double _gravity = 0.65;
  static const double _jumpVelocity = -12.5;
  static const double _groundFraction = 0.72;

  // ── Game state ────────────────────────────────────────────────────────────
  double _playerY = 0;
  double _playerVelY = 0;
  int _jumpsRemaining = 2;
  double _rotation = 0;
  List<RunnerObstacle> _obstacles = [];
  List<RunnerOrb> _orbs = [];
  double _speed = 6.0;
  int _lastSpawnMs = 0;
  int _lastOrbSpawnMs = 0;
  int _bestScore = 0;

  final ValueNotifier<int> _score = ValueNotifier(0);
  final ValueNotifier<bool> _isGameOver = ValueNotifier(false);
  final ValueNotifier<bool> _isStarted = ValueNotifier(false);
  final ValueNotifier<bool> _isPaused = ValueNotifier(false);
  final ValueNotifier<bool> _isNewBest = ValueNotifier(false);

  final Random _random = Random();

  double get _groundY => _screenHeight * _groundFraction;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.of(context).size;
    _screenWidth = size.width;
    _screenHeight = size.height;
    _playerY = _groundY;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..addListener(_update);
    _loadBestScore();
  }

  Future<void> _loadBestScore() async {
    _bestScore = await DatabaseService(uid: widget.uid).getBestScore('pulse_runner');
  }

  void _startGame() {
    _score.value = 0;
    _isGameOver.value = false;
    _isStarted.value = true;
    _isNewBest.value = false;
    _playerY = _groundY;
    _playerVelY = 0;
    _jumpsRemaining = 2;
    _rotation = 0;
    _obstacles = [];
    _orbs = [];
    _speed = 6.0;
    _lastSpawnMs = DateTime.now().millisecondsSinceEpoch;
    _lastOrbSpawnMs = DateTime.now().millisecondsSinceEpoch;
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    _controller.repeat();
  }

  void _jump() {
    if (_isStarted.value && !_isGameOver.value && !_isPaused.value && _jumpsRemaining > 0) {
      _playerVelY = _jumpVelocity;
      _jumpsRemaining--;
      AudioManager().playSfx('jump.mp3');
      SettingsManager().triggerLightHaptic();
    }
  }

  void _update() {
    if (_isGameOver.value || !_isStarted.value || _isPaused.value) return;

    // Apply physics
    _playerVelY += _gravity;
    _playerY += _playerVelY;

    if (_playerY >= _groundY) {
      _playerY = _groundY;
      _playerVelY = 0;
      _jumpsRemaining = 2;
      _rotation = 0;
    } else {
      _rotation += 0.08;
    }

    // Move obstacles
    for (final obs in _obstacles) {
      obs.x -= _speed;
    }
    _obstacles.removeWhere((o) => o.x < -60);

    // Move orbs
    for (final orb in _orbs) {
      orb.x -= _speed;
    }
    _orbs.removeWhere((o) => o.x < -40 || o.isCollected);

    final int nowMs = DateTime.now().millisecondsSinceEpoch;

    // Spawn obstacles with guaranteed jumpable spacing
    final double spawnInterval = (1400 / (_speed / 6.0)).clamp(750, 1800);
    if (nowMs - _lastSpawnMs > spawnInterval) {
      final double h = 26 + _random.nextDouble() * 32;
      final double w = 18 + _random.nextDouble() * 14;
      _obstacles.add(RunnerObstacle(
        x: _screenWidth + 30,
        y: _groundY - h,
        width: w,
        height: h,
      ));
      _lastSpawnMs = nowMs;
    }

    // Spawn collectible orbs
    if (nowMs - _lastOrbSpawnMs > 1800) {
      _orbs.add(RunnerOrb(
        x: _screenWidth + 60,
        y: _groundY - 50 - _random.nextDouble() * 50,
      ));
      _lastOrbSpawnMs = nowMs;
    }

    // Check orb collection
    final playerRect = Rect.fromCenter(
      center: Offset(_playerX, _playerY - _playerSize / 2),
      width: _playerSize - 4,
      height: _playerSize - 4,
    );

    for (final orb in _orbs) {
      if (!orb.isCollected) {
        final orbRect = Rect.fromCircle(center: Offset(orb.x, orb.y), radius: 14);
        if (playerRect.overlaps(orbRect)) {
          orb.isCollected = true;
          _score.value += 15;
          if (_score.value > _bestScore && _bestScore > 0) {
            _isNewBest.value = true;
          }
          AudioManager().playSfx('hit.mp3');
          SettingsManager().triggerLightHaptic();
        }
      }
    }

    // Distance score accumulation
    _score.value += 1;
    if (_score.value > _bestScore && _bestScore > 0) {
      _isNewBest.value = true;
    }

    // Speed progression
    _speed = (6.0 + (_score.value / 350)).clamp(6.0, 16.0);

    // Collision detection
    for (final obs in _obstacles) {
      final obsRect = Rect.fromLTWH(obs.x + 4, obs.y + 4, obs.width - 8, obs.height - 4);
      if (playerRect.overlaps(obsRect)) {
        _gameOver();
        return;
      }
    }
  }

  void _gameOver() {
    _isGameOver.value = true;
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();
    _controller.stop();
    DatabaseService(uid: widget.uid).updateScore('pulse_runner', _score.value);
    if (_score.value > _bestScore) {
      _bestScore = _score.value;
      _isNewBest.value = true;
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
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            if (!_isStarted.value || _isGameOver.value) {
              _startGame();
            } else {
              _jump();
            }
          },
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _controller,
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
                        isGameOver: _isGameOver.value,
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
                            shadows: [
                              Shadow(color: Colors.orangeAccent, blurRadius: 15),
                            ],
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
                                color: Colors.orangeAccent.withValues(alpha: 0.2),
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
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.orangeAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.orangeAccent),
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

              // ── Top-Left Back Button ──────────────────────────────────────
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
    // Ground line
    final groundPaint = Paint()
      ..color = Colors.cyanAccent.withValues(alpha: 0.8)
      ..strokeWidth = 3;
    if (graphicsQuality != GraphicsQuality.low) {
      groundPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 8 : 4);
    }
    canvas.drawLine(Offset(0, groundY), Offset(size.width, groundY), groundPaint);
    canvas.drawLine(Offset(0, groundY), Offset(size.width, groundY), Paint()..color = Colors.white..strokeWidth = 1.5);

    // Orbs
    for (final orb in orbs) {
      if (orb.isCollected) continue;
      final orbPaint = Paint()..color = Colors.yellowAccent;
      if (graphicsQuality != GraphicsQuality.low) {
        orbPaint.maskFilter = MaskFilter.blur(BlurStyle.normal,
            graphicsQuality == GraphicsQuality.high ? 8 : 4);
      }
      canvas.drawCircle(Offset(orb.x, orb.y), 8, orbPaint);
      canvas.drawCircle(Offset(orb.x, orb.y), 4, Paint()..color = Colors.white);
    }

    // Obstacles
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
      canvas.drawRRect(rrect, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.5);
    }

    // Player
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
      Rect.fromCenter(center: Offset.zero, width: playerSize, height: playerSize),
      const Radius.circular(6),
    );
    canvas.drawRRect(pRect, playerPaint);
    canvas.drawRRect(pRect, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant RunnerPainter oldDelegate) => true;
}
