import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class CyberSliceGame extends ConsumerStatefulWidget {
  final String? uid;
  const CyberSliceGame({super.key, this.uid});

  @visibleForTesting
  static double distToSegment(Offset p, Offset v, Offset w) {
    final l2 = (v - w).distanceSquared;
    if (l2 == 0) return (p - v).distance;
    final t =
        ((p.dx - v.dx) * (w.dx - v.dx) + (p.dy - v.dy) * (w.dy - v.dy)) / l2;
    final clampedT = t.clamp(0.0, 1.0);
    final projection =
        Offset(v.dx + clampedT * (w.dx - v.dx), v.dy + clampedT * (w.dy - v.dy));
    return (p - projection).distance;
  }

  @override
  ConsumerState<CyberSliceGame> createState() => _CyberSliceGameState();
}

class _CyberSliceGameState extends ConsumerState<CyberSliceGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<CyberSliceGame> {
  final Random random = Random();

  // ── Game constants ────────────────────────────────────────────────────────
  static const int maxLives = 3;
  static const double _gravityPx = 1008.0; // 0.28 * 3600 px/s^2
  static const double _sliceRadius = 42.0;

  // ── Game state ────────────────────────────────────────────────────────────
  List<SliceNode> activeNodes = [];
  List<SliceParticle> particles = [];
  List<Offset> swipePath = [];
  Offset? _lastSwipePos;
  double _spawnTimer = 0.0;
  double _nextSpawnInterval = 0.65;
  double _missFlash = 0.0;
  int _consecutiveBombs = 0;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  final ValueNotifier<int> _combo = ValueNotifier(0);
  final ValueNotifier<int> _lives = ValueNotifier(maxLives);

  @override
  String get gameId => 'pulse_dash';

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

  @override
  void onGamePaused() {
    swipePath = [];
    _lastSwipePos = null;
  }

  void _startGame() {
    _combo.value = 0;
    _lives.value = maxLives;
    activeNodes = [];
    particles = [];
    swipePath = [];
    _lastSwipePos = null;
    _spawnTimer = 0.0;
    _nextSpawnInterval = 0.25; // Launch first wave quickly on start
    _missFlash = 0.0;
    _consecutiveBombs = 0;
    beginGameLoop();
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0) return;

    if (_missFlash > 0) {
      _missFlash = (_missFlash - dt * 2.5).clamp(0.0, 1.0);
    }

    // Update active nodes
    for (final node in activeNodes) {
      node.update(_gravityPx, dt);
    }

    // Update particles
    for (final p in particles) {
      p.update(dt);
    }
    particles.removeWhere((p) => p.isDead);

    // Cull off-screen nodes; deduct a shield life for missed non-bomb shapes
    int missedShapes = 0;
    activeNodes.removeWhere((node) {
      if (node.isSliced) {
        return node.slicePosLeft.dy > _screenHeight + 80 &&
            node.slicePosRight.dy > _screenHeight + 80 &&
            node.sliceVelocityLeft.dy > 0 &&
            node.sliceVelocityRight.dy > 0;
      }
      if (node.position.dy > _screenHeight + 80 && node.velocity.dy > 0) {
        if (!node.isBomb) {
          missedShapes++;
        }
        return true;
      }
      return false;
    });

    if (missedShapes > 0) {
      _combo.value = 0;
      _lives.value = (_lives.value - missedShapes).clamp(0, maxLives);
      _missFlash = 1.0;
      SettingsManager().triggerMediumHaptic();
      if (_lives.value <= 0) {
        triggerGameOver();
        return;
      }
    }

