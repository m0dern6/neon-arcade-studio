import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_service.dart';

/// Grid-tile ad card matching the exact dimensions and neon border of GameCard
/// at the end of the Studio Home grid.
///
/// Attempts an AdMob Native Ad first via the custom `gridTileAd` layout and
/// falls back cleanly to a tile-sized Inline Adaptive Banner if Native returns
/// a transient or device-specific error.
class NeonGridNativeAd extends StatefulWidget {
  const NeonGridNativeAd({super.key});

  @override
  State<NeonGridNativeAd> createState() => _NeonGridNativeAdState();
}

class _NeonGridNativeAdState extends State<NeonGridNativeAd>
    with AutomaticKeepAliveClientMixin {
  NativeAd? _nativeAd;
  NativeAd? _pendingNativeAd;
  BannerAd? _fallbackBannerAd;
  BannerAd? _pendingBannerAd;
  AdSize? _fallbackBannerSize;

  bool _isNativeLoaded = false;
  bool _isBannerLoaded = false;
  bool _loadStarted = false;
  bool _loadFailed = false;
  int _loadRequestId = 0;

  void _ensureStarted(BoxConstraints constraints) {
    if (_loadStarted ||
        AdService.instance.showTestPlaceholder ||
        !AdService.instance.isMobileAdsSupported) {
      return;
    }
    final width = constraints.maxWidth.truncate();
    final height = constraints.maxHeight.truncate();
    if (width <= 0 || height <= 0) return;

    _loadStarted = true;
    _loadNativeAd(tileWidth: width, tileHeight: height);
  }

  Future<void> _loadNativeAd({
    required int tileWidth,
    required int tileHeight,
  }) async {
    final adUnitId = AdService.instance.nativeAdUnitId();
    if (adUnitId == null) {
      await _loadInlineAdaptiveFallback(
        tileWidth: tileWidth,
        tileHeight: tileHeight,
      );
      return;
    }

    final requestId = ++_loadRequestId;
    final initialized = await AdService.instance.ensureInitialized();
    if (!initialized || !mounted || requestId != _loadRequestId) {
      return;
    }

    final nativeAd = NativeAd(
      adUnitId: adUnitId,
      factoryId: AdService.gridNativeFactoryId,
      request: const AdRequest(),
      nativeAdOptions: NativeAdOptions(
        adChoicesPlacement: AdChoicesPlacement.topRightCorner,
        mediaAspectRatio: MediaAspectRatio.landscape,
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (_pendingNativeAd == ad) {
            _pendingNativeAd = null;
          }
          if (!mounted || requestId != _loadRequestId) {
            ad.dispose();
            return;
          }
          setState(() {
            _nativeAd = ad as NativeAd;
            _isNativeLoaded = true;
            _loadFailed = false;
          });
        },
        onAdFailedToLoad: (ad, error) {
          if (_pendingNativeAd == ad) {
            _pendingNativeAd = null;
          }
          ad.dispose();
          if (!mounted || requestId != _loadRequestId) return;
          debugPrint(
            'AdMob grid native ad failed to load: '
            '${error.message} (code ${error.code}); trying inline fallback.',
          );
          _loadInlineAdaptiveFallback(
            tileWidth: tileWidth,
            tileHeight: tileHeight,
          );
        },
      ),
    );

    _pendingNativeAd = nativeAd;
    await nativeAd.load();
  }

  Future<void> _loadInlineAdaptiveFallback({
    required int tileWidth,
    required int tileHeight,
  }) async {
    final adUnitId = AdService.instance.inlineAdaptiveAdUnitId();
    if (adUnitId == null || tileWidth <= 0 || tileHeight <= 0) {
      if (mounted) setState(() => _loadFailed = true);
      return;
    }

    final requestId = ++_loadRequestId;
    final inlineSize = AdSize.getInlineAdaptiveBannerAdSize(
      tileWidth,
      tileHeight,
    );

    final banner = BannerAd(
      adUnitId: adUnitId,
      size: inlineSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) async {
          if (_pendingBannerAd == ad) {
            _pendingBannerAd = null;
          }
          final loadedBanner = ad as BannerAd;
          final platformSize = await loadedBanner.getPlatformAdSize();
          if (!mounted || requestId != _loadRequestId || platformSize == null) {
            loadedBanner.dispose();
            return;
          }
          setState(() {
            _fallbackBannerAd = loadedBanner;
            _fallbackBannerSize = platformSize;
            _isBannerLoaded = true;
            _loadFailed = false;
          });
        },
        onAdFailedToLoad: (ad, error) {
          if (_pendingBannerAd == ad) {
            _pendingBannerAd = null;
          }
          ad.dispose();
          if (!mounted || requestId != _loadRequestId) return;
          debugPrint(
            'AdMob grid inline banner fallback failed: '
            '${error.message} (code ${error.code})',
          );
          setState(() {
            _fallbackBannerAd = null;
            _isBannerLoaded = false;
            _loadFailed = true;
          });
        },
      ),
    );

    _pendingBannerAd = banner;
    await banner.load();
  }

  @override
  void dispose() {
    _loadRequestId++;
    final pendingNative = _pendingNativeAd;
    _pendingNativeAd = null;
    final loadedNative = _nativeAd;
    _nativeAd = null;
    final pendingBanner = _pendingBannerAd;
    _pendingBannerAd = null;
    final loadedBanner = _fallbackBannerAd;
    _fallbackBannerAd = null;

    Future<void>.microtask(() {
      pendingNative?.dispose();
      if (loadedNative != null && loadedNative != pendingNative) {
        loadedNative.dispose();
      }
      pendingBanner?.dispose();
      if (loadedBanner != null && loadedBanner != pendingBanner) {
        loadedBanner.dispose();
      }
    });
    super.dispose();
  }

  Widget _buildCardShell({required Widget child}) {
    return Container(
      key: const Key('neon_grid_native_ad'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.black.withValues(alpha: 0.5),
        border: Border.all(
          color: Colors.cyanAccent.withValues(alpha: 0.45),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.cyanAccent.withValues(alpha: 0.12),
            blurRadius: 15,
            spreadRadius: 1,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (AdService.instance.showTestPlaceholder) {
      return _buildCardShell(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.cyanAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.campaign_rounded,
                      color: Colors.cyanAccent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.cyanAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: Colors.cyanAccent.withValues(alpha: 0.5),
                      ),
                    ),
                    child: const Text(
                      'AD',
                      style: TextStyle(
                        color: Colors.cyanAccent,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const Text(
                'FEATURED AD',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.cyanAccent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.cyanAccent.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text(
                  'OPEN',
                  style: TextStyle(
                    color: Colors.cyanAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        _ensureStarted(constraints);

        final nativeAd = _nativeAd;
        if (_isNativeLoaded && nativeAd != null) {
          return ClipRRect(
            key: const Key('neon_grid_native_ad'),
            borderRadius: BorderRadius.circular(20),
            child: AdWidget(key: ObjectKey(nativeAd), ad: nativeAd),
          );
        }

        final fallbackBanner = _fallbackBannerAd;
        final fallbackSize = _fallbackBannerSize;
        if (_isBannerLoaded &&
            fallbackBanner != null &&
            fallbackSize != null) {
          return _buildCardShell(
            child: Center(
              child: SizedBox(
                width: fallbackSize.width
                    .toDouble()
                    .clamp(0.0, constraints.maxWidth),
                height: fallbackSize.height
                    .toDouble()
                    .clamp(0.0, constraints.maxHeight),
                child: AdWidget(
                  key: ObjectKey(fallbackBanner),
                  ad: fallbackBanner,
                ),
              ),
            ),
          );
        }

        if (_loadFailed || !AdService.instance.isMobileAdsSupported) {
          return const SizedBox.shrink();
        }

        return _buildCardShell(
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.cyanAccent.withValues(alpha: 0.4),
              ),
            ),
          ),
        );
      },
    );
  }
}
