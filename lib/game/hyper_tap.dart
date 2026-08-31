import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import 'audio_manager.dart';
import '../widgets/pause_overlay.dart';

class HyperTapGame extends ConsumerStatefulWidget {
  final String? uid;
  const HyperTapGame({super.key, this.uid});

  @override
  ConsumerState<HyperTapGame> createState() => _HyperTapGameState();
}

class _HyperTapGameState extends ConsumerState<HyperTapGame>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  // ── Game constants ────────────────────────────────────────────────────────
  static const int _maxLives = 3;
  static const double _initialLifespan = 2200;
  static const double _minLifespan = 850;
  static const double _initialSpawnInterval = 1100;
  static const double _minSpawnInterval = 420;

  // ── Game state ────────────────────────────────────────────────────────────
  List<TapTarget> _targets = [];
  List<TapRipple> _ripples = [];
  int _lives = _maxLives;
  double _spawnInterval = _initialSpawnInterval;
  int _lastSpawnMs = 0;
  int _combo = 0;
  int _bestScore = 0;

  final ValueNotifier<int> _score = ValueNotifier(0);
  final ValueNotifier<int> _livesNotifier = ValueNotifier(_maxLives);
  final ValueNotifier<bool> _isGameOver = ValueNotifier(false);
  final ValueNotifier<bool> _isStarted = ValueNotifier(false);
  final ValueNotifier<bool> _isPaused = ValueNotifier(false);
  final ValueNotifier<bool> _isNewBest = ValueNotifier(false);

  final Random _random = Random();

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
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..addListener(_update);
    _loadBestScore();
  }

  Future<void> _loadBestScore() async {
    _bestScore = await DatabaseService(uid: widget.uid).getBestScore('hyper_tap');
  }

  void _startGame() {
    _score.value = 0;
    _lives = _maxLives;
    _livesNotifier.value = _maxLives;
    _isGameOver.value = false;
    _isStarted.value = true;
    _isNewBest.value = false;
    _targets = [];
    _ripples = [];
    _combo = 0;
    _spawnInterval = _initialSpawnInterval;
    _lastSpawnMs = DateTime.now().millisecondsSinceEpoch;
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    _controller.repeat();
  }

  void _update() {
    if (_isGameOver.value || !_isStarted.value || _isPaused.value) return;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;

    // Update ripples
    for (final r in _ripples) {
      r.update();
    }
    _ripples.removeWhere((r) => r.isDead);

    // Update progress and remove expired targets
    bool lostLife = false;
    _targets.removeWhere((t) {
      t.progress = (nowMs - t.spawnMs) / t.lifespan;
      if (t.progress >= 1.0) {
        lostLife = true;
        return true;
      }
      return false;
    });

    if (lostLife) {
      _lives--;
      _combo = 0;
      _livesNotifier.value = _lives;
      SettingsManager().triggerMediumHaptic();
      if (_lives <= 0) {
        _gameOver();
        return;
      }
    }

    // Spawn new target without overlapping existing targets
    if (nowMs - _lastSpawnMs > _spawnInterval) {
      _spawnTarget(nowMs);
      _lastSpawnMs = nowMs;
      _spawnInterval = (_spawnInterval - 10).clamp(_minSpawnInterval, _initialSpawnInterval);
    }
  }

  void _spawnTarget(int nowMs) {
    if (_screenWidth <= 0 || _screenHeight <= 0) return;

    const double paddingX = 55;
    const double topPadding = 120;
    const double bottomPadding = 80;

    final double lifespan =
        (_initialLifespan - _score.value * 5.0).clamp(_minLifespan, _initialLifespan);

    Offset candidatePos = Offset.zero;
    bool foundValid = false;

    for (int attempt = 0; attempt < 8; attempt++) {
      final x = paddingX + _random.nextDouble() * (_screenWidth - paddingX * 2);
      final y = topPadding + _random.nextDouble() * (_screenHeight - topPadding - bottomPadding);
      candidatePos = Offset(x, y);

      // Check distance from existing targets
      bool tooClose = false;
      for (final t in _targets) {
        if ((t.pos - candidatePos).distance < 75) {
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
      return; // Skip spawn if screen is overcrowded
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
      spawnMs: nowMs,
      lifespan: lifespan,
      baseRadius: 30 + _random.nextDouble() * 10,
      color: colors[_random.nextInt(colors.length)],
    ));
  }

  void _handleTap(Offset position) {
    if (!_isStarted.value || _isGameOver.value || _isPaused.value) return;

    bool hit = false;
    for (int i = _targets.length - 1; i >= 0; i--) {
      final t = _targets[i];
      // Generous comfortable touch slop radius (at least 42px)
      final double hitRadius = max(t.baseRadius + 12, 42.0);

      if ((position - t.pos).distance <= hitRadius) {
        _targets.removeAt(i);
        _combo++;
        final multiplier = 1 + (_combo ~/ 5);
        final scoreGained = ((15 * (1.0 - t.progress * 0.5)) * multiplier).round();
        _score.value += scoreGained;

        _ripples.add(TapRipple(pos: t.pos, color: t.color));

        SettingsManager().triggerLightHaptic();
        AudioManager().playSfx('hit.mp3');

        if (_score.value > _bestScore && _bestScore > 0) {
          _isNewBest.value = true;
        }
        hit = true;
        break;
      }
    }

    if (!hit) {
      _combo = 0;
    }
  }

  void _gameOver() {
    _isGameOver.value = true;
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();
    _controller.stop();
    DatabaseService(uid: widget.uid).updateScore('hyper_tap', _score.value);
    if (_score.value > _bestScore) {
      _bestScore = _score.value;
      _isNewBest.value = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _score.dispose();
    _livesNotifier.dispose();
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
          onTapDown: (details) {
            if (!_isStarted.value || _isGameOver.value) {
              _startGame();
            } else {
              _handleTap(details.localPosition);
            }
          },
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _controller,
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

              // ── Top Header (Score + Lives) ────────────────────────────────
              Positioned(
                top: 48,
                left: 0,
                right: 0,
                child: Column(
                  children: [
                    ValueListenableBuilder<int>(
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
                                Shadow(color: Colors.amberAccent, blurRadius: 15),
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
                          _maxLives,
                          (i) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              i < lives ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                              color: i < lives ? Colors.redAccent : Colors.white24,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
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
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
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

class TapTarget {
  final Offset pos;
  final int spawnMs;
  final double lifespan;
  final double baseRadius;
  final Color color;
  double progress = 0.0;

  TapTarget({
    required this.pos,
    required this.spawnMs,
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

  void update() {
    radius += 3.5;
    opacity = (opacity - 0.06).clamp(0.0, 1.0);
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
    // Draw tap ripples
    for (final r in ripples) {
      final ripplePaint = Paint()
        ..color = r.color.withValues(alpha: r.opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawCircle(r.pos, r.radius, ripplePaint);
    }

    // Draw active targets
    for (final t in targets) {
      final double countdownRadius = t.baseRadius + (35.0 * (1.0 - t.progress));

      // Glow
      if (graphicsQuality != GraphicsQuality.low) {
        canvas.drawCircle(
          t.pos,
          t.baseRadius + 6,
          Paint()
            ..color = t.color.withValues(alpha: 0.35)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 12 : 6),
        );
      }

      // Base target disk
      final targetPaint = Paint()
        ..color = t.color.withValues(alpha: 0.25)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(t.pos, t.baseRadius, targetPaint);

      // Target border
      final borderPaint = Paint()
        ..color = t.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      canvas.drawCircle(t.pos, t.baseRadius, borderPaint);

      // Core center dot
      canvas.drawCircle(t.pos, 8, Paint()..color = Colors.white);

      // Contracting countdown ring
      final ringPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(t.pos, countdownRadius, ringPaint);
    }
  }

  @override
  bool shouldRepaint(covariant TapPainter oldDelegate) => true;
}
