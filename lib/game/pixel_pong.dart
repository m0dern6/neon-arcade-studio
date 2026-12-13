import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

class PixelPongGame extends ConsumerStatefulWidget {
  final String? uid;
  const PixelPongGame({super.key, this.uid});

  static const double paddleHeight = 84;
  static const double ballSize = 10;

  /// Applies relative drag delta regardless of where on screen the user touches.
  @visibleForTesting
  static double applyPaddleDelta({
    required double currentY,
    required double deltaY,
    required double screenHeight,
    double paddleHeight = paddleHeight,
  }) {
    if (screenHeight <= paddleHeight) return currentY;
    return (currentY + deltaY)
        .clamp(paddleHeight / 2, screenHeight - paddleHeight / 2);
  }

  /// Front-face swept paddle collision check (blocks tunneling & behind-paddle scooping).
  @visibleForTesting
  static bool hitLeftPaddleFront({
    required Offset prevBallPos,
    required Offset nextBallPos,
    required double paddleCenterY,
    required double paddleFrontX,
    double paddleHeight = paddleHeight,
    double ballRadius = ballSize,
  }) {
    return prevBallPos.dx >= paddleFrontX - 4.0 &&
        nextBallPos.dx <= paddleFrontX &&
        nextBallPos.dy >= paddleCenterY - paddleHeight / 2 - ballRadius &&
        nextBallPos.dy <= paddleCenterY + paddleHeight / 2 + ballRadius;
  }

  @visibleForTesting
  static bool hitRightPaddleFront({
    required Offset prevBallPos,
    required Offset nextBallPos,
    required double paddleCenterY,
    required double paddleFrontX,
    double paddleHeight = paddleHeight,
    double ballRadius = ballSize,
  }) {
    return prevBallPos.dx <= paddleFrontX + 4.0 &&
        nextBallPos.dx >= paddleFrontX &&
        nextBallPos.dy >= paddleCenterY - paddleHeight / 2 - ballRadius &&
        nextBallPos.dy <= paddleCenterY + paddleHeight / 2 + ballRadius;
  }

  /// Computes serve velocity from center court.
  ///
  /// Defaults to serving right (`dx > 0`) toward the AI from a centered reset
  /// court, matching initial game launch.
  @visibleForTesting
  static Offset computeServeVelocity({
    required double speed,
    required double angle,
    bool towardPlayer = false,
  }) {
    final horizontal = speed * cos(angle).abs();
    return Offset(towardPlayer ? -horizontal : horizontal, speed * sin(angle));
  }

  @override
  ConsumerState<PixelPongGame> createState() => _PixelPongGameState();
}

class _PixelPongGameState extends ConsumerState<PixelPongGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<PixelPongGame> {
  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  // ── Game constants ────────────────────────────────────────────────────────
  static const double _paddleHeight = PixelPongGame.paddleHeight;
  static const double _paddleWidth = 14;
  static const double _ballSize = PixelPongGame.ballSize;
  static const double _paddleMargin = 22;
  static const double _baseSpeed = 450.0; // px/sec (7.5 * 60)
  static const double _maxSpeed = 960.0; // px/sec (16.0 * 60)

  // ── Game state ────────────────────────────────────────────────────────────
  double _playerY = 0;
  double _aiY = 0;
  Offset _ballPos = Offset.zero;
  Offset _ballVel = Offset.zero;
  double _speed = _baseSpeed;
  Timer? _goalTimer;

  final ValueNotifier<bool> _isGoalAlert = ValueNotifier(false);
  final Random _random = Random();

  @override
  String get gameId => 'pixel_pong';

