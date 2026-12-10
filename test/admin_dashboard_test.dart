import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:neon_arcade_cyber_mini_games/screens/admin_dashboard.dart';
import 'package:neon_arcade_cyber_mini_games/screens/studio_home.dart';
import 'package:neon_arcade_cyber_mini_games/services/telemetry_service.dart';

class _FakeAdminActions implements AdminActions {
  final List<String> calls = [];

  @override
  Future<void> resetAllUserScores(String uid) async {
    calls.add('resetAll:$uid');
  }

  @override
  Future<void> resetUserGameScore(String uid, String gameId) async {
    calls.add('resetGame:$uid:$gameId');
  }

  @override
  Future<void> saveAdminNote(String uid, String note) async {
    calls.add('note:$uid:$note');
  }

  @override
  Future<void> setUserBanned(String uid, bool banned) async {
    calls.add('ban:$uid:$banned');
  }

  @override
  Future<void> updateStudioConfig({
    required String announcement,
    required bool maintenanceMode,
  }) async {
    calls.add('config:$maintenanceMode:$announcement');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AdminConfig & Telemetry helpers', () {
    test('isAdminEmail only matches modrn153@gmail.com case-insensitively', () {
      expect(AdminConfig.isAdminEmail('modrn153@gmail.com'), isTrue);
      expect(AdminConfig.isAdminEmail('  MODRN153@Gmail.COM '), isTrue);
      expect(AdminConfig.isAdminEmail('modrn153@yahoo.com'), isFalse);
      expect(AdminConfig.isAdminEmail('other@gmail.com'), isFalse);
      expect(AdminConfig.isAdminEmail(''), isFalse);
      expect(AdminConfig.isAdminEmail(null), isFalse);
    });

    test('isCurrentlyActive requires fresh heartbeat within 2 minutes', () {
      final now = DateTime(2026, 12, 10, 12, 0, 0);
      expect(
        AdminConfig.isCurrentlyActive(
          isOnlineFlag: true,
          lastActiveAt: now.subtract(const Duration(seconds: 40)),
          now: now,
        ),
        isTrue,
      );
      expect(
        AdminConfig.isCurrentlyActive(
          isOnlineFlag: true,
          lastActiveAt: now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        isFalse,
      );
      expect(
        AdminConfig.isCurrentlyActive(
          isOnlineFlag: false,
          lastActiveAt: now.subtract(const Duration(seconds: 5)),
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('AdminUserRecord & AdminAnalytics', () {
    test('mergeFromMaps merges users telemetry and legacy scores cleanly', () {
      final t1 = DateTime(2026, 12, 1, 9, 0);
      final t2 = DateTime(2026, 12, 10, 11, 59);

      final user = AdminUserRecord.mergeFromMaps(
        uid: 'u1',
        userMap: {
          'email': 'alice@gmail.com',
          'displayName': 'Alice',
          'firstSignedInAt': t1,
          'lastSignedInAt': t2,
          'lastActiveAt': t2,
          'isOnline': true,
          'lastGamePlayed': 'cyber_stack',
          'lastGameScore': 45,
          'totalGamesPlayed': 12,
          'totalPlayTimeSec': 540,
          'gamePlayCounts': {'cyber_stack': 8, 'hyper_tap': 4},
          'deviceIds': ['dev-1', 'dev-2'],
        },
        scoreMap: {
          'cyber_stack': 45,
          'hyper_tap': 120,
        },
      );

      expect(user.email, 'alice@gmail.com');
      expect(user.displayName, 'Alice');
      expect(user.firstSignedInAt, t1);
      expect(user.lastSignedInAt, t2);
      expect(user.resolvedLastGameTitle, 'Cyber Stack');
      expect(user.totalXp, 165);
      expect(user.deviceIds.length, 2);

      // Legacy user with only scores/{uid}
      final legacy = AdminUserRecord.mergeFromMaps(
        uid: 'u2',
        scoreMap: {
          'displayName': 'LegacyBob',
          'neon_gravity': 33,
          'last_updated': t1,
        },
      );
      expect(legacy.displayName, 'LegacyBob');
      expect(legacy.bestScores['neon_gravity'], 33);
      expect(legacy.firstSignedInAt, t1);
    });

    test('AdminAnalytics computes active users, devices by appId, and game stats', () {
      final now = DateTime(2026, 12, 10, 12, 0, 0);
      final users = [
        AdminUserRecord(
          uid: 'admin',
          email: AdminConfig.adminEmail,
          displayName: 'Admin',
          firstSignedInAt: now.subtract(const Duration(days: 10)),
          lastSignedInAt: now.subtract(const Duration(minutes: 2)),
          lastActiveAt: now.subtract(const Duration(seconds: 20)),
          isOnlineFlag: true,
          lastGamePlayed: 'cyber_stack',
          totalGamesPlayed: 5,
          totalPlayTimeSec: 300,
          gamePlayCounts: const {'cyber_stack': 5},
          bestScores: const {'cyber_stack': 50},
        ),
        AdminUserRecord(
          uid: 'player2',
          email: 'player2@gmail.com',
          displayName: 'Player Two',
          firstSignedInAt: now.subtract(const Duration(days: 3)),
          lastSignedInAt: now.subtract(const Duration(hours: 6)),
          lastActiveAt: now.subtract(const Duration(hours: 5)),
          isOnlineFlag: true, // stale online flag > 2 min -> NOT currently active
          lastGamePlayed: 'neon_snake',
          totalGamesPlayed: 7,
          totalPlayTimeSec: 420,
          gamePlayCounts: const {'neon_snake': 7},
          bestScores: const {'neon_snake': 80},
          isBanned: true,
        ),
      ];

      final devices = [
        AdminDeviceRecord(
          installId: 'dev-a',
          appId: 'com.neon.arcade.studio',
          appVersion: '1.0.1+9',
          platform: 'android',
          firstOpenedAt: now.subtract(const Duration(days: 5)),
          lastOpenedAt: now.subtract(const Duration(minutes: 1)),
          lastActiveAt: now.subtract(const Duration(seconds: 15)),
          isOpenFlag: true,
          openCount: 14,
        ),
        AdminDeviceRecord(
          installId: 'dev-b',
          appId: 'com.neon.arcade.studio',
          appVersion: '1.0.1+9',
          platform: 'android',
          firstOpenedAt: now.subtract(const Duration(days: 2)),
          lastOpenedAt: now.subtract(const Duration(hours: 4)),
          lastActiveAt: now.subtract(const Duration(hours: 4)),
          isOpenFlag: false,
          openCount: 3,
        ),
      ];

      final stats = AdminAnalytics.compute(
        users: users,
        devices: devices,
        primaryAppId: 'com.neon.arcade.studio',
        now: now,
      );

      expect(stats.totalUsers, 2);
      expect(stats.currentlyActiveUsers, 1);
      expect(stats.activeLast24hUsers, 2);
      expect(stats.bannedUsers, 1);
      expect(stats.totalDevicesInstalled, 2);
      expect(stats.devicesMatchingPrimaryAppId, 2);
      expect(stats.currentlyOpenDevices, 1);
      expect(stats.totalAppOpens, 17);
      expect(stats.totalMatchesPlayed, 12);
      expect(stats.totalPlayTimeSec, 720);
      expect(stats.gamePlayCounts['cyber_stack'], 5);
      expect(stats.gameTopScores['neon_snake'], 80);
    });
  });

  group('AdminDashboard widgets', () {
    testWidgets('AdminDashboardScreen denies access when unauthenticated',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: AdminDashboardScreen()),
      );
      await tester.pump();
      expect(find.text('ADMIN ACCESS RESTRICTED'), findsOneWidget);
    });

    testWidgets('StudioHomeScreen hides Admin button when not signed in as admin',
        (tester) async {
      tester.view.physicalSize = const Size(400, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: StudioHomeScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('ADMIN DASHBOARD'), findsNothing);
    });

    testWidgets(
        'AdminDashboardBody renders overview, users, devices, ranks & executes moderation',
        (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final actions = _FakeAdminActions();
      final data = AdminDashboardData(
        primaryAppId: 'com.neon.arcade.studio',
        firebaseAppId: '1:280328504204:android:test',
        config: const AdminStudioConfig(
          announcement: 'Double XP Weekend!',
          maintenanceMode: false,
        ),
        users: [
          AdminUserRecord(
            uid: 'uid-admin',
            email: 'modrn153@gmail.com',
            displayName: 'Studio Admin',
            firstSignedInAt: now.subtract(const Duration(days: 12)),
            lastSignedInAt: now.subtract(const Duration(minutes: 3)),
            lastActiveAt: now.subtract(const Duration(seconds: 20)),
            isOnlineFlag: true,
            lastGamePlayed: 'neon_gravity',
            lastGamePlayedAt: now.subtract(const Duration(minutes: 1)),
            lastGameScore: 64,
            totalGamesPlayed: 20,
            totalPlayTimeSec: 1200,
            gamePlayCounts: const {'neon_gravity': 20},
            bestScores: const {'neon_gravity': 64},
            deviceIds: const ['install-1'],
            lastDevicePlatform: 'android',
            lastAppVersion: '1.0.1+9',
          ),
          AdminUserRecord(
            uid: 'uid-alice',
            email: 'alice@gmail.com',
            displayName: 'AliceCyber',
            firstSignedInAt: now.subtract(const Duration(days: 4)),
            lastSignedInAt: now.subtract(const Duration(hours: 2)),
            lastActiveAt: now.subtract(const Duration(hours: 2)),
            isOnlineFlag: false,
            lastGamePlayed: 'cyber_stack',
            lastGamePlayedAt: now.subtract(const Duration(hours: 2)),
            lastGameScore: 31,
            totalGamesPlayed: 9,
            totalPlayTimeSec: 450,
            gamePlayCounts: const {'cyber_stack': 9},
            bestScores: const {'cyber_stack': 31},
            deviceIds: const ['install-2'],
            lastDevicePlatform: 'android',
            lastAppVersion: '1.0.1+9',
          ),
        ],
        devices: [
          AdminDeviceRecord(
            installId: 'install-1',
            appId: 'com.neon.arcade.studio',
            appVersion: '1.0.1+9',
            platform: 'android',
            firstOpenedAt: now.subtract(const Duration(days: 12)),
            lastOpenedAt: now.subtract(const Duration(minutes: 3)),
            lastActiveAt: now.subtract(const Duration(seconds: 20)),
            isOpenFlag: true,
            openCount: 18,
            uid: 'uid-admin',
            email: 'modrn153@gmail.com',
            displayName: 'Studio Admin',
            lastGameTitle: 'Neon Gravity',
          ),
          AdminDeviceRecord(
            installId: 'install-2',
            appId: 'com.neon.arcade.studio',
            appVersion: '1.0.1+9',
            platform: 'android',
            firstOpenedAt: now.subtract(const Duration(days: 4)),
            lastOpenedAt: now.subtract(const Duration(hours: 2)),
            lastActiveAt: now.subtract(const Duration(hours: 2)),
            isOpenFlag: false,
            openCount: 5,
            uid: 'uid-alice',
            email: 'alice@gmail.com',
            displayName: 'AliceCyber',
            lastGameTitle: 'Cyber Stack',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboardBody(
            adminEmail: 'modrn153@gmail.com',
            data: data,
            actions: actions,
          ),
        ),
      );
      await tester.pump();

      // Overview tab checks
      expect(find.text('ADMIN CONSOLE'), findsOneWidget);
      expect(find.text('modrn153@gmail.com'), findsOneWidget);
      expect(find.text('com.neon.arcade.studio'), findsOneWidget);
      expect(find.text('DEVICES INSTALLED'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Publish studio config action
      await tester.scrollUntilVisible(
        find.text('PUBLISH CONFIG'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('PUBLISH CONFIG'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PUBLISH CONFIG'));
      await tester.pump();
      expect(actions.calls, contains('config:false:Double XP Weekend!'));

      // Users tab checks
      await tester.tap(find.text('USERS'));
      await tester.pumpAndSettle();
      expect(find.text('Studio Admin'), findsOneWidget);
      expect(find.text('AliceCyber'), findsOneWidget);
      expect(find.text('ACTIVE NOW'), findsWidgets);
      expect(find.text('OFFLINE'), findsOneWidget);
      expect(find.textContaining('Last Game: Neon Gravity'), findsOneWidget);
      expect(find.textContaining('Last Game: Cyber Stack'), findsOneWidget);

      // Search filters to AliceCyber
      await tester.enterText(find.byType(TextField), 'alice');
      await tester.pump();
      expect(find.text('AliceCyber'), findsOneWidget);
      expect(find.text('Studio Admin'), findsNothing);

      // Open User Inspector for AliceCyber and toggle ban
      await tester.tap(find.text('AliceCyber'));
      await tester.pumpAndSettle();
      expect(find.text('ACCOUNT & ACTIVITY DETAILS'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('RESTRICT / BAN ACCOUNT'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('RESTRICT / BAN ACCOUNT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RESTRICT / BAN ACCOUNT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CONFIRM'));
      await tester.pumpAndSettle();
      expect(actions.calls, contains('ban:uid-alice:true'));

      // Devices tab checks
      await tester.tap(find.text('DEVICES'));
      await tester.pumpAndSettle();
      expect(find.text('App ID: com.neon.arcade.studio'), findsOneWidget);
      expect(find.text('OPEN NOW'), findsOneWidget);
      expect(find.text('CLOSED'), findsOneWidget);

      // Ranks tab checks
      await tester.tap(find.text('RANKS'));
      await tester.pumpAndSettle();
      expect(find.text('64'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
