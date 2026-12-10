import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/settings_manager.dart';
import 'arcade_game_mixin.dart';
import 'audio_manager.dart';

enum PowerUpImpact { tactical, force, overdrive }

enum PowerUpType {
  widePaddle,
  bottomShield,
  tripleBall,
  blastPulse,
  pierceBall,
  freezeRows,
}

class BounceBall {
  Offset pos;
  Offset vel;
  BounceBall({required this.pos, required this.vel});
}

class BounceBrickRow {
  double y;
  final List<bool> active;
  final int rowIndex;
  double appearProgress;

  BounceBrickRow({
    required this.y,
    required this.active,
    required this.rowIndex,
    this.appearProgress = 0.0,
  });

  bool get hasBricks => active.any((b) => b);
}

class BouncePowerUpOrb {
  final Offset basePos;
  final PowerUpType type;
  final PowerUpImpact impact;
  double age = 0.0;

  BouncePowerUpOrb({
    required this.basePos,
    required this.type,
    required this.impact,
  });

  Offset get currentPos =>
      Offset(basePos.dx, basePos.dy + sin(age * 3.5) * 6.0);
}

class BounceBurst {
  final Offset pos;
  final Color color;
  double age = 0.0;
  final double maxAge = 0.45;
  BounceBurst({required this.pos, required this.color});
  bool get isDead => age >= maxAge;
}

class NeonBounceGame extends ConsumerStatefulWidget {
  final String? uid;
  const NeonBounceGame({super.key, this.uid});

  static const double basePaddleWidth = 100;
  static const double widePaddleWidth = 156;
  static const double paddleHeight = 14;
  static const double ballRadius = 8;
  static const int brickCols = 8;

  /// Normalizes velocity vector to maintain constant [targetSpeed] and avoid
  /// dead-horizontal endless loops.
  @visibleForTesting
  static Offset normalizeBounceVelocity(Offset vel, double targetSpeed) {
    final double mag = vel.distance;
    if (mag == 0) return Offset(targetSpeed * 0.3, -targetSpeed * 0.95);
    double nx = vel.dx / mag;
    double ny = vel.dy / mag;
    if (ny.abs() < 0.25) {
      ny = ny >= 0 ? 0.25 : -0.25;
      final double rem = sqrt(max(0.01, 1.0 - ny * ny));
      nx = (nx >= 0 ? 1.0 : -1.0) * rem;
    }
    return Offset(nx * targetSpeed, ny * targetSpeed);
  }

  /// True circle-vs-AABB collision with minimum penetration axis push-out.
  @visibleForTesting
  static ({bool hit, Offset pos, Offset vel}) resolveBrickCollision({
    required Offset ballPos,
    required Offset ballVel,
    required double ballRadius,
    required Rect brickRect,
    required double speed,
    bool bounce = true,
  }) {
    final double closestX = ballPos.dx.clamp(brickRect.left, brickRect.right);
    final double closestY = ballPos.dy.clamp(brickRect.top, brickRect.bottom);
    final double diffX = ballPos.dx - closestX;
    final double diffY = ballPos.dy - closestY;

    if (diffX * diffX + diffY * diffY > ballRadius * ballRadius) {
      return (hit: false, pos: ballPos, vel: ballVel);
    }

    // Piercing mode: break brick without bouncing or altering velocity
    if (!bounce) {
      return (hit: true, pos: ballPos, vel: ballVel);
    }

    Offset nextPos = ballPos;
    Offset nextVel = ballVel;

    if (diffX == 0 && diffY == 0) {
      final double penLeft = (ballPos.dx - brickRect.left).abs();
      final double penRight = (brickRect.right - ballPos.dx).abs();
      final double penTop = (ballPos.dy - brickRect.top).abs();
      final double penBottom = (brickRect.bottom - ballPos.dy).abs();
      final double minPen = min(min(penLeft, penRight), min(penTop, penBottom));

      if (minPen == penLeft) {
        nextPos = Offset(brickRect.left - ballRadius, ballPos.dy);
        nextVel = Offset(-ballVel.dx.abs(), ballVel.dy);
      } else if (minPen == penRight) {
        nextPos = Offset(brickRect.right + ballRadius, ballPos.dy);
        nextVel = Offset(ballVel.dx.abs(), ballVel.dy);
      } else if (minPen == penTop) {
        nextPos = Offset(ballPos.dx, brickRect.top - ballRadius);
        nextVel = Offset(ballVel.dx, -ballVel.dy.abs());
      } else {
        nextPos = Offset(ballPos.dx, brickRect.bottom + ballRadius);
        nextVel = Offset(ballVel.dx, ballVel.dy.abs());
      }
    } else if (diffX.abs() > diffY.abs()) {
      final double signX = diffX >= 0 ? 1.0 : -1.0;
      nextPos = Offset(
        signX > 0 ? brickRect.right + ballRadius : brickRect.left - ballRadius,
        ballPos.dy,
      );
      nextVel = Offset(signX * ballVel.dx.abs(), ballVel.dy);
    } else {
      final double signY = diffY >= 0 ? 1.0 : -1.0;
      nextPos = Offset(
        ballPos.dx,
        signY > 0 ? brickRect.bottom + ballRadius : brickRect.top - ballRadius,
      );
      nextVel = Offset(ballVel.dx, signY * ballVel.dy.abs());
    }

    return (
      hit: true,
      pos: nextPos,
      vel: normalizeBounceVelocity(nextVel, speed),
    );
  }

