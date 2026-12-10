import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/game_data.dart';
import '../services/settings_manager.dart';
import '../services/telemetry_service.dart';

// ---------------------------------------------------------------------------
// Pure Admin Data Models & Analytics Aggregators
// ---------------------------------------------------------------------------

DateTime? _parseTimestamp(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  return null;
}

class AdminUserRecord {
  final String uid;
  final String? email;
  final String displayName;
  final String? photoURL;
  final List<String> providers;
  final DateTime? firstSignedInAt;
  final DateTime? lastSignedInAt;
  final DateTime? lastActiveAt;
  final bool isOnlineFlag;
  final String? lastGamePlayed;
  final String? lastGameTitle;
  final DateTime? lastGamePlayedAt;
  final int? lastGameScore;
  final int totalGamesPlayed;
  final int totalPlayTimeSec;
  final Map<String, int> gamePlayCounts;
  final Map<String, int> bestScores;
  final List<String> deviceIds;
  final String? lastAppId;
  final String? lastAppVersion;
  final String? lastDevicePlatform;
  final bool isBanned;
  final String? adminNotes;

  const AdminUserRecord({
    required this.uid,
    this.email,
    required this.displayName,
    this.photoURL,
    this.providers = const [],
    this.firstSignedInAt,
    this.lastSignedInAt,
    this.lastActiveAt,
    this.isOnlineFlag = false,
    this.lastGamePlayed,
    this.lastGameTitle,
    this.lastGamePlayedAt,
    this.lastGameScore,
    this.totalGamesPlayed = 0,
    this.totalPlayTimeSec = 0,
    this.gamePlayCounts = const {},
    this.bestScores = const {},
    this.deviceIds = const [],
    this.lastAppId,
    this.lastAppVersion,
    this.lastDevicePlatform,
    this.isBanned = false,
    this.adminNotes,
  });

  bool isCurrentlyActive({DateTime? now}) => AdminConfig.isCurrentlyActive(
        isOnlineFlag: isOnlineFlag,
        lastActiveAt: lastActiveAt,
        now: now,
      );

  int get totalXp => bestScores.values.fold(0, (a, b) => a + b);

  String get resolvedLastGameTitle =>
      lastGameTitle ??
      (lastGamePlayed != null ? GameCatalog.titleForId(lastGamePlayed) : 'None yet');

  factory AdminUserRecord.mergeFromMaps({
    required String uid,
    Map<String, dynamic>? userMap,
    Map<String, dynamic>? scoreMap,
  }) {
    final u = userMap ?? const <String, dynamic>{};
    final s = scoreMap ?? const <String, dynamic>{};

    final Map<String, int> bestScores = {};
    for (final entry in GameCatalog.entries) {
      final raw = s[entry.id];
      if (raw is num && raw.toInt() > 0) {
        bestScores[entry.id] = raw.toInt();
      }
    }

    final Map<String, int> playCounts = {};
    final rawCounts = u['gamePlayCounts'];
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        if (v is num) playCounts[k.toString()] = v.toInt();
      });
    }

    final List<String> providers = (u['providers'] is List)
        ? (u['providers'] as List).map((e) => e.toString()).toList()
        : const [];

    final List<String> devices = (u['deviceIds'] is List)
        ? (u['deviceIds'] as List).map((e) => e.toString()).toList()
        : const [];

    final fallbackUpdated = _parseTimestamp(s['last_updated']);
    final lastActive = _parseTimestamp(u['lastActiveAt']) ?? fallbackUpdated;

    return AdminUserRecord(
      uid: uid,
      email: u['email'] as String?,
      displayName: (u['displayName'] as String?) ??
          (s['displayName'] as String?) ??
          'Player',
      photoURL: u['photoURL'] as String?,
      providers: providers,
      firstSignedInAt: _parseTimestamp(u['firstSignedInAt']) ?? fallbackUpdated,
      lastSignedInAt: _parseTimestamp(u['lastSignedInAt']) ?? fallbackUpdated,
      lastActiveAt: lastActive,
      isOnlineFlag: (u['isOnline'] as bool?) ?? false,
      lastGamePlayed: u['lastGamePlayed'] as String?,
      lastGameTitle: u['lastGameTitle'] as String?,
      lastGamePlayedAt: _parseTimestamp(u['lastGamePlayedAt']),
      lastGameScore: (u['lastGameScore'] as num?)?.toInt(),
      totalGamesPlayed: (u['totalGamesPlayed'] as num?)?.toInt() ?? 0,
      totalPlayTimeSec: (u['totalPlayTimeSec'] as num?)?.toInt() ?? 0,
      gamePlayCounts: playCounts,
      bestScores: bestScores,
      deviceIds: devices,
      lastAppId: u['lastAppId'] as String?,
      lastAppVersion: u['lastAppVersion'] as String?,
      lastDevicePlatform: u['lastDevicePlatform'] as String?,
      isBanned: (u['isBanned'] as bool?) ?? false,
      adminNotes: u['adminNotes'] as String?,
    );
  }
}

class AdminDeviceRecord {
  final String installId;
  final String appId;
  final String firebaseAppId;
  final String appName;
  final String appVersion;
  final String platform;
  final String osVersion;
  final DateTime? firstOpenedAt;
  final DateTime? lastOpenedAt;
  final DateTime? lastActiveAt;
  final bool isOpenFlag;
  final int openCount;
  final String? uid;
  final String? email;
  final String? displayName;
  final String? lastGamePlayed;
  final String? lastGameTitle;
  final DateTime? lastGamePlayedAt;
  final int totalGamesPlayed;

  const AdminDeviceRecord({
    required this.installId,
    required this.appId,
    this.firebaseAppId = '',
    this.appName = 'Neon Arcade Studio',
    this.appVersion = '1.0.0',
    this.platform = 'unknown',
    this.osVersion = '',
    this.firstOpenedAt,
    this.lastOpenedAt,
    this.lastActiveAt,
    this.isOpenFlag = false,
    this.openCount = 1,
    this.uid,
    this.email,
    this.displayName,
    this.lastGamePlayed,
    this.lastGameTitle,
    this.lastGamePlayedAt,
    this.totalGamesPlayed = 0,
  });

