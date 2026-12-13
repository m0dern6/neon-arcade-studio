import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/ad_service.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import '../services/telemetry_service.dart';
import '../widgets/neon_banner_ad.dart';
import '../widgets/pause_overlay.dart';
import 'audio_manager.dart';

/// Shared game-loop, lifecycle, pause, PopScope, and game-over cooldown support
/// for every Neon Arcade mini-game.
mixin ArcadeGameMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, SingleTickerProviderStateMixin<T>, WidgetsBindingObserver {
  late final AnimationController arcadeController;

  final ValueNotifier<int> scoreNotifier = ValueNotifier(0);
  final ValueNotifier<bool> isGameOverNotifier = ValueNotifier(false);
  final ValueNotifier<bool> isStartedNotifier = ValueNotifier(false);
  final ValueNotifier<bool> isPausedNotifier = ValueNotifier(false);
  final ValueNotifier<bool> showPauseMenuNotifier = ValueNotifier(false);
  final ValueNotifier<bool> isNewBestNotifier = ValueNotifier(false);

  int bestScore = 0;

  int? _lastElapsedUs;
  Timer? _restartCooldownTimer;
  bool _canRestart = true;
  DateTime? _sessionStartTime;

  /// Firestore/local key for this mini-game.
  String get gameId;

  /// Optional signed-in user ID.
  String? get playerUid;

  /// Called on each frame tick with delta time in seconds, clamped to `(0, 0.05]`.
  void onGameTick(double dt);

  /// Optional hook invoked right when the game is paused.
  void onGamePaused() {}

  /// Optional hook invoked right when the game is resumed.
  void onGameResumed() {}

  void initArcadeLoop() {
    WidgetsBinding.instance.addObserver(this);
    arcadeController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_onControllerTick);
    _loadBestScore();
  }

  Future<void> _loadBestScore() async {
    final loaded = await DatabaseService(uid: playerUid).getBestScore(gameId);
    if (mounted) {
      bestScore = loaded;
    }
  }

  void _onControllerTick() {
    if (isGameOverNotifier.value ||
        !isStartedNotifier.value ||
        isPausedNotifier.value) {
      return;
    }

    final int elapsedUs =
        arcadeController.lastElapsedDuration?.inMicroseconds ?? 0;
    final double dt;
    if (_lastElapsedUs == null) {
      dt = 0.0;
    } else {
      final int deltaUs = elapsedUs - _lastElapsedUs!;
      dt = deltaUs > 0 ? (deltaUs / 1000000.0).clamp(0.0, 0.05) : 0.0;
    }
    _lastElapsedUs = elapsedUs;

    onGameTick(dt);
  }

  /// Starts or restarts the active game loop.
  void beginGameLoop() {
    _restartCooldownTimer?.cancel();
    _canRestart = true;
    scoreNotifier.value = 0;
    isGameOverNotifier.value = false;
    isStartedNotifier.value = true;
    isPausedNotifier.value = false;
    showPauseMenuNotifier.value = false;
    isNewBestNotifier.value = false;
    _lastElapsedUs = 0;
    _sessionStartTime = DateTime.now();
    AudioManager().playSfx('start.mp3');
    SettingsManager().triggerLightHaptic();
    TelemetryService.instance.recordGameStarted(
      gameId: gameId,
      uid: playerUid,
    );
    arcadeController.repeat();
  }

  /// Whether tapping to start or retry is currently allowed.
  bool get canStartOrRetry =>
      !isPausedNotifier.value &&
      (!isStartedNotifier.value || (isGameOverNotifier.value && _canRestart));

  /// Whether active gameplay inputs should be processed.
  bool get isActivelyPlaying =>
      isStartedNotifier.value &&
      !isGameOverNotifier.value &&
      !isPausedNotifier.value;

  void addScore(int points) {
    if (points <= 0) return;
    scoreNotifier.value += points;
    if (scoreNotifier.value > bestScore && bestScore > 0) {
      isNewBestNotifier.value = true;
    }
  }

  void pauseGame() {
    if (!isStartedNotifier.value ||
        isGameOverNotifier.value ||
        isPausedNotifier.value) {
      return;
    }
    showPauseMenuNotifier.value = false;
    isPausedNotifier.value = true;
    _lastElapsedUs = null;
    arcadeController.stop();
    onGamePaused();
  }

  void resumeGame() {
    if (!isPausedNotifier.value) return;
    showPauseMenuNotifier.value = false;
    isPausedNotifier.value = false;
    _lastElapsedUs = 0;
    onGameResumed();
    if (isStartedNotifier.value && !isGameOverNotifier.value) {
      arcadeController.repeat();
    }
  }

  void triggerGameOver({
    Duration restartCooldown = const Duration(milliseconds: 450),
  }) {
    if (isGameOverNotifier.value) return;
    isGameOverNotifier.value = true;
    _canRestart = false;
    _restartCooldownTimer?.cancel();
    _restartCooldownTimer = Timer(restartCooldown, () {
      if (mounted) _canRestart = true;
    });

    _lastElapsedUs = null;
    arcadeController.stop();
    AudioManager().playSfx('gameover.mp3');
    SettingsManager().triggerHeavyHaptic();

    final finalScore = scoreNotifier.value;
    final durationSec = _sessionStartTime == null
        ? 0
        : DateTime.now().difference(_sessionStartTime!).inSeconds;
    _sessionStartTime = null;
    DatabaseService(uid: playerUid).updateScore(gameId, finalScore);
    TelemetryService.instance.recordGameFinished(
      gameId: gameId,
      score: finalScore,
      durationSec: durationSec,
      uid: playerUid,
    );
    if (finalScore > bestScore) {
      bestScore = finalScore;
      isNewBestNotifier.value = true;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      pauseGame();
    }
  }

  Widget buildArcadePopScope({required Widget child}) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        isStartedNotifier,
        isGameOverNotifier,
        isPausedNotifier,
      ]),
      builder: (context, _) {
        final canPop = !isStartedNotifier.value || isGameOverNotifier.value;
        return PopScope(
          canPop: canPop,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            if (isPausedNotifier.value) {
              if (showPauseMenuNotifier.value) {
                showPauseMenuNotifier.value = false;
              } else {
                resumeGame();
              }
            } else {
              pauseGame();
            }
          },
          child: child,
        );
      },
    );
  }

  List<Widget> buildTopControls(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final buttonTop = top > 32 ? top + 8 : 44.0;
    return [
      Positioned(
        top: buttonTop,
        left: 16,
        child: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () {
            if (isStartedNotifier.value && !isGameOverNotifier.value) {
              SettingsManager().triggerLightHaptic();
              pauseGame();
            } else {
              Navigator.pop(context);
            }
          },
        ),
      ),
      Positioned(
        top: buttonTop,
        right: 16,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            isStartedNotifier,
            isGameOverNotifier,
            isPausedNotifier,
          ]),
          builder: (context, _) {
            if (!isActivelyPlaying) return const SizedBox.shrink();
            return IconButton(
              icon: const Icon(
                Icons.pause_rounded,
                color: Colors.white,
                size: 28,
              ),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                SettingsManager().triggerLightHaptic();
                pauseGame();
              },
            );
          },
        ),
      ),
    ];
  }

  Widget buildPauseOverlayLayer() {
    final graphicsQuality = ref.watch(graphicsQualityProvider);
    final isMusicEnabled = ref.watch(musicEnabledProvider);
    final isSfxEnabled = ref.watch(sfxEnabledProvider);
    final isHapticsEnabled = ref.watch(hapticsEnabledProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([
        isStartedNotifier,
        isPausedNotifier,
        showPauseMenuNotifier,
        isGameOverNotifier,
      ]),
      builder: (context, _) {
        final isStarted = isStartedNotifier.value;
        final isPaused = isPausedNotifier.value;
        final showMenu = showPauseMenuNotifier.value;
        final isGameOver = isGameOverNotifier.value;

        // Remove all ads during active gameplay ("when play, remove them").
        if (isStarted && !isPaused && !isGameOver) {
          return const SizedBox.shrink();
        }

        // Full Pause Menu (opened via MENU button): PauseOverlay above slim bottom banner.
        if (isPaused && showMenu) {
          return Column(
            children: [
              Expanded(
                child: PauseOverlay(
                  onResume: resumeGame,
                  onHome: () => Navigator.pop(context),
                  onToggleMusic: () =>
                      ref.read(musicEnabledProvider.notifier).toggle(),
                  onToggleSfx: () =>
                      ref.read(sfxEnabledProvider.notifier).toggle(),
                  onToggleHaptics: () =>
                      ref.read(hapticsEnabledProvider.notifier).toggle(),
                  onToggleGraphics: () =>
                      ref.read(graphicsQualityProvider.notifier).cycle(),
                  isMusicEnabled: isMusicEnabled,
                  isSfxEnabled: isSfxEnabled,
                  isHapticsEnabled: isHapticsEnabled,
                  graphicsQuality: graphicsQuality,
                ),
              ),
              const NeonBannerAd(
                placement: AdPlacement.pauseMenuBottom,
                backgroundColor: Colors.black,
              ),
            ],
          );
        }

        final mediaPadding = MediaQuery.paddingOf(context);
        final double topHudEnd =
            mediaPadding.top > 32 ? mediaPadding.top + 88.0 : 126.0;
        final double bottomSafe = mediaPadding.bottom;

        // Quick Pause (3-option horizontal box) stays strictly centered while top
        // & bottom banners render inside their Stack slots without shifting the box.
        if (isPaused) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight;
              final centerY = height / 2.0;
              final double pauseBoxHalfHeight = 60.0;
              const double bannerHeight = 64.0;

              final double topBoxEdge = centerY - pauseBoxHalfHeight;
              final double bottomBoxEdge = centerY + pauseBoxHalfHeight;
              final double availableTop = topBoxEdge - topHudEnd;
              final double availableBottom =
                  (height - bottomSafe - 16.0) - bottomBoxEdge;

              final bool showTopBanner = availableTop >= bannerHeight + 4.0;
              final double topAdY =
                  topHudEnd + (availableTop - bannerHeight) / 2.0;

              final bool showBottomBanner =
                  availableBottom >= bannerHeight + 4.0;
              final double bottomAdOffset =
                  bottomSafe + 16.0 + (availableBottom - bannerHeight) / 2.0;

              return Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: Colors.black.withValues(alpha: 0.48),
                    child: Center(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 20),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF13133A).withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.cyanAccent.withValues(alpha: 0.6),
                            width: 1.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.cyanAccent.withValues(alpha: 0.25),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _QuickPauseAction(
                              icon: Icons.play_arrow_rounded,
                              label: 'RESUME',
                              color: Colors.cyanAccent,
                              onTap: () {
                                SettingsManager().triggerLightHaptic();
                                resumeGame();
                              },
                            ),
                            const SizedBox(width: 10),
                            _QuickPauseAction(
                              icon: Icons.menu_rounded,
                              label: 'MENU',
                              color: Colors.purpleAccent,
                              onTap: () {
                                SettingsManager().triggerLightHaptic();
                                showPauseMenuNotifier.value = true;
                              },
                            ),
                            const SizedBox(width: 10),
                            _QuickPauseAction(
                              icon: Icons.exit_to_app_rounded,
                              label: 'EXIT',
                              color: Colors.amberAccent,
                              onTap: () {
                                SettingsManager().triggerLightHaptic();
                                Navigator.pop(context);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (showTopBanner)
                    Positioned(
                      top: topAdY,
                      left: 0,
                      right: 0,
                      child: const NeonBannerAd(
                        placement: AdPlacement.gameTop,
                        useSafeAreaBottom: false,
                      ),
                    ),
                  if (showBottomBanner)
                    Positioned(
                      bottom: bottomAdOffset,
                      left: 0,
                      right: 0,
                      child: const NeonBannerAd(
                        placement: AdPlacement.gameBottom,
                        useSafeAreaBottom: false,
                      ),
                    ),
                ],
              );
            },
          );
        }

        // Start & Game Over overlays: keep the game's centered card clickable in
        // the middle while showing non-intrusive top & bottom banners when clear.
        return LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxHeight;
            final centerY = height / 2.0;
            const double cardHalfHeight = 165.0;
            const double bannerHeight = 64.0;

            final double topCardEdge = centerY - cardHalfHeight;
            final double bottomCardEdge = centerY + cardHalfHeight;
            final double availableTop = topCardEdge - topHudEnd;
            final double availableBottom =
                (height - bottomSafe - 12.0) - bottomCardEdge;

            final bool showTopBanner = availableTop >= bannerHeight + 6.0;
            final double topAdY =
                topHudEnd + (availableTop - bannerHeight) / 2.0;

            final bool showBottomBanner =
                availableBottom >= bannerHeight + 6.0;
            final double bottomAdOffset = bottomSafe +
                12.0 +
                ((availableBottom - bannerHeight) / 2.0)
                    .clamp(0.0, double.infinity);

            if (!showTopBanner && !showBottomBanner) {
              return const SizedBox.shrink();
            }

            return Stack(
              children: [
                if (showTopBanner)
                  Positioned(
                    top: topAdY,
                    left: 0,
                    right: 0,
                    child: const NeonBannerAd(
                      placement: AdPlacement.gameTop,
                      useSafeAreaBottom: false,
                    ),
                  ),
                if (showBottomBanner)
                  Positioned(
                    bottom: bottomAdOffset,
                    left: 0,
                    right: 0,
                    child: const NeonBannerAd(
                      placement: AdPlacement.gameBottom,
                      useSafeAreaBottom: false,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  void disposeArcadeLoop() {
    _restartCooldownTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    arcadeController.dispose();
    scoreNotifier.dispose();
    isGameOverNotifier.dispose();
    isStartedNotifier.dispose();
    isPausedNotifier.dispose();
    showPauseMenuNotifier.dispose();
    isNewBestNotifier.dispose();
  }
}

class _QuickPauseAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickPauseAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashColor: color.withValues(alpha: 0.3),
        child: Container(
          width: 82,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.55), width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
