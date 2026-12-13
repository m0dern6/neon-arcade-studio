import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/game_data.dart';
import '../game/neon_gravity.dart';
import '../game/orbital_strike.dart';
import '../game/cyber_slice.dart';
import '../game/cyber_stack.dart';
import '../game/pixel_pong.dart';
import '../game/neon_snake.dart';
import '../game/pulse_runner.dart';
import '../game/hyper_tap.dart';
import '../game/neon_bounce.dart';
import '../providers/app_providers.dart';
import '../services/ad_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/settings_manager.dart';
import '../services/telemetry_service.dart';
import '../widgets/neon_banner_ad.dart';
import '../widgets/neon_grid_native_ad.dart';
import 'admin_dashboard.dart';

class StudioHomeScreen extends ConsumerStatefulWidget {
  const StudioHomeScreen({super.key});

  @override
  ConsumerState<StudioHomeScreen> createState() => _StudioHomeScreenState();
}

class _StudioHomeScreenState extends ConsumerState<StudioHomeScreen> {
  final AuthService _authService = AuthService();
  Map<String, int> localBestScores = {};
  StreamSubscription<User?>? _authSubscription;
  String _selectedCategory = 'ALL';

  // ── Game widget cache ─────────────────────────────────────────────────────
  String? _cachedUid;
  List<GameMetadata>? _cachedGames;

