import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import 'audio_manager.dart';
import '../widgets/pause_overlay.dart';

class CyberSliceGame extends ConsumerStatefulWidget {
  final String? uid;
  const CyberSliceGame({super.key, this.uid});

  @override
  ConsumerState<CyberSliceGame> createState() => _CyberSliceGameState();
}

class _CyberSliceGameState extends ConsumerState<CyberSliceGame>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final Random random = Random();

  // ── Game constants ────────────────────────────────────────────────────────
  static const double _gravity = 0.28;

  // ── Game state ────────────────────────────────────────────────────────────
  List<SliceNode> activeNodes = [];
  List<SliceParticle> particles = [];
  List<Offset> swipePath = [];
  Offset? _lastSwipePos;
  int _lastSpawnMs = 0;
  int _bestScore = 0;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  final ValueNotifier<int> _score = ValueNotifier(0);
  final ValueNotifier<int> _combo = ValueNotifier(0);
  final ValueNotifier<bool> _isGameOver = ValueNotifier(false);
  final ValueNotifier<bool> _isStarted = ValueNotifier(false);
  final ValueNotifier<bool> _isPaused = ValueNotifier(false);
  final ValueNotifier<bool> _isNewBest = ValueNotifier(false);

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
    _bestScore = await DatabaseService(uid: widget.uid).getBestScore('pulse_dash');
  }

  void _startGame() {
    _score.value = 0;
    _combo.value = 0;
    _isGameOver.value = false;
    _isStarted.value = true;
    _isNewBest.value = false;
    activeNodes = [];
    particles = [];
    swipePath = [];
    _lastSwipePos = null;
    _lastSpawnMs = DateTime.now().millisecondsSinceEpoch;
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    _controller.repeat();
  }

  void _update() {
    if (_isGameOver.value || !_isStarted.value || _isPaused.value) return;

    // Update active nodes
    for (final node in activeNodes) {
      node.update(_gravity);
    }

    // Update particles
    for (final p in particles) {
      p.update();
    }
    particles.removeWhere((p) => p.isDead);

    activeNodes.removeWhere((node) {
      if (node.position.dy > _screenHeight + 80 && node.velocity.dy > 0) {
        if (!node.isSliced && !node.isBomb) {
          _combo.value = 0;
        }
        return true;
      }
      return false;
    });

    final int score = _score.value;
    final double spawnInterval = (1100 / (1 + (score / 400))).clamp(450, 1400);
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastSpawnMs > spawnInterval) {
      _spawnWave();
      _lastSpawnMs = nowMs;
    }
  }

  void _spawnWave() {
    if (_screenWidth <= 0 || _screenHeight <= 0) return;

    final int waveCount = (random.nextDouble() < 0.35 && _score.value >= 30) ? 2 : 1;
    for (int i = 0; i < waveCount; i++) {
      _spawnNode();
    }
  }

  void _spawnNode() {
    final double startX = 60 + random.nextDouble() * (_screenWidth - 120);
    final double startY = _screenHeight + 40;

    // Calculate upward velocity so node reaches 20% to 55% of screen height
    final double targetPeakY = _screenHeight * (0.22 + random.nextDouble() * 0.35);
    final double heightToTravel = startY - targetPeakY;
    final double vy = -sqrt(2 * _gravity * heightToTravel);

    // Lateral velocity directed towards screen center
    final double screenCenter = _screenWidth / 2;
    final double directionToCenter = (screenCenter - startX) / screenCenter;
    final double vx = directionToCenter * (1.2 + random.nextDouble() * 2.5) +
        (random.nextDouble() - 0.5) * 1.5;

    activeNodes.add(SliceNode(
      position: Offset(startX, startY),
      velocity: Offset(vx, vy),
      type: random.nextDouble() < 0.16 ? NodeType.bomb : NodeType.shape,
      shape: ShapeType.values[random.nextInt(ShapeType.values.length)],
      color: _getRandomNeonColor(),
      random: random,
    ));
  }

  Color _getRandomNeonColor() {
    const colors = [
      Colors.cyanAccent,
      Colors.pinkAccent,
      Colors.yellowAccent,
      Colors.purpleAccent,
      Colors.greenAccent,
    ];
    return colors[random.nextInt(colors.length)];
  }

  void _handlePanStart(DragStartDetails details) {
    if (!_isStarted.value || _isGameOver.value || _isPaused.value) return;
    _lastSwipePos = details.localPosition;
    swipePath = [_lastSwipePos!];
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (!_isStarted.value || _isGameOver.value || _isPaused.value) return;
    final currentPos = details.localPosition;
    swipePath.add(currentPos);
    if (swipePath.length > 12) swipePath.removeAt(0);

    if (_lastSwipePos != null) {
      final p1 = _lastSwipePos!;
      final p2 = currentPos;

      for (final node in activeNodes) {
        if (!node.isSliced) {
          final dist = _distToSegment(node.position, p1, p2);
          if (dist < 42) {
            _sliceNode(node);
          }
        }
      }
    }

    _lastSwipePos = currentPos;
  }

  void _handlePanEnd(DragEndDetails _) {
    swipePath = [];
    _lastSwipePos = null;
  }

  double _distToSegment(Offset p, Offset v, Offset w) {
    final l2 = (v - w).distanceSquared;
    if (l2 == 0) return (p - v).distance;
    final t = max(0, min(1, ((p.dx - v.dx) * (w.dx - v.dx) + (p.dy - v.dy) * (w.dy - v.dy)) / l2));
    final projection = Offset(v.dx + t * (w.dx - v.dx), v.dy + t * (w.dy - v.dy));
    return (p - projection).distance;
  }

  void _sliceNode(SliceNode node) {
    if (node.isBomb) {
      _createExplosion(node.position, Colors.redAccent);
      _gameOver();
      return;
    }

    node.isSliced = true;
    node.sliceVelocityLeft = Offset(node.velocity.dx - 3.5, node.velocity.dy - 1.5);
    node.sliceVelocityRight = Offset(node.velocity.dx + 3.5, node.velocity.dy - 1.5);

    _createExplosion(node.position, node.color);

    final combo = _combo.value;
    final int points = 10 * (1 + combo ~/ 4);
    _score.value += points;
    _combo.value = combo + 1;

    AudioManager().playSfx('hit.mp3');
    SettingsManager().triggerLightHaptic();

    if (_score.value > _bestScore && _bestScore > 0) {
      _isNewBest.value = true;
    }
  }

  void _createExplosion(Offset pos, Color color) {
    for (int i = 0; i < 14; i++) {
      final angle = random.nextDouble() * 2 * pi;
      final speed = 2.0 + random.nextDouble() * 5.0;
      particles.add(SliceParticle(
        pos: pos,
        vel: Offset(cos(angle) * speed, sin(angle) * speed),
        color: color,
        maxLife: 20 + random.nextInt(15),
      ));
    }
  }

  void _gameOver() {
    _isGameOver.value = true;
    swipePath = [];
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();
    _controller.stop();
    DatabaseService(uid: widget.uid).updateScore('pulse_dash', _score.value);
    if (_score.value > _bestScore) {
      _bestScore = _score.value;
      _isNewBest.value = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _score.dispose();
    _combo.dispose();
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
          onPanStart: _handlePanStart,
          onPanUpdate: _handlePanUpdate,
          onPanEnd: _handlePanEnd,
          onTapDown: (_) {
            if (!_isStarted.value || _isGameOver.value) _startGame();
          },
          child: Stack(
            children: [
              // ── Game Canvas ───────────────────────────────────────────────
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      painter: SlicePainter(
                        nodes: activeNodes,
                        particles: particles,
                        swipePath: swipePath,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score / Combo ─────────────────────────────────────────────
              Positioned(
                top: 50,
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
                                Shadow(color: Colors.cyanAccent, blurRadius: 15)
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
                    ValueListenableBuilder<int>(
                      valueListenable: _combo,
                      builder: (context, combo, _) {
                        if (combo <= 1) return const SizedBox.shrink();
                        return Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.yellowAccent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.yellowAccent),
                          ),
                          child: Text(
                            'COMBO X${combo ~/ 4 + 1} 🔥',
                            style: const TextStyle(
                              color: Colors.yellowAccent,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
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
                              color: (gameOver ? Colors.redAccent : Colors.cyanAccent)
                                  .withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (gameOver ? Colors.redAccent : Colors.cyanAccent)
                                    .withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? 'CORE BREACHED' : 'CYBER SLICE',
                                style: TextStyle(
                                  color: gameOver ? Colors.redAccent : Colors.cyanAccent,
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
                                'Swipe across flying cyber nodes to slice them!\nWatch out for red data bombs.',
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
                                  color: (gameOver ? Colors.redAccent : Colors.cyanAccent)
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: gameOver ? Colors.redAccent : Colors.cyanAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: TextStyle(
                                    color: gameOver ? Colors.redAccent : Colors.cyanAccent,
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

enum NodeType { shape, bomb }

enum ShapeType { square, triangle, circle }

class SliceParticle {
  Offset pos;
  Offset vel;
  Color color;
  int life = 0;
  final int maxLife;

  SliceParticle({
    required this.pos,
    required this.vel,
    required this.color,
    required this.maxLife,
  });

  void update() {
    pos += vel;
    vel = Offset(vel.dx * 0.95, vel.dy * 0.95 + 0.1);
    life++;
  }

  bool get isDead => life >= maxLife;
}

class SliceNode {
  Offset position;
  Offset velocity;
  NodeType type;
  ShapeType shape;
  Color color;
  bool isSliced = false;
  Offset slicePosLeft = Offset.zero;
  Offset slicePosRight = Offset.zero;
  Offset sliceVelocityLeft = Offset.zero;
  Offset sliceVelocityRight = Offset.zero;
  double rotation = 0;
  final double rotationSpeed;

  SliceNode({
    required this.position,
    required this.velocity,
    required this.type,
    required this.shape,
    required this.color,
    required Random random,
  })  : rotationSpeed = (random.nextDouble() - 0.5) * 0.18,
        slicePosLeft = position,
        slicePosRight = position;

  void update(double gravity) {
    if (!isSliced) {
      position += velocity;
      velocity = Offset(velocity.dx, velocity.dy + gravity);
      rotation += rotationSpeed;
      slicePosLeft = position;
      slicePosRight = position;
    } else {
      slicePosLeft += sliceVelocityLeft;
      slicePosRight += sliceVelocityRight;
      sliceVelocityLeft = Offset(sliceVelocityLeft.dx, sliceVelocityLeft.dy + gravity * 1.2);
      sliceVelocityRight = Offset(sliceVelocityRight.dx, sliceVelocityRight.dy + gravity * 1.2);
      position = slicePosLeft; // used for culling
    }
  }

  bool get isBomb => type == NodeType.bomb;
}

class SlicePainter extends CustomPainter {
  final List<SliceNode> nodes;
  final List<SliceParticle> particles;
  final List<Offset> swipePath;
  final GraphicsQuality graphicsQuality;

  static final Paint _swipeCorePaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round;

  static final Paint _swipeGlowPaint = Paint()
    ..color = Colors.cyanAccent
    ..style = PaintingStyle.stroke
    ..strokeWidth = 8
    ..strokeCap = StrokeCap.round
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

  static final Paint _innerCore = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.fill;

  SlicePainter({
    required this.nodes,
    required this.particles,
    required this.swipePath,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Swipe path trail
    if (swipePath.length > 1) {
      final path = Path();
      path.moveTo(swipePath.first.dx, swipePath.first.dy);
      for (int i = 1; i < swipePath.length; i++) {
        path.lineTo(swipePath[i].dx, swipePath[i].dy);
      }
      if (graphicsQuality != GraphicsQuality.low) {
        canvas.drawPath(path, _swipeGlowPaint);
      }
      canvas.drawPath(path, _swipeCorePaint);
    }

    // Particles
    for (final p in particles) {
      final alpha = (1.0 - (p.life / p.maxLife)).clamp(0.0, 1.0);
      final pPaint = Paint()
        ..color = p.color.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(p.pos, 3.0, pPaint);
    }

    // Nodes
    for (final node in nodes) {
      if (node.isSliced) {
        _drawSlicedPieces(canvas, node);
      } else {
        _drawNode(canvas, node);
      }
    }
  }

  void _drawNode(Canvas canvas, SliceNode node) {
    final paint = Paint()
      ..color = node.type == NodeType.bomb ? Colors.redAccent : node.color
      ..style = PaintingStyle.fill;

    if (graphicsQuality != GraphicsQuality.low) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 14 : 7);
    }

    canvas.save();
    canvas.translate(node.position.dx, node.position.dy);
    canvas.rotate(node.rotation);

    if (node.type == NodeType.bomb) {
      final bombPath = Path();
      for (int i = 0; i < 8; i++) {
        final angle = i * pi / 4;
        final r = i % 2 == 0 ? 32.0 : 16.0;
        if (i == 0) {
          bombPath.moveTo(cos(angle) * r, sin(angle) * r);
        } else {
          bombPath.lineTo(cos(angle) * r, sin(angle) * r);
        }
      }
      bombPath.close();
      canvas.drawPath(bombPath, paint);
      canvas.drawCircle(Offset.zero, 12, _innerCore);
    } else {
      switch (node.shape) {
        case ShapeType.square:
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(center: Offset.zero, width: 44, height: 44),
                  const Radius.circular(10)),
              paint);
          break;
        case ShapeType.triangle:
          final path = Path()
            ..moveTo(0, -28)
            ..lineTo(26, 18)
            ..lineTo(-26, 18)
            ..close();
          canvas.drawPath(path, paint);
          break;
        case ShapeType.circle:
          canvas.drawCircle(Offset.zero, 24, paint);
          break;
      }
      canvas.drawCircle(
          Offset.zero,
          7,
          Paint()..color = Colors.white.withValues(alpha: 0.8));
    }
    canvas.restore();
  }

  void _drawSlicedPieces(Canvas canvas, SliceNode node) {
    final paint = Paint()
      ..color = node.color.withValues(alpha: 0.7)
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.translate(node.slicePosLeft.dx, node.slicePosLeft.dy);
    canvas.drawCircle(Offset.zero, 15, paint);
    canvas.restore();

    canvas.save();
    canvas.translate(node.slicePosRight.dx, node.slicePosRight.dy);
    canvas.drawCircle(Offset.zero, 15, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SlicePainter old) => true;
}
