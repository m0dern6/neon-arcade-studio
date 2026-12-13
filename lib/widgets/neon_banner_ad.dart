import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_service.dart';

/// Compact banner widget for Neon Arcade Studio.
///
/// Uses slim full-width Anchored Adaptive banners (~50-60dp) on bottom docks
/// for higher eCPM, and fixed 320x50 banners on floating Start/Quick-Pause
/// slots, with zero top label bar and clean disposal during active play.
class NeonBannerAd extends StatefulWidget {
  final AdPlacement placement;
  final bool visible;
  final bool useSafeAreaBottom;
  final Color? backgroundColor;

  const NeonBannerAd({
    super.key,
    required this.placement,
    this.visible = true,
    this.useSafeAreaBottom = true,
    this.backgroundColor,
  });

  @override
  State<NeonBannerAd> createState() => _NeonBannerAdState();
}

class _NeonBannerAdState extends State<NeonBannerAd> {
  BannerAd? _bannerAd;
  BannerAd? _pendingAd;
  bool _isLoaded = false;
  bool _isLoading = false;
  int _loadRequestId = 0;
  int? _lastRequestedWidth;
  Orientation? _lastOrientation;

  bool get _isAnchoredAdaptive =>
      AdService.instance.usesAnchoredAdaptive(widget.placement);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLoadForCurrentMetrics();
  }

  @override
  void didUpdateWidget(covariant NeonBannerAd oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible) {
      if (oldWidget.visible || _bannerAd != null || _pendingAd != null) {
        _disposeBanner(notifyUi: false);
      }
      return;
    }

    if (!oldWidget.visible || widget.placement != oldWidget.placement) {
      _lastRequestedWidth = null;
      _lastOrientation = null;
      _maybeLoadForCurrentMetrics(forceReload: true);
    }
  }

  void _maybeLoadForCurrentMetrics({bool forceReload = false}) {
    if (!widget.visible ||
        AdService.instance.showTestPlaceholder ||
        !AdService.instance.isMobileAdsSupported) {
      return;
    }

    if (!_isAnchoredAdaptive) {
      if (!forceReload && (_bannerAd != null || _isLoading)) return;
      _loadBanner(width: 320, orientation: Orientation.portrait);
      return;
    }

    final size = MediaQuery.sizeOf(context);
    final orientation = MediaQuery.orientationOf(context);
    final width = size.width.truncate();
    if (width <= 0) return;

    final unchanged = !forceReload &&
        _lastRequestedWidth == width &&
        _lastOrientation == orientation &&
        (_bannerAd != null || _isLoading);
    if (unchanged) return;

    _loadBanner(width: width, orientation: orientation);
  }

  Future<void> _loadBanner({
    required int width,
    required Orientation orientation,
  }) async {
    final adUnitId = AdService.instance.bannerAdUnitId(widget.placement);
    if (adUnitId == null || width <= 0) return;

    final requestId = ++_loadRequestId;
    _isLoading = true;
    _lastRequestedWidth = width;
    _lastOrientation = orientation;
    _releaseActiveAdsDeferred();

    final initialized = await AdService.instance.ensureInitialized();
    if (!initialized ||
        !mounted ||
        !widget.visible ||
        requestId != _loadRequestId) {
      _isLoading = false;
      return;
    }

    AdSize adSize = AdSize.banner;
    if (_isAnchoredAdaptive) {
      // Standard anchored adaptive (~50-60dp slim) yields higher eCPM than
      // fixed 320x50 without the ~90-100dp height of the Large variant.
      // ignore: deprecated_member_use
      final adaptiveSize = await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
      if (!mounted || !widget.visible || requestId != _loadRequestId) {
        _isLoading = false;
        return;
      }
      if (adaptiveSize != null) {
        adSize = adaptiveSize;
      }
    }

    final banner = BannerAd(
      adUnitId: adUnitId,
      size: adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (_pendingAd == ad) {
            _pendingAd = null;
          }
          if (!mounted || !widget.visible || requestId != _loadRequestId) {
            ad.dispose();
            return;
          }
          setState(() {
            _bannerAd = ad as BannerAd;
            _isLoaded = true;
            _isLoading = false;
          });
        },
        onAdFailedToLoad: (ad, error) {
          if (_pendingAd == ad) {
            _pendingAd = null;
          }
          ad.dispose();
          if (!mounted || requestId != _loadRequestId) return;
          debugPrint(
            'AdMob banner (${widget.placement.name}) failed to load: '
            '${error.message} (code ${error.code})',
          );
          setState(() {
            _bannerAd = null;
            _isLoaded = false;
            _isLoading = false;
          });
        },
      ),
    );

    _pendingAd = banner;
    await banner.load();
  }

  void _releaseActiveAdsDeferred({bool notifyUi = true}) {
    final pending = _pendingAd;
    _pendingAd = null;
    final loaded = _bannerAd;
    _bannerAd = null;
    final hadLoaded = _isLoaded;
    _isLoaded = false;

    if (notifyUi && hadLoaded && mounted) {
      setState(() {});
    }

    // Defer native disposal past child AdWidget unmount so Android PlatformViews
    // never tear down before Flutter unmounts the view tree.
    if (pending != null || loaded != null) {
      Future<void>.microtask(() {
        pending?.dispose();
        if (loaded != null && loaded != pending) {
          loaded.dispose();
        }
      });
    }
  }

  void _disposeBanner({bool notifyUi = true}) {
    _loadRequestId++;
    _isLoading = false;
    _lastRequestedWidth = null;
    _lastOrientation = null;
    _releaseActiveAdsDeferred(notifyUi: notifyUi);
  }

  @override
  void dispose() {
    _disposeBanner(notifyUi: false);
    super.dispose();
  }

  Widget _wrapFrame({required Widget child}) {
    final Widget centered = Center(
      heightFactor: 1,
      child: child,
    );
    final Widget bounded = widget.useSafeAreaBottom
        ? SafeArea(top: false, child: centered)
        : centered;

    return Container(
      key: Key('neon_banner_ad_${widget.placement.name}'),
      width: double.infinity,
      color: widget.backgroundColor ?? Colors.transparent,
      child: bounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();

    if (AdService.instance.showTestPlaceholder) {
      final isAdaptive = _isAnchoredAdaptive;
      return _wrapFrame(
        child: Container(
          width: isAdaptive ? double.infinity : 320,
          height: isAdaptive ? 56 : 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF12123B),
            borderRadius: BorderRadius.circular(isAdaptive ? 0 : 8),
            border: Border.all(
              color: Colors.cyanAccent.withValues(alpha: 0.3),
            ),
          ),
          child: Text(
            isAdaptive ? 'TEST ADAPTIVE BANNER' : 'TEST AD 320x50',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
            ),
          ),
        ),
      );
    }

    final ad = _bannerAd;
    if (!_isLoaded || ad == null) return const SizedBox.shrink();

    return _wrapFrame(
      child: SizedBox(
        width: ad.size.width.toDouble(),
        height: ad.size.height.toDouble(),
        child: AdWidget(key: ObjectKey(ad), ad: ad),
      ),
    );
  }
}
