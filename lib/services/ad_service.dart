import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Non-intrusive ad slots supported by Neon Arcade Studio.
///
/// Full-screen formats (interstitial / app-open) are intentionally omitted
/// while building player trust.
enum AdPlacement {
  studioHome,
  settingsModal,
  gameTop,
  gameBottom,
  pauseMenuBottom,
}

/// Manages Google AdMob SDK initialization and production/test ad unit IDs.
class AdService {
  AdService._();
  static final AdService instance = AdService._();

  // Production AdMob IDs (Neon Arcade - Google Play).
  static const String androidProdAppId =
      'ca-app-pub-1602613381853693~9662828360';
  static const String androidProdBannerId =
      'ca-app-pub-1602613381853693/1247096385';
  static const String androidProdNativeId =
      'ca-app-pub-1602613381853693/9195924506';

  // Google-provided official test App IDs.
  static const String androidTestAppId =
      'ca-app-pub-3940256099942544~3347511713';
  static const String iosTestAppId =
      'ca-app-pub-3940256099942544~1458002511';

  // Google-provided official standard banner (320x50) test Ad Unit IDs.
  static const String androidTestBannerId =
      'ca-app-pub-3940256099942544/6300978111';
  static const String iosTestBannerId =
      'ca-app-pub-3940256099942544/2934735716';

  // Google-provided official anchored adaptive banner test Ad Unit IDs.
  static const String androidTestAdaptiveBannerId =
      'ca-app-pub-3940256099942544/9214589741';
  static const String iosTestAdaptiveBannerId =
      'ca-app-pub-3940256099942544/2435281174';

  // Google-provided official native advanced test Ad Unit IDs (for grid card).
  static const String androidTestNativeId =
      'ca-app-pub-3940256099942544/2247696110';
  static const String iosTestNativeId =
      'ca-app-pub-3940256099942544/3986624511';

  static const String gridNativeFactoryId = 'gridTileAd';

  static bool _testPlaceholderMode = false;
  static bool? _testUseProductionAdIdsOverride;

  /// Allows widget tests to render lightweight ad placeholders without
  /// invoking Android/iOS platform channels.
  @visibleForTesting
  static set testPlaceholderMode(bool value) => _testPlaceholderMode = value;

  /// Allows tests to verify production vs debug ad-unit ID resolution.
  @visibleForTesting
  static set testUseProductionAdIds(bool? value) =>
      _testUseProductionAdIdsOverride = value;

  /// True only during widget tests when [testPlaceholderMode] is enabled.
  bool get showTestPlaceholder => _isTestBinding && _testPlaceholderMode;

  /// Uses live AdMob Ad Unit IDs in release builds and Google test IDs in
  /// debug/profile builds so local testing stays policy-safe.
  bool get useProductionAdIds =>
      _testUseProductionAdIdsOverride ?? kReleaseMode;

  Future<bool>? _initFuture;
  bool _isInitialized = false;

  bool get isInitialized => _isInitialized;

  static bool get _isTestBinding =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  /// True only on Android/iOS runtimes outside automated Flutter widget tests.
  bool get isMobileAdsSupported {
    if (kIsWeb || _isTestBinding) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Whether [placement] uses full-width anchored adaptive sizing (~50-60dp)
  /// instead of fixed 320x50 sizing.
  bool usesAnchoredAdaptive(AdPlacement placement) => true;

  /// Resolves the Banner Ad Unit ID for the current platform and placement slot.
  /// Returns `null` on unsupported desktop/web targets.
  String? bannerAdUnitId(AdPlacement placement) {
    if (kIsWeb) return null;
    final adaptive = usesAnchoredAdaptive(placement);
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        if (useProductionAdIds) return androidProdBannerId;
        return adaptive ? androidTestAdaptiveBannerId : androidTestBannerId;
      case TargetPlatform.iOS:
        return adaptive ? iosTestAdaptiveBannerId : iosTestBannerId;
      default:
        return null;
    }
  }

  /// Resolves the Native Ad Unit ID for the grid tile on the current platform.
  String? nativeAdUnitId() {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return useProductionAdIds ? androidProdNativeId : androidTestNativeId;
      case TargetPlatform.iOS:
        return iosTestNativeId;
      default:
        return null;
    }
  }

  /// Resolves the Inline Adaptive Banner Ad Unit ID for grid fallback sizing.
  String? inlineAdaptiveAdUnitId() {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return useProductionAdIds
            ? androidProdBannerId
            : androidTestAdaptiveBannerId;
      case TargetPlatform.iOS:
        return iosTestAdaptiveBannerId;
      default:
        return null;
    }
  }

  /// Initializes Google Mobile Ads once safely without blocking app startup.
  Future<bool> ensureInitialized() {
    if (_isInitialized) return Future<bool>.value(true);
    if (!isMobileAdsSupported) return Future<bool>.value(false);
    return _initFuture ??= _initializeInternal();
  }

  Future<bool> _initializeInternal() async {
    try {
      await MobileAds.instance.initialize();
      _isInitialized = true;
      return true;
    } catch (e) {
      debugPrint('AdMob initialization skipped/failed: $e');
      _initFuture = null;
      return false;
    }
  }
}
