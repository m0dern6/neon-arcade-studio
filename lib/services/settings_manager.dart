import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GraphicsQuality { low, medium, high }

class SettingsManager {
  static final SettingsManager _instance = SettingsManager._internal();
  factory SettingsManager() => _instance;

  SettingsManager._internal();

  static const String _keyGraphicsQuality = 'graphics_quality';
  static const String _keyMusicEnabled = 'music_enabled';
  static const String _keySfxEnabled = 'sfx_enabled';
  static const String _keyHapticsEnabled = 'haptics_enabled';

  // Default to low until init() completes; also acts as a safe fallback for
  // any synchronous access that might happen before the async init finishes.
  GraphicsQuality _graphicsQuality = GraphicsQuality.low;
  bool _isMusicEnabled = true;
  bool _isSfxEnabled = true;
  bool _isHapticsEnabled = true;

  GraphicsQuality get graphicsQuality => _graphicsQuality;
  bool get isMusicEnabled => _isMusicEnabled;
  bool get isSfxEnabled => _isSfxEnabled;
  bool get isHapticsEnabled => _isHapticsEnabled;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    // Graphics Quality
    if (!prefs.containsKey(_keyGraphicsQuality)) {
      _graphicsQuality = _detectDefaultQuality();
      await prefs.setInt(_keyGraphicsQuality, _graphicsQuality.index);
    } else {
      final qualityIndex = prefs.getInt(_keyGraphicsQuality) ?? GraphicsQuality.low.index;
      _graphicsQuality = GraphicsQuality.values[qualityIndex.clamp(0, GraphicsQuality.values.length - 1)];
    }

    // Music
    _isMusicEnabled = prefs.getBool(_keyMusicEnabled) ?? true;

    // SFX
    _isSfxEnabled = prefs.getBool(_keySfxEnabled) ?? true;

    // Haptics
    _isHapticsEnabled = prefs.getBool(_keyHapticsEnabled) ?? true;
  }

  Future<void> setGraphicsQuality(GraphicsQuality quality) async {
    _graphicsQuality = quality;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyGraphicsQuality, quality.index);
  }

  Future<void> setMusicEnabled(bool enabled) async {
    _isMusicEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyMusicEnabled, enabled);
  }

  Future<void> setSfxEnabled(bool enabled) async {
    _isSfxEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySfxEnabled, enabled);
  }

  Future<void> setHapticsEnabled(bool enabled) async {
    _isHapticsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHapticsEnabled, enabled);
  }

  // --- Haptic Feedback Helpers ---
  void triggerLightHaptic() {
    if (!_isHapticsEnabled) return;
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
  }

  void triggerMediumHaptic() {
    if (!_isHapticsEnabled) return;
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  void triggerHeavyHaptic() {
    if (!_isHapticsEnabled) return;
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  void triggerSelectionHaptic() {
    if (!_isHapticsEnabled) return;
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
  }

  void triggerVibrate() {
    if (!_isHapticsEnabled) return;
    try {
      HapticFeedback.vibrate();
    } catch (_) {}
  }

  /// Returns a safe default based on the platform.
  /// On Android (the most common low-end target), we default to [GraphicsQuality.low]
  /// to ensure smooth gameplay on devices like the Samsung Galaxy A20.
  /// Users can always raise the quality through the in-game pause menu.
  static GraphicsQuality _detectDefaultQuality() {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        return GraphicsQuality.low;
      }
    } catch (_) {
      // Ignore; keep low as a safe default.
    }
    return GraphicsQuality.medium;
  }
}