    final int score = scoreNotifier.value;
    _spawnTimer += dt;
    if (_spawnTimer >= _nextSpawnInterval) {
      _spawnWave();
      _spawnTimer = 0.0;
      _nextSpawnInterval = (1.15 / (1 + (score / 450))).clamp(0.48, 1.35);
    }
  }

  void _spawnWave() {
    if (_screenWidth <= 0 || _screenHeight <= 0) return;

    final int score = scoreNotifier.value;
    int waveCount = 1;
    if (score >= 120 && random.nextDouble() < 0.25) {
      waveCount = 3;
    } else if (score >= 30 && random.nextDouble() < 0.4) {
      waveCount = 2;
    }

    final List<double> waveShapeXs = [];
    bool spawnedBombInWave = false;

    for (int i = 0; i < waveCount; i++) {
      final bool allowBomb = score > 0 &&
          !spawnedBombInWave &&
          _consecutiveBombs < 1 &&
          waveCount > 0;
      final double bombChance = (0.14 + (score / 2500)).clamp(0.14, 0.22);
      final bool wantBomb = allowBomb && random.nextDouble() < bombChance;

      final node = _spawnNode(
        isBomb: wantBomb,
        avoidShapeXs: wantBomb ? waveShapeXs : const [],
      );

      if (node.isBomb) {
        spawnedBombInWave = true;
        _consecutiveBombs++;
      } else {
        _consecutiveBombs = 0;
        waveShapeXs.add(node.position.dx);
      }
      activeNodes.add(node);
    }
  }

  SliceNode _spawnNode({
    required bool isBomb,
    List<double> avoidShapeXs = const [],
  }) {
    final double usableWidth = max(40.0, _screenWidth - 120.0);
    double startX = 60.0 + random.nextDouble() * usableWidth;

    if (isBomb) {
      final recentShapesX = <double>[
        ...avoidShapeXs,
        for (final n in activeNodes)
          if (!n.isBomb && !n.isSliced && n.position.dy > _screenHeight * 0.72)
            n.position.dx,
      ];
      for (int attempt = 0; attempt < 8; attempt++) {
        final candidate = 60.0 + random.nextDouble() * usableWidth;
        final tooClose = recentShapesX.any((sx) => (sx - candidate).abs() < 85);
        if (!tooClose) {
          startX = candidate;
          break;
        }
      }
    }

    final double startY = _screenHeight + 40;
    final double targetPeakY =
        _screenHeight * (0.20 + random.nextDouble() * 0.34);
    final double heightToTravel = max(120.0, startY - targetPeakY);
    final double vy = -sqrt(2 * _gravityPx * heightToTravel);
    final double timeToPeak = -vy / _gravityPx;

    // Aim horizontal velocity so peak stays comfortably on-screen
    final double peakMargin = min(56.0, _screenWidth * 0.18);
    final double targetPeakX = peakMargin +
        random.nextDouble() * max(20.0, _screenWidth - peakMargin * 2);
    final double vx = (targetPeakX - startX) / max(0.35, timeToPeak);

    return SliceNode(
      position: Offset(startX, startY),
      velocity: Offset(vx, vy),
      type: isBomb ? NodeType.bomb : NodeType.shape,
      shape: ShapeType.values[random.nextInt(ShapeType.values.length)],
      color: _getRandomNeonColor(),
      random: random,
    );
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
    if (!isActivelyPlaying) return;
    _lastSwipePos = details.localPosition;
    swipePath = [_lastSwipePos!];
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (!isActivelyPlaying) return;
    final currentPos = details.localPosition;
    swipePath.add(currentPos);
    if (swipePath.length > 12) swipePath.removeAt(0);

    if (_lastSwipePos != null) {
      final p1 = _lastSwipePos!;
      final p2 = currentPos;

      for (final node in activeNodes) {
        if (!node.isSliced) {
          final dist = CyberSliceGame.distToSegment(node.position, p1, p2);
          if (dist < _sliceRadius) {
            _sliceNode(node);
            if (isGameOverNotifier.value) break;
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

  void _sliceNode(SliceNode node) {
    if (node.isBomb) {
      node.isSliced = true;
      _createExplosion(node.position, Colors.redAccent);
      triggerGameOver();
      return;
    }

    node.isSliced = true;
    node.sliceVelocityLeft =
        Offset(node.velocity.dx - 210.0, node.velocity.dy - 90.0);
    node.sliceVelocityRight =
        Offset(node.velocity.dx + 210.0, node.velocity.dy - 90.0);

    _createExplosion(node.position, node.color);

    final combo = _combo.value;
    final int points = 10 * (1 + combo ~/ 4);
    addScore(points);
    _combo.value = combo + 1;

    AudioManager().playSfx('hit.mp3');
    SettingsManager().triggerLightHaptic();
  }

  void _createExplosion(Offset pos, Color color) {
    for (int i = 0; i < 14; i++) {
      final angle = random.nextDouble() * 2 * pi;
      final speed = 120.0 + random.nextDouble() * 300.0;
      particles.add(SliceParticle(
        pos: pos,
        vel: Offset(cos(angle) * speed, sin(angle) * speed),
        color: color,
        maxLifeSec: 0.34 + random.nextDouble() * 0.25,
      ));
    }
  }

  @override
  void dispose() {
    _combo.dispose();
    _lives.dispose();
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
          onPanStart: _handlePanStart,
          onPanUpdate: _handlePanUpdate,
          onPanEnd: _handlePanEnd,
          onTapDown: (_) {
            if (canStartOrRetry) _startGame();
          },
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
                      painter: SlicePainter(
                        nodes: activeNodes,
                        particles: particles,
                        swipePath: swipePath,
                        missFlash: _missFlash,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score / Lives / Combo ─────────────────────────────────────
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
                                Shadow(color: Colors.cyanAccent, blurRadius: 15)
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
                    const SizedBox(height: 6),
                    ValueListenableBuilder<int>(
                      valueListenable: _lives,
                      builder: (context, lives, _) => Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          maxLives,
                          (i) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              i < lives
                                  ? Icons.shield_rounded
                                  : Icons.shield_outlined,
                              color: i < lives
                                  ? Colors.cyanAccent
                                  : Colors.white24,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: _combo,
                      builder: (context, combo, _) {
                        if (combo <= 1) return const SizedBox.shrink();
                        return Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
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
                                  color: gameOver
                                      ? Colors.redAccent
                                      : Colors.cyanAccent,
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
                                'Swipe flying cyber nodes before they fall!\nWatch out for red data bombs.',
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
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: TextStyle(
                                    color: gameOver
                                        ? Colors.redAccent
                                        : Colors.cyanAccent,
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

enum NodeType { shape, bomb }

enum ShapeType { square, triangle, circle }

class SliceParticle {
  Offset pos;
  Offset vel;
  Color color;
  double lifeSec = 0.0;
  final double maxLifeSec;

  SliceParticle({
    required this.pos,
    required this.vel,
    required this.color,
    required this.maxLifeSec,
  });

  void update(double dt) {
    pos += vel * dt;
    final drag = pow(0.95, dt * 60.0).toDouble();
    vel = Offset(vel.dx * drag, vel.dy * drag + 360.0 * dt);
    lifeSec += dt;
  }

  bool get isDead => lifeSec >= maxLifeSec;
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
  final double rotationSpeed; // rad/s

  SliceNode({
    required this.position,
    required this.velocity,
    required this.type,
    required this.shape,
    required this.color,
    required Random random,
  })  : rotationSpeed = (random.nextDouble() - 0.5) * 10.8,
        slicePosLeft = position,
        slicePosRight = position;

  void update(double gravityPx, double dt) {
    if (!isSliced) {
      position += velocity * dt;
      velocity = Offset(velocity.dx, velocity.dy + gravityPx * dt);
      rotation += rotationSpeed * dt;
      slicePosLeft = position;
      slicePosRight = position;
    } else {
      slicePosLeft += sliceVelocityLeft * dt;
      slicePosRight += sliceVelocityRight * dt;
      sliceVelocityLeft = Offset(
          sliceVelocityLeft.dx, sliceVelocityLeft.dy + gravityPx * 1.2 * dt);
      sliceVelocityRight = Offset(
          sliceVelocityRight.dx, sliceVelocityRight.dy + gravityPx * 1.2 * dt);
      rotation += 4.0 * dt;
    }
  }

  bool get isBomb => type == NodeType.bomb;
}

class SlicePainter extends CustomPainter {
  final List<SliceNode> nodes;
  final List<SliceParticle> particles;
  final List<Offset> swipePath;
  final double missFlash;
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
    this.missFlash = 0.0,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (missFlash > 0) {
      final flashRect =
          Rect.fromLTWH(0, size.height - 60, size.width, 60);
      canvas.drawRect(
        flashRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.redAccent.withValues(alpha: 0.45 * missFlash),
              Colors.transparent,
            ],
          ).createShader(flashRect),
      );
    }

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
      final alpha = (1.0 - (p.lifeSec / p.maxLifeSec)).clamp(0.0, 1.0);
      final pPaint = Paint()
        ..color = p.color.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(p.pos, 3.0, pPaint);
    }

    // Nodes
    for (final node in nodes) {
      if (node.isSliced) {
        if (!node.isBomb) _drawSlicedPieces(canvas, node);
      } else {
        _drawNode(canvas, node);
      }
    }
  }

  void _drawShapeGeometry(Canvas canvas, ShapeType shape, Paint paint) {
    switch (shape) {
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
      _drawShapeGeometry(canvas, node.shape, paint);
      canvas.drawCircle(
          Offset.zero, 7, Paint()..color = Colors.white.withValues(alpha: 0.8));
    }
    canvas.restore();
  }

  void _drawSlicedPieces(Canvas canvas, SliceNode node) {
    final paint = Paint()
      ..color = node.color.withValues(alpha: 0.78)
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.translate(node.slicePosLeft.dx, node.slicePosLeft.dy);
    canvas.rotate(-node.rotation * 0.6);
    canvas.clipRect(const Rect.fromLTRB(-36, -36, -1, 36));
    _drawShapeGeometry(canvas, node.shape, paint);
    canvas.restore();

    canvas.save();
    canvas.translate(node.slicePosRight.dx, node.slicePosRight.dy);
    canvas.rotate(node.rotation * 0.6);
    canvas.clipRect(const Rect.fromLTRB(1, -36, 36, 36));
    _drawShapeGeometry(canvas, node.shape, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SlicePainter old) => true;
}