  /// Splits [balls] into 3 spread balls per active ball up to [maxBalls].
  @visibleForTesting
  static List<BounceBall> splitTripleBalls(
    List<BounceBall> balls,
    double targetSpeed, {
    int maxBalls = 9,
  }) {
    if (balls.isEmpty) return balls;
    final List<BounceBall> result = List<BounceBall>.from(balls);
    final source = balls.first;
    final double baseAngle = atan2(source.vel.dy, source.vel.dx);
    for (final offset in [-0.36, 0.36]) {
      if (result.length >= maxBalls) break;
      final a = baseAngle + offset;
      result.add(BounceBall(
        pos: source.pos,
        vel: normalizeBounceVelocity(
            Offset(cos(a) * targetSpeed, sin(a) * targetSpeed), targetSpeed),
      ));
    }
    return result;
  }

  @override
  ConsumerState<NeonBounceGame> createState() => _NeonBounceGameState();
}

class _NeonBounceGameState extends ConsumerState<NeonBounceGame>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        ArcadeGameMixin<NeonBounceGame> {
  // ── Cached screen size ────────────────────────────────────────────────────
  double _screenWidth = 0;
  double _screenHeight = 0;
  double _safeTop = 0;
  double _safeBottom = 0;

  // ── Game constants ────────────────────────────────────────────────────────
  static const int _brickCols = NeonBounceGame.brickCols;
  static const double _ballRadius = NeonBounceGame.ballRadius;
  static const double _paddleHeight = NeonBounceGame.paddleHeight;
  static const double _baseBallSpeed = 380.0; // px/sec
  static const double _maxBallSpeed = 760.0; // px/sec
  static const double _powerUpSpawnIntervalSec = 5.0;

  // ── Game state ────────────────────────────────────────────────────────────
  double _paddleX = 0;
  double _currentPaddleWidth = NeonBounceGame.basePaddleWidth;
  double _lastPaddleDeltaX = 0;
  List<BounceBall> _balls = [];
  List<BounceBrickRow> _rows = [];
  List<BouncePowerUpOrb> _powerUps = [];
  List<BounceBurst> _bursts = [];

  double _ballSpeed = _baseBallSpeed;
  int _nextRowIndex = 0;
  double _powerUpTimer = 0.0;
  double _elapsedPlaySec = 0.0;

  // Timed active power-up durations (seconds)
  double _pierceTimer = 0.0;
  double _shieldTimer = 0.0;
  double _wideTimer = 0.0;
  double _freezeTimer = 0.0;
  String _gameOverTitle = 'BALL LOST';

  final ValueNotifier<int> _hudTick = ValueNotifier(0);
  final Random _random = Random();

  double get _paddleTopY => _screenHeight - max(82.0, _safeBottom + 66.0);
  double get _bottomShieldY => _screenHeight - max(28.0, _safeBottom + 20.0);
  double get _spawnTopY => max(136.0, _safeTop + 100.0);
  double get _brickH => _screenHeight < 660 ? 18.0 : 22.0;
  double get _rowStep => _brickH + 6.0;

