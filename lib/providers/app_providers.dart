import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/settings_manager.dart';
import '../game/audio_manager.dart';

// ---------------------------------------------------------------------------
// Graphics quality provider
// Backed by SettingsManager so changes are persisted automatically.
// ---------------------------------------------------------------------------

class GraphicsQualityNotifier extends Notifier<GraphicsQuality> {
  @override
  GraphicsQuality build() => SettingsManager().graphicsQuality;

  void cycle() {
    final next = GraphicsQuality.values[(state.index + 1) % GraphicsQuality.values.length];
    state = next;
    SettingsManager().setGraphicsQuality(next);
  }

  void set(GraphicsQuality quality) {
    if (state == quality) return;
    state = quality;
    SettingsManager().setGraphicsQuality(quality);
  }
}

final graphicsQualityProvider =
    NotifierProvider<GraphicsQualityNotifier, GraphicsQuality>(
  GraphicsQualityNotifier.new,
);

// ---------------------------------------------------------------------------
// Audio state providers (backed by SettingsManager and AudioManager)
// ---------------------------------------------------------------------------

class MusicEnabledNotifier extends StateNotifier<bool> {
  MusicEnabledNotifier() : super(SettingsManager().isMusicEnabled);

  void toggle() {
    final next = !state;
    state = next;
    SettingsManager().setMusicEnabled(next);
    AudioManager().toggleMusic(next);
  }

  void set(bool value) {
    if (state == value) return;
    state = value;
    SettingsManager().setMusicEnabled(value);
    AudioManager().toggleMusic(value);
  }
}

final musicEnabledProvider = StateNotifierProvider<MusicEnabledNotifier, bool>(
  (ref) => MusicEnabledNotifier(),
);

class SfxEnabledNotifier extends StateNotifier<bool> {
  SfxEnabledNotifier() : super(SettingsManager().isSfxEnabled);

  void toggle() {
    final next = !state;
    state = next;
    SettingsManager().setSfxEnabled(next);
    AudioManager().toggleSfx(next);
  }

  void set(bool value) {
    if (state == value) return;
    state = value;
    SettingsManager().setSfxEnabled(value);
    AudioManager().toggleSfx(value);
  }
}

final sfxEnabledProvider = StateNotifierProvider<SfxEnabledNotifier, bool>(
  (ref) => SfxEnabledNotifier(),
);

// ---------------------------------------------------------------------------
// Haptics provider (backed by SettingsManager)
// ---------------------------------------------------------------------------

class HapticsEnabledNotifier extends StateNotifier<bool> {
  HapticsEnabledNotifier() : super(SettingsManager().isHapticsEnabled);

  void toggle() {
    final next = !state;
    state = next;
    SettingsManager().setHapticsEnabled(next);
    if (next) {
      SettingsManager().triggerLightHaptic();
    }
  }

  void set(bool value) {
    if (state == value) return;
    state = value;
    SettingsManager().setHapticsEnabled(value);
    if (value) {
      SettingsManager().triggerLightHaptic();
    }
  }
}

final hapticsEnabledProvider = StateNotifierProvider<HapticsEnabledNotifier, bool>(
  (ref) => HapticsEnabledNotifier(),
);
