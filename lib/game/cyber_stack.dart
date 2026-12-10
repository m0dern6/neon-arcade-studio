import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class CyberStackGame extends ConsumerStatefulWidget {
  final String? uid;
  const CyberStackGame({super.key, this.uid});

  static const double initialBlockWidth = 200.0;
  static const double perfectTolerance = 4.5;
  static const double minSurvivableWidth = 3.0;

  /// Pure overlap calculation so placement physics can be unit-tested cleanly.
  @visibleForTesting
  static StackDropResult evaluateDrop({
    required double lastX,
    required double currentX,
    required double width,
    double perfectTol = perfectTolerance,
    double minWidth = minSurvivableWidth,
  }) {
    final double diff = (currentX - lastX).abs();
    if (diff <= perfectTol) {
      return StackDropResult(
        landed: true,
        isPerfect: true,
        placedX: lastX,
        placedWidth: width,
        cutX: 0,
        cutWidth: 0,
      );
    }

    final double overlapLeft = max(lastX - width / 2, currentX - width / 2);
    final double overlapRight = min(lastX + width / 2, currentX + width / 2);
    final double overlapWidth = overlapRight - overlapLeft;

    if (overlapWidth < minWidth) {
      return StackDropResult(
        landed: false,
        isPerfect: false,
        placedX: currentX,
        placedWidth: 0,
        cutX: currentX,
        cutWidth: width,
      );
    }

    final double placedX = (overlapLeft + overlapRight) / 2;
    final bool overhangsRight = currentX > lastX;
    final double cutWidth = width - overlapWidth;
    final double cutX = overhangsRight
        ? overlapRight + cutWidth / 2
        : overlapLeft - cutWidth / 2;

    return StackDropResult(
      landed: true,
      isPerfect: false,
      placedX: placedX,
      placedWidth: overlapWidth,
      cutX: cutX,
      cutWidth: cutWidth,
    );
  }

  @override
  ConsumerState<CyberStackGame> createState() => _CyberStackGameState();
}

class _CyberStackGameState extends ConsumerState<CyberStackGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<CyberStackGame> {
  // ── Game constants ────────────────────────────────────────────────────────
  static const double initialBlockWidth = CyberStackGame.initialBlockWidth;
  static const double _baseSpeed = 190.0; // px/sec
  static const double _maxSpeed = 460.0; // px/sec

  // ── Game state ────────────────────────────────────────────────────────────
  List<StackBlock> stack = [];
  List<FallingPiece> fallingPieces = [];
  double currentBlockX = 0;
  double blockDirection = 1.0;
  double blockWidth = initialBlockWidth;
  double lastBlockX = 0;
  double speed = _baseSpeed;
  double _cameraLevel = 0.0;
  int _perfectStreak = 0;
  double _perfectBannerTimer = 0.0;
  int _nextSpawnDir = 1;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;

  @override
  String get gameId => 'cyber_stack';

