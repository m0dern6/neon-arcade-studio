import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import '../models/game_data.dart';

/// Admin account configuration & pure helper checks.
class AdminConfig {
  static const String adminEmail = 'modrn153@gmail.com';
  static const String defaultAppId = 'com.neon.arcade.studio';
  static const Duration activeOnlineWindow = Duration(minutes: 2);

  static bool isAdminEmail(String? email) {
    if (email == null) return false;
    return email.trim().toLowerCase() == adminEmail;
  }

  static bool isAdminUser(User? user) => isAdminEmail(user?.email);

  /// A user/device is considered "currently active" if marked online/open
  /// AND its last heartbeat is within [activeOnlineWindow].
  static bool isCurrentlyActive({
    required bool isOnlineFlag,
    required DateTime? lastActiveAt,
    DateTime? now,
  }) {
    if (!isOnlineFlag || lastActiveAt == null) return false;
    final refNow = now ?? DateTime.now();
    return refNow.difference(lastActiveAt) <= activeOnlineWindow;
  }
}

/// Tracks device installations (by App ID + persistent install ID),
/// user sign-in history, live presence heartbeats, and last game played.
class TelemetryService {
  static final TelemetryService instance = TelemetryService._internal();
  TelemetryService._internal();

  static const String _installIdKey = 'neon_arcade_install_id';
  static const Duration _heartbeatInterval = Duration(seconds: 45);

  String? _installId;
  String _appId = AdminConfig.defaultAppId;
  String _firebaseAppId = '';
  String _appVersion = '1.0.0';
  String _appName = 'Neon Arcade Studio';
  String _platform = defaultTargetPlatform.name;
  String _osVersion = '';
  bool _initialized = false;
  Timer? _heartbeatTimer;

  String get appId => _appId;
  String get firebaseAppId => _firebaseAppId;
  String get appVersion => _appVersion;
  String? get installId => _installId;