  bool isCurrentlyOpen({DateTime? now}) => AdminConfig.isCurrentlyActive(
        isOnlineFlag: isOpenFlag,
        lastActiveAt: lastActiveAt,
        now: now,
      );

  factory AdminDeviceRecord.fromMap(String id, Map<String, dynamic> map) {
    return AdminDeviceRecord(
      installId: (map['installId'] as String?) ?? id,
      appId: (map['appId'] as String?) ?? AdminConfig.defaultAppId,
      firebaseAppId: (map['firebaseAppId'] as String?) ?? '',
      appName: (map['appName'] as String?) ?? 'Neon Arcade Studio',
      appVersion: (map['appVersion'] as String?) ?? 'unknown',
      platform: (map['platform'] as String?) ?? 'unknown',
      osVersion: (map['osVersion'] as String?) ?? '',
      firstOpenedAt: _parseTimestamp(map['firstOpenedAt']),
      lastOpenedAt: _parseTimestamp(map['lastOpenedAt']),
      lastActiveAt: _parseTimestamp(map['lastActiveAt']),
      isOpenFlag: (map['isOpen'] as bool?) ?? false,
      openCount: (map['openCount'] as num?)?.toInt() ?? 1,
      uid: map['uid'] as String?,
      email: map['email'] as String?,
      displayName: map['displayName'] as String?,
      lastGamePlayed: map['lastGamePlayed'] as String?,
      lastGameTitle: map['lastGameTitle'] as String?,
      lastGamePlayedAt: _parseTimestamp(map['lastGamePlayedAt']),
      totalGamesPlayed: (map['totalGamesPlayed'] as num?)?.toInt() ?? 0,
    );
  }
}

class AdminStudioConfig {
  final String announcement;
  final bool maintenanceMode;
  final DateTime? updatedAt;

  const AdminStudioConfig({
    this.announcement = '',
    this.maintenanceMode = false,
    this.updatedAt,
  });

  factory AdminStudioConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const AdminStudioConfig();
    return AdminStudioConfig(
      announcement: (map['announcement'] as String?) ?? '',
      maintenanceMode: (map['maintenanceMode'] as bool?) ?? false,
      updatedAt: _parseTimestamp(map['updatedAt']),
    );
  }
}

class AdminAnalytics {
  final int totalUsers;
  final int currentlyActiveUsers;
  final int activeLast24hUsers;
  final int bannedUsers;
  final int totalDevicesInstalled;
  final int devicesMatchingPrimaryAppId;
  final int currentlyOpenDevices;
  final int totalAppOpens;
  final int totalMatchesPlayed;
  final int totalPlayTimeSec;
  final Map<String, int> platformCounts;
  final Map<String, int> versionCounts;
  final Map<String, int> gamePlayCounts;
  final Map<String, int> gameTopScores;

  const AdminAnalytics({
    required this.totalUsers,
    required this.currentlyActiveUsers,
    required this.activeLast24hUsers,
    required this.bannedUsers,
    required this.totalDevicesInstalled,
    required this.devicesMatchingPrimaryAppId,
    required this.currentlyOpenDevices,
    required this.totalAppOpens,
    required this.totalMatchesPlayed,
    required this.totalPlayTimeSec,
    required this.platformCounts,
    required this.versionCounts,
    required this.gamePlayCounts,
    required this.gameTopScores,
  });

  static AdminAnalytics compute({
    required List<AdminUserRecord> users,
    required List<AdminDeviceRecord> devices,
    String primaryAppId = AdminConfig.defaultAppId,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final cutoff24h = refNow.subtract(const Duration(hours: 24));

    int activeUsersNow = 0;
    int active24h = 0;
    int banned = 0;
    int totalMatches = 0;
    int totalPlaySec = 0;

    final Map<String, int> gamePlays = {
      for (final g in GameCatalog.entries) g.id: 0,
    };
    final Map<String, int> topScores = {
      for (final g in GameCatalog.entries) g.id: 0,
    };

    for (final u in users) {
      if (u.isCurrentlyActive(now: refNow)) activeUsersNow++;
      if (u.lastActiveAt != null && u.lastActiveAt!.isAfter(cutoff24h)) {
        active24h++;
      }
      if (u.isBanned) banned++;
      totalMatches += u.totalGamesPlayed;
      totalPlaySec += u.totalPlayTimeSec;

      for (final entry in u.gamePlayCounts.entries) {
        gamePlays[entry.key] = (gamePlays[entry.key] ?? 0) + entry.value;
      }
      for (final entry in u.bestScores.entries) {
        final cur = topScores[entry.key] ?? 0;
        if (entry.value > cur) topScores[entry.key] = entry.value;
      }
    }

    int appIdDevices = 0;
    int openDevicesNow = 0;
    int totalOpens = 0;
    final Map<String, int> platforms = {};
    final Map<String, int> versions = {};

    for (final d in devices) {
      if (d.appId == primaryAppId) appIdDevices++;
      if (d.isCurrentlyOpen(now: refNow)) openDevicesNow++;
      totalOpens += d.openCount;
      platforms[d.platform] = (platforms[d.platform] ?? 0) + 1;
      versions[d.appVersion] = (versions[d.appVersion] ?? 0) + 1;
    }

    return AdminAnalytics(
      totalUsers: users.length,
      currentlyActiveUsers: activeUsersNow,
      activeLast24hUsers: active24h,
      bannedUsers: banned,
      totalDevicesInstalled: devices.length,
      devicesMatchingPrimaryAppId: appIdDevices,
      currentlyOpenDevices: openDevicesNow,
      totalAppOpens: totalOpens,
      totalMatchesPlayed: totalMatches,
      totalPlayTimeSec: totalPlaySec,
      platformCounts: platforms,
      versionCounts: versions,
      gamePlayCounts: gamePlays,
      gameTopScores: topScores,
    );
  }
}

class AdminDashboardData {
  final List<AdminUserRecord> users;
  final List<AdminDeviceRecord> devices;
  final AdminStudioConfig config;
  final String primaryAppId;
  final String firebaseAppId;

