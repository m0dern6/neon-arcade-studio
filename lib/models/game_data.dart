import 'package:flutter/material.dart';

enum MedalTier { none, bronze, silver, gold, cyber }

class GameInfo {
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final Color themeColor;
  final String category;

  const GameInfo({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.themeColor,
    this.category = 'Action',
  });
}

class GameCatalog {
  static const List<GameInfo> entries = [
    GameInfo(
      id: 'neon_gravity',
      title: 'Neon Gravity',
      description: 'Defy gravity in a high-speed neon runner.',
      icon: Icons.unfold_more_rounded,
      themeColor: Colors.cyanAccent,
      category: 'Action',
    ),
    GameInfo(
      id: 'orbital',
      title: 'Orbital Strike',
      description: 'Defend the core from circular threats.',
      icon: Icons.blur_circular_rounded,
      themeColor: Colors.pinkAccent,
      category: 'Action',
    ),
    GameInfo(
      id: 'pulse_dash',
      title: 'Cyber Slice',
      description: 'Slice the neon cores and avoid data bombs.',
      icon: Icons.content_cut_rounded,
      themeColor: Colors.cyanAccent,
      category: 'Reflex',
    ),
    GameInfo(
      id: 'cyber_stack',
      title: 'Cyber Stack',
      description: 'Stack the blocks with perfect precision.',
      icon: Icons.layers_rounded,
      themeColor: Colors.purpleAccent,
      category: 'Reflex',
    ),
    GameInfo(
      id: 'pixel_pong',
      title: 'Pixel Pong',
      description: 'Beat the AI paddle in neon-lit pong.',
      icon: Icons.sports_tennis_rounded,
      themeColor: Colors.yellowAccent,
      category: 'Classic',
    ),
    GameInfo(
      id: 'neon_snake',
      title: 'Neon Snake',
      description: 'Swipe to steer. Eat orbs, grow, survive.',
      icon: Icons.linear_scale_rounded,
      themeColor: Colors.limeAccent,
      category: 'Classic',
    ),
    GameInfo(
      id: 'pulse_runner',
      title: 'Pulse Runner',
      description: 'Tap to jump and outrun the neon storm.',
      icon: Icons.directions_run_rounded,
      themeColor: Colors.orangeAccent,
      category: 'Action',
    ),
    GameInfo(
      id: 'hyper_tap',
      title: 'Hyper Tap',
      description: 'Tap the shrinking circles before they vanish.',
      icon: Icons.touch_app_rounded,
      themeColor: Colors.amberAccent,
      category: 'Reflex',
    ),
    GameInfo(
      id: 'neon_bounce',
      title: 'Neon Bounce',
      description: 'Break every neon brick with your paddle.',
      icon: Icons.sports_basketball_rounded,
      themeColor: Colors.deepPurpleAccent,
      category: 'Classic',
    ),
  ];

  static final Map<String, GameInfo> byId = {
    for (final e in entries) e.id: e,
  };

  static GameInfo? findById(String? id) => id == null ? null : byId[id];

  static String titleForId(String? id) =>
      findById(id)?.title ?? (id ?? 'None yet');
}

class GameMetadata {
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final Color themeColor;
  final String category;
  final Widget gameWidget;

  GameMetadata({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.themeColor,
    this.category = 'Action',
    required this.gameWidget,
  });

  MedalTier getMedalTier(int bestScore) {
    if (bestScore <= 0) return MedalTier.none;
    if (bestScore < 20) return MedalTier.bronze;
    if (bestScore < 50) return MedalTier.silver;
    if (bestScore < 100) return MedalTier.gold;
    return MedalTier.cyber;
  }
}