  List<GameMetadata> _getGames(String? uid) {
    if (_cachedGames != null && _cachedUid == uid) return _cachedGames!;
    _cachedUid = uid;
    final widgets = <String, Widget>{
      'neon_gravity': NeonGravityGame(uid: uid),
      'orbital': OrbitalStrikeGame(uid: uid),
      'pulse_dash': CyberSliceGame(uid: uid),
      'cyber_stack': CyberStackGame(uid: uid),
      'pixel_pong': PixelPongGame(uid: uid),
      'neon_snake': NeonSnakeGame(uid: uid),
      'pulse_runner': PulseRunnerGame(uid: uid),
      'hyper_tap': HyperTapGame(uid: uid),
      'neon_bounce': NeonBounceGame(uid: uid),
    };
    _cachedGames = [
      for (final info in GameCatalog.entries)
        GameMetadata(
          id: info.id,
          title: info.title,
          description: info.description,
          icon: info.icon,
          themeColor: info.themeColor,
          category: info.category,
          gameWidget: widgets[info.id]!,
        ),
    ];
    return _cachedGames!;
  }

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isNotEmpty) {
      _authSubscription =
          FirebaseAuth.instance.authStateChanges().listen((user) {
        _loadUserScores(user);
        if (user != null) {
          TelemetryService.instance.recordUserSignIn(
            user,
            isInteractiveSignIn: false,
          );
        }
      });
      _autoSignIn();
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadUserScores(User? user) async {
    final db = DatabaseService(uid: user?.uid);
    if (user != null) {
      await db.migrateGuestScores();
      await db.syncPendingScores();
    }
    final cached = await db.getCachedBestScores();
    if (mounted) {
      setState(() {
        localBestScores = cached;
      });
    }
  }

  void _autoSignIn() async {
    try {
      User? user = await _authService.initializeAuth();
      if (user == null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (mounted) {
            await _authService.signInWithGoogleMaster(context);
          }
        });
      }
    } catch (e) {
      if (kDebugMode) debugPrint("Auto sign-in failed: $e");
    }
  }

  Future<void> _handleSignOut() async {
    bool isCanceled = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (context) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: Colors.cyanAccent),
              const SizedBox(height: 24),
              const Text(
                'SIGNING OUT...',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.none,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Tap anywhere or press back to cancel',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 12,
                  decoration: TextDecoration.none,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        );
      },
    ).then((_) {
      isCanceled = true;
    });

    try {
      await Future.delayed(const Duration(milliseconds: 1500));
      if (!isCanceled) {
        await _authService.signOut();
        if (mounted) {
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      if (!isCanceled && mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  Map<String, int> _mergeBestScores(
    Map<String, int> local,
    Map<String, int> remote,
  ) {
    final merged = <String, int>{...local};
    for (final entry in remote.entries) {
      final current = merged[entry.key] ?? 0;
      merged[entry.key] = entry.value > current ? entry.value : current;
    }
    return merged;
  }

  void _launchGame(
    GameMetadata game, {
    required bool isBanned,
    required bool isMaintenance,
    required bool isAdmin,
  }) {
    if (isBanned && !isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Account restricted by studio admin.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    if (isMaintenance && !isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Arcade is currently in maintenance mode. Please check back shortly.'),
          backgroundColor: Colors.orangeAccent,
        ),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => game.gameWidget),
    );
  }

  void _quickPlay(
    List<GameMetadata> games, {
    required bool isBanned,
    required bool isMaintenance,
    required bool isAdmin,
  }) {
    if (games.isEmpty) return;
    SettingsManager().triggerMediumHaptic();
    final randomGame = games[Random().nextInt(games.length)];
    _launchGame(
      randomGame,
      isBanned: isBanned,
      isMaintenance: isMaintenance,
      isAdmin: isAdmin,
    );
  }

  void _openAdminDashboard() {
    SettingsManager().triggerMediumHaptic();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const AdminDashboardScreen()),
    );
  }

  bool _isExitDialogOpen = false;

  Future<void> _showExitConfirmationDialog() async {
    if (_isExitDialogOpen || !mounted) return;
    _isExitDialogOpen = true;
    SettingsManager().triggerLightHaptic();

    bool shouldExit = false;
    try {
      final result = await showDialog<bool>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        builder: (dialogContext) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF13133A).withValues(alpha: 0.97),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.cyanAccent.withValues(alpha: 0.55),
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.cyanAccent.withValues(alpha: 0.22),
                    blurRadius: 24,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.amberAccent.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.amberAccent.withValues(alpha: 0.55),
                      ),
                    ),
                    child: const Icon(
                      Icons.power_settings_new_rounded,
                      color: Colors.amberAccent,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'EXIT STUDIO?',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                        shadows: [
                          Shadow(color: Colors.cyanAccent, blurRadius: 10),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Ready to leave Neon Arcade Studio?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            SettingsManager().triggerLightHaptic();
                            Navigator.of(dialogContext).pop(false);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.cyanAccent,
                            backgroundColor:
                                Colors.cyanAccent.withValues(alpha: 0.08),
                            side: BorderSide(
                              color: Colors.cyanAccent.withValues(alpha: 0.65),
                              width: 1.5,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'CANCEL',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.6,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            SettingsManager().triggerMediumHaptic();
                            Navigator.of(dialogContext).pop(true);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.amberAccent,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 6,
                            shadowColor:
                                Colors.amberAccent.withValues(alpha: 0.45),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'EXIT',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.6,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      shouldExit = result ?? false;
    } finally {
      _isExitDialogOpen = false;
    }

    if (shouldExit && mounted) {
      unawaited(TelemetryService.instance.onAppLifecycleChanged(false));
      await SystemNavigator.pop();
    }
  }

  void _showSettingsModal() {
    SettingsManager().triggerLightHaptic();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF13133A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => Consumer(
        builder: (sheetContext, ref, _) {
          final isMusic = ref.watch(musicEnabledProvider);
          final isSfx = ref.watch(sfxEnabledProvider);
          final isHaptics = ref.watch(hapticsEnabledProvider);
          final graphics = ref.watch(graphicsQualityProvider);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'STUDIO SETTINGS',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 3,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white70,
                            ),
                            onPressed: () => Navigator.pop(sheetContext),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _buildSettingTile(
                        icon: isMusic
                            ? Icons.music_note_rounded
                            : Icons.music_off_rounded,
                        color: Colors.pinkAccent,
                        title: 'Music Soundtrack',
                        subtitle: isMusic ? 'ENABLED' : 'DISABLED',
                        value: isMusic,
                        onChanged: (v) =>
                            ref.read(musicEnabledProvider.notifier).set(v),
                      ),
                      _buildSettingTile(
                        icon: isSfx
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        color: Colors.cyanAccent,
                        title: 'Sound Effects',
                        subtitle: isSfx ? 'ENABLED' : 'DISABLED',
                        value: isSfx,
                        onChanged: (v) =>
                            ref.read(sfxEnabledProvider.notifier).set(v),
                      ),
                      _buildSettingTile(
                        icon: isHaptics
                            ? Icons.vibration_rounded
                            : Icons.smartphone_rounded,
                        color: Colors.tealAccent,
                        title: 'Haptic Feedback',
                        subtitle: isHaptics ? 'VIBRATIONS ON' : 'VIBRATIONS OFF',
                        value: isHaptics,
                        onChanged: (v) =>
                            ref.read(hapticsEnabledProvider.notifier).set(v),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.orangeAccent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.speed_rounded,
                            color: Colors.orangeAccent,
                            size: 22,
                          ),
                        ),
                        title: const Text(
                          'Graphics Quality',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          graphics.name.toUpperCase(),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: 12,
                          ),
                        ),
                        trailing: TextButton(
                          onPressed: () => ref
                              .read(graphicsQualityProvider.notifier)
                              .cycle(),
                          child: const Text(
                            'CHANGE',
                            style: TextStyle(
                              color: Colors.orangeAccent,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Divider(
                        color: Colors.white.withValues(alpha: 0.1),
                        height: 1,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _showExitConfirmationDialog();
                          },
                          icon: const Icon(
                            Icons.power_settings_new_rounded,
                            size: 18,
                          ),
                          label: const Text(
                            'EXIT GAME',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.8,
                              fontSize: 13,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.amberAccent,
                            backgroundColor:
                                Colors.amberAccent.withValues(alpha: 0.10),
                            side: BorderSide(
                              color: Colors.amberAccent.withValues(alpha: 0.55),
                              width: 1.4,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const NeonBannerAd(
                placement: AdPlacement.settingsModal,
                backgroundColor: Color(0xFF0D0D2B),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
      subtitle: Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12)),
      trailing: Switch(
        value: value,
        activeThumbColor: color,
        activeTrackColor: color.withValues(alpha: 0.3),
        inactiveTrackColor: Colors.white10,
        onChanged: (v) {
          SettingsManager().triggerLightHaptic();
          onChanged(v);
        },
      ),
    );
  }

  void _showLeaderboard(BuildContext context, GameMetadata game) {
    SettingsManager().triggerLightHaptic();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF13133A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(game.icon, color: game.themeColor),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${game.title} Leaderboard',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 20,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: DatabaseService.leaderboardStream(game.id),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator(color: Colors.cyanAccent));
                      }

                      final docs = snapshot.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return const Center(
                          child: Text(
                            'No scores logged yet. Be the first to rank!',
                            style: TextStyle(color: Colors.white70),
                          ),
                        );
                      }

                      return ListView.builder(
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final row = docs[index].data();
                          final name = (row['displayName'] as String?) ?? 'Player';
                          final score = (row[game.id] as int?) ?? 0;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: index == 0
                                    ? Colors.amberAccent.withValues(alpha: 0.6)
                                    : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 38,
                                  child: Text(
                                    index == 0
                                        ? '👑'
                                        : '#${index + 1}',
                                    style: TextStyle(
                                      color: index == 0 ? Colors.amberAccent : game.themeColor,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  '$score',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfileHeader(User? user) {
    if (user == null) {
      return ElevatedButton.icon(
        onPressed: () => _authService.signInWithGoogleMaster(context),
        icon: const Icon(Icons.account_circle, size: 18),
        label: const Text(
          'SIGN IN',
          style: TextStyle(letterSpacing: 1.5, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.1),
          foregroundColor: Colors.white,
          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: _authService.isSyncingProfile,
      builder: (context, isSyncing, _) {
        if (isSyncing) {
          return Row(
            children: [
              Text(
                'SYNCING...',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 10,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(width: 8),
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                ),
              ),
            ],
          );
        }

        final latestUser = FirebaseAuth.instance.currentUser ?? user;

        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  latestUser.displayName ?? 'Player',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: _handleSignOut,
                  child: Text(
                    'SIGN OUT',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 10,
                      letterSpacing: 1,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white12,
              backgroundImage: latestUser.photoURL != null
                  ? NetworkImage(latestUser.photoURL!)
                  : null,
              child: latestUser.photoURL == null
                  ? const Icon(Icons.person, color: Colors.white54, size: 20)
                  : null,
            ),
          ],
        );
      },
    );
  }

  (String rankTitle, double progress, int nextTarget) _calculateCyberRank(int totalScore) {
    if (totalScore < 50) {
      return ('CYBER INITIATE', totalScore / 50.0, 50);
    } else if (totalScore < 150) {
      return ('NEON DRIFTER', (totalScore - 50) / 100.0, 150);
    } else if (totalScore < 300) {
      return ('GRID RUNNER', (totalScore - 150) / 150.0, 300);
    } else if (totalScore < 500) {
      return ('SYNTH OPERATOR', (totalScore - 300) / 200.0, 500);
    } else if (totalScore < 800) {
      return ('VECTOR STRIKER', (totalScore - 500) / 300.0, 800);
    } else if (totalScore < 1200) {
      return ('ARCADE OVERLORD', (totalScore - 800) / 400.0, 1200);
    } else {
      return ('CYBER GOD', 1.0, 1200);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool hasFirebase = Firebase.apps.isNotEmpty;
    return StreamBuilder<User?>(
      stream: hasFirebase ? _authService.user : const Stream.empty(),
      builder: (context, authSnapshot) {
        final user = authSnapshot.data;
        final bool isAdmin = AdminConfig.isAdminUser(user);

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: hasFirebase
              ? FirebaseFirestore.instance
                  .collection('studio_config')
                  .doc('global')
                  .snapshots()
              : const Stream.empty(),
          builder: (context, configSnapshot) {
            final studioConfig =
                AdminStudioConfig.fromMap(configSnapshot.data?.data());

            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: hasFirebase && user != null
                  ? FirebaseFirestore.instance
                      .collection('users')
                      .doc(user.uid)
                      .snapshots()
                  : const Stream.empty(),
              builder: (context, userDocSnap) {
                final bool isBanned =
                    (userDocSnap.data?.data()?['isBanned'] as bool?) ?? false;

                return StreamBuilder<Map<String, dynamic>>(
                  stream: DatabaseService(uid: user?.uid).userDataStream,
                  initialData: user == null
                      ? Map<String, dynamic>.from(localBestScores)
                      : null,
                  builder: (context, scoreSnapshot) {
                    final remoteBestScores = <String, int>{};
                    if (scoreSnapshot.hasData && scoreSnapshot.data != null) {
                      final data = scoreSnapshot.data!;
                      for (final entry in data.entries) {
                        if (entry.value is num) {
                          remoteBestScores[entry.key] =
                              (entry.value as num).toInt();
                        }
                      }
                    }

                    final bestScores = _mergeBestScores(
                      localBestScores,
                      remoteBestScores,
                    );

                    final String? currentUid = user?.uid;
                    final List<GameMetadata> allGames = _getGames(currentUid);

                    final filteredGames = _selectedCategory == 'ALL'
                        ? allGames
                        : allGames
                            .where((g) =>
                                g.category.toUpperCase() == _selectedCategory)
                            .toList();

                    final int totalScore =
                        bestScores.values.fold(0, (a, b) => a + b);
                    final (rankTitle, rankProgress, nextTarget) =
                        _calculateCyberRank(totalScore);

            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, result) {
                if (didPop) return;
                _showExitConfirmationDialog();
              },
              child: Scaffold(
              bottomNavigationBar: const NeonBannerAd(
                placement: AdPlacement.studioHome,
                backgroundColor: Color(0xFF07071A),
              ),
              body: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF07071A),
                      Color(0xFF12123B),
                      Color(0xFF07071A),
                    ],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: CustomScrollView(
                    scrollCacheExtent: const ScrollCacheExtent.pixels(3000),
                    slivers: [
                      // Header
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            'NEON ARCADE',
                                            style: TextStyle(
                                              color: Colors.cyanAccent.withValues(alpha: 0.9),
                                              fontSize: 12,
                                              letterSpacing: 4,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            'STUDIO',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 34,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: -0.5,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.settings_rounded, color: Colors.white70),
                                        onPressed: _showSettingsModal,
                                        style: IconButton.styleFrom(
                                          backgroundColor: Colors.white.withValues(alpha: 0.08),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _buildProfileHeader(user),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),

                              // Cyber Rank & XP Progress Card
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.cyanAccent.withValues(alpha: 0.15),
                                      Colors.pinkAccent.withValues(alpha: 0.1),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.cyanAccent.withValues(alpha: 0.35),
                                    width: 1.5,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Row(
                                            children: [
                                              const Icon(Icons.military_tech_rounded, color: Colors.cyanAccent, size: 22),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  alignment: Alignment.centerLeft,
                                                  child: Text(
                                                    rankTitle,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 14,
                                                      fontWeight: FontWeight.w900,
                                                      letterSpacing: 1.5,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'TOTAL XP: $totalScore',
                                          style: const TextStyle(
                                            color: Colors.cyanAccent,
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: rankProgress.clamp(0.0, 1.0),
                                        backgroundColor: Colors.white12,
                                        valueColor: const AlwaysStoppedAnimation<Color>(Colors.cyanAccent),
                                        minHeight: 6,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: Text(
                                        totalScore >= 1200 ? 'MAX LEVEL REACHED' : 'NEXT TIER: $nextTarget XP',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.5),
                                          fontSize: 10,
                                          letterSpacing: 1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.1),

                              const SizedBox(height: 16),

                              if (studioConfig.announcement.isNotEmpty) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.purpleAccent
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                        color: Colors.purpleAccent
                                            .withValues(alpha: 0.6)),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.campaign_rounded,
                                          color: Colors.purpleAccent, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          studioConfig.announcement,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],

                              if (studioConfig.maintenanceMode && !isAdmin) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.orangeAccent
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                        color: Colors.orangeAccent
                                            .withValues(alpha: 0.6)),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.build_rounded,
                                          color: Colors.orangeAccent, size: 18),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Studio is under brief maintenance.',
                                          style: TextStyle(
                                            color: Colors.orangeAccent,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],

                              if (isAdmin) ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: _openAdminDashboard,
                                    icon: const Icon(
                                      Icons.admin_panel_settings_rounded,
                                      color: Colors.black,
                                      size: 20,
                                    ),
                                    label: const Text(
                                      'ADMIN DASHBOARD',
                                      style: TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.amberAccent,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                      elevation: 8,
                                      shadowColor: Colors.amberAccent
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],

                              // Quick Play Button + Categories
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: () => _quickPlay(
                                        allGames,
                                        isBanned: isBanned,
                                        isMaintenance:
                                            studioConfig.maintenanceMode,
                                        isAdmin: isAdmin,
                                      ),
                                      icon: const Icon(Icons.flash_on_rounded, color: Colors.black, size: 20),
                                      label: const Text(
                                        'QUICK PLAY',
                                        style: TextStyle(
                                          color: Colors.black,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.5,
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.cyanAccent,
                                        padding: const EdgeInsets.symmetric(vertical: 14),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                        elevation: 8,
                                        shadowColor: Colors.cyanAccent.withValues(alpha: 0.5),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 16),

                              // Category Tabs
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: ['ALL', 'ACTION', 'REFLEX', 'CLASSIC'].map((cat) {
                                    final isSelected = _selectedCategory == cat;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: FilterChip(
                                        label: Text(
                                          cat,
                                          style: TextStyle(
                                            color: isSelected ? Colors.cyanAccent : Colors.white60,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                            letterSpacing: 1,
                                          ),
                                        ),
                                        selected: isSelected,
                                        onSelected: (_) {
                                          SettingsManager().triggerLightHaptic();
                                          setState(() => _selectedCategory = cat);
                                        },
                                        backgroundColor: Colors.white.withValues(alpha: 0.05),
                                        selectedColor: Colors.cyanAccent.withValues(alpha: 0.2),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                          side: BorderSide(
                                            color: isSelected
                                                ? Colors.cyanAccent.withValues(alpha: 0.6)
                                                : Colors.transparent,
                                          ),
                                        ),
                                        showCheckmark: false,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Game Grid
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 8,
                        ),
                        sliver: SliverGrid(
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 16,
                            childAspectRatio: 0.82,
                          ),
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            if (index == filteredGames.length) {
                              return const NeonGridNativeAd();
                            }
                            final game = filteredGames[index];
                            final best = bestScores[game.id] ?? 0;
                            return _KeepAliveGridItem(
                              key: ValueKey('grid_game_${game.id}'),
                              child: GameCard(
                                game: game,
                                bestScore: best,
                                onTap: () {
                                  SettingsManager().triggerLightHaptic();
                                  _launchGame(
                                    game,
                                    isBanned: isBanned,
                                    isMaintenance: studioConfig.maintenanceMode,
                                    isAdmin: isAdmin,
                                  );
                                },
                                onLeaderboardTap: () {
                                  _showLeaderboard(context, game);
                                },
                              )
                                  .animate(delay: (60 * index).ms)
                                  .fadeIn(duration: 400.ms)
                                  .scaleXY(begin: 0.9, curve: Curves.easeOut),
                            );
                          },
                            childCount: filteredGames.length +
                                ((AdService.instance.isMobileAdsSupported ||
                                        AdService.instance.showTestPlaceholder)
                                    ? 1
                                    : 0),
                          ),
                        ),
                      ),

                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              '⚡ NEON ARCADE STUDIO ⚡',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.3),
                                fontSize: 11,
                                letterSpacing: 3,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class GameCard extends StatelessWidget {
  final GameMetadata game;
  final int bestScore;
  final VoidCallback? onTap;
  final VoidCallback onLeaderboardTap;

  const GameCard({
    super.key,
    required this.game,
    required this.bestScore,
    this.onTap,
    required this.onLeaderboardTap,
  });

  Widget _buildMedalBadge(MedalTier tier) {
    if (tier == MedalTier.none) return const SizedBox.shrink();
    String label;
    Color color;
    switch (tier) {
      case MedalTier.bronze:
        label = 'BRONZE';
        color = const Color(0xFFCD7F32);
        break;
      case MedalTier.silver:
        label = 'SILVER';
        color = const Color(0xFFC0C0C0);
        break;
      case MedalTier.gold:
        label = 'GOLD';
        color = const Color(0xFFFFD700);
        break;
      case MedalTier.cyber:
        label = 'CYBER';
        color = Colors.cyanAccent;
        break;
      case MedalTier.none:
        return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final medal = game.getMedalTier(bestScore);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap ??
            () {
              SettingsManager().triggerLightHaptic();
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => game.gameWidget),
              );
            },
        borderRadius: BorderRadius.circular(20),
        splashColor: game.themeColor.withValues(alpha: 0.2),
        highlightColor: game.themeColor.withValues(alpha: 0.1),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: Colors.black.withValues(alpha: 0.5),
            border: Border.all(color: game.themeColor.withValues(alpha: 0.45), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: game.themeColor.withValues(alpha: 0.15),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // Background neon glow orb
              Positioned(
                right: -25,
                bottom: -25,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: game.themeColor.withValues(alpha: 0.12),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: game.themeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: game.themeColor.withValues(alpha: 0.5),
                              width: 1,
                            ),
                          ),
                          child: Icon(
                            game.icon,
                            color: game.themeColor,
                            size: 24,
                          ),
                        ),
                        IconButton(
                          onPressed: onLeaderboardTap,
                          icon: Icon(
                            Icons.emoji_events_rounded,
                            color: game.themeColor,
                            size: 20,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: game.themeColor.withValues(alpha: 0.1),
                            minimumSize: const Size(34, 34),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(
                                color: game.themeColor.withValues(alpha: 0.3),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            game.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              height: 1.1,
                              shadows: [
                                Shadow(color: game.themeColor, blurRadius: 8),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: game.themeColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: game.themeColor.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  'BEST: $bestScore',
                                  style: TextStyle(
                                    color: game.themeColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                              _buildMedalBadge(medal),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeepAliveGridItem extends StatefulWidget {
  final Widget child;

  const _KeepAliveGridItem({super.key, required this.child});

  @override
  State<_KeepAliveGridItem> createState() => _KeepAliveGridItemState();
}

class _KeepAliveGridItemState extends State<_KeepAliveGridItem>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