  @override
  String? get playerUid => widget.uid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.of(context).size;
    _screenWidth = size.width;
    _screenHeight = size.height;
    if (_screenHeight > _paddleHeight) {
      _playerY = _playerY == 0
          ? _screenHeight / 2
          : _playerY.clamp(_paddleHeight / 2, _screenHeight - _paddleHeight / 2);
      _aiY = _aiY == 0
          ? _screenHeight / 2
          : _aiY.clamp(_paddleHeight / 2, _screenHeight - _paddleHeight / 2);
    }
    if (!isStartedNotifier.value && _screenWidth > 0 && _screenHeight > 0) {
      _ballPos = Offset(_screenWidth / 2, _screenHeight / 2);
    }
  }

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
  }

  void _resetPositionsAndServe() {
    _speed = _baseSpeed;
    if (_screenHeight > _paddleHeight) {
      _playerY = _screenHeight / 2;
      _aiY = _screenHeight / 2;
    }
    _ballPos = Offset(_screenWidth / 2, _screenHeight / 2);
    double angle = (_random.nextDouble() - 0.5) * (pi / 4.2);
    if (angle.abs() < 0.08) angle = angle >= 0 ? 0.14 : -0.14;
    _ballVel = PixelPongGame.computeServeVelocity(
      speed: _speed,
      angle: angle,
      towardPlayer: false,
    );
  }

  void _startGame() {
    _goalTimer?.cancel();
    _isGoalAlert.value = false;
    _resetPositionsAndServe();
    beginGameLoop();
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0 || _screenWidth <= 0 || _screenHeight <= 0) return;

    final int subSteps = max(1, ((_speed * dt) / 5.0).ceil());
    final double stepDt = dt / subSteps;

    final double playerFrontX = _paddleMargin + _paddleWidth + _ballSize;
    final double aiFrontX =
        _screenWidth - _paddleMargin - _paddleWidth - _ballSize;

    for (int step = 0; step < subSteps; step++) {
      final Offset prevPos = _ballPos;
      _ballPos += _ballVel * stepDt;

      // Bounce off top / bottom walls
      if (_ballPos.dy < _ballSize) {
        _ballVel = Offset(_ballVel.dx, _ballVel.dy.abs());
        _ballPos = Offset(_ballPos.dx, _ballSize);
        AudioManager().playSfx('hit.mp3');
      } else if (_ballPos.dy > _screenHeight - _ballSize) {
        _ballVel = Offset(_ballVel.dx, -_ballVel.dy.abs());
        _ballPos = Offset(_ballPos.dx, _screenHeight - _ballSize);
        AudioManager().playSfx('hit.mp3');
      }

      // Player paddle (left) front-face collision
      if (_ballVel.dx < 0 &&
          PixelPongGame.hitLeftPaddleFront(
            prevBallPos: prevPos,
            nextBallPos: _ballPos,
            paddleCenterY: _playerY,
            paddleFrontX: playerFrontX,
          )) {
        final hitOffset =
            ((_ballPos.dy - _playerY) / (_paddleHeight / 2)).clamp(-1.0, 1.0);
        final angle = hitOffset * (pi / 3.2);
        _speed = (_speed + 9.0).clamp(_baseSpeed, _maxSpeed);
        _ballVel = Offset(cos(angle).abs() * _speed, sin(angle) * _speed);
        _ballPos = Offset(playerFrontX + 0.5, _ballPos.dy);

        AudioManager().playSfx('hit.mp3');
        SettingsManager().triggerLightHaptic();
      }

      // AI paddle (right) front-face collision
      if (_ballVel.dx > 0 &&
          PixelPongGame.hitRightPaddleFront(
            prevBallPos: prevPos,
            nextBallPos: _ballPos,
            paddleCenterY: _aiY,
            paddleFrontX: aiFrontX,
          )) {
        final hitOffset =
            ((_ballPos.dy - _aiY) / (_paddleHeight / 2)).clamp(-1.0, 1.0);
        final angle = hitOffset * (pi / 3.2);
        _ballVel = Offset(-cos(angle).abs() * _speed, sin(angle) * _speed);
        _ballPos = Offset(aiFrontX - 0.5, _ballPos.dy);

        AudioManager().playSfx('hit.mp3');
        SettingsManager().triggerLightHaptic();
      }

      // Smooth AI tracking
      final double aiSpeed =
          (240.0 + (scoreNotifier.value ~/ 20) * 24.0).clamp(240.0, 510.0);
      final double targetY = _ballVel.dx > 0 ? _ballPos.dy : _screenHeight / 2;
      final double diff = targetY - _aiY;
      final double maxStep = aiSpeed * stepDt;
      if (_screenHeight > _paddleHeight) {
        _aiY = (_aiY + diff.clamp(-maxStep, maxStep))
            .clamp(_paddleHeight / 2, _screenHeight - _paddleHeight / 2);
      }

      // Ball passed AI → PLAYER SCORES!
      if (_ballPos.dx > _screenWidth + _ballSize) {
        _onPlayerScore();
        break;
      }

      // Ball passed player → GAME OVER (reset court behind overlay like initial launch)
      if (_ballPos.dx < -_ballSize) {
        if (_screenHeight > _paddleHeight) {
          _playerY = _screenHeight / 2;
          _aiY = _screenHeight / 2;
        }
        _ballPos = Offset(_screenWidth / 2, _screenHeight / 2);
        triggerGameOver();
        break;
      }
    }
  }

  void _onPlayerScore() {
    addScore(10);
    _isGoalAlert.value = true;
    _goalTimer?.cancel();
    _goalTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) _isGoalAlert.value = false;
    });

    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerMediumHaptic();

    // Reset both bars, ball, and serve pace just like opening a fresh round
    _resetPositionsAndServe();
  }

  void _handleDragDelta(double deltaY) {
    if (!isActivelyPlaying || _screenHeight <= _paddleHeight) return;
    _playerY = PixelPongGame.applyPaddleDelta(
      currentY: _playerY,
      deltaY: deltaY,
      screenHeight: _screenHeight,
    );
  }

  @override
  void dispose() {
    _goalTimer?.cancel();
    _isGoalAlert.dispose();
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
          onPanUpdate: (details) => _handleDragDelta(details.delta.dy),
          onTapDown: (_) {
            if (!isStartedNotifier.value || isGameOverNotifier.value) {
              if (canStartOrRetry) _startGame();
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
                      painter: PongPainter(
                        playerY: _playerY,
                        aiY: _aiY,
                        ballPos: _ballPos,
                        screenWidth: _screenWidth,
                        screenHeight: _screenHeight,
                        isGameOver: isGameOverNotifier.value,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score & Goal Alert ────────────────────────────────────────
              Positioned(
                top: 46,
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
                              Shadow(color: Colors.yellowAccent, blurRadius: 15),
                            ],
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _isGoalAlert,
                          builder: (context, isGoal, _) {
                            if (!isGoal) return const SizedBox.shrink();
                            return Container(
                              margin: const EdgeInsets.only(top: 2),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.greenAccent.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.greenAccent),
                              ),
                              child: const Text(
                                'GOAL! +10',
                                style: TextStyle(
                                  color: Colors.greenAccent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2,
                                ),
                              ),
                            );
                          },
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
                                color: Colors.yellowAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.yellowAccent),
                              ),
                              child: const Text(
                                '★ NEW RECORD ★',
                                style: TextStyle(
                                  color: Colors.yellowAccent,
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
                              color: Colors.yellowAccent.withValues(alpha: 0.8),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.yellowAccent.withValues(alpha: 0.3),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? 'BALL MISSED' : 'PIXEL PONG',
                                style: const TextStyle(
                                  color: Colors.yellowAccent,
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
                                'Slide up/down anywhere on screen to move your paddle.\nOutplay the cyber AI and score goals past it!',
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
                                  color: Colors.yellowAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border:
                                      Border.all(color: Colors.yellowAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: const TextStyle(
                                    color: Colors.yellowAccent,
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

class PongPainter extends CustomPainter {
  final double playerY;
  final double aiY;
  final Offset ballPos;
  final double screenWidth;
  final double screenHeight;
  final bool isGameOver;
  final GraphicsQuality graphicsQuality;

  static const double _paddleHeight = PixelPongGame.paddleHeight;
  static const double _paddleWidth = 14;
  static const double _ballSize = PixelPongGame.ballSize;
  static const double _paddleMargin = 22;

  PongPainter({
    required this.playerY,
    required this.aiY,
    required this.ballPos,
    required this.screenWidth,
    required this.screenHeight,
    required this.isGameOver,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (screenWidth <= 0) return;

    // Crisp dividing center line and arena center circle
    final centerPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 2;
    for (double y = 0; y < size.height; y += 22) {
      canvas.drawLine(
        Offset(size.width / 2, y),
        Offset(size.width / 2, y + 12),
        centerPaint,
      );
    }
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      44,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Player paddle (left): soft outer glow behind, crisp sharp core on top
    final playerRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(_paddleMargin + _paddleWidth / 2, playerY),
        width: _paddleWidth,
        height: _paddleHeight,
      ),
      const Radius.circular(5),
    );
    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawRRect(
        playerRect.inflate(2),
        Paint()
          ..color = Colors.yellowAccent.withValues(alpha: 0.3)
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }
    canvas.drawRRect(playerRect, Paint()..color = Colors.yellowAccent);
    canvas.drawRRect(
      playerRect.deflate(3.5),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );

    // AI paddle (right): crisp solid shape
    final aiColor = isGameOver ? Colors.redAccent : Colors.cyanAccent;
    final aiRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(screenWidth - _paddleMargin - _paddleWidth / 2, aiY),
        width: _paddleWidth,
        height: _paddleHeight,
      ),
      const Radius.circular(5),
    );
    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawRRect(
        aiRect.inflate(2),
        Paint()
          ..color = aiColor.withValues(alpha: 0.3)
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }
    canvas.drawRRect(aiRect, Paint()..color = aiColor);
    canvas.drawRRect(
      aiRect.deflate(3.5),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );

    // Ball: crisp sharp solid core with optional outer halo behind
    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawCircle(
        ballPos,
        _ballSize + 5,
        Paint()
          ..color = Colors.cyanAccent.withValues(alpha: 0.25)
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }
    canvas.drawCircle(ballPos, _ballSize, Paint()..color = Colors.white);
    canvas.drawCircle(
      ballPos,
      _ballSize,
      Paint()
        ..color = Colors.yellowAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant PongPainter oldDelegate) => true;
}
