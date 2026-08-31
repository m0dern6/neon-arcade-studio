import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import 'audio_manager.dart';
import '../widgets/pause_overlay.dart';

class NeonSnakeGame extends ConsumerStatefulWidget {
  final String? uid;
  const NeonSnakeGame({super.key, this.uid});

  @override
  ConsumerState<NeonSnakeGame> createState() => _NeonSnakeGameState();
}

class _NeonSnakeGameState extends ConsumerState<NeonSnakeGame>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // ── Grid dimensions ───────────────────────────────────────────────────────
  static const int _cols = 18;
  static const int _rows = 24;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  // ── Game state ────────────────────────────────────────────────────────────
  List<Point<int>> _snake = [];
  List<Point<int>> _prevSnake = [];
  Point<int> _direction = const Point(1, 0);
  Point<int> _nextDirection = const Point(1, 0);
  Point<int> _prevDirection = const Point(1, 0);
  Point<int> _food = const Point(9, 12);
  int _lastMoveMs = 0;
  int _moveInterval = 160;
  double _stepFraction = 0.0;
  int _bestScore = 0;
  Offset _dragAccumulator = Offset.zero;

  final ValueNotifier<int> _score = ValueNotifier(0);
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
    _bestScore = await DatabaseService(uid: widget.uid).getBestScore('neon_snake');
  }

  void _startGame() {
    _score.value = 0;
    _isGameOver.value = false;
    _isStarted.value = true;
    _isNewBest.value = false;
    _snake = [const Point(9, 12), const Point(8, 12), const Point(7, 12)];
    _prevSnake = List.from(_snake);
    _direction = const Point(1, 0);
    _nextDirection = const Point(1, 0);
    _prevDirection = const Point(1, 0);
    _moveInterval = 160;
    _stepFraction = 0.0;
    _dragAccumulator = Offset.zero;
    _spawnFood();
    _lastMoveMs = DateTime.now().millisecondsSinceEpoch;
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    _controller.repeat();
  }

  void _spawnFood() {
    Point<int> candidate;
    do {
      candidate = Point(_random.nextInt(_cols), _random.nextInt(_rows));
    } while (_snake.contains(candidate));
    _food = candidate;
  }

  void _update() {
    if (_isGameOver.value || !_isStarted.value || _isPaused.value) return;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final int elapsed = nowMs - _lastMoveMs;

    _stepFraction = (elapsed / _moveInterval).clamp(0.0, 1.0);

    if (elapsed < _moveInterval) return;

    _lastMoveMs = nowMs;
    _stepFraction = 0.0;
    _prevSnake = List.from(_snake);
    _prevDirection = _direction;

    // Apply queued direction
    if (_nextDirection.x + _direction.x != 0 ||
        _nextDirection.y + _direction.y != 0) {
      _direction = _nextDirection;
    }

    final head = _snake.first;
    final newHead = Point(head.x + _direction.x, head.y + _direction.y);

    // Wall collision (fixed boundary)
    if (newHead.x < 0 || newHead.x >= _cols || newHead.y < 0 || newHead.y >= _rows) {
      _gameOver();
      return;
    }

    // Self-collision
    if (_snake.contains(newHead)) {
      _gameOver();
      return;
    }

    _snake.insert(0, newHead);

    if (newHead == _food) {
      _score.value += 10;
      if (_score.value > _bestScore && _bestScore > 0) {
        _isNewBest.value = true;
      }
      AudioManager().playSfx('hit.mp3');
      SettingsManager().triggerLightHaptic();
      _moveInterval = (_moveInterval - 2).clamp(85, 160);
      _spawnFood();
    } else {
      _snake.removeLast();
    }
  }

  void _onPanStart(DragStartDetails _) {
    _dragAccumulator = Offset.zero;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (!_isStarted.value || _isGameOver.value || _isPaused.value) return;
    _dragAccumulator += details.delta;

    const double threshold = 18.0;
    if (_dragAccumulator.dx.abs() >= threshold || _dragAccumulator.dy.abs() >= threshold) {
      if (_dragAccumulator.dx.abs() > _dragAccumulator.dy.abs()) {
        _setDirection(_dragAccumulator.dx > 0 ? const Point(1, 0) : const Point(-1, 0));
      } else {
        _setDirection(_dragAccumulator.dy > 0 ? const Point(0, 1) : const Point(0, -1));
      }
      _dragAccumulator = Offset.zero;
    }
  }

  void _setDirection(Point<int> direction) {
    if (!_isStarted.value || _isGameOver.value || _isPaused.value) return;
    if (direction.x + _direction.x == 0 && direction.y + _direction.y == 0) {
      return;
    }
    _nextDirection = direction;
    SettingsManager().triggerLightHaptic();
  }

  void _gameOver() {
    _isGameOver.value = true;
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();
    _controller.stop();
    DatabaseService(uid: widget.uid).updateScore('neon_snake', _score.value);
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

  Widget _buildDpadButton(IconData icon, Point<int> dir) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _setDirection(dir),
        borderRadius: BorderRadius.circular(16),
        splashColor: Colors.limeAccent.withValues(alpha: 0.3),
        highlightColor: Colors.limeAccent.withValues(alpha: 0.15),
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.limeAccent.withValues(alpha: 0.45),
              width: 1.5,
            ),
          ),
          child: Icon(icon, color: Colors.limeAccent, size: 28),
        ),
      ),
    );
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
          onPanStart: _onPanStart,
          onPanUpdate: _onPanUpdate,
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
                      painter: SnakePainter(
                        snake: _snake,
                        prevSnake: _prevSnake,
                        food: _food,
                        cols: _cols,
                        rows: _rows,
                        screenWidth: _screenWidth,
                        screenHeight: _screenHeight,
                        stepFraction: _stepFraction,
                        direction: _direction,
                        prevDirection: _prevDirection,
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
                top: 44,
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
                            fontSize: 44,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                            shadows: [
                              Shadow(color: Colors.limeAccent, blurRadius: 15),
                            ],
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _isNewBest,
                          builder: (context, isNew, _) {
                            if (!isNew) return const SizedBox.shrink();
                            return Container(
                              margin: const EdgeInsets.only(top: 2),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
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
                bottom: 18,
                left: 0,
                right: 0,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildDpadButton(Icons.keyboard_arrow_up_rounded, const Point(0, -1)),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildDpadButton(Icons.keyboard_arrow_left_rounded, const Point(-1, 0)),
                          const SizedBox(width: 54),
                          _buildDpadButton(Icons.keyboard_arrow_right_rounded, const Point(1, 0)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      _buildDpadButton(Icons.keyboard_arrow_down_rounded, const Point(0, 1)),
                    ],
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
                                gameOver ? 'COLLISION DETECTED' : 'NEON SNAKE',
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
                                'Guide the cyber serpent inside the arena.\nAvoid hitting the perimeter walls or your own tail!',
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

              // ── Top-Left Back Button ──────────────────────────────────────
              Positioned(
                top: 44,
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
                top: 44,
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

class SnakePainter extends CustomPainter {
  final List<Point<int>> snake;
  final List<Point<int>> prevSnake;
  final Point<int> food;
  final int cols;
  final int rows;
  final double screenWidth;
  final double screenHeight;
  final double stepFraction;
  final Point<int> direction;
  final Point<int> prevDirection;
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
    required this.stepFraction,
    required this.direction,
    required this.prevDirection,
    required this.isGameOver,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (screenWidth <= 0 || screenHeight <= 0 || snake.isEmpty) return;

    // Arena geometry
    const double arenaTop = 110.0;
    final double arenaBottom = screenHeight - 150.0;
    final double availableHeight = arenaBottom - arenaTop;
    final double availableWidth = screenWidth - 32.0;

    final double cellSize = min(availableWidth / cols, availableHeight / rows);
    final double arenaWidth = cols * cellSize;
    final double arenaHeight = rows * cellSize;

    final double originX = (screenWidth - arenaWidth) / 2;
    final double originY = arenaTop + (availableHeight - arenaHeight) / 2;

    final arenaRect = Rect.fromLTWH(originX, originY, arenaWidth, arenaHeight);

    // ── Draw Fixed Arena Boundary ───────────────────────────────────────────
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
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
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
    // Top Left
    canvas.drawLine(Offset(originX, originY + cl), Offset(originX, originY), cornerAccentPaint);
    canvas.drawLine(Offset(originX, originY), Offset(originX + cl, originY), cornerAccentPaint);
    // Top Right
    canvas.drawLine(Offset(originX + arenaWidth - cl, originY), Offset(originX + arenaWidth, originY), cornerAccentPaint);
    canvas.drawLine(Offset(originX + arenaWidth, originY), Offset(originX + arenaWidth, originY + cl), cornerAccentPaint);
    // Bottom Left
    canvas.drawLine(Offset(originX, originY + arenaHeight - cl), Offset(originX, originY + arenaHeight), cornerAccentPaint);
    canvas.drawLine(Offset(originX, originY + arenaHeight), Offset(originX + cl, originY + arenaHeight), cornerAccentPaint);
    // Bottom Right
    canvas.drawLine(Offset(originX + arenaWidth - cl, originY + arenaHeight), Offset(originX + arenaWidth, originY + arenaHeight), cornerAccentPaint);
    canvas.drawLine(Offset(originX + arenaWidth, originY + arenaHeight), Offset(originX + arenaWidth, originY + arenaHeight - cl), cornerAccentPaint);

    // ── Draw Food ───────────────────────────────────────────────────────────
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
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 12 : 6),
      );
    }
    canvas.drawCircle(foodCenter, cellSize * 0.38, Paint()..color = Colors.pinkAccent);
    canvas.drawCircle(foodCenter, cellSize * 0.18, Paint()..color = Colors.white);

    // ── 60 FPS Interpolated Snake Body & Serpent Character ─────────────────
    final List<Offset> interpolatedPoints = [];
    final double t = stepFraction.clamp(0.0, 1.0);

    for (int i = 0; i < snake.length; i++) {
      final cur = snake[i];
      final prev = (i < prevSnake.length) ? prevSnake[i] : cur;

      final double px = originX + (prev.x + (cur.x - prev.x) * t) * cellSize + cellSize / 2;
      final double py = originY + (prev.y + (cur.y - prev.y) * t) * cellSize + cellSize / 2;
      interpolatedPoints.add(Offset(px, py));
    }

    if (interpolatedPoints.isEmpty) return;

    // Draw snake body segments (from tail to neck) with organic tapering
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
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 8 : 4);
        canvas.drawLine(p1, p2, glowPaint);
      }

      final segPaint = Paint()
        ..color = bodyColor
        ..strokeWidth = segRadius * 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(p1, p2, segPaint);

      // Spine highlight
      final spinePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.4 * taperRatio)
        ..strokeWidth = segRadius * 0.6
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(p1, p2, spinePaint);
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
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }

    // Head capsule
    final headRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(2, 0), width: headRadius * 2.2, height: headRadius * 2),
      Radius.circular(headRadius * 0.9),
    );
    canvas.drawRRect(headRRect, Paint()..color = headColor);

    // Glowing Cyber Eyes
    final eyePaint = Paint()..color = Colors.cyanAccent;
    final pupilPaint = Paint()..color = const Color(0xFF0D0D2B);

    final double eyeOffsetY = headRadius * 0.45;
    final double eyeOffsetX = headRadius * 0.2;

    // Top Eye
    canvas.drawCircle(Offset(eyeOffsetX, -eyeOffsetY), headRadius * 0.28, eyePaint);
    canvas.drawCircle(Offset(eyeOffsetX + 1, -eyeOffsetY), headRadius * 0.14, pupilPaint);
    canvas.drawCircle(Offset(eyeOffsetX + 0.5, -eyeOffsetY - 0.5), headRadius * 0.07, Paint()..color = Colors.white);

    // Bottom Eye
    canvas.drawCircle(Offset(eyeOffsetX, eyeOffsetY), headRadius * 0.28, eyePaint);
    canvas.drawCircle(Offset(eyeOffsetX + 1, eyeOffsetY), headRadius * 0.14, pupilPaint);
    canvas.drawCircle(Offset(eyeOffsetX + 0.5, eyeOffsetY - 0.5), headRadius * 0.07, Paint()..color = Colors.white);

    // Subtle snout nostrils
    canvas.drawCircle(Offset(headRadius * 0.9, -headRadius * 0.2), 1.2, Paint()..color = Colors.black38);
    canvas.drawCircle(Offset(headRadius * 0.9, headRadius * 0.2), 1.2, Paint()..color = Colors.black38);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SnakePainter oldDelegate) => true;
}