  @override
  String? get playerUid => widget.uid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screenWidth = MediaQuery.of(context).size.width;
  }

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
    _resetGame();
  }

  Color _colorForLevel(int level) {
    final hue = (275.0 + level * 14.0) % 360.0;
    return HSLColor.fromAHSL(1.0, hue, 0.85, 0.62).toColor();
  }

  (double left, double right) _computeTravelBounds() {
    final double halfScreen = _screenWidth > 0 ? _screenWidth / 2 : 180.0;
    final double clearance = blockWidth + 24.0;
    final double maxVisibleOffset = halfScreen + blockWidth * 0.25;
    final double left =
        max(-maxVisibleOffset, min(lastBlockX - clearance, -halfScreen * 0.6));
    final double right =
        min(maxVisibleOffset, max(lastBlockX + clearance, halfScreen * 0.6));
    return (left, right);
  }

  void _spawnNextMovingBlock() {
    final (left, right) = _computeTravelBounds();
    blockDirection = _nextSpawnDir.toDouble();
    currentBlockX = _nextSpawnDir > 0 ? left : right;
    _nextSpawnDir *= -1;
  }

  void _resetGame() {
    blockWidth = initialBlockWidth;
    lastBlockX = 0;
    speed = _baseSpeed;
    _cameraLevel = 0.0;
    _perfectStreak = 0;
    _perfectBannerTimer = 0.0;
    _nextSpawnDir = 1;
    fallingPieces = [];
    stack = [
      StackBlock(
        level: 0,
        x: 0,
        width: initialBlockWidth,
        color: _colorForLevel(0),
      ),
    ];
    _spawnNextMovingBlock();
  }

  void _startGame() {
    _resetGame();
    beginGameLoop();
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0) return;

    final (leftLimit, rightLimit) = _computeTravelBounds();
    currentBlockX += speed * blockDirection * dt;

    if (currentBlockX >= rightLimit) {
      currentBlockX = rightLimit;
      blockDirection = -1.0;
    } else if (currentBlockX <= leftLimit) {
      currentBlockX = leftLimit;
      blockDirection = 1.0;
    }

    // Smooth camera follow
    final double targetCamera = max(0.0, (stack.last.level - 4).toDouble());
    _cameraLevel +=
        (targetCamera - _cameraLevel) * (1.0 - exp(-8.0 * dt));

    // Update trimmed offcut pieces
    for (final piece in fallingPieces) {
      piece.update(dt);
    }
    fallingPieces.removeWhere((p) => p.yOffset > 600);

    if (_perfectBannerTimer > 0) {
      _perfectBannerTimer = (_perfectBannerTimer - dt).clamp(0.0, 1.0);
    }
  }

  void _onTap() {
    if (isPausedNotifier.value) return;
    if (!isStartedNotifier.value || isGameOverNotifier.value) {
      if (canStartOrRetry) _startGame();
      return;
    }

    final result = CyberStackGame.evaluateDrop(
      lastX: lastBlockX,
      currentX: currentBlockX,
      width: blockWidth,
    );

    final int nextLevel = stack.last.level + 1;
    final Color blockColor = _colorForLevel(nextLevel);

    if (!result.landed) {
      fallingPieces.add(FallingPiece(
        level: nextLevel.toDouble(),
        x: currentBlockX,
        width: blockWidth,
        vx: blockDirection * 60.0,
        color: Colors.redAccent,
      ));
      triggerGameOver();
      return;
    }

    if (result.isPerfect) {
      _perfectStreak++;
      _perfectBannerTimer = 0.85;
      // Reward 5 consecutive perfects with slight width recovery clamped within base
      if (_perfectStreak >= 5 && blockWidth < initialBlockWidth) {
        blockWidth = min(initialBlockWidth, blockWidth + 12.0);
        final double maxShift = (initialBlockWidth - blockWidth) / 2;
        lastBlockX = result.placedX.clamp(-maxShift, maxShift);
      } else {
        lastBlockX = result.placedX;
      }
    } else {
      _perfectStreak = 0;
      lastBlockX = result.placedX;
      blockWidth = result.placedWidth;
      fallingPieces.add(FallingPiece(
        level: nextLevel.toDouble(),
        x: result.cutX,
        width: result.cutWidth,
        vx: currentBlockX > result.placedX ? 70.0 : -70.0,
        color: blockColor,
      ));
    }

    stack.add(StackBlock(
      level: nextLevel,
      x: lastBlockX,
      width: blockWidth,
      color: blockColor,
    ));

    if (stack.length > 16) stack.removeAt(0);

    addScore(1);
    speed = (_baseSpeed + scoreNotifier.value * 8.0).clamp(_baseSpeed, _maxSpeed);
    _spawnNextMovingBlock();

    AudioManager().playSfx('hit.mp3');
    SettingsManager().triggerLightHaptic();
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
                      painter: StackPainter(
                        stack: stack,
                        fallingPieces: fallingPieces,
                        currentX: currentBlockX,
                        currentWidth: blockWidth,
                        movingLevel: stack.last.level + 1,
                        movingColor: _colorForLevel(stack.last.level + 1),
                        cameraLevel: _cameraLevel,
                        isStarted: isStartedNotifier.value,
                        isGameOver: isGameOverNotifier.value,
                        perfectFlash: _perfectBannerTimer,
                        perfectStreak: _perfectStreak,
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
                              Shadow(color: Colors.purpleAccent, blurRadius: 15)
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
                                color: Colors.purpleAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.purpleAccent),
                              ),
                              child: const Text(
                                '★ NEW RECORD ★',
                                style: TextStyle(
                                  color: Colors.purpleAccent,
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
                              color: Colors.purpleAccent.withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.purpleAccent.withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? 'TOWER FELL' : 'CYBER STACK',
                                style: const TextStyle(
                                  color: Colors.purpleAccent,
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
                                'Tap to drop moving blocks cleanly onto the stack.\n5 perfect drops in a row expand your block!',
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
                                  color: Colors.purpleAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.purpleAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: const TextStyle(
                                    color: Colors.purpleAccent,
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

class StackDropResult {
  final bool landed;
  final bool isPerfect;
  final double placedX;
  final double placedWidth;
  final double cutX;
  final double cutWidth;

  const StackDropResult({
    required this.landed,
    required this.isPerfect,
    required this.placedX,
    required this.placedWidth,
    required this.cutX,
    required this.cutWidth,
  });
}

class StackBlock {
  final int level;
  final double x;
  final double width;
  final Color color;

  StackBlock({
    required this.level,
    required this.x,
    required this.width,
    required this.color,
  });
}

class FallingPiece {
  final double level;
  double x;
  final double width;
  double yOffset = 0;
  double vy = 40;
  final double vx;
  final Color color;

  FallingPiece({
    required this.level,
    required this.x,
    required this.width,
    required this.vx,
    required this.color,
  });

  void update(double dt) {
    x += vx * dt;
    vy += 1200 * dt;
    yOffset += vy * dt;
  }
}

class StackPainter extends CustomPainter {
  final List<StackBlock> stack;
  final List<FallingPiece> fallingPieces;
  final double currentX;
  final double currentWidth;
  final int movingLevel;
  final Color movingColor;
  final double cameraLevel;
  final bool isStarted;
  final bool isGameOver;
  final double perfectFlash;
  final int perfectStreak;
  final GraphicsQuality graphicsQuality;

  static final Paint _borderPaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;

  StackPainter({
    required this.stack,
    required this.fallingPieces,
    required this.currentX,
    required this.currentWidth,
    required this.movingLevel,
    required this.movingColor,
    required this.cameraLevel,
    required this.isStarted,
    required this.isGameOver,
    required this.perfectFlash,
    required this.perfectStreak,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final bottomY = size.height - 150;
    const blockHeight = 38.0;

    for (final b in stack) {
      final drawX = centerX + b.x - (b.width / 2);
      final drawY = bottomY - ((b.level - cameraLevel) * blockHeight);
      if (drawY > size.height + 60) continue;
      _drawNeonBlock(
        canvas,
        Rect.fromLTWH(drawX, drawY, b.width, blockHeight),
        b.color,
        1.0,
      );
    }

    for (final p in fallingPieces) {
      final drawX = centerX + p.x - (p.width / 2);
      final drawY =
          bottomY - ((p.level - cameraLevel) * blockHeight) + p.yOffset;
      _drawNeonBlock(
        canvas,
        Rect.fromLTWH(drawX, drawY, p.width, blockHeight),
        p.color,
        0.75,
      );
    }

    if (isStarted && !isGameOver) {
      final movingX = centerX + currentX - (currentWidth / 2);
      final movingY = bottomY - ((movingLevel - cameraLevel) * blockHeight);
      _drawNeonBlock(
        canvas,
        Rect.fromLTWH(movingX, movingY, currentWidth, blockHeight),
        movingColor,
        0.85,
      );
    }

    if (perfectFlash > 0 && stack.isNotEmpty) {
      final top = stack.last;
      final drawY = bottomY - ((top.level - cameraLevel) * blockHeight);
      final tp = TextPainter(
        text: TextSpan(
          text: perfectStreak > 1 ? 'PERFECT x$perfectStreak!' : 'PERFECT!',
          style: TextStyle(
            color: Colors.cyanAccent.withValues(alpha: perfectFlash.clamp(0.0, 1.0)),
            fontSize: 16,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(centerX + top.x - tp.width / 2, drawY - 34 - (1 - perfectFlash) * 18),
      );
    }
  }

  void _drawNeonBlock(Canvas canvas, Rect rect, Color color, double opacity) {
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.fill;

    if (graphicsQuality != GraphicsQuality.low) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 10 : 5);

      if (graphicsQuality == GraphicsQuality.high) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(2), const Radius.circular(6)),
          Paint()
            ..color = color.withValues(alpha: 0.2 * opacity)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
        );
      }
    }

    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)), paint);

    _borderPaint.color = Colors.white.withValues(alpha: opacity);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)), _borderPaint);
  }

  @override
  bool shouldRepaint(covariant StackPainter old) => true;
}
