import 'package:flutter/material.dart';

/// Chess.com-style move classifications layered over Lichess engine evaluations.
enum MoveClassification {
  brilliant('!!', 'Brilliant', Color(0xFF1BACA6)),
  great('!', 'Great', Color(0xFF5C8BB0)),
  best('★', 'Best', Color(0xFF81B64C)),
  excellent('✓', 'Excellent', Color(0xFF96BC4B)),
  good('·', 'Good', Color(0xFFA3B86C)),
  book('📖', 'Book', Color(0xFFA88764)),
  inaccuracy('?!', 'Inaccuracy', Color(0xFFF7C045)),
  mistake('?', 'Mistake', Color(0xFFE58F2A)),
  miss('⊗', 'Miss', Color(0xFFEE6B5B)),
  blunder('??', 'Blunder', Color(0xFFCA3431));

  const MoveClassification(this.glyph, this.label, this.color);

  final String glyph;
  final String label;
  final Color color;
}

class MoveReviewEntry {
  const MoveReviewEntry({
    required this.ply,
    required this.san,
    required this.classification,
    required this.evalBefore,
    required this.evalAfter,
    required this.winProbLoss,
    required this.coachLine,
    this.bestSan,
    this.isSacrifice = false,
  });

  final int ply;
  final String san;
  final MoveClassification classification;
  final double evalBefore;
  final double evalAfter;
  final double winProbLoss;
  final String coachLine;
  final String? bestSan;
  final bool isSacrifice;
}

/// Computes Chess.com-style classification from centipawn win-probability drop.
MoveClassification classifyMove({
  required double winProbLoss,
  required bool isBookMove,
  required bool isBestMove,
  required bool isOnlyGoodMove,
  required bool isSoundSacrifice,
  required bool opponentBlunderedBefore,
}) {
  if (isBookMove) return MoveClassification.book;
  if (isSoundSacrifice && winProbLoss <= 0.04) return MoveClassification.brilliant;
  if (isOnlyGoodMove && isBestMove) return MoveClassification.great;
  if (isBestMove || winProbLoss <= 0.01) return MoveClassification.best;
  if (winProbLoss <= 0.03) return MoveClassification.excellent;
  if (winProbLoss <= 0.06) return MoveClassification.good;
  if (opponentBlunderedBefore && winProbLoss > 0.14) return MoveClassification.miss;
  if (winProbLoss <= 0.11) return MoveClassification.inaccuracy;
  if (winProbLoss <= 0.20) return MoveClassification.mistake;
  return MoveClassification.blunder;
}
