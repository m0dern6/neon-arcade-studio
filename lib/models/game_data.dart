import 'package:flutter/material.dart';

enum MedalTier { none, bronze, silver, gold, cyber }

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
