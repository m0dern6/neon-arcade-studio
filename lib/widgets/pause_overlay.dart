import 'package:flutter/material.dart';
import '../services/settings_manager.dart';

class PauseOverlay extends StatelessWidget {
  final VoidCallback onResume;
  final VoidCallback onHome;
  final VoidCallback onToggleMusic;
  final VoidCallback onToggleSfx;
  final VoidCallback onToggleGraphics;
  final VoidCallback? onToggleHaptics;
  final bool isMusicEnabled;
  final bool isSfxEnabled;
  final bool isHapticsEnabled;
  final GraphicsQuality graphicsQuality;

  const PauseOverlay({
    super.key,
    required this.onResume,
    required this.onHome,
    required this.onToggleMusic,
    required this.onToggleSfx,
    required this.onToggleGraphics,
    this.onToggleHaptics,
    required this.isMusicEnabled,
    required this.isSfxEnabled,
    this.isHapticsEnabled = true,
    required this.graphicsQuality,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.8),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            decoration: BoxDecoration(
              color: const Color(0xFF13133A).withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Colors.cyanAccent.withValues(alpha: 0.5),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.cyanAccent.withValues(alpha: 0.25),
                  blurRadius: 24,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'PAUSED',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                    shadows: [
                      Shadow(color: Colors.cyanAccent, blurRadius: 10),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                _MenuButton(
                  label: 'RESUME',
                  icon: Icons.play_arrow_rounded,
                  color: Colors.cyanAccent,
                  onPressed: () {
                    SettingsManager().triggerLightHaptic();
                    onResume();
                  },
                ),
                const SizedBox(height: 10),
                _MenuButton(
                  label: isMusicEnabled ? 'MUSIC: ON' : 'MUSIC: OFF',
                  icon: isMusicEnabled ? Icons.music_note_rounded : Icons.music_off_rounded,
                  color: Colors.pinkAccent,
                  onPressed: () {
                    SettingsManager().triggerLightHaptic();
                    onToggleMusic();
                  },
                ),
                const SizedBox(height: 10),
                _MenuButton(
                  label: isSfxEnabled ? 'SFX: ON' : 'SFX: OFF',
                  icon: isSfxEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                  color: Colors.purpleAccent,
                  onPressed: () {
                    SettingsManager().triggerLightHaptic();
                    onToggleSfx();
                  },
                ),
                if (onToggleHaptics != null) ...[
                  const SizedBox(height: 10),
                  _MenuButton(
                    label: isHapticsEnabled ? 'HAPTICS: ON' : 'HAPTICS: OFF',
                    icon: isHapticsEnabled ? Icons.vibration_rounded : Icons.smartphone_rounded,
                    color: Colors.tealAccent,
                    onPressed: () {
                      SettingsManager().triggerLightHaptic();
                      onToggleHaptics!();
                    },
                  ),
                ],
                const SizedBox(height: 10),
                _MenuButton(
                  label: 'GFX: ${graphicsQuality.name.toUpperCase()}',
                  icon: Icons.speed_rounded,
                  color: Colors.orangeAccent,
                  onPressed: () {
                    SettingsManager().triggerLightHaptic();
                    onToggleGraphics();
                  },
                ),
                const SizedBox(height: 10),
                _MenuButton(
                  label: 'EXIT TO STUDIO',
                  icon: Icons.exit_to_app_rounded,
                  color: Colors.amberAccent,
                  onPressed: () {
                    SettingsManager().triggerLightHaptic();
                    onHome();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  const _MenuButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        splashColor: color.withValues(alpha: 0.3),
        highlightColor: color.withValues(alpha: 0.15),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: color.withValues(alpha: 0.12),
            border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
