import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../game/audio_manager.dart';
import 'studio_home.dart';

class _TapRipple {
  _TapRipple({required this.origin, required this.createdAt, required this.color});

  final Offset origin;
  final double createdAt;
  final Color color;
}

class _GameLoadingTip {
  const _GameLoadingTip({
    required this.game,
    required this.tip,
    required this.accent,
  });

  final String game;
  final String tip;
  final Color accent;
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.stageDelay = const Duration(milliseconds: 360),
    this.autoNavigate = true,
  });

  final Duration stageDelay;
  final bool autoNavigate;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const int _latestRemoteBuild = 11;
  static const String _playStoreWebUrl =
      'https://play.google.com/store/apps/details?id=com.neon.arcade.studio';
  static const String _playStoreMarketUrl =
      'market://details?id=com.neon.arcade.studio';

  static const List<_GameLoadingTip> _loadingTips = [
    _GameLoadingTip(
      game: 'NEON BOUNCE',
      tip: 'Combine Triple Orb & Pierce orbs to shatter full brick rows.',
      accent: Color(0xFF00F5FF),
    ),
    _GameLoadingTip(
      game: 'NEON GRAVITY',
      tip: 'Tap mid-drift to flip gravity & dodge crimson laser spikes.',
      accent: Color(0xFFFF2EF5),
    ),
    _GameLoadingTip(
      game: 'CYBER STACK',
      tip: 'Drop slabs dead-center to chain golden PERFECT snaps.',
      accent: Color(0xFFFFD166),
    ),
    _GameLoadingTip(
      game: 'ORBITAL STRIKE',
      tip: 'Tap to reverse shield orbit & block incoming waves.',
      accent: Color(0xFF9D4EDD),
    ),
    _GameLoadingTip(
      game: 'CYBER SLICE',
      tip: 'Carve smooth multi-target arcs to rack up cyber combos.',
      accent: Color(0xFF00FF9D),
    ),
  ];

  late final AnimationController _ambientController;
  late final AnimationController _progressController;
  late Animation<double> _progressAnim;

  String _statusText = 'INITIALIZING CORE ENGINE...';
  String _versionText = 'BUILD 1.2.0+11';
  bool _isUpdateRequired = false;
  int _tipIndex = 0;
  Timer? _tipTimer;
  double _elapsedSeconds = 0.0;
  final List<_TapRipple> _ripples = [];

  @override
  void initState() {
    super.initState();

    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..addListener(() {
        _elapsedSeconds = _ambientController.value * 6.0;
        if (_ripples.isNotEmpty) {
          _ripples.removeWhere((r) {
            final age = (_elapsedSeconds - r.createdAt + 6.0) % 6.0;
            return age > 0.85;
          });
        }
      });
    _ambientController.repeat();

    _progressController = AnimationController(
      vsync: this,
      duration: widget.stageDelay > Duration.zero
          ? widget.stageDelay
          : const Duration(milliseconds: 1),
    );
    _progressAnim = const AlwaysStoppedAnimation(0.0);

    AudioManager().playMusic('background.mp3');

    _tipTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      if (!mounted) return;
      setState(() => _tipIndex = (_tipIndex + 1) % _loadingTips.length);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _precacheAssets();
      _startBootSequence();
    });
  }

  Future<void> _precacheAssets() async {
    try {
      await precacheImage(const AssetImage('assets/images/splash.png'), context);
    } catch (_) {}
  }

  Future<void> _animateProgressTo(double target, String status) async {
    if (!mounted) return;
    final current = _progressAnim.value;
    setState(() => _statusText = status);
    _progressAnim = Tween<double>(begin: current, end: target.clamp(0.0, 1.0))
        .animate(
      CurvedAnimation(
        parent: _progressController,
        curve: Curves.easeOutCubic,
      ),
    );
    _progressController.forward(from: 0.0);
    await Future.delayed(widget.stageDelay);
  }

  Future<void> _startBootSequence() async {
    await _animateProgressTo(0.22, 'INITIALIZING ARCADE KERNEL...');
    if (!mounted) return;

    await _animateProgressTo(0.42, 'SCANNING INTEGRITY & PATCHES...');
    await _checkForUpdates();
    if (!mounted) return;

    if (_isUpdateRequired) {
      await _animateProgressTo(0.50, 'MANDATORY UPDATE DETECTED');
      if (mounted) _showPlayStoreDialog();
      return;
    }

    final stages = <(double, String)>[
      (0.64, 'MOUNTING NEON SHADERS...'),
      (0.84, 'WARMING 9 MINI-GAME ENGINES...'),
      (1.00, 'SYSTEMS ARMED // READY'),
    ];

    for (final (progress, label) in stages) {
      await _animateProgressTo(progress, label);
      if (!mounted) return;
    }

    final settleDelay = widget.stageDelay < const Duration(milliseconds: 220)
        ? widget.stageDelay
        : const Duration(milliseconds: 220);
    await Future.delayed(settleDelay);
    if (mounted && widget.autoNavigate) {
      _navigateToHome();
    }
  }

  Future<void> _checkForUpdates() async {
    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(seconds: 2),
      );
      if (mounted) {
        setState(() {
          _versionText = 'v${info.version}+${info.buildNumber}';
        });
      }
      final currentBuild = int.tryParse(info.buildNumber) ?? 0;
      if (currentBuild < _latestRemoteBuild &&
          (_latestRemoteBuild - currentBuild > 5)) {
        _isUpdateRequired = true;
      }
    } catch (_) {
      _isUpdateRequired = false;
    }
  }

  Future<void> _openPlayStore() async {
    final marketUri = Uri.parse(_playStoreMarketUrl);
    final webUri = Uri.parse(_playStoreWebUrl);
    try {
      if (await canLaunchUrl(marketUri)) {
        await launchUrl(marketUri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {}

    try {
      if (await canLaunchUrl(webUri)) {
        await launchUrl(webUri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  void _showPlayStoreDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF0E1338),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFF00F5FF), width: 1.4),
        ),
        title: const Text(
          'UPDATE REQUIRED',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
        ),
        content: const Text(
          'A major system update is available on Google Play. Update now to continue the neon drift.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: _navigateToHome,
            child: const Text('SKIP', style: TextStyle(color: Colors.white38)),
          ),
          ElevatedButton(
            onPressed: _openPlayStore,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00F5FF).withValues(alpha: 0.18),
              foregroundColor: const Color(0xFF00F5FF),
              side: const BorderSide(color: Color(0xFF00F5FF)),
            ),
            child: const Text('UPDATE NOW'),
          ),
        ],
      ),
    );
  }

  void _navigateToHome() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const StudioHomeScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 650),
      ),
    );
  }

  void _handleScreenTap(TapDownDetails details) {
    final tipColor = _loadingTips[_tipIndex].accent;
    setState(() {
      _ripples.add(
        _TapRipple(
          origin: details.localPosition,
          createdAt: _elapsedSeconds,
          color: tipColor,
        ),
      );
      _tipIndex = (_tipIndex + 1) % _loadingTips.length;
    });
  }

  @override
  void dispose() {
    _tipTimer?.cancel();
    _ambientController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF040618),
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: _handleScreenTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Layer 1: Animated Synthwave Horizon, Energy Motes & Tap Ripples
            AnimatedBuilder(
              animation: _ambientController,
              builder: (context, _) => CustomPaint(
                painter: _CyberBackdropPainter(
                  phase: _ambientController.value,
                  elapsedSeconds: _elapsedSeconds,
                  ripples: _ripples,
                ),
              ),
            ),

            // Layer 2: Subtle Corner Cyber HUD Reticles
            IgnorePointer(
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: CustomPaint(
                    painter: _HudCornerBracketsPainter(),
                  ),
                ),
              ),
            ),

            // Layer 3: Foreground Mobile Game Loading HUD
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                child: Column(
                  children: [
                    _buildTopTelemetryBar(),
                    Expanded(child: _buildHeroStage()),
                    const SizedBox(height: 10),
                    _buildLoadingDeck(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopTelemetryBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _TelemetryBadge(
              dotColor: const Color(0xFF00FF9D),
              label: 'ENGINE // ONLINE',
              pulseAnimation: _ambientController,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _TelemetryBadge(
              dotColor: const Color(0xFF00F5FF),
              label: '9 MINI-GAMES',
              pulseAnimation: _ambientController,
              phaseShift: 0.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeroStage() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxHeight < 330;
        final chromeOverhead = isCompact ? 76.0 : 94.0;
        final availForOrbital =
            math.max(96.0, constraints.maxHeight - chromeOverhead);
        final maxPortal = math.min(
          constraints.maxWidth * 0.68,
          availForOrbital / 1.24,
        );
        final portalSize = maxPortal.clamp(84.0, 260.0);

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF00F5FF).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFF00F5FF).withValues(alpha: 0.45),
                ),
              ),
              child: const Text(
                'CYBER ARCADE COLLECTION',
                style: TextStyle(
                  color: Color(0xFF7CF7FF),
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.8,
                ),
              ),
            ),
            SizedBox(height: isCompact ? 10 : 18),
            SizedBox(
              width: portalSize * 1.24,
              height: portalSize * 1.24,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _ambientController,
                    builder: (context, _) => CustomPaint(
                      size: Size.square(portalSize * 1.24),
                      painter: _OrbitalReticlePainter(
                        phase: _ambientController.value,
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: _ambientController,
                    builder: (context, child) {
                      final breathe = 1.0 +
                          0.025 *
                              math.sin(
                                _ambientController.value * 2 * math.pi,
                              );
                      return Transform.scale(scale: breathe, child: child);
                    },
                    child: Container(
                      width: portalSize,
                      height: portalSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: const Color(0xFF00F5FF).withValues(alpha: 0.72),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF00F5FF).withValues(alpha: 0.34),
                            blurRadius: 28,
                            spreadRadius: 2,
                          ),
                          BoxShadow(
                            color:
                                const Color(0xFFFF2EF5).withValues(alpha: 0.24),
                            blurRadius: 36,
                            spreadRadius: -2,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              'assets/images/splash.png',
                              fit: BoxFit.cover,
                              alignment: const Alignment(0.0, -0.04),
                              errorBuilder: (context, _, _) => Container(
                                color: const Color(0xFF0D1138),
                                child: const Icon(
                                  Icons.sports_esports_rounded,
                                  color: Color(0xFF00F5FF),
                                  size: 64,
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  colors: [
                                    Colors.transparent,
                                    const Color(0xFF040618)
                                        .withValues(alpha: 0.45),
                                  ],
                                  radius: 0.96,
                                ),
                              ),
                            ),
                            AnimatedBuilder(
                              animation: _ambientController,
                              builder: (context, _) {
                                final sweep =
                                    (_ambientController.value * 2.4) % 2.4 - 0.7;
                                return DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment(sweep - 0.4, -1),
                                      end: Alignment(sweep + 0.4, 1),
                                      colors: [
                                        Colors.transparent,
                                        Colors.white.withValues(alpha: 0.14),
                                        Colors.transparent,
                                      ],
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
                ],
              ),
            ),
            SizedBox(height: isCompact ? 10 : 18),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _ambientController,
                    builder: (context, _) => _AudioBarsIndicator(
                      phase: _ambientController.value,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'STUDIO EDITION',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 5,
                      shadows: [
                        Shadow(color: Color(0xFF00F5FF), blurRadius: 12),
                        Shadow(color: Color(0xFFFF2EF5), blurRadius: 16),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  AnimatedBuilder(
                    animation: _ambientController,
                    builder: (context, _) => _AudioBarsIndicator(
                      phase: _ambientController.value,
                      mirrored: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLoadingDeck() {
    final currentTip = _loadingTips[_tipIndex];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Pro Game Tip Panel (tap also cycles tip)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF0B1033).withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: currentTip.accent.withValues(alpha: 0.45),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: currentTip.accent.withValues(alpha: 0.12),
                blurRadius: 14,
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: Row(
              key: ValueKey(_tipIndex),
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: currentTip.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: currentTip.accent.withValues(alpha: 0.65),
                    ),
                  ),
                  child: Text(
                    currentTip.game,
                    style: TextStyle(
                      color: currentTip.accent,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    currentTip.tip,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Smooth 60fps Boot Progress Telemetry
        AnimatedBuilder(
          animation: Listenable.merge([_progressController, _ambientController]),
          builder: (context, _) {
            final value = _progressAnim.value.clamp(0.0, 1.0);
            final percent = (value * 100).round();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Transform.rotate(
                      angle: _ambientController.value * 2 * math.pi,
                      child: const Icon(
                        Icons.settings_suggest_rounded,
                        color: Color(0xFF00F5FF),
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF7CF7FF),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${percent.toString().padLeft(2, '0')}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                        shadows: [
                          Shadow(color: Color(0xFF00F5FF), blurRadius: 8),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 16,
                  child: CustomPaint(
                    painter: _SegmentedEnergyBarPainter(
                      progress: value,
                      shimmerPhase: _ambientController.value,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _SubsystemPill(
                        label: 'SHADERS',
                        active: value >= 0.20,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _SubsystemPill(
                        label: 'AUDIO',
                        active: value >= 0.42,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _SubsystemPill(
                        label: 'PROFILES',
                        active: value >= 0.64,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _SubsystemPill(
                        label: 'ARENA',
                        active: value >= 0.90,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Text(
          '$_versionText  //  TAP ANYWHERE TO SPARK',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.34),
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.2,
          ),
        ),
      ],
    );
  }
}

class _TelemetryBadge extends StatelessWidget {
  const _TelemetryBadge({
    required this.dotColor,
    required this.label,
    required this.pulseAnimation,
    this.phaseShift = 0.0,
  });

  final Color dotColor;
  final String label;
  final Animation<double> pulseAnimation;
  final double phaseShift;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1033).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: dotColor.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: pulseAnimation,
            builder: (context, _) {
              final wave = 0.55 +
                  0.45 *
                      math.sin(
                        (pulseAnimation.value + phaseShift) * 2 * math.pi,
                      );
              return Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor.withValues(alpha: wave),
                  boxShadow: [
                    BoxShadow(
                      color: dotColor.withValues(alpha: 0.8 * wave),
                      blurRadius: 6,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _SubsystemPill extends StatelessWidget {
  const _SubsystemPill({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final accent = active ? const Color(0xFF00FF9D) : Colors.white24;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: active
            ? const Color(0xFF00FF9D).withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: active
              ? const Color(0xFF00FF9D).withValues(alpha: 0.65)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
              size: 10,
              color: accent,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? const Color(0xFFA6FFE0) : Colors.white38,
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioBarsIndicator extends StatelessWidget {
  const _AudioBarsIndicator({required this.phase, this.mirrored = false});

  final double phase;
  final bool mirrored;

  @override
  Widget build(BuildContext context) {
    const barCount = 4;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(barCount, (index) {
        final idx = mirrored ? (barCount - 1 - index) : index;
        final wave =
            0.35 + 0.65 * math.sin((phase * 2 + idx * 0.22) * math.pi).abs();
        return Container(
          width: 3,
          height: 5 + 10 * wave,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            color: index.isEven
                ? const Color(0xFF00F5FF)
                : const Color(0xFFFF2EF5),
          ),
        );
      }),
    );
  }
}

class _CyberBackdropPainter extends CustomPainter {
  _CyberBackdropPainter({
    required this.phase,
    required this.elapsedSeconds,
    required this.ripples,
  });

  final double phase;
  final double elapsedSeconds;
  final List<_TapRipple> ripples;

  static const List<List<double>> _motes = [
    [0.08, 0.15, 1.8, 0.25, 0],
    [0.16, 0.72, 2.4, 0.40, 1],
    [0.24, 0.42, 1.6, 0.18, 2],
    [0.31, 0.88, 2.6, 0.35, 0],
    [0.39, 0.26, 2.0, 0.30, 1],
    [0.48, 0.61, 1.5, 0.20, 2],
    [0.57, 0.12, 2.5, 0.32, 0],
    [0.64, 0.79, 1.9, 0.28, 1],
    [0.72, 0.35, 2.2, 0.22, 2],
    [0.81, 0.66, 1.7, 0.36, 0],
    [0.89, 0.22, 2.4, 0.24, 1],
    [0.93, 0.84, 2.1, 0.31, 2],
    [0.12, 0.55, 1.4, 0.26, 1],
    [0.29, 0.09, 2.3, 0.38, 0],
    [0.52, 0.92, 1.9, 0.21, 1],
    [0.77, 0.51, 2.2, 0.29, 0],
    [0.86, 0.47, 1.6, 0.33, 2],
    [0.44, 0.38, 1.8, 0.27, 0],
  ];

  static const List<Color> _moteColors = [
    Color(0xFF00F5FF),
    Color(0xFFFF2EF5),
    Color(0xFF9D4EDD),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Deep cosmic gradient base
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF030414),
          Color(0xFF0A0D32),
          Color(0xFF040618),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Subtle breathing aura behind the central portal
    final glowPulse = 0.5 + 0.5 * math.sin(phase * 2 * math.pi);
    final auraPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.0, -0.08),
        radius: 0.72,
        colors: [
          const Color(0xFF9D4EDD).withValues(alpha: 0.16 + 0.06 * glowPulse),
          const Color(0xFF00F5FF).withValues(alpha: 0.08 + 0.04 * glowPulse),
          Colors.transparent,
        ],
      ).createShader(rect);
    canvas.drawRect(rect, auraPaint);

    // Animated Synthwave Perspective Grid in the lower third
    final horizonY = size.height * 0.62;
    final vanishX = size.width * 0.5;
    final gridPaint = Paint()
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    // Perspective vertical fan lines
    const verticalCount = 12;
    for (int i = -verticalCount ~/ 2; i <= verticalCount ~/ 2; i++) {
      final spreadX = vanishX + (i * size.width * 0.18);
      gridPaint.color = const Color(0xFF00F5FF).withValues(alpha: 0.10);
      canvas.drawLine(
        Offset(vanishX + i * 16.0, horizonY),
        Offset(spreadX, size.height),
        gridPaint,
      );
    }

    // Perspective horizontal scrolling tracks
    const rowCount = 8;
    final scroll = (phase * 3.0) % 1.0;
    for (int r = 0; r < rowCount; r++) {
      final t = (r + scroll) / rowCount;
      final easedT = t * t;
      final y = horizonY + (size.height - horizonY) * easedT;
      gridPaint.color =
          const Color(0xFFFF2EF5).withValues(alpha: 0.05 + 0.12 * easedT);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Soft horizon neon line
    final horizonPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          const Color(0xFF00F5FF).withValues(alpha: 0.28),
          const Color(0xFFFF2EF5).withValues(alpha: 0.28),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, horizonY - 1, size.width, 2))
      ..strokeWidth = 1.5;
    canvas.drawLine(
      Offset(0, horizonY),
      Offset(size.width, horizonY),
      horizonPaint,
    );

    // Drifting Neon Motes
    final motePaint = Paint()..style = PaintingStyle.fill;
    for (final mote in _motes) {
      final baseX = mote[0] * size.width;
      final baseY = mote[1];
      final radius = mote[2];
      final speed = mote[3];
      final color = _moteColors[mote[4].toInt()];

      final yFrac = (baseY - (phase * speed * 4)) % 1.0;
      final yPos = (yFrac < 0 ? yFrac + 1.0 : yFrac) * size.height;
      final xPos =
          baseX + math.sin((phase + baseY) * 2 * math.pi) * 10.0;
      final twinkle =
          0.35 + 0.55 * math.sin((phase * 2 + baseX) * math.pi).abs();

      motePaint.color = color.withValues(alpha: twinkle);
      canvas.drawCircle(Offset(xPos, yPos), radius, motePaint);
    }

    // Interactive Neon Tap Ripples
    final ripplePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    for (final ripple in ripples) {
      final age = ((elapsedSeconds - ripple.createdAt + 6.0) % 6.0) / 0.85;
      if (age < 0 || age > 1.0) continue;
      final radius = 12.0 + age * 92.0;
      ripplePaint.color = ripple.color.withValues(alpha: (1.0 - age) * 0.75);
      canvas.drawCircle(ripple.origin, radius, ripplePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CyberBackdropPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.ripples.isNotEmpty;
}

class _OrbitalReticlePainter extends CustomPainter {
  _OrbitalReticlePainter({required this.phase});

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width * 0.47;
    final innerRadius = size.width * 0.425;

    final outerPaint = Paint()
      ..color = const Color(0xFF00F5FF).withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final startOuter = phase * 2 * math.pi;
    for (int i = 0; i < 4; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius),
        startOuter + i * (math.pi / 2) + 0.16,
        (math.pi / 2) - 0.34,
        false,
        outerPaint,
      );
    }

    final innerPaint = Paint()
      ..color = const Color(0xFFFF2EF5).withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    final startInner = -phase * 4 * math.pi;
    for (int i = 0; i < 6; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: innerRadius),
        startInner + i * (math.pi / 3) + 0.12,
        (math.pi / 3) - 0.28,
        false,
        innerPaint,
      );
    }

    // Two orbiting energy nodes on outer track
    final nodePaint = Paint()
      ..color = const Color(0xFF00F5FF)
      ..style = PaintingStyle.fill;
    for (int i = 0; i < 2; i++) {
      final angle = startOuter + i * math.pi;
      final pos = Offset(
        center.dx + outerRadius * math.cos(angle),
        center.dy + outerRadius * math.sin(angle),
      );
      canvas.drawCircle(pos, 3.2, nodePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitalReticlePainter oldDelegate) =>
      oldDelegate.phase != phase;
}

class _SegmentedEnergyBarPainter extends CustomPainter {
  _SegmentedEnergyBarPainter({
    required this.progress,
    required this.shimmerPhase,
  });

  final double progress;
  final double shimmerPhase;

  static const int _segmentCount = 20;

  @override
  void paint(Canvas canvas, Size size) {
    final trackRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.drawRRect(
      trackRect,
      Paint()..color = const Color(0xFF0C1238),
    );
    canvas.drawRRect(
      trackRect,
      Paint()
        ..color = const Color(0xFF00F5FF).withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    const padX = 4.0;
    const padY = 3.0;
    const gap = 3.0;
    final usableW = math.max(10.0, size.width - padX * 2);
    final cellW = (usableW - gap * (_segmentCount - 1)) / _segmentCount;
    final cellH = size.height - padY * 2;
    final litExact = progress * _segmentCount;

    final cellPaint = Paint()..style = PaintingStyle.fill;

    for (int i = 0; i < _segmentCount; i++) {
      final left = padX + i * (cellW + gap);
      final t = i / (_segmentCount - 1);
      final baseColor = Color.lerp(
        const Color(0xFF00F5FF),
        const Color(0xFFFF2EF5),
        t,
      )!;

      final fillFraction = (litExact - i).clamp(0.0, 1.0);
      final cellRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, padY, cellW, cellH),
        const Radius.circular(2.5),
      );

      // Dim unlit cell slot
      cellPaint.color = Colors.white.withValues(alpha: 0.07);
      canvas.drawRRect(cellRect, cellPaint);

      if (fillFraction > 0.01) {
        final isFrontier = fillFraction < 1.0 ||
            (i == (litExact.floor() - 1).clamp(0, _segmentCount - 1));
        final shimmerBoost = isFrontier
            ? 0.25 + 0.75 * math.sin(shimmerPhase * 4 * math.pi).abs()
            : 1.0;
        cellPaint.color =
            baseColor.withValues(alpha: fillFraction * (0.78 + 0.22 * shimmerBoost));
        canvas.drawRRect(cellRect, cellPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentedEnergyBarPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.shimmerPhase != shimmerPhase;
}

class _HudCornerBracketsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF00F5FF).withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.square;

    const len = 18.0;
    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(0, len)
        ..lineTo(0, 0)
        ..lineTo(len, 0),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(size.width - len, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, len),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height - len)
        ..lineTo(0, size.height)
        ..lineTo(len, size.height),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(size.width - len, size.height)
        ..lineTo(size.width, size.height)
        ..lineTo(size.width, size.height - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
