import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import '../services/settings_manager.dart';

class AudioManager {
  static final AudioManager _instance = AudioManager._internal();
  factory AudioManager() => _instance;

  AudioManager._internal() {
    // Sync initial state from SettingsManager
    _isMusicEnabled = SettingsManager().isMusicEnabled;
    _isSfxEnabled = SettingsManager().isSfxEnabled;

    // Set global context to allow mixing (prevents one sound from cutting off another)
    try {
      AudioPlayer.global.setAudioContext(
        AudioContext(
          android: AudioContextAndroid(
            usageType: AndroidUsageType.game,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.ambient, // Ambient allows mixing
          ),
        ),
      ).catchError((_) {});
    } catch (_) {}

    // Pre-initialize a pool for SFX to prevent lags and memory leaks
    for (int i = 0; i < _poolSize; i++) {
      try {
        _sfxPool.add(AudioPlayer());
      } catch (_) {}
    }
  }

  final AudioPlayer _musicPlayer = AudioPlayer();
  final List<AudioPlayer> _sfxPool = [];
  final int _poolSize = 5; // Increased pool to handle faster games
  int _poolIndex = 0;

  String? _currentMusicFile;

  bool _isMusicEnabled = true;
  bool _isSfxEnabled = true;

  bool get isMusicEnabled => _isMusicEnabled;
  bool get isSfxEnabled => _isSfxEnabled;

  Future<void> playMusic(String fileName) async {
    // Safety check: if it's already playing, just ensure it's not paused
    try {
      if (_musicPlayer.state == PlayerState.playing &&
          _currentMusicFile == fileName) {
        return;
      }
      _currentMusicFile = fileName;
      if (!_isMusicEnabled) return;

      await _musicPlayer.setReleaseMode(ReleaseMode.loop);
      await _musicPlayer.play(AssetSource('audio/$fileName'));
    } catch (e) {
      if (kDebugMode) debugPrint("Error playing music: $e");
    }
  }

  Future<void> pauseMusic() async {
    try {
      await _musicPlayer.pause();
    } catch (_) {}
  }

  Future<void> resumeMusic() async {
    if (_isMusicEnabled && _currentMusicFile != null) {
      try {
        await _musicPlayer.resume();
      } catch (_) {}
    }
  }

  Future<void> stopMusic() async {
    try {
      await _musicPlayer.stop();
    } catch (_) {}
  }

  Future<void> playSfx(String fileName) async {
    if (!_isSfxEnabled || _sfxPool.isEmpty) return;

    try {
      // Pick next player in pool (Round-robin)
      final player = _sfxPool[_poolIndex];
      _poolIndex = (_poolIndex + 1) % _sfxPool.length;

      // Ensure we don't 'stack' too many async play calls on one player
      if (player.state == PlayerState.playing) {
        await player.stop();
      }

      await player.play(AssetSource('audio/$fileName'), volume: 0.5);
    } catch (e) {
      if (kDebugMode) debugPrint("Error playing SFX: $e");
    }
  }

  void toggleMusic(bool enabled) {
    _isMusicEnabled = enabled;
    if (!enabled) {
      stopMusic();
    } else if (_currentMusicFile != null) {
      playMusic(_currentMusicFile!);
    }
  }

  void toggleSfx(bool enabled) {
    _isSfxEnabled = enabled;
    if (!enabled) {
      // Immediately stop all active SFX in the pool
      for (var player in _sfxPool) {
        try {
          player.stop();
        } catch (_) {}
      }
    }
  }

  // Call this if needed for a full cleanup
  void dispose() {
    _musicPlayer.dispose();
    for (var player in _sfxPool) {
      player.dispose();
    }
  }
}
