import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import 'audio_manager.dart';
import '../widgets/pause_overlay.dart';

class PixelPongGame extends ConsumerStatefulWidget {
  final String? uid;
  const PixelPongGame({super.key, this.uid});

  @override
  ConsumerState<PixelPongGame> createState() => _PixelPongGameState();
}

class _PixelPongGameState extends ConsumerState<PixelPongGame>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;

  // ── Game constants ────────────────────────────────────────────────────────
  static const double _paddleHeight = 84;
  static const double _paddleWidth = 14;
  static const double _ballSize = 10;
  static const double _paddleMargin = 22;

  // ── Game state ────────────────────────────────────────────────────────────
  double _playerY = 0;
  double _aiY = 0;
  Offset _ballPos = Offset.zero;
  Offset _ballVel = Offset.zero;
  double _speed = 7.5;
  int _bestScore = 0;

  final ValueNotifier<int> _score = ValueNotifier(0);
  final ValueNotifier<bool> _isGameOver = ValueNotifier(false);
  final ValueNotifier<bool> _isStarted = ValueNotifier(false);
  final ValueNotifier<bool> _isPaused = ValueNotifier(false);
  final ValueNotifier<bool> _isNewBest = ValueNotifier(false);
  final ValueNotifier<bool> _isGoalAlert = ValueNotifier(false);

  final Random _random = Random();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.of(context).size;
    _screenWidth = size.width;
    _screenHeight = size.height;
    if (_playerY == 0) _playerY = _screenHeight / 2;
    if (_aiY == 0) _aiY = _screenHeight / 2;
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
    _bestScore = await DatabaseService(uid: widget.uid).getBestScore('pixel_pong');
  }

  void _startGame() {
    _score.value = 0;
    _isGameOver.value = false;
    _isStarted.value = true;
    _isNewBest.value = false;
    _isGoalAlert.value = false;
    _speed = 7.5;
    _playerY = _screenHeight / 2;
    _aiY = _screenHeight / 2;
    _ballPos = Offset(_screenWidth / 2, _screenHeight / 2);

    final angle = (_random.nextDouble() - 0.5) * (pi / 5);
    _ballVel = Offset(_speed * cos(angle), _speed * sin(angle));

    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    _controller.repeat();
  }

  void _update() {
    if (_isGameOver.value || !_isStarted.value || _isPaused.value) return;

    _ballPos += _ballVel;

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

    // Player paddle (left) collision
    final playerPaddleRight = _paddleMargin + _paddleWidth;
    if (_ballVel.dx < 0 &&
        _ballPos.dx <= playerPaddleRight + _ballSize &&
        _ballPos.dx >= _paddleMargin - 5 &&
        _ballPos.dy >= _playerY - _paddleHeight / 2 - _ballSize &&
        _ballPos.dy <= _playerY + _paddleHeight / 2 + _ballSize) {
      final hitOffset = (_ballPos.dy - _playerY) / (_paddleHeight / 2);
      final angle = hitOffset.clamp(-1.0, 1.0) * (pi / 3.2);
      _speed = (_speed + 0.15).clamp(7.5, 16.0);
      _ballVel = Offset(cos(angle).abs() * _speed, sin(angle) * _speed);
      _ballPos = Offset(playerPaddleRight + _ballSize + 1, _ballPos.dy);

      AudioManager().playSfx('hit.mp3');
      SettingsManager().triggerLightHaptic();
    }

    // AI paddle (right) collision
    final aiPaddleLeft = _screenWidth - _paddleMargin - _paddleWidth;
    if (_ballVel.dx > 0 &&
        _ballPos.dx >= aiPaddleLeft - _ballSize &&
        _ballPos.dx <= _screenWidth - _paddleMargin + 5 &&
        _ballPos.dy >= _aiY - _paddleHeight / 2 - _ballSize &&
        _ballPos.dy <= _aiY + _paddleHeight / 2 + _ballSize) {
      final hitOffset = (_ballPos.dy - _aiY) / (_paddleHeight / 2);
      final angle = hitOffset.clamp(-1.0, 1.0) * (pi / 3.2);
      _ballVel = Offset(-cos(angle).abs() * _speed, sin(angle) * _speed);
      _ballPos = Offset(aiPaddleLeft - _ballSize - 1, _ballPos.dy);

      AudioManager().playSfx('hit.mp3');
      SettingsManager().triggerLightHaptic();
    }

    // AI tracking logic with realistic reaction speed
    final aiSpeed = (4.0 + (_score.value ~/ 20) * 0.4).clamp(4.0, 8.5);
    final targetY = _ballVel.dx > 0 ? _ballPos.dy : _screenHeight / 2;
    if ((_aiY - targetY).abs() > 8) {
      if (_aiY < targetY) {
        _aiY = (_aiY + aiSpeed).clamp(_paddleHeight / 2, _screenHeight - _paddleHeight / 2);
      } else {
        _aiY = (_aiY - aiSpeed).clamp(_paddleHeight / 2, _screenHeight - _paddleHeight / 2);
      }
    }

    // Ball passed the AI → PLAYER SCORES!
    if (_ballPos.dx > _screenWidth + _ballSize) {
      _onPlayerScore();
    }

    // Ball passed the player → GAME OVER
    if (_ballPos.dx < -_ballSize) {
      _gameOver();
    }
  }

  void _onPlayerScore() {
    _score.value += 10;
    if (_score.value > _bestScore && _bestScore > 0) {
      _isNewBest.value = true;
    }
    _isGoalAlert.value = true;
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted) _isGoalAlert.value = false;
    });

    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerMediumHaptic();

    // Serve ball from center toward AI
    _ballPos = Offset(_screenWidth / 2, _screenHeight / 2);
    final angle = (_random.nextDouble() - 0.5) * (pi / 4);
    _speed = (7.5 + (_score.value / 40)).clamp(7.5, 15.0);
    _ballVel = Offset(_speed * cos(angle).abs(), _speed * sin(angle));
  }

  void _gameOver() {
    _isGameOver.value = true;
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();
    _controller.stop();
    DatabaseService(uid: widget.uid).updateScore('pixel_pong', _score.value);
    if (_score.value > _bestScore) {
      _bestScore = _score.value;
      _isNewBest.value = true;
    }
  }

  void _handleTouch(Offset localPos) {
    if (!_isStarted.value || _isGameOver.value || _isPaused.value) return;
    _playerY = localPos.dy.clamp(_paddleHeight / 2, _screenHeight - _paddleHeight / 2);
  }

  @override
  void dispose() {
    _controller.dispose();
    _score.dispose();
    _isGameOver.dispose();
    _isStarted.dispose();
    _isPaused.dispose();
    _isNewBest.dispose();
    _isGoalAlert.dispose();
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
          onPanStart: (details) => _handleTouch(details.localPosition),
          onPanUpdate: (details) => _handleTouch(details.localPosition),
          onTapDown: (details) {
            if (!_isStarted.value || _isGameOver.value) {
              _startGame();
            } else {
              _handleTouch(details.localPosition);
            }
          },
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      painter: PongPainter(
                        playerY: _playerY,
                        aiY: _aiY,
                        ballPos: _ballPos,
                        screenWidth: _screenWidth,
                        screenHeight: _screenHeight,
                        isGameOver: _isGameOver.value,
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
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
                          valueListenable: _isNewBest,
                          builder: (context, isNew, _) {
                            if (!isNew) return const SizedBox.shrink();
                            return Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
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
                                'Slide your finger to move your left paddle.\nOutplay the cyber AI and score goals past it!',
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
                                  color: Colors.yellowAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.yellowAccent),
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

class PongPainter extends CustomPainter {
  final double playerY;
  final double aiY;
  final Offset ballPos;
  final double screenWidth;
  final double screenHeight;
  final bool isGameOver;
  final GraphicsQuality graphicsQuality;

  static const double _paddleHeight = 84;
  static const double _paddleWidth = 14;
  static const double _ballSize = 10;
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
    // Centre dividing dashed line
    final centerPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 2;
    for (double y = 0; y < size.height; y += 22) {
      canvas.drawLine(
        Offset(size.width / 2, y),
        Offset(size.width / 2, y + 12),
        centerPaint,
      );
    }

    // Player paddle (left)
    final playerPaint = Paint()..color = Colors.yellowAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      playerPaint.maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 10 : 5);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(_paddleMargin + _paddleWidth / 2, playerY),
          width: _paddleWidth,
          height: _paddleHeight,
        ),
        const Radius.circular(5),
      ),
      playerPaint,
    );

    // AI paddle (right)
    final aiPaint = Paint()
      ..color = isGameOver ? Colors.redAccent : Colors.cyanAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      aiPaint.maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 10 : 5);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(screenWidth - _paddleMargin - _paddleWidth / 2, aiY),
          width: _paddleWidth,
          height: _paddleHeight,
        ),
        const Radius.circular(5),
      ),
      aiPaint,
    );

    // Ball
    if (graphicsQuality == GraphicsQuality.high) {
      canvas.drawCircle(
        ballPos,
        _ballSize + 6,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15),
      );
    }
    final ballPaint = Paint()..color = Colors.white;
    if (graphicsQuality != GraphicsQuality.low) {
      ballPaint.maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          graphicsQuality == GraphicsQuality.high ? 8 : 4);
    }
    canvas.drawCircle(ballPos, _ballSize, ballPaint);
  }

  @override
  bool shouldRepaint(covariant PongPainter oldDelegate) => true;
}