  bool get _firebaseReady => Firebase.apps.isNotEmpty;
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Future<String> _getOrCreateInstallId() async {
    if (_installId != null) return _installId!;
    final prefs = await SharedPreferences.getInstance();
    var existing = prefs.getString(_installIdKey);
    if (existing == null || existing.isEmpty) {
      existing = _generateUuidV4();
      await prefs.setString(_installIdKey, existing);
    }
    _installId = existing;
    return existing;
  }

  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _loadAppMetadata() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.packageName.isNotEmpty) _appId = info.packageName;
      if (info.appName.isNotEmpty) _appName = info.appName;
      final build = info.buildNumber.isNotEmpty ? '+${info.buildNumber}' : '';
      if (info.version.isNotEmpty) _appVersion = '${info.version}$build';
    } catch (_) {}

    try {
      _firebaseAppId = DefaultFirebaseOptions.currentPlatform.appId;
    } catch (_) {}

    _platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    if (!kIsWeb) {
      try {
        _osVersion = Platform.operatingSystemVersion;
      } catch (_) {}
    }
  }

  /// Initializes device installation telemetry on app launch.
  Future<void> initOnAppLaunch() async {
    if (_initialized) return;
    _initialized = true;

    try {
      await _getOrCreateInstallId();
      await _loadAppMetadata();
      await _recordDeviceOpen(incrementOpen: true);
      _startHeartbeat();
    } catch (e) {
      if (kDebugMode) debugPrint('Telemetry init error: $e');
    }
  }

  Future<void> _recordDeviceOpen({required bool incrementOpen}) async {
    if (!_firebaseReady) return;
    final id = await _getOrCreateInstallId();
    final user = FirebaseAuth.instance.currentUser;
    final docRef = _db.collection('app_installs').doc(id);

    try {
      final snap = await docRef.get();
      final Map<String, dynamic> payload = {
        'installId': id,
        'appId': _appId,
        'firebaseAppId': _firebaseAppId,
        'appName': _appName,
        'appVersion': _appVersion,
        'platform': _platform,
        'osVersion': _osVersion,
        'isOpen': true,
        'lastActiveAt': FieldValue.serverTimestamp(),
        if (incrementOpen) 'lastOpenedAt': FieldValue.serverTimestamp(),
        if (incrementOpen) 'openCount': FieldValue.increment(1),
        if (user != null) 'uid': user.uid,
        if (user?.email != null) 'email': user!.email,
        if (user?.displayName != null) 'displayName': user!.displayName,
      };

      if (!snap.exists) {
        payload['firstOpenedAt'] = FieldValue.serverTimestamp();
      }
      await docRef.set(payload, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) debugPrint('Telemetry device open error: $e');
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      sendHeartbeat();
    });
  }

  Future<void> sendHeartbeat() async {
    if (!_firebaseReady) return;
    final id = _installId;
    if (id != null) {
      try {
        await _db.collection('app_installs').doc(id).set({
          'isOpen': true,
          'lastActiveAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        await _db.collection('users').doc(user.uid).set({
          'isOnline': true,
          'lastActiveAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  Future<void> onAppLifecycleChanged(
    bool isForeground, {
    bool isResume = false,
  }) async {
    if (!_firebaseReady) return;
    if (isForeground) {
      await _recordDeviceOpen(incrementOpen: isResume);
      _startHeartbeat();
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await _db.collection('users').doc(user.uid).set({
            'isOnline': true,
            'lastActiveAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }
    } else {
      _heartbeatTimer?.cancel();
      final id = _installId;
      if (id != null) {
        try {
          await _db.collection('app_installs').doc(id).set({
            'isOpen': false,
            'lastActiveAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await _db.collection('users').doc(user.uid).set({
            'isOnline': false,
            'lastActiveAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }
    }
  }

  /// Records/updates the user profile in `users/{uid}` on sign-in or session restore.
  Future<void> recordUserSignIn(
    User user, {
    required bool isInteractiveSignIn,
  }) async {
    if (!_firebaseReady) return;
    try {
      final id = await _getOrCreateInstallId();
      if (_appVersion == '1.0.0') await _loadAppMetadata();

      final userRef = _db.collection('users').doc(user.uid);
      final snap = await userRef.get();
      final existing = snap.data();

      final providers = user.providerData.map((p) => p.providerId).toList();
      final Map<String, dynamic> data = {
        'uid': user.uid,
        'email': user.email,
        'displayName': user.displayName ?? 'Player',
        'photoURL': user.photoURL,
        'providers': providers,
        'isOnline': true,
        'lastActiveAt': FieldValue.serverTimestamp(),
        'lastAppId': _appId,
        'lastAppVersion': _appVersion,
        'lastDevicePlatform': _platform,
        'deviceIds': FieldValue.arrayUnion([id]),
      };

      if (!snap.exists || existing?['firstSignedInAt'] == null) {
        final createdAt = user.metadata.creationTime;
        data['firstSignedInAt'] = createdAt != null
            ? Timestamp.fromDate(createdAt)
            : FieldValue.serverTimestamp();
      }

      if (isInteractiveSignIn || existing?['lastSignedInAt'] == null) {
        final lastSignIn = user.metadata.lastSignInTime;
        data['lastSignedInAt'] = isInteractiveSignIn || lastSignIn == null
            ? FieldValue.serverTimestamp()
            : Timestamp.fromDate(lastSignIn);
      }

      await userRef.set(data, SetOptions(merge: true));

      await _db.collection('app_installs').doc(id).set({
        'uid': user.uid,
        'email': user.email,
        'displayName': user.displayName ?? 'Player',
        'lastActiveAt': FieldValue.serverTimestamp(),
        'isOpen': true,
      }, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) debugPrint('Telemetry sign-in record error: $e');
    }
  }

  /// Marks user offline before signing out.
  Future<void> recordUserSignOut(String? uid) async {
    if (!_firebaseReady || uid == null) return;
    try {
      await _db.collection('users').doc(uid).set({
        'isOnline': false,
        'lastActiveAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}

    final id = _installId;
    if (id != null) {
      try {
        await _db.collection('app_installs').doc(id).set({
          'uid': null,
          'email': null,
          'displayName': null,
          'lastActiveAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  /// Records when a user starts playing a mini-game.
  Future<void> recordGameStarted({
    required String gameId,
    String? uid,
  }) async {
    if (!_firebaseReady) return;
    final gameTitle = GameCatalog.titleForId(gameId);
    final effectiveUid = uid ?? FirebaseAuth.instance.currentUser?.uid;

    if (effectiveUid != null) {
      try {
        await _db.collection('users').doc(effectiveUid).set({
          'isOnline': true,
          'lastActiveAt': FieldValue.serverTimestamp(),
          'lastGamePlayed': gameId,
          'lastGameTitle': gameTitle,
          'lastGamePlayedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }

    final id = _installId;
    if (id != null) {
      try {
        await _db.collection('app_installs').doc(id).set({
          'lastGamePlayed': gameId,
          'lastGameTitle': gameTitle,
          'lastGamePlayedAt': FieldValue.serverTimestamp(),
          'lastActiveAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  /// Records completed match telemetry (last game, score, duration, play counts).
  Future<void> recordGameFinished({
    required String gameId,
    required int score,
    required int durationSec,
    String? uid,
  }) async {
    if (!_firebaseReady) return;
    final gameTitle = GameCatalog.titleForId(gameId);
    final effectiveUid = uid ?? FirebaseAuth.instance.currentUser?.uid;
    final safeDuration = durationSec.clamp(0, 86400);

    if (effectiveUid != null) {
      try {
        await _db.collection('users').doc(effectiveUid).set({
          'isOnline': true,
          'lastActiveAt': FieldValue.serverTimestamp(),
          'lastGamePlayed': gameId,
          'lastGameTitle': gameTitle,
          'lastGamePlayedAt': FieldValue.serverTimestamp(),
          'lastGameScore': score,
          'totalGamesPlayed': FieldValue.increment(1),
          'totalPlayTimeSec': FieldValue.increment(safeDuration),
          'gamePlayCounts': {gameId: FieldValue.increment(1)},
        }, SetOptions(merge: true));
      } catch (_) {}
    }

    final id = _installId;
    if (id != null) {
      try {
        await _db.collection('app_installs').doc(id).set({
          'lastGamePlayed': gameId,
          'lastGameTitle': gameTitle,
          'lastGamePlayedAt': FieldValue.serverTimestamp(),
          'lastActiveAt': FieldValue.serverTimestamp(),
          'totalGamesPlayed': FieldValue.increment(1),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  void dispose() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }
}