  const AdminDashboardData({
    required this.users,
    required this.devices,
    this.config = const AdminStudioConfig(),
    this.primaryAppId = AdminConfig.defaultAppId,
    this.firebaseAppId = '',
  });
}

// ---------------------------------------------------------------------------
// Admin Actions Interface
// ---------------------------------------------------------------------------

abstract class AdminActions {
  Future<void> setUserBanned(String uid, bool banned);
  Future<void> saveAdminNote(String uid, String note);
  Future<void> resetUserGameScore(String uid, String gameId);
  Future<void> resetAllUserScores(String uid);
  Future<void> updateStudioConfig({
    required String announcement,
    required bool maintenanceMode,
  });
}

class FirestoreAdminActions implements AdminActions {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  @override
  Future<void> setUserBanned(String uid, bool banned) async {
    await _db.collection('users').doc(uid).set({
      'isBanned': banned,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> saveAdminNote(String uid, String note) async {
    await _db.collection('users').doc(uid).set({
      'adminNotes': note.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> resetUserGameScore(String uid, String gameId) async {
    await _db.collection('scores').doc(uid).set({
      gameId: 0,
      'last_updated': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> resetAllUserScores(String uid) async {
    final Map<String, dynamic> cleared = {
      for (final g in GameCatalog.entries) g.id: 0,
      'last_updated': FieldValue.serverTimestamp(),
    };
    await _db.collection('scores').doc(uid).set(cleared, SetOptions(merge: true));
  }

  @override
  Future<void> updateStudioConfig({
    required String announcement,
    required bool maintenanceMode,
  }) async {
    await _db.collection('studio_config').doc('global').set({
      'announcement': announcement.trim(),
      'maintenanceMode': maintenanceMode,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': FirebaseAuth.instance.currentUser?.email,
    }, SetOptions(merge: true));
  }
}

// ---------------------------------------------------------------------------
// Main Screen with Strict Admin Auth Guard
// ---------------------------------------------------------------------------

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (Firebase.apps.isEmpty) {
      return const _AccessDeniedScreen(
        reason: 'Firebase is not initialized in this environment.',
      );
    }

    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      initialData: FirebaseAuth.instance.currentUser,
      builder: (context, authSnap) {
        final user = authSnap.data;
        if (!AdminConfig.isAdminUser(user)) {
          return _AccessDeniedScreen(
            reason: user == null
                ? 'Please sign in with ${AdminConfig.adminEmail} to open the Admin Console.'
                : 'Account ${user.email ?? user.uid} does not have admin privileges.',
          );
        }

        return _FirestoreAdminLoader(adminEmail: user!.email!);
      },
    );
  }
}

class _AccessDeniedScreen extends StatelessWidget {
  final String reason;
  const _AccessDeniedScreen({required this.reason});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07071A),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded,
                    color: Colors.redAccent, size: 56),
                const SizedBox(height: 16),
                const Text(
                  'ADMIN ACCESS RESTRICTED',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  reason,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('BACK TO STUDIO'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.cyanAccent.withValues(alpha: 0.2),
                    foregroundColor: Colors.cyanAccent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FirestoreAdminLoader extends StatelessWidget {
  final String adminEmail;
  const _FirestoreAdminLoader({required this.adminEmail});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    final actions = FirestoreAdminActions();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('users').snapshots(),
      builder: (context, usersSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('scores').snapshots(),
          builder: (context, scoresSnap) {
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db.collection('app_installs').snapshots(),
              builder: (context, devicesSnap) {
                return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: db.collection('studio_config').doc('global').snapshots(),
                  builder: (context, configSnap) {
                    if (usersSnap.hasError ||
                        scoresSnap.hasError ||
                        devicesSnap.hasError) {
                      return Scaffold(
                        backgroundColor: const Color(0xFF07071A),
                        appBar: AppBar(
                          backgroundColor: const Color(0xFF0E0E2C),
                          title: const Text('ADMIN CONSOLE'),
                        ),
                        body: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Firestore query failed: ${usersSnap.error ?? scoresSnap.error ?? devicesSnap.error}\n\nMake sure Firestore rules allow ${AdminConfig.adminEmail} read/write access.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ),
                        ),
                      );
                    }

                    final bool waitingInitial =
                        (usersSnap.connectionState == ConnectionState.waiting &&
                            !usersSnap.hasData) ||
                        (devicesSnap.connectionState == ConnectionState.waiting &&
                            !devicesSnap.hasData);

                    if (waitingInitial) {
                      return const Scaffold(
                        backgroundColor: Color(0xFF07071A),
                        body: Center(
                          child: CircularProgressIndicator(
                              color: Colors.cyanAccent),
                        ),
                      );
                    }

                    final Map<String, Map<String, dynamic>> userDocs = {
                      for (final d in usersSnap.data?.docs ?? const [])
                        d.id: d.data(),
                    };
                    final Map<String, Map<String, dynamic>> scoreDocs = {
                      for (final d in scoresSnap.data?.docs ?? const [])
                        d.id: d.data(),
                    };

                    final allUids = <String>{
                      ...userDocs.keys,
                      ...scoreDocs.keys,
                    };
                    final users = allUids
                        .map((uid) => AdminUserRecord.mergeFromMaps(
                              uid: uid,
                              userMap: userDocs[uid],
                              scoreMap: scoreDocs[uid],
                            ))
                        .toList();

                    final devices = (devicesSnap.data?.docs ?? const [])
                        .map((d) => AdminDeviceRecord.fromMap(d.id, d.data()))
                        .toList();

                    final config =
                        AdminStudioConfig.fromMap(configSnap.data?.data());

                    return AdminDashboardBody(
                      adminEmail: adminEmail,
                      data: AdminDashboardData(
                        users: users,
                        devices: devices,
                        config: config,
                        primaryAppId: TelemetryService.instance.appId,
                        firebaseAppId: TelemetryService.instance.firebaseAppId,
                      ),
                      actions: actions,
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

// ---------------------------------------------------------------------------
// Testable Admin Dashboard Body Presenter
// ---------------------------------------------------------------------------

enum _UserFilter { all, activeNow, active24h, banned }

enum _UserSort { lastActive, lastSignedIn, firstSignedIn, totalXp, gamesPlayed }

enum _DeviceFilter { all, openNow, android, other }

class AdminDashboardBody extends StatefulWidget {
  final String adminEmail;
  final AdminDashboardData data;
  final AdminActions actions;

  const AdminDashboardBody({
    super.key,
    required this.adminEmail,
    required this.data,
    required this.actions,
  });

  @override
  State<AdminDashboardBody> createState() => _AdminDashboardBodyState();
}

class _AdminDashboardBodyState extends State<AdminDashboardBody>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final TextEditingController _searchController;
  late final TextEditingController _announcementController;

  String _searchQuery = '';
  _UserFilter _userFilter = _UserFilter.all;
  _UserSort _userSort = _UserSort.lastActive;
  _DeviceFilter _deviceFilter = _DeviceFilter.all;
  String _selectedLeaderboardGameId = GameCatalog.entries.first.id;
  bool _maintenanceDraft = false;
  bool _configDirty = false;
  Timer? _refreshTicker;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _searchController = TextEditingController();
    _announcementController =
        TextEditingController(text: widget.data.config.announcement);
    _maintenanceDraft = widget.data.config.maintenanceMode;
    // Periodically refresh relative timestamps and 2-minute active status
    _refreshTicker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant AdminDashboardBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_configDirty &&
        oldWidget.data.config.announcement != widget.data.config.announcement) {
      _announcementController.text = widget.data.config.announcement;
    }
    if (!_configDirty &&
        oldWidget.data.config.maintenanceMode !=
            widget.data.config.maintenanceMode) {
      _maintenanceDraft = widget.data.config.maintenanceMode;
    }
  }

  @override
  void dispose() {
    _refreshTicker?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    _announcementController.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final l = dt.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final m = months[l.month - 1];
    final hh = l.hour.toString().padLeft(2, '0');
    final mm = l.minute.toString().padLeft(2, '0');
    return '$m ${l.day}, ${l.year} · $hh:$mm';
  }

  String _formatRelative(DateTime? dt) {
    if (dt == null) return '—';
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative || diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 30) return '${diff.inDays}d ago';
    return '${(diff.inDays / 30).floor()}mo ago';
  }

  String _formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '0m';
    final hours = totalSeconds ~/ 3600;
    final mins = (totalSeconds % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${mins}m';
    return '${max(1, mins)}m';
  }

  Future<void> _copyReport(AdminAnalytics analytics) async {
    final buffer = StringBuffer()
      ..writeln('NEON ARCADE ADMIN REPORT')
      ..writeln('Admin: ${widget.adminEmail}')
      ..writeln('App ID: ${widget.data.primaryAppId}')
      ..writeln('Accounts: ${analytics.totalUsers} (Active now: ${analytics.currentlyActiveUsers})')
      ..writeln('Devices Installed: ${analytics.totalDevicesInstalled} (Open now: ${analytics.currentlyOpenDevices}, Opens: ${analytics.totalAppOpens})')
      ..writeln('Total Matches: ${analytics.totalMatchesPlayed}')
      ..writeln('Total Playtime: ${_formatDuration(analytics.totalPlayTimeSec)}');
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Admin telemetry report copied to clipboard'),
        backgroundColor: Color(0xFF13133A),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final analytics = AdminAnalytics.compute(
      users: widget.data.users,
      devices: widget.data.devices,
      primaryAppId: widget.data.primaryAppId,
      now: now,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF07071A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0E2C),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'ADMIN CONSOLE',
                      style: TextStyle(
                        color: Colors.cyanAccent,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.greenAccent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.greenAccent, width: 1),
                  ),
                  child: const Text(
                    'LIVE',
                    style: TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              widget.adminEmail,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 11,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Copy Telemetry Summary',
            icon: const Icon(Icons.copy_all_rounded, color: Colors.cyanAccent),
            onPressed: () => _copyReport(analytics),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.cyanAccent,
          labelColor: Colors.cyanAccent,
          unselectedLabelColor: Colors.white54,
          labelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
          ),
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_rounded, size: 18), text: 'OVERVIEW'),
            Tab(icon: Icon(Icons.people_alt_rounded, size: 18), text: 'USERS'),
            Tab(icon: Icon(Icons.devices_rounded, size: 18), text: 'DEVICES'),
            Tab(icon: Icon(Icons.emoji_events_rounded, size: 18), text: 'RANKS'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(analytics, now),
          _buildUsersTab(now),
          _buildDevicesTab(analytics, now),
          _buildRanksTab(now),
        ],
      ),
    );
  }

  // ── TAB 1: OVERVIEW ───────────────────────────────────────────────────────

  Widget _buildOverviewTab(AdminAnalytics analytics, DateTime now) {
    final recentUsers = List<AdminUserRecord>.from(widget.data.users)
      ..sort((a, b) => (b.lastActiveAt ?? DateTime(0))
          .compareTo(a.lastActiveAt ?? DateTime(0)));

    final maxGamePlays = max(
      1,
      analytics.gamePlayCounts.values.fold(0, (a, b) => max(a, b)),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 2x2 KPI Grid
        Row(
          children: [
            Expanded(
              child: _KpiCard(
                label: 'ACTIVE NOW',
                value: '${analytics.currentlyActiveUsers}',
                subtitle: '${analytics.activeLast24hUsers} active in 24h',
                icon: Icons.sensors_rounded,
                color: Colors.greenAccent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _KpiCard(
                label: 'SIGNED ACCOUNTS',
                value: '${analytics.totalUsers}',
                subtitle: '${analytics.bannedUsers} restricted',
                icon: Icons.supervisor_account_rounded,
                color: Colors.cyanAccent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _KpiCard(
                label: 'DEVICES INSTALLED',
                value: '${analytics.totalDevicesInstalled}',
                subtitle:
                    '${analytics.currentlyOpenDevices} open · ${analytics.totalAppOpens} opens',
                icon: Icons.phone_android_rounded,
                color: Colors.pinkAccent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _KpiCard(
                label: 'MATCHES PLAYED',
                value: '${analytics.totalMatchesPlayed}',
                subtitle:
                    'Playtime: ${_formatDuration(analytics.totalPlayTimeSec)}',
                icon: Icons.videogame_asset_rounded,
                color: Colors.amberAccent,
              ),
            ),
          ],
        ),

        const SizedBox(height: 18),

        // App ID & Device Telemetry Summary
        _SectionCard(
          title: 'APP ID & DEVICE TELEMETRY',
          accent: Colors.pinkAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoRow(label: 'App ID (Package)', value: widget.data.primaryAppId),
              if (widget.data.firebaseAppId.isNotEmpty)
                _InfoRow(
                    label: 'Firebase App ID', value: widget.data.firebaseAppId),
              _InfoRow(
                label: 'Devices Installed (App ID)',
                value:
                    '${analytics.devicesMatchingPrimaryAppId} / ${analytics.totalDevicesInstalled} total',
              ),
              _InfoRow(
                label: 'Currently Open Devices',
                value: '${analytics.currentlyOpenDevices}',
              ),
              _InfoRow(
                label: 'Cumulative App Opens',
                value: '${analytics.totalAppOpens}',
              ),
              if (analytics.platformCounts.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'PLATFORMS & VERSIONS',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in analytics.platformCounts.entries)
                      _StatPill(
                        label: '${entry.key.toUpperCase()}: ${entry.value}',
                        color: Colors.pinkAccent,
                      ),
                    for (final entry in analytics.versionCounts.entries)
                      _StatPill(
                        label: 'v${entry.key}: ${entry.value}',
                        color: Colors.cyanAccent,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Studio Broadcast & Maintenance Controls
        _SectionCard(
          title: 'STUDIO CONTROLS & BROADCAST',
          accent: Colors.purpleAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Maintenance Mode',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: const Text(
                  'Pause new game launches for non-admin players with notice',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
                value: _maintenanceDraft,
                activeThumbColor: Colors.orangeAccent,
                onChanged: (v) {
                  setState(() {
                    _maintenanceDraft = v;
                    _configDirty = true;
                  });
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _announcementController,
                maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                onChanged: (_) => _configDirty = true,
                decoration: InputDecoration(
                  labelText: 'Global Studio Announcement Banner',
                  labelStyle: const TextStyle(color: Colors.white60),
                  hintText: 'Leave empty to hide banner on home screen',
                  hintStyle: const TextStyle(color: Colors.white30),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.campaign_rounded, size: 18),
                      label: const Text('PUBLISH CONFIG'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            Colors.purpleAccent.withValues(alpha: 0.25),
                        foregroundColor: Colors.purpleAccent,
                      ),
                      onPressed: () async {
                        SettingsManager().triggerLightHaptic();
                        await widget.actions.updateStudioConfig(
                          announcement: _announcementController.text,
                          maintenanceMode: _maintenanceDraft,
                        );
                        _configDirty = false;
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Studio config published'),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () async {
                      _announcementController.clear();
                      setState(() {
                        _maintenanceDraft = false;
                        _configDirty = false;
                      });
                      await widget.actions.updateStudioConfig(
                        announcement: '',
                        maintenanceMode: false,
                      );
                    },
                    child: const Text('CLEAR',
                        style: TextStyle(color: Colors.white60)),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Game Popularity Breakdown
        _SectionCard(
          title: 'GAME POPULARITY & PEAK SCORES',
          accent: Colors.cyanAccent,
          child: Column(
            children: GameCatalog.entries.map((g) {
              final plays = analytics.gamePlayCounts[g.id] ?? 0;
              final top = analytics.gameTopScores[g.id] ?? 0;
              final ratio = plays / maxGamePlays;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(g.icon, color: g.themeColor, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            g.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '$plays plays · Peak $top',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio.clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation<Color>(g.themeColor),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),

        const SizedBox(height: 16),

        // Recent Activity Feed
        _SectionCard(
          title: 'RECENT PLAYER ACTIVITY',
          accent: Colors.greenAccent,
          child: recentUsers.isEmpty
              ? const Text(
                  'No signed-in user activity recorded yet.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                )
              : Column(
                  children: recentUsers.take(8).map((u) {
                    final active = u.isCurrentlyActive(now: now);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: () => _showUserInspector(u, now),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: active
                            ? Colors.greenAccent.withValues(alpha: 0.2)
                            : Colors.white10,
                        child: Icon(
                          active ? Icons.bolt_rounded : Icons.person_rounded,
                          color: active ? Colors.greenAccent : Colors.white54,
                          size: 18,
                        ),
                      ),
                      title: Text(
                        u.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        'Last game: ${u.resolvedLastGameTitle} · ${_formatRelative(u.lastActiveAt)}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 11),
                      ),
                      trailing: Text(
                        active ? 'ACTIVE' : 'OFFLINE',
                        style: TextStyle(
                          color: active ? Colors.greenAccent : Colors.white38,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  // ── TAB 2: USERS (ALL SIGNED-IN ACCOUNTS) ─────────────────────────────────

  Widget _buildUsersTab(DateTime now) {
    final cutoff24h = now.subtract(const Duration(hours: 24));
    final q = _searchQuery.trim().toLowerCase();

    final filtered = widget.data.users.where((u) {
      if (_userFilter == _UserFilter.activeNow && !u.isCurrentlyActive(now: now)) {
        return false;
      }
      if (_userFilter == _UserFilter.active24h &&
          (u.lastActiveAt == null || !u.lastActiveAt!.isAfter(cutoff24h))) {
        return false;
      }
      if (_userFilter == _UserFilter.banned && !u.isBanned) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${u.displayName} ${u.email ?? ''} ${u.uid} ${u.resolvedLastGameTitle}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (_userSort) {
        case _UserSort.lastActive:
          return (b.lastActiveAt ?? DateTime(0))
              .compareTo(a.lastActiveAt ?? DateTime(0));
        case _UserSort.lastSignedIn:
          return (b.lastSignedInAt ?? DateTime(0))
              .compareTo(a.lastSignedInAt ?? DateTime(0));
        case _UserSort.firstSignedIn:
          return (a.firstSignedInAt ?? DateTime(2999))
              .compareTo(b.firstSignedInAt ?? DateTime(2999));
        case _UserSort.totalXp:
          return b.totalXp.compareTo(a.totalXp);
        case _UserSort.gamesPlayed:
          return b.totalGamesPlayed.compareTo(a.totalGamesPlayed);
      }
    });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  prefixIcon:
                      const Icon(Icons.search_rounded, color: Colors.cyanAccent),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close, color: Colors.white54),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  hintText: 'Search name, email, UID, or last game...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _filterChip('ALL', _userFilter == _UserFilter.all,
                              () => setState(() => _userFilter = _UserFilter.all)),
                          _filterChip(
                              'ACTIVE NOW',
                              _userFilter == _UserFilter.activeNow,
                              () => setState(
                                  () => _userFilter = _UserFilter.activeNow)),
                          _filterChip(
                              '24H',
                              _userFilter == _UserFilter.active24h,
                              () => setState(
                                  () => _userFilter = _UserFilter.active24h)),
                          _filterChip(
                              'BANNED',
                              _userFilter == _UserFilter.banned,
                              () => setState(
                                  () => _userFilter = _UserFilter.banned)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<_UserSort>(
                    value: _userSort,
                    dropdownColor: const Color(0xFF13133A),
                    underline: const SizedBox.shrink(),
                    style: const TextStyle(
                        color: Colors.cyanAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold),
                    items: const [
                      DropdownMenuItem(
                          value: _UserSort.lastActive,
                          child: Text('Sort: Last Active')),
                      DropdownMenuItem(
                          value: _UserSort.lastSignedIn,
                          child: Text('Sort: Last Sign-In')),
                      DropdownMenuItem(
                          value: _UserSort.firstSignedIn,
                          child: Text('Sort: First Sign-In')),
                      DropdownMenuItem(
                          value: _UserSort.totalXp,
                          child: Text('Sort: Total XP')),
                      DropdownMenuItem(
                          value: _UserSort.gamesPlayed,
                          child: Text('Sort: Matches')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _userSort = v);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'No matching accounts found.',
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) =>
                      _buildUserCard(filtered[index], now),
                ),
        ),
      ],
    );
  }

  Widget _buildUserCard(AdminUserRecord u, DateTime now) {
    final bool activeNow = u.isCurrentlyActive(now: now);
    final bool isAdmin = AdminConfig.isAdminEmail(u.email);
    final lastGameEntry = GameCatalog.findById(u.lastGamePlayed);

    return GestureDetector(
      onTap: () => _showUserInspector(u, now),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF101032),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: u.isBanned
                ? Colors.redAccent.withValues(alpha: 0.7)
                : activeNow
                    ? Colors.greenAccent.withValues(alpha: 0.6)
                    : Colors.white.withValues(alpha: 0.12),
            width: 1.4,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row: avatar + name/email + live active status
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.white12,
                  backgroundImage:
                      u.photoURL != null ? NetworkImage(u.photoURL!) : null,
                  child: u.photoURL == null
                      ? const Icon(Icons.person_rounded,
                          color: Colors.white70, size: 22)
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              u.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (isAdmin) ...[
                            const SizedBox(width: 6),
                            const _StatPill(
                                label: 'ADMIN', color: Colors.amberAccent),
                          ],
                          if (u.isBanned) ...[
                            const SizedBox(width: 6),
                            const _StatPill(
                                label: 'BANNED', color: Colors.redAccent),
                          ],
                        ],
                      ),
                      Text(
                        u.email ?? 'UID: ${u.uid}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (activeNow ? Colors.greenAccent : Colors.white24)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: activeNow ? Colors.greenAccent : Colors.white24,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 8,
                        color: activeNow ? Colors.greenAccent : Colors.white38,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        activeNow ? 'ACTIVE NOW' : 'OFFLINE',
                        style: TextStyle(
                          color: activeNow ? Colors.greenAccent : Colors.white54,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Timestamps grid
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _MetaBadge(
                  icon: Icons.login_rounded,
                  label: 'First Sign-In',
                  value: _formatDateTime(u.firstSignedInAt),
                ),
                _MetaBadge(
                  icon: Icons.schedule_rounded,
                  label: 'Last Sign-In',
                  value: _formatDateTime(u.lastSignedInAt),
                ),
                _MetaBadge(
                  icon: Icons.bolt_rounded,
                  label: 'Last Active',
                  value:
                      '${_formatRelative(u.lastActiveAt)} (${_formatDateTime(u.lastActiveAt)})',
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Last game played + summary stats
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    lastGameEntry?.icon ?? Icons.sports_esports_rounded,
                    color: lastGameEntry?.themeColor ?? Colors.white54,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      u.lastGamePlayed == null
                          ? 'Last Game: None yet'
                          : 'Last Game: ${u.resolvedLastGameTitle}'
                              '${u.lastGameScore != null ? ' · ${u.lastGameScore} pts' : ''}'
                              ' (${_formatRelative(u.lastGamePlayedAt)})',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'XP ${u.totalXp} · ${u.totalGamesPlayed}G',
                    style: const TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── TAB 3: DEVICES (INSTALLED / OPEN BY APP ID) ───────────────────────────

  Widget _buildDevicesTab(AdminAnalytics analytics, DateTime now) {
    final devices = widget.data.devices.where((d) {
      switch (_deviceFilter) {
        case _DeviceFilter.all:
          return true;
        case _DeviceFilter.openNow:
          return d.isCurrentlyOpen(now: now);
        case _DeviceFilter.android:
          return d.platform.toLowerCase() == 'android';
        case _DeviceFilter.other:
          return d.platform.toLowerCase() != 'android';
      }
    }).toList()
      ..sort((a, b) => (b.lastActiveAt ?? DateTime(0))
          .compareTo(a.lastActiveAt ?? DateTime(0)));

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.pinkAccent.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.pinkAccent.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.phonelink_setup_rounded,
                  color: Colors.pinkAccent, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'App ID: ${widget.data.primaryAppId}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${analytics.totalDevicesInstalled} devices installed/opened · ${analytics.currentlyOpenDevices} open now · ${analytics.totalAppOpens} total opens',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _filterChip('ALL (${widget.data.devices.length})',
                  _deviceFilter == _DeviceFilter.all,
                  () => setState(() => _deviceFilter = _DeviceFilter.all)),
              _filterChip(
                  'OPEN NOW (${analytics.currentlyOpenDevices})',
                  _deviceFilter == _DeviceFilter.openNow,
                  () => setState(() => _deviceFilter = _DeviceFilter.openNow)),
              _filterChip('ANDROID', _deviceFilter == _DeviceFilter.android,
                  () => setState(() => _deviceFilter = _DeviceFilter.android)),
              _filterChip('OTHER', _deviceFilter == _DeviceFilter.other,
                  () => setState(() => _deviceFilter = _DeviceFilter.other)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: devices.isEmpty
              ? const Center(
                  child: Text(
                    'No devices recorded yet for this filter.',
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: devices.length,
                  itemBuilder: (context, i) =>
                      _buildDeviceCard(devices[i], now),
                ),
        ),
      ],
    );
  }

  Widget _buildDeviceCard(AdminDeviceRecord d, DateTime now) {
    final openNow = d.isCurrentlyOpen(now: now);
    final shortId = d.installId.length > 14
        ? '${d.installId.substring(0, 14)}...'
        : d.installId;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF101032),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: openNow
              ? Colors.greenAccent.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                d.platform == 'android'
                    ? Icons.android_rounded
                    : d.platform == 'iOS'
                        ? Icons.phone_iphone_rounded
                        : Icons.devices_rounded,
                color: openNow ? Colors.greenAccent : Colors.pinkAccent,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d.platform.toUpperCase()} · v${d.appVersion}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      'Install ID: $shortId · App: ${d.appId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              _StatPill(
                label: openNow ? 'OPEN NOW' : 'CLOSED',
                color: openNow ? Colors.greenAccent : Colors.white38,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _MetaBadge(
                icon: Icons.download_done_rounded,
                label: 'First Opened',
                value: _formatDateTime(d.firstOpenedAt),
              ),
              _MetaBadge(
                icon: Icons.open_in_new_rounded,
                label: 'Last Opened',
                value: _formatDateTime(d.lastOpenedAt),
              ),
              _MetaBadge(
                icon: Icons.touch_app_rounded,
                label: 'Opens',
                value: '${d.openCount}',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Account: ${d.displayName ?? d.email ?? 'Guest Device'}'
            '${d.lastGameTitle != null ? ' · Last game: ${d.lastGameTitle}' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  // ── TAB 4: RANKS (LEADERBOARD MODERATION) ─────────────────────────────────

  Widget _buildRanksTab(DateTime now) {
    final game = GameCatalog.findById(_selectedLeaderboardGameId) ??
        GameCatalog.entries.first;
    final ranked = widget.data.users
        .where((u) => (u.bestScores[game.id] ?? 0) > 0)
        .toList()
      ..sort((a, b) =>
          (b.bestScores[game.id] ?? 0).compareTo(a.bestScores[game.id] ?? 0));

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: GameCatalog.entries.map((g) {
              final selected = g.id == game.id;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(g.title),
                  selected: selected,
                  onSelected: (_) =>
                      setState(() => _selectedLeaderboardGameId = g.id),
                  selectedColor: g.themeColor.withValues(alpha: 0.25),
                  backgroundColor: Colors.white.withValues(alpha: 0.06),
                  labelStyle: TextStyle(
                    color: selected ? g.themeColor : Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: ranked.isEmpty
              ? Center(
                  child: Text(
                    'No recorded scores for ${game.title}.',
                    style: const TextStyle(color: Colors.white54),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: ranked.length,
                  itemBuilder: (context, index) {
                    final u = ranked[index];
                    final score = u.bestScores[game.id] ?? 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF101032),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: index == 0
                              ? Colors.amberAccent.withValues(alpha: 0.5)
                              : Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 34,
                            child: Text(
                              '#${index + 1}',
                              style: TextStyle(
                                color: index == 0
                                    ? Colors.amberAccent
                                    : game.themeColor,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  u.displayName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  u.email ?? u.uid,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white54, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '$score',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Reset this score',
                            icon: const Icon(Icons.restart_alt_rounded,
                                color: Colors.redAccent, size: 20),
                            onPressed: () =>
                                _confirmResetGameScore(u, game.id, game.title),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ── User Inspector Sheet & Moderation Actions ─────────────────────────────

  void _showUserInspector(AdminUserRecord u, DateTime now) {
    final noteController = TextEditingController(text: u.adminNotes ?? '');
    final isSelfAdmin = AdminConfig.isAdminEmail(u.email);

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF13133A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          maxChildSize: 0.94,
          minChildSize: 0.5,
          builder: (_, scrollCtrl) {
            return ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(20),
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: Colors.white12,
                      backgroundImage:
                          u.photoURL != null ? NetworkImage(u.photoURL!) : null,
                      child: u.photoURL == null
                          ? const Icon(Icons.person_rounded,
                              color: Colors.white70)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            u.displayName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            u.email ?? 'No email',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy, color: Colors.cyanAccent),
                      tooltip: 'Copy UID',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: u.uid));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('UID copied')),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _SectionCard(
                  title: 'ACCOUNT & ACTIVITY DETAILS',
                  accent: Colors.cyanAccent,
                  child: Column(
                    children: [
                      _InfoRow(label: 'UID', value: u.uid),
                      _InfoRow(
                          label: 'Current Active',
                          value: u.isCurrentlyActive(now: now)
                              ? 'YES (Online now)'
                              : 'NO (Offline)'),
                      _InfoRow(
                          label: 'First Signed In',
                          value: _formatDateTime(u.firstSignedInAt)),
                      _InfoRow(
                          label: 'Last Signed In',
                          value: _formatDateTime(u.lastSignedInAt)),
                      _InfoRow(
                          label: 'Last Active',
                          value:
                              '${_formatDateTime(u.lastActiveAt)} (${_formatRelative(u.lastActiveAt)})'),
                      _InfoRow(
                          label: 'Last Game Played',
                          value: u.resolvedLastGameTitle),
                      _InfoRow(
                          label: 'Matches / Playtime',
                          value:
                              '${u.totalGamesPlayed} matches · ${_formatDuration(u.totalPlayTimeSec)}'),
                      _InfoRow(
                          label: 'Linked Devices',
                          value: '${u.deviceIds.length}'),
                      if (u.lastDevicePlatform != null)
                        _InfoRow(
                            label: 'Last Platform / Ver',
                            value:
                                '${u.lastDevicePlatform} · v${u.lastAppVersion ?? '-'}'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _SectionCard(
                  title: 'PER-GAME SCORES & MODERATION',
                  accent: Colors.amberAccent,
                  child: Column(
                    children: GameCatalog.entries.map((g) {
                      final best = u.bestScores[g.id] ?? 0;
                      final plays = u.gamePlayCounts[g.id] ?? 0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(g.icon, color: g.themeColor, size: 20),
                        title: Text(g.title,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13)),
                        subtitle: Text('$plays plays',
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 11)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$best',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                              ),
                            ),
                            if (best > 0)
                              IconButton(
                                icon: const Icon(Icons.clear_rounded,
                                    color: Colors.redAccent, size: 18),
                                onPressed: () => _confirmResetGameScore(
                                    u, g.id, g.title),
                              ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: noteController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Admin Notes (Private)',
                    labelStyle: const TextStyle(color: Colors.white60),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.save_rounded, size: 18),
                        label: const Text('SAVE NOTE'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              Colors.cyanAccent.withValues(alpha: 0.2),
                          foregroundColor: Colors.cyanAccent,
                        ),
                        onPressed: () async {
                          await widget.actions
                              .saveAdminNote(u.uid, noteController.text);
                          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                        label: const Text('RESET SCORES'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              Colors.orangeAccent.withValues(alpha: 0.2),
                          foregroundColor: Colors.orangeAccent,
                        ),
                        onPressed: () async {
                          final confirmed = await _confirmDialog(
                            'Reset All Scores?',
                            'Clear every high score for ${u.displayName}?',
                          );
                          if (confirmed) {
                            await widget.actions.resetAllUserScores(u.uid);
                            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                if (!isSelfAdmin) ...[
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    icon: Icon(
                      u.isBanned ? Icons.check_circle_rounded : Icons.block_rounded,
                      size: 18,
                    ),
                    label: Text(
                        u.isBanned ? 'UNBAN ACCOUNT' : 'RESTRICT / BAN ACCOUNT'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: (u.isBanned
                              ? Colors.greenAccent
                              : Colors.redAccent)
                          .withValues(alpha: 0.2),
                      foregroundColor:
                          u.isBanned ? Colors.greenAccent : Colors.redAccent,
                    ),
                    onPressed: () async {
                      final confirmed = await _confirmDialog(
                        u.isBanned ? 'Unban User?' : 'Ban User?',
                        u.isBanned
                            ? 'Restore studio play access for ${u.displayName}?'
                            : 'Block ${u.displayName} from launching games?',
                      );
                      if (confirmed) {
                        await widget.actions.setUserBanned(u.uid, !u.isBanned);
                        if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      }
                    },
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmResetGameScore(
    AdminUserRecord u,
    String gameId,
    String gameTitle,
  ) async {
    final ok = await _confirmDialog(
      'Reset $gameTitle Score?',
      'Reset ${u.displayName}\'s best score on $gameTitle to 0?',
    );
    if (ok) {
      await widget.actions.resetUserGameScore(u.uid, gameId);
    }
  }

  Future<bool> _confirmDialog(String title, String body) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF13133A),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(body, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent.withValues(alpha: 0.25),
              foregroundColor: Colors.redAccent,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CONFIRM'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        label: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.cyanAccent : Colors.white60,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        backgroundColor: Colors.white.withValues(alpha: 0.06),
        selectedColor: Colors.cyanAccent.withValues(alpha: 0.2),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Reusable Neon Console Cards & Badges
// ---------------------------------------------------------------------------

class _KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w900,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Color accent;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.accent,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF101032),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: accent.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final Color color;

  const _StatPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MetaBadge({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, color: Colors.white38, size: 13),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                TextSpan(
                  text: value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            softWrap: true,
          ),
        ),
      ],
    );
  }
}
