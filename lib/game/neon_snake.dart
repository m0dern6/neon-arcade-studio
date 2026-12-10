import 'dart:collection';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class NeonSnakeGame extends ConsumerStatefulWidget {
  final String? uid;
  const NeonSnakeGame({super.key, this.uid});

  static const int cols = 18;
  static const int rows = 24;

  /// Pure collision check helper (includes tail-vacate logic when not growing).
  @visibleForTesting
  static bool isCollisionStep({
    required List<Point<int>> snake,
    required Point<int> newHead,
    required bool willEatFood,
    int gridCols = cols,
    int gridRows = rows,
  }) {
    if (newHead.x < 0 ||
        newHead.x >= gridCols ||
        newHead.y < 0 ||
        newHead.y >= gridRows) {
      return true;
    }
    final int bodyCheckLimit = willEatFood ? snake.length : snake.length - 1;
    for (int i = 0; i < bodyCheckLimit; i++) {
      if (snake[i] == newHead) return true;
    }
    return false;
  }

  @override
  ConsumerState<NeonSnakeGame> createState() => _NeonSnakeGameState();
}

class _NeonSnakeGameState extends ConsumerState<NeonSnakeGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<NeonSnakeGame> {
  // ── Grid dimensions ───────────────────────────────────────────────────────
  static const int cols = NeonSnakeGame.cols;
  static const int rows = NeonSnakeGame.rows;

  // ── Cached screen size & safe insets ──────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;
  double _safeTop = 0;
  double _safeBottom = 0;

  // ── Game state ────────────────────────────────────────────────────────────
  List<Point<int>> _snake = [];
  List<Point<int>> _prevSnake = [];
  Point<int> _direction = const Point(1, 0);
  final Queue<Point<int>> _dirQueue = Queue<Point<int>>();
  Point<int> _food = const Point(9, 12);
  double _stepAccumulator = 0.0;
  int _moveIntervalMs = 135;
  double _stepFraction = 0.0;
  bool _didWin = false;
  Offset _dragAccumulator = Offset.zero;
  final ValueNotifier<Point<int>?> _pressedDir = ValueNotifier(null);

  final Random _random = Random();