  @override
  String get gameId => 'neon_bounce';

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
    if (_screenWidth > _currentPaddleWidth) {
      if (_paddleX == 0) {
        _paddleX = _screenWidth / 2;
      } else {
        _paddleX = _paddleX.clamp(
            _currentPaddleWidth / 2, _screenWidth - _currentPaddleWidth / 2);
      }
    }
    if (!isStartedNotifier.value && _screenWidth > 0 && _screenHeight > 0) {
      _initPreviewArena();
    }
  }

  @override
  void initState() {
    super.initState();
    initArcadeLoop();
  }

  List<bool> _generateRowPattern(int index) {
    final patternType = index % 6;
    switch (patternType) {
      case 0:
        return List<bool>.filled(_brickCols, true);
      case 1:
        return List<bool>.generate(_brickCols, (c) => (c + index) % 2 == 0);
      case 2:
        return List<bool>.generate(_brickCols, (c) => c != 0 && c != _brickCols - 1);
      case 3:
        return List<bool>.generate(_brickCols, (c) => c != 3 && c != 4);
      case 4:
        return List<bool>.generate(
            _brickCols, (c) => c == 0 || c == _brickCols - 1 || (c >= 2 && c <= 5));
      default:
        return List<bool>.generate(
            _brickCols, (c) => _random.nextDouble() > 0.22);
    }
  }

  void _initPreviewArena() {
    _currentPaddleWidth = NeonBounceGame.basePaddleWidth;
    _paddleX = _screenWidth / 2;
    _rows = [];
    _nextRowIndex = 0;
    for (int i = 0; i < 5; i++) {
      _rows.add(BounceBrickRow(
        y: _spawnTopY + (4 - i) * _rowStep,
        active: _generateRowPattern(_nextRowIndex),
        rowIndex: _nextRowIndex++,
        appearProgress: 1.0,
      ));
    }
    _rows.sort((a, b) => a.y.compareTo(b.y));
    _balls = [
      BounceBall(
        pos: Offset(_paddleX, _paddleTopY - _ballRadius - 18),
        vel: Offset(_baseBallSpeed * 0.25, -_baseBallSpeed * 0.96),
      ),
    ];
  }

  void _startGame() {
    _ballSpeed = _baseBallSpeed;
    _currentPaddleWidth = NeonBounceGame.basePaddleWidth;
    _paddleX = _screenWidth / 2;
    _lastPaddleDeltaX = 0;
    _powerUps = [];
    _bursts = [];
    _powerUpTimer = 2.0; // First power-up arrives quickly after start
    _elapsedPlaySec = 0.0;
    _pierceTimer = 0.0;
    _shieldTimer = 0.0;
    _wideTimer = 0.0;
    _freezeTimer = 0.0;
    _gameOverTitle = 'BALL LOST';

    _rows = [];
    _nextRowIndex = 0;
    for (int i = 0; i < 5; i++) {
      _rows.add(BounceBrickRow(
        y: _spawnTopY + (4 - i) * _rowStep,
        active: _generateRowPattern(_nextRowIndex),
        rowIndex: _nextRowIndex++,
        appearProgress: 1.0,
      ));
    }
    _rows.sort((a, b) => a.y.compareTo(b.y));

    final angleOffset = (_random.nextDouble() - 0.5) * 0.6;
    final angle = -pi / 2 + (angleOffset.abs() < 0.12 ? 0.18 : angleOffset);
    _balls = [
      BounceBall(
        pos: Offset(_paddleX, _paddleTopY - _ballRadius - 18),
        vel: Offset(cos(angle) * _ballSpeed, sin(angle) * _ballSpeed),
      ),
    ];
    _hudTick.value++;
    beginGameLoop();
  }

  void _spawnPowerUpOrb() {
    if (_screenWidth <= 100 || _powerUps.length >= 2) return;

    double lowestBrickBottom = _spawnTopY + _rowStep;
    for (final row in _rows) {
      if (row.hasBricks) {
        lowestBrickBottom = max(lowestBrickBottom, row.y + _brickH);
      }
    }

    final double minY = min(lowestBrickBottom + 36.0, _paddleTopY - 90.0);
    final double maxY = max(minY + 12.0, _paddleTopY - 68.0);
    final double orbX = 48.0 + _random.nextDouble() * max(20.0, _screenWidth - 96.0);
    final double orbY = minY + _random.nextDouble() * max(10.0, maxY - minY);

    // Impact-categorized selection scaling cleanly with play progression
    final double roll = _random.nextDouble();
    final double overdriveWeight = (_elapsedPlaySec / 120.0).clamp(0.16, 0.34);
    final double forceWeight = 0.36;

    PowerUpImpact impact;
    PowerUpType type;
    if (roll < overdriveWeight) {
      impact = PowerUpImpact.overdrive;
      type = _random.nextBool() ? PowerUpType.pierceBall : PowerUpType.freezeRows;
    } else if (roll < overdriveWeight + forceWeight) {
      impact = PowerUpImpact.force;
      type = _random.nextBool() ? PowerUpType.tripleBall : PowerUpType.blastPulse;
    } else {
      impact = PowerUpImpact.tactical;
      type = _random.nextBool()
          ? PowerUpType.bottomShield
          : PowerUpType.widePaddle;
    }

    _powerUps.add(BouncePowerUpOrb(
      basePos: Offset(orbX, orbY),
      type: type,
      impact: impact,
    ));
  }

  void _activatePowerUp(BouncePowerUpOrb orb, BounceBall triggerBall) {
    _bursts.add(BounceBurst(pos: orb.currentPos, color: _powerUpColor(orb.type)));
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerMediumHaptic();

    switch (orb.type) {
      case PowerUpType.tripleBall:
        _balls = NeonBounceGame.splitTripleBalls(_balls, _ballSpeed);
        break;
      case PowerUpType.pierceBall:
        _pierceTimer = 7.0;
        break;
      case PowerUpType.bottomShield:
        _shieldTimer = 10.0;
        break;
      case PowerUpType.widePaddle:
        _wideTimer = 10.0;
        break;
      case PowerUpType.freezeRows:
        _freezeTimer = 7.0;
        break;
      case PowerUpType.blastPulse:
        _triggerBlastPulse(orb.currentPos);
        break;
    }
    _hudTick.value++;
  }

  void _triggerBlastPulse(Offset center) {
    const double blastRadius = 135.0;
    final double brickW = _screenWidth / _brickCols;
    int broken = 0;

    for (final row in _rows) {
      for (int col = 0; col < row.active.length; col++) {
        if (!row.active[col]) continue;
        final bx = col * brickW + brickW / 2;
        final by = row.y + _brickH / 2;
        if ((Offset(bx, by) - center).distance <= blastRadius) {
          row.active[col] = false;
          broken++;
          _bursts.add(BounceBurst(pos: Offset(bx, by), color: Colors.orangeAccent));
        }
      }
    }
    if (broken > 0) {
      addScore(broken * 10);
    }
  }

  static Color _powerUpColor(PowerUpType type) {
    switch (type) {
      case PowerUpType.tripleBall:
        return Colors.amberAccent;
      case PowerUpType.pierceBall:
        return Colors.pinkAccent;
      case PowerUpType.bottomShield:
        return Colors.cyanAccent;
      case PowerUpType.widePaddle:
        return Colors.greenAccent;
      case PowerUpType.freezeRows:
        return Colors.lightBlueAccent;
      case PowerUpType.blastPulse:
        return Colors.orangeAccent;
    }
  }

  static String _powerUpLabel(PowerUpType type) {
    switch (type) {
      case PowerUpType.tripleBall:
        return 'x3';
      case PowerUpType.pierceBall:
        return 'PIERCE';
      case PowerUpType.bottomShield:
        return 'SHIELD';
      case PowerUpType.widePaddle:
        return 'WIDE';
      case PowerUpType.freezeRows:
        return 'FREEZE';
      case PowerUpType.blastPulse:
        return 'BLAST';
    }
  }

  @override
  void onGameTick(double dt) {
    if (dt <= 0 || _screenWidth <= 0 || _screenHeight <= 0) return;

    _elapsedPlaySec += dt;
    final int prevTimersHash =
        (_pierceTimer > 0 ? 1 : 0) +
        (_shieldTimer > 0 ? 2 : 0) +
        (_wideTimer > 0 ? 4 : 0) +
        (_freezeTimer > 0 ? 8 : 0);

    _pierceTimer = max(0.0, _pierceTimer - dt);
    _shieldTimer = max(0.0, _shieldTimer - dt);
    _wideTimer = max(0.0, _wideTimer - dt);
    _freezeTimer = max(0.0, _freezeTimer - dt);

    // Smoothly animate paddle width
    final double targetPaddleW = _wideTimer > 0
        ? NeonBounceGame.widePaddleWidth
        : NeonBounceGame.basePaddleWidth;
    _currentPaddleWidth +=
        (targetPaddleW - _currentPaddleWidth) * (1.0 - exp(-10.0 * dt));
    if (_screenWidth > _currentPaddleWidth) {
      _paddleX = _paddleX.clamp(
          _currentPaddleWidth / 2, _screenWidth - _currentPaddleWidth / 2);
    }

    // Spawn power-ups every 5 seconds
    _powerUpTimer += dt;
    if (_powerUpTimer >= _powerUpSpawnIntervalSec) {
      _powerUpTimer = 0.0;
      _spawnPowerUpOrb();
    }

    for (final p in _powerUps) {
      p.age += dt;
    }
    _powerUps.removeWhere((p) => p.age >= 14.0);

    for (final b in _bursts) {
      b.age += dt;
    }
    _bursts.removeWhere((b) => b.isDead);

    // Continuous downward row flow & smooth appearing animation at the top
    final double scrollSpeed = _freezeTimer > 0
        ? 0.0
        : (12.0 + scoreNotifier.value * 0.035).clamp(12.0, 28.0);

    for (final row in _rows) {
      row.y += scrollSpeed * dt;
      if (row.appearProgress < 1.0) {
        row.appearProgress = (row.appearProgress + dt * 2.4).clamp(0.0, 1.0);
      }
    }

    // Remove empty rows before checking breach or spawning top rows
    _rows.removeWhere((r) => !r.hasBricks);

    // Continuously spawn new brick rows at top in a single seamless flow
    while (_rows.isEmpty || _rows.first.y >= _spawnTopY + _rowStep) {
      final double newY =
          _rows.isEmpty ? _spawnTopY : _rows.first.y - _rowStep;
      _rows.insert(
        0,
        BounceBrickRow(
          y: newY,
          active: _generateRowPattern(_nextRowIndex),
          rowIndex: _nextRowIndex++,
          appearProgress: 0.0,
        ),
      );
      if (newY <= _spawnTopY - _rowStep) break;
    }

    // Check if bricks reached the paddle danger zone
    for (final row in _rows) {
      if (row.hasBricks && row.y + _brickH >= _paddleTopY - 8.0) {
        _gameOverTitle = 'BLOCKS BREACHED';
        triggerGameOver();
        return;
      }
    }

    // Ball physics sub-stepping
    _ballSpeed = (_baseBallSpeed + scoreNotifier.value * 0.45)
        .clamp(_baseBallSpeed, _maxBallSpeed);

    final int subSteps = max(1, ((_ballSpeed * dt) / 5.0).ceil());
    final double stepDt = dt / subSteps;
    final bool isPiercing = _pierceTimer > 0;
    final bool hasBottomShield = _shieldTimer > 0;
    final double brickW = _screenWidth / _brickCols;

    for (int step = 0; step < subSteps; step++) {
      final List<BounceBall> survivingBalls = [];

      for (final ball in _balls) {
        final Offset prevPos = ball.pos;
        ball.pos += ball.vel * stepDt;

        // Left / right walls
        if (ball.pos.dx <= _ballRadius) {
          ball.vel = Offset(ball.vel.dx.abs(), ball.vel.dy);
          ball.pos = Offset(_ballRadius, ball.pos.dy);
        } else if (ball.pos.dx >= _screenWidth - _ballRadius) {
          ball.vel = Offset(-ball.vel.dx.abs(), ball.vel.dy);
          ball.pos = Offset(_screenWidth - _ballRadius, ball.pos.dy);
        }

        // Ceiling bounce
        if (ball.pos.dy <= _ballRadius) {
          ball.vel = Offset(ball.vel.dx, ball.vel.dy.abs());
          ball.pos = Offset(ball.pos.dx, _ballRadius);
        }

        // Paddle collision
        final paddleLeft = _paddleX - _currentPaddleWidth / 2;
        final paddleTop = _paddleTopY;
        if (ball.vel.dy > 0 &&
            prevPos.dy <= paddleTop + _paddleHeight * 0.45 &&
            ball.pos.dy >= paddleTop - _ballRadius &&
            ball.pos.dy <= paddleTop + _paddleHeight &&
            ball.pos.dx >= paddleLeft - _ballRadius * 0.7 &&
            ball.pos.dx <= paddleLeft + _currentPaddleWidth + _ballRadius * 0.7) {
          final hitOffset =
              ((ball.pos.dx - _paddleX) / (_currentPaddleWidth / 2))
                  .clamp(-1.0, 1.0);
          double angle = -pi / 2 + hitOffset * (pi / 3);
          angle += (_lastPaddleDeltaX * 0.008).clamp(-0.15, 0.15);
          if ((angle + pi / 2).abs() < 0.04) {
            angle = -pi / 2 + (_lastPaddleDeltaX >= 0 ? 0.05 : -0.05);
          }
          angle = angle.clamp(-pi / 2 - pi / 2.7, -pi / 2 + pi / 2.7);
          ball.vel =
              Offset(cos(angle) * _ballSpeed, sin(angle) * _ballSpeed);
          ball.pos = Offset(ball.pos.dx, paddleTop - _ballRadius - 0.5);
          AudioManager().playSfx('hit.mp3');
          SettingsManager().triggerLightHaptic();
        }

        // Bottom Shield safety barrier collision (prevents ball elimination!)
        if (hasBottomShield &&
            ball.vel.dy > 0 &&
            ball.pos.dy >= _bottomShieldY - _ballRadius) {
          ball.vel = NeonBounceGame.normalizeBounceVelocity(
              Offset(ball.vel.dx, -ball.vel.dy.abs()), _ballSpeed);
          ball.pos = Offset(ball.pos.dx, _bottomShieldY - _ballRadius - 0.5);
          AudioManager().playSfx('hit.mp3');
        }

        // Brick collisions (in piercing mode, break ALL bricks along path without bouncing!)
        for (final row in _rows) {
          for (int col = 0; col < row.active.length; col++) {
            if (!row.active[col]) continue;
            final bLeft = col * brickW + 2;
            final bRect = Rect.fromLTWH(bLeft, row.y, brickW - 4, _brickH);

            final res = NeonBounceGame.resolveBrickCollision(
              ballPos: ball.pos,
              ballVel: ball.vel,
              ballRadius: _ballRadius,
              brickRect: bRect,
              speed: _ballSpeed,
              bounce: !isPiercing,
            );
            if (res.hit) {
              row.active[col] = false;
              ball.pos = res.pos;
              ball.vel = res.vel;
              addScore(10);
              _bursts.add(BounceBurst(
                pos: bRect.center,
                color: BouncePainter.colorForRow(row.rowIndex),
              ));
              AudioManager().playSfx('hit.mp3');
              SettingsManager().triggerLightHaptic();
              if (!isPiercing) break; // Non-piercing bounces once per substep
            }
          }
        }

        // Power-up orb touch check
        final List<BouncePowerUpOrb> collected = [];
        for (final orb in _powerUps) {
          if ((ball.pos - orb.currentPos).distance <= _ballRadius + 18.0) {
            collected.add(orb);
          }
        }
        for (final orb in collected) {
          _powerUps.remove(orb);
          _activatePowerUp(orb, ball);
        }

        // Keep ball if still inside bottom playfield (or protected by bottom shield)
        if (ball.pos.dy <= _screenHeight + _ballRadius) {
          survivingBalls.add(ball);
        }
      }

      _balls = survivingBalls;
      if (_balls.isEmpty) {
        _gameOverTitle = 'BALL LOST';
        triggerGameOver();
        return;
      }
    }

    _lastPaddleDeltaX *= pow(0.6, dt * 60.0).toDouble();
    final int nextTimersHash =
        (_pierceTimer > 0 ? 1 : 0) +
        (_shieldTimer > 0 ? 2 : 0) +
        (_wideTimer > 0 ? 4 : 0) +
        (_freezeTimer > 0 ? 8 : 0);
    if (prevTimersHash != nextTimersHash ||
        (_pierceTimer + _shieldTimer + _wideTimer + _freezeTimer) > 0) {
      _hudTick.value++;
    }
  }

  @override
  void dispose() {
    _hudTick.dispose();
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
          onPanUpdate: (details) {
            if (isActivelyPlaying && _screenWidth > _currentPaddleWidth) {
              _lastPaddleDeltaX = details.delta.dx;
              _paddleX = (_paddleX + details.delta.dx).clamp(
                  _currentPaddleWidth / 2,
                  _screenWidth - _currentPaddleWidth / 2);
            }
          },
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
                      painter: BouncePainter(
                        paddleX: _paddleX,
                        paddleWidth: _currentPaddleWidth,
                        paddleTopY: _paddleTopY,
                        bottomShieldY: _bottomShieldY,
                        balls: _balls,
                        rows: _rows,
                        powerUps: _powerUps,
                        bursts: _bursts,
                        brickHeight: _brickH,
                        screenWidth: _screenWidth,
                        isGameOver: isGameOverNotifier.value,
                        isPiercing: _pierceTimer > 0,
                        hasBottomShield: _shieldTimer > 0,
                        shieldTimer: _shieldTimer,
                        isFrozen: _freezeTimer > 0,
                        graphicsQuality: graphicsQuality,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              ),

              // ── Score + Active Power-Up Badges ────────────────────────────
              Positioned(
                top: 44,
                left: 60,
                right: 60,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<int>(
                      valueListenable: scoreNotifier,
                      builder: (context, score, _) => Text(
                        '$score',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                          shadows: [
                            Shadow(color: Colors.deepPurpleAccent, blurRadius: 12),
                          ],
                        ),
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
                    ValueListenableBuilder<int>(
                      valueListenable: _hudTick,
                      builder: (context, _, _) {
                        final pills = <Widget>[];
                        if (_pierceTimer > 0) {
                          pills.add(_ActiveBuffChip(
                            label: 'PIERCE ${_pierceTimer.ceil()}s',
                            color: Colors.pinkAccent,
                          ));
                        }
                        if (_shieldTimer > 0) {
                          pills.add(_ActiveBuffChip(
                            label: 'SHIELD ${_shieldTimer.ceil()}s',
                            color: Colors.cyanAccent,
                          ));
                        }
                        if (_wideTimer > 0) {
                          pills.add(_ActiveBuffChip(
                            label: 'WIDE ${_wideTimer.ceil()}s',
                            color: Colors.greenAccent,
                          ));
                        }
                        if (_freezeTimer > 0) {
                          pills.add(_ActiveBuffChip(
                            label: 'FREEZE ${_freezeTimer.ceil()}s',
                            color: Colors.lightBlueAccent,
                          ));
                        }
                        if (pills.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            alignment: WrapAlignment.center,
                            children: pills,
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
                          padding: const EdgeInsets.all(28),
                          margin: const EdgeInsets.symmetric(horizontal: 28),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.80),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Colors.deepPurpleAccent
                                  .withValues(alpha: 0.85),
                              width: 2,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                gameOver ? _gameOverTitle : 'NEON BOUNCE',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.deepPurpleAccent,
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
                              const SizedBox(height: 16),
                              const Text(
                                'Shatter descending neon rows before they reach you!\nHit glowing orbs for x3 Ball, Pierce, Shield & more.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 22),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.deepPurpleAccent
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                  border:
                                      Border.all(color: Colors.deepPurpleAccent),
                                ),
                                child: Text(
                                  gameOver ? 'TAP TO RETRY' : 'TAP TO START',
                                  style: const TextStyle(
                                    color: Colors.deepPurpleAccent,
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

class _ActiveBuffChip extends StatelessWidget {
  final String label;
  final Color color;
  const _ActiveBuffChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class BouncePainter extends CustomPainter {
  final double paddleX;
  final double paddleWidth;
  final double paddleTopY;
  final double bottomShieldY;
  final List<BounceBall> balls;
  final List<BounceBrickRow> rows;
  final List<BouncePowerUpOrb> powerUps;
  final List<BounceBurst> bursts;
  final double brickHeight;
  final double screenWidth;
  final bool isGameOver;
  final bool isPiercing;
  final bool hasBottomShield;
  final double shieldTimer;
  final bool isFrozen;
  final GraphicsQuality graphicsQuality;

  static const double _paddleHeight = NeonBounceGame.paddleHeight;
  static const double _ballRadius = NeonBounceGame.ballRadius;
  static const int _brickCols = NeonBounceGame.brickCols;

  static const List<Color> _brickColors = [
    Colors.redAccent,
    Colors.orangeAccent,
    Colors.yellowAccent,
    Colors.greenAccent,
    Colors.cyanAccent,
    Colors.blueAccent,
    Colors.purpleAccent,
    Colors.pinkAccent,
    Colors.tealAccent,
  ];

  static Color colorForRow(int rowIndex) =>
      _brickColors[rowIndex % _brickColors.length];

  BouncePainter({
    required this.paddleX,
    required this.paddleWidth,
    required this.paddleTopY,
    required this.bottomShieldY,
    required this.balls,
    required this.rows,
    required this.powerUps,
    required this.bursts,
    required this.brickHeight,
    required this.screenWidth,
    required this.isGameOver,
    required this.isPiercing,
    required this.hasBottomShield,
    required this.shieldTimer,
    required this.isFrozen,
    required this.graphicsQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (screenWidth <= 0) return;
    final double brickW = screenWidth / _brickCols;

    // Subtle danger threshold line right above the paddle
    final double dangerY = paddleTopY - 8.0;
    final dangerPaint = Paint()
      ..color = Colors.redAccent.withValues(alpha: 0.25)
      ..strokeWidth = 1.5;
    for (double x = 8; x < size.width - 8; x += 18) {
      canvas.drawLine(Offset(x, dangerY), Offset(x + 9, dangerY), dangerPaint);
    }

    // Crisp flowing brick rows with smooth spawn animation
    for (final row in rows) {
      final double scale = (0.35 + 0.65 * row.appearProgress).clamp(0.35, 1.0);
      final double alpha = row.appearProgress.clamp(0.15, 1.0);
      final Color rowColor = colorForRow(row.rowIndex);

      for (int col = 0; col < row.active.length; col++) {
        if (!row.active[col]) continue;
        final Rect fullRect =
            Rect.fromLTWH(col * brickW + 2, row.y, brickW - 4, brickHeight);
        final Rect animRect = Rect.fromCenter(
          center: fullRect.center,
          width: fullRect.width * scale,
          height: fullRect.height * scale,
        );
        final rrect = RRect.fromRectAndRadius(animRect, const Radius.circular(4));

        // Crisp solid brick body (NO foreground MaskFilter.blur)
        canvas.drawRRect(
          rrect,
          Paint()..color = rowColor.withValues(alpha: alpha),
        );
        // Subtle crisp top highlight & border
        canvas.drawRRect(
          rrect,
          Paint()
            ..color = (isFrozen ? Colors.lightBlueAccent : Colors.white)
                .withValues(alpha: (isFrozen ? 0.85 : 0.45) * alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = isFrozen ? 1.8 : 1.0,
        );
      }
    }

    // Burst feedback rings
    for (final b in bursts) {
      final t = (b.age / b.maxAge).clamp(0.0, 1.0);
      canvas.drawCircle(
        b.pos,
        10.0 + t * 28.0,
        Paint()
          ..color = b.color.withValues(alpha: 1.0 - t)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    // Power-up orbs
    for (final orb in powerUps) {
      final pos = orb.currentPos;
      final color = _NeonBounceGameState._powerUpColor(orb.type);
      final label = _NeonBounceGameState._powerUpLabel(orb.type);

      canvas.drawCircle(
        pos,
        18,
        Paint()..color = color.withValues(alpha: 0.22),
      );
      canvas.drawCircle(
        pos,
        18,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: Colors.white,
            fontSize: label.length > 4 ? 7.5 : 9,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
    }

    // Bottom Shield barrier (when active)
    if (hasBottomShield) {
      final bool flicker = shieldTimer < 2.5 && ((shieldTimer * 8).floor() % 2 == 0);
      final shieldColor = flicker ? Colors.white : Colors.cyanAccent;
      canvas.drawLine(
        Offset(10, bottomShieldY),
        Offset(size.width - 10, bottomShieldY),
        Paint()
          ..color = shieldColor
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }

    // Crisp Paddle (soft bloom behind only, sharp foreground body)
    final paddleRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        paddleX - paddleWidth / 2,
        paddleTopY,
        paddleWidth,
        _paddleHeight,
      ),
      const Radius.circular(6),
    );
    final paddleColor = isGameOver ? Colors.redAccent : Colors.deepPurpleAccent;
    if (graphicsQuality != GraphicsQuality.low) {
      canvas.drawRRect(
        paddleRRect.inflate(2),
        Paint()
          ..color = paddleColor.withValues(alpha: 0.28)
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
      );
    }
    canvas.drawRRect(paddleRRect, Paint()..color = paddleColor);
    canvas.drawRRect(
      paddleRRect.deflate(3),
      Paint()..color = Colors.white.withValues(alpha: 0.75),
    );

    // Crisp Balls
    for (final ball in balls) {
      final ballColor = isPiercing ? Colors.pinkAccent : Colors.white;
      if (graphicsQuality != GraphicsQuality.low) {
        canvas.drawCircle(
          ball.pos,
          _ballRadius + 4,
          Paint()
            ..color =
                (isPiercing ? Colors.pinkAccent : Colors.purpleAccent)
                    .withValues(alpha: 0.3)
            ..maskFilter = MaskFilter.blur(
                BlurStyle.normal, graphicsQuality == GraphicsQuality.high ? 10 : 5),
        );
      }
      canvas.drawCircle(ball.pos, _ballRadius, Paint()..color = ballColor);
      canvas.drawCircle(
        ball.pos,
        _ballRadius * 0.45,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant BouncePainter oldDelegate) => true;
}