  @override
  String get gameId => 'neon_snake';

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
    _snake = [const Point(9, 12), const Point(8, 12), const Point(7, 12)];
    _prevSnake = List.from(_snake);
  }

  void _startGame() {
    _snake = [const Point(9, 12), const Point(8, 12), const Point(7, 12)];
    _prevSnake = List.from(_snake);
    _direction = const Point(1, 0);
    _dirQueue.clear();
    _moveIntervalMs = 135;
    _stepAccumulator = 0.0;
    _stepFraction = 0.0;
    _didWin = false;
    _dragAccumulator = Offset.zero;
    _pressedDir.value = null;
    _spawnFood();
    beginGameLoop();
  }

  bool _spawnFood() {
    final emptyCells = <Point<int>>[];
    final occupied = _snake.toSet();
    for (int x = 0; x < cols; x++) {
      for (int y = 0; y < rows; y++) {
        final p = Point(x, y);
        if (!occupied.contains(p)) emptyCells.add(p);
      }
    }
    if (emptyCells.isEmpty) return false;
    _food = emptyCells[_random.nextInt(emptyCells.length)];
    return true;
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0) return;

    final double moveIntervalSec = _moveIntervalMs / 1000.0;
    _stepAccumulator += dt;

    while (_stepAccumulator >= moveIntervalSec) {
      _stepAccumulator -= moveIntervalSec;
      _stepGrid();
      if (isGameOverNotifier.value) return;
    }

    _stepFraction = (_stepAccumulator / moveIntervalSec).clamp(0.0, 1.0);
  }

  void _stepGrid() {
    _prevSnake = List.from(_snake);

    if (_dirQueue.isNotEmpty) {
      final candidate = _dirQueue.removeFirst();
      if (candidate.x + _direction.x != 0 || candidate.y + _direction.y != 0) {
        _direction = candidate;
      }
    }

    final head = _snake.first;
    final newHead = Point(head.x + _direction.x, head.y + _direction.y);
    final bool willEat = newHead == _food;

    if (NeonSnakeGame.isCollisionStep(
      snake: _snake,
      newHead: newHead,
      willEatFood: willEat,
    )) {
      _stepFraction = 0.0;
      triggerGameOver();
      return;
    }

    _snake.insert(0, newHead);

    if (willEat) {
      addScore(10);
      AudioManager().playSfx('hit.mp3');
      SettingsManager().triggerLightHaptic();
      _moveIntervalMs = (_moveIntervalMs - 2).clamp(80, 135);
      if (!_spawnFood()) {
        // Entire grid conquered!
        _didWin = true;
        addScore(100);
        triggerGameOver();
      }
    } else {
      _snake.removeLast();
    }
  }

  void _onPanStart(DragStartDetails _) {
    _dragAccumulator = Offset.zero;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (!isActivelyPlaying) return;
    _dragAccumulator += details.delta;

    const double threshold = 12.0;
    if (_dragAccumulator.dx.abs() >= threshold ||
        _dragAccumulator.dy.abs() >= threshold) {
      if (_dragAccumulator.dx.abs() > _dragAccumulator.dy.abs()) {
        _setDirection(
            _dragAccumulator.dx > 0 ? const Point(1, 0) : const Point(-1, 0));
      } else {
        _setDirection(
            _dragAccumulator.dy > 0 ? const Point(0, 1) : const Point(0, -1));
      }
      _dragAccumulator = Offset.zero;
    }
  }

  void _setDirection(Point<int> direction) {
    if (!isActivelyPlaying) return;
    final Point<int> reference =
        _dirQueue.isEmpty ? _direction : _dirQueue.last;
    if (direction == reference) return;
    if (direction.x + reference.x == 0 && direction.y + reference.y == 0) {
      return;
    }
    if (_dirQueue.length < 2) {
      _dirQueue.addLast(direction);
      SettingsManager().triggerLightHaptic();
    }
  }

  @override
  void dispose() {
    _pressedDir.dispose();
    disposeArcadeLoop();
    super.dispose();
  }

  Widget _buildDpadButton(IconData icon, Point<int> dir) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        _pressedDir.value = dir;
        _setDirection(dir);
      },
      onPointerUp: (_) {
        if (_pressedDir.value == dir) _pressedDir.value = null;
      },
      onPointerCancel: (_) {
        if (_pressedDir.value == dir) _pressedDir.value = null;
      },
      child: ValueListenableBuilder<Point<int>?>(
        valueListenable: _pressedDir,
        builder: (context, pressed, _) {
          final isPressed = pressed == dir;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 60),
            width: 68,
            height: 54,
            decoration: BoxDecoration(
              color: isPressed
                  ? Colors.limeAccent.withValues(alpha: 0.28)
                  : Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isPressed
                    ? Colors.limeAccent
                    : Colors.limeAccent.withValues(alpha: 0.55),
                width: isPressed ? 2.2 : 1.6,
              ),
            ),
            child: Icon(
              icon,
              color: isPressed ? Colors.white : Colors.limeAccent,
              size: 36,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final graphicsQuality = ref.watch(graphicsQualityProvider);

    return buildArcadePopScope(
      child: Scaffold(
        backgroundColor: const Color(0xFF0D0D2B),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: _onPanStart,
          onPanUpdate: _onPanUpdate,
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
                      painter: SnakePainter(
                        snake: _snake,
                        prevSnake: _prevSnake,
                        food: _food,
                        cols: cols,
                        rows: rows,
                        screenWidth: _screenWidth,
                        screenHeight: _screenHeight,
                        safeTop: _safeTop,
                        safeBottom: _safeBottom,
                        stepFraction: _stepFraction,
                        direction: _direction,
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
                top: max(42.0, _safeTop + 6.0),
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
                            fontSize: 44,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                            shadows: [
                              Shadow(color: Colors.limeAccent, blurRadius: 15),
                            ],
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: isNewBestNotifier,
                          builder: (context, isNew, _) {
                            if (!isNew) return const SizedBox.shrink();
                            return Container(
                              margin: const EdgeInsets.only(top: 2),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.limeAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.limeAccent),
                              ),
                              child: const Text(
                                '★ NEW RECORD ★',
                                style: TextStyle(
                                  color: Colors.limeAccent,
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

              // ── On-Screen Neon D-Pad Controls ─────────────────────────────
              Positioned(
                bottom: max(12.0, _safeBottom + 6.0),
                left: 0,
                right: 0,
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    isStartedNotifier,
                    isGameOverNotifier,
                    isPausedNotifier,
                  ]),
                  builder: (context, child) {
                    return IgnorePointer(
                      ignoring: !isActivelyPlaying,
                      child: Opacity(
                        opacity: isActivelyPlaying ? 1.0 : 0.25,
                        child: child,
                      ),
                    );
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (_) {},
                    onPanStart: (_) {},
                    onPanUpdate: (_) {},
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildDpadButton(
                              Icons.keyboard_arrow_up_rounded,
                              const Point(0, -1)),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildDpadButton(
                                  Icons.keyboard_arrow_left_rounded,
                                  const Point(-1, 0)),
                              const SizedBox(width: 58),
                              _buildDpadButton(
                                  Icons.keyboard_arrow_right_rounded,
                                  const Point(1, 0)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _buildDpadButton(
                              Icons.keyboard_arrow_down_rounded,
                              const Point(0, 1)),
                        ],
                      ),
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
                              color: Colors.limeAccent.withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.limeAccent.withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver
                                    ? (_didWin
                                        ? 'GRID CONQUERED!'
                                        : 'COLLISION DETECTED')
                                    : 'NEON SNAKE',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.limeAccent,
                                  fontSize: 26,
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
                                'Swipe or tap D-pad to steer inside the arena.\nAvoid hitting the walls or your own tail!',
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
                                  color: Colors.limeAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.limeAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: const TextStyle(
                                    color: Colors.limeAccent,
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

class SnakePainter extends CustomPainter {
  final List<Point<int>> snake;
  final List<Point<int>> prevSnake;
  final Point<int> food;
  final int cols;
  final int rows;
  final double screenWidth;
  final double screenHeight;
  final double safeTop;
  final double safeBottom;
  final double stepFraction;
  final Point<int> direction;
  final bool isGameOver;
  final GraphicsQuality graphicsQuality;

  SnakePainter({
    required this.snake,
    required this.prevSnake,
    required this.food,
    required this.cols,
    required this.rows,
    required this.screenWidth,
    required this.screenHeight,
    required this.safeTop,
    required this.safeBottom,
    required this.stepFraction,
    required this.direction,
    required this.isGameOver,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (screenWidth <= 0 || screenHeight <= 0 || snake.isEmpty) return;

    // Arena geometry strictly cleared of top HUD and larger bottom D-pad
    final double arenaTop = max(124.0, safeTop + 82.0);
    final double arenaBottom = screenHeight - max(12.0, safeBottom + 6.0) - 182.0;
    final double availableHeight = max(100.0, arenaBottom - arenaTop);
    final double availableWidth = max(100.0, screenWidth - 32.0);

    final double cellSize = min(availableWidth / cols, availableHeight / rows);
    final double arenaWidth = cols * cellSize;
    final double arenaHeight = rows * cellSize;

    final double originX = (screenWidth - arenaWidth) / 2;
    final double originY = arenaTop + (availableHeight - arenaHeight) / 2;

    final arenaRect = Rect.fromLTWH(originX, originY, arenaWidth, arenaHeight);

    final borderPaint = Paint()
      ..color = Colors.limeAccent.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(arenaRect, const Radius.circular(16)),
        Paint()
          ..color = Colors.limeAccent.withValues(alpha: 0.15)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.0
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(arenaRect, const Radius.circular(16)),
      Paint()..color = const Color(0xFF080820).withValues(alpha: 0.8),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(arenaRect, const Radius.circular(16)),
      borderPaint,
    );

    // Arena Corner Accents
    final cornerAccentPaint = Paint()
      ..color = Colors.limeAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0;
    const cl = 16.0;
    canvas.drawLine(Offset(originX, originY + cl), Offset(originX, originY),
        cornerAccentPaint);
    canvas.drawLine(Offset(originX, originY), Offset(originX + cl, originY),
        cornerAccentPaint);
    canvas.drawLine(Offset(originX + arenaWidth - cl, originY),
        Offset(originX + arenaWidth, originY), cornerAccentPaint);
    canvas.drawLine(Offset(originX + arenaWidth, originY),
        Offset(originX + arenaWidth, originY + cl), cornerAccentPaint);
    canvas.drawLine(Offset(originX, originY + arenaHeight - cl),
        Offset(originX, originY + arenaHeight), cornerAccentPaint);
    canvas.drawLine(Offset(originX, originY + arenaHeight),
        Offset(originX + cl, originY + arenaHeight), cornerAccentPaint);
    canvas.drawLine(Offset(originX + arenaWidth - cl, originY + arenaHeight),
        Offset(originX + arenaWidth, originY + arenaHeight), cornerAccentPaint);
    canvas.drawLine(Offset(originX + arenaWidth, originY + arenaHeight),
        Offset(originX + arenaWidth, originY + arenaHeight - cl),
        cornerAccentPaint);

    // Draw Food
    final foodCenter = Offset(
      originX + food.x * cellSize + cellSize / 2,
      originY + food.y * cellSize + cellSize / 2,
    );

    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawCircle(
        foodCenter,
        cellSize * 0.7,
        Paint()
          ..color = Colors.pinkAccent.withValues(alpha: 0.4)
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 12 : 6),
      );
    }
    canvas.drawCircle(
        foodCenter, cellSize * 0.38, Paint()..color = Colors.pinkAccent);
    canvas.drawCircle(
        foodCenter, cellSize * 0.18, Paint()..color = Colors.white);

    // Interpolated Snake Body & Serpent Character
    final List<Offset> interpolatedPoints = [];
    final double t = stepFraction.clamp(0.0, 1.0);

    for (int i = 0; i < snake.length; i++) {
      final cur = snake[i];
      final prev = (i < prevSnake.length) ? prevSnake[i] : cur;
      final double px =
          originX + (prev.x + (cur.x - prev.x) * t) * cellSize + cellSize / 2;
      final double py =
          originY + (prev.y + (cur.y - prev.y) * t) * cellSize + cellSize / 2;
      interpolatedPoints.add(Offset(px, py));
    }

    if (interpolatedPoints.isEmpty) return;

    final int count = interpolatedPoints.length;
    for (int i = count - 1; i >= 1; i--) {
      final p1 = interpolatedPoints[i];
      final p2 = interpolatedPoints[i - 1];
      final double taperRatio = (1.0 - (i / count)).clamp(0.4, 1.0);
      final double segRadius = (cellSize * 0.42) * taperRatio;

      final bodyColor = isGameOver
          ? Colors.redAccent.withValues(alpha: 0.8)
          : Color.lerp(Colors.greenAccent, Colors.limeAccent, taperRatio)!;

      if (graphicsQuality != GraphicsQuality.low) {
        final glowPaint = Paint()
          ..color = bodyColor.withValues(alpha: 0.3)
          ..strokeWidth = segRadius * 2.2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 8 : 4);
        canvas.drawLine(p1, p2, glowPaint);
      }

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = bodyColor
          ..strokeWidth = segRadius * 2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.4 * taperRatio)
          ..strokeWidth = segRadius * 0.6
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }

    // Draw Snake Head
    final headPos = interpolatedPoints.first;
    final double headRadius = cellSize * 0.46;
    final double angle = atan2(direction.y.toDouble(), direction.x.toDouble());

    canvas.save();
    canvas.translate(headPos.dx, headPos.dy);
    canvas.rotate(angle);

    final headColor = isGameOver ? Colors.redAccent : Colors.limeAccent;

    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawCircle(
        Offset.zero,
        headRadius * 1.3,
        Paint()
          ..color = headColor.withValues(alpha: 0.35)
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }

    final headRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: const Offset(2, 0),
          width: headRadius * 2.2,
          height: headRadius * 2),
      Radius.circular(headRadius * 0.9),
    );
    canvas.drawRRect(headRRect, Paint()..color = headColor);

    final eyePaint = Paint()..color = Colors.cyanAccent;
    final pupilPaint = Paint()..color = const Color(0xFF0D0D2B);
    final double eyeOffsetY = headRadius * 0.45;
    final double eyeOffsetX = headRadius * 0.2;

    canvas.drawCircle(
        Offset(eyeOffsetX, -eyeOffsetY), headRadius * 0.28, eyePaint);
    canvas.drawCircle(
        Offset(eyeOffsetX + 1, -eyeOffsetY), headRadius * 0.14, pupilPaint);
    canvas.drawCircle(Offset(eyeOffsetX + 0.5, -eyeOffsetY - 0.5),
        headRadius * 0.07, Paint()..color = Colors.white);

    canvas.drawCircle(
        Offset(eyeOffsetX, eyeOffsetY), headRadius * 0.28, eyePaint);
    canvas.drawCircle(
        Offset(eyeOffsetX + 1, eyeOffsetY), headRadius * 0.14, pupilPaint);
    canvas.drawCircle(Offset(eyeOffsetX + 0.5, eyeOffsetY - 0.5),
        headRadius * 0.07, Paint()..color = Colors.white);

    canvas.drawCircle(Offset(headRadius * 0.9, -headRadius * 0.2), 1.2,
        Paint()..color = Colors.black38);
    canvas.drawCircle(Offset(headRadius * 0.9, headRadius * 0.2), 1.2,
        Paint()..color = Colors.black38);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SnakePainter oldDelegate) => true;
}
