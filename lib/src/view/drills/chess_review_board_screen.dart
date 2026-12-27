import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lichess_mobile/src/model/common/chess.dart';
import 'package:lichess_mobile/src/model/settings/board_preferences.dart';
import 'package:lichess_mobile/src/service/move_feedback.dart';
import 'package:lichess_mobile/src/service/opening_service.dart';
import 'package:lichess_mobile/src/service/sound_service.dart';
import 'package:lichess_mobile/src/styles/styles.dart';
import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/utils/studio_store.dart';
import 'package:lichess_mobile/src/utils/voice_coach.dart';
import 'package:lichess_mobile/src/view/drills/coach_mode_screen.dart';
import 'package:lichess_mobile/src/view/settings/piece_set_screen.dart';
import 'package:lichess_mobile/src/widgets/board.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';

enum ReviewMoveType {
  brilliant('Brilliant', '!!', Color(0xFF1BADA6), Icons.auto_awesome),
  great('Great', '!', Color(0xFF5B8BBF), Icons.priority_high_rounded),
  best('Best', '★', Color(0xFF629924), Icons.star_rounded),
  excellent('Excellent', '✓', Color(0xFF7CB342), Icons.thumb_up_alt_rounded),
  good('Good', '●', Color(0xFF95A87A), Icons.check_rounded),
  book('Book', 'B', Color(0xFFA88865), Icons.menu_book_rounded),
  inaccuracy('Inaccuracy', '?!', Color(0xFFE5A93B), Icons.help_outline_rounded),
  mistake('Mistake', '?', Color(0xFFE58F2A), Icons.question_mark_rounded),
  miss('Miss', '✕', Color(0xFFCA6B34), Icons.close_rounded),
  blunder('Blunder', '??', Color(0xFFCA3431), Icons.warning_amber_rounded);

  const ReviewMoveType(this.label, this.symbol, this.color, this.icon);
  final String label;
  final String symbol;
  final Color color;
  final IconData icon;
}

class _ReviewPly {
  const _ReviewPly({
    required this.plyIndex, // 0-based move index
    required this.before,
    required this.after,
    required this.move,
    required this.san,
    required this.type,
    required this.evalWhiteCp,
    required this.bestMove,
    required this.bestSan,
    required this.dropCp,
    required this.openingLabel,
    required this.explanation,
    required this.highlights,
  });

  final int plyIndex;
  final Position before;
  final Position after;
  final NormalMove move;
  final String san;
  final ReviewMoveType type;
  final int evalWhiteCp;
  final NormalMove? bestMove;
  final String? bestSan;
  final int dropCp;
  final String openingLabel;
  final String explanation;
  final Set<Shape> highlights;
}

/// Chess.com-style Animated Game Review Board powered by official chessground!
/// Features:
/// - Pop-in animated on-board move badge anchored right on the destination square
/// - Animated vertical Evaluation Bar + accuracy % breakdown for White & Black
/// - Previous / Next / Start / End / Auto-Play buttons + Move Scrubber Slider
/// - Warm Dr. Wolf-style offline explanations + square control / defense highlights
/// - Key Moments chips + Retry Mistake mode directly on the board
class ChessReviewBoardScreen extends ConsumerStatefulWidget {
  const ChessReviewBoardScreen({
    required this.whiteName,
    required this.blackName,
    required this.resultLabel,
    required this.openingName,
    required this.userSide,
    required this.sanMoves,
    this.platformLabel = 'Game',
    super.key,
  });

  final String whiteName;
  final String blackName;
  final String resultLabel;
  final String openingName;
  final Side userSide;
  final List<String> sanMoves;
  final String platformLabel;

  static Route<dynamic> buildRoute({
    required String whiteName,
    required String blackName,
    required String resultLabel,
    required String openingName,
    required Side userSide,
    required List<String> sanMoves,
    String platformLabel = 'Game',
  }) {
    return buildScreenRoute(
      screen: ChessReviewBoardScreen(
        whiteName: whiteName,
        blackName: blackName,
        resultLabel: resultLabel,
        openingName: openingName,
        userSide: userSide,
        sanMoves: sanMoves,
        platformLabel: platformLabel,
      ),
    );
  }

  @override
  ConsumerState<ChessReviewBoardScreen> createState() => _ChessReviewBoardScreenState();
}

class _ChessReviewBoardScreenState extends ConsumerState<ChessReviewBoardScreen>
    with SingleTickerProviderStateMixin {
  ChessboardController? _controller;
  late final AnimationController _badgeAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );

  bool _analyzing = true;
  double _progress = 0;
  List<_ReviewPly> _plies = const [];
  int _cursor = -1; // -1 = initial position, 0.._plies.length-1 = after ply
  Side _orientation = Side.white;
  bool _showEvalBar = true;
  bool _showBadges = true;
  bool _autoPlaying = false;
  bool _voiceOn = false;
  bool _retryMode = false;
  String _retryFeedback = '';
  Timer? _autoTimer;

  int _whiteAccuracy = 80;
  int _blackAccuracy = 80;

  @override
  void initState() {
    super.initState();
    _orientation = widget.userSide;
    _loadPrefsAndAnalyze();
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _badgeAnim.dispose();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _loadPrefsAndAnalyze() async {
    final evalOn = await StudioStore.getReviewShowEvalBar();
    final badgesOn = await StudioStore.getReviewShowMoveBadges();
    if (mounted) {
      setState(() {
        _showEvalBar = evalOn;
        _showBadges = badgesOn;
      });
    }
    await _runOfflineReview();
  }

  // ---- Fast Offline Chess.com-style Evaluator & Move Classifier ----

  static int _roleValue(Role r) {
    switch (r) {
      case Role.pawn:
        return 100;
      case Role.knight:
        return 320;
      case Role.bishop:
        return 330;
      case Role.rook:
        return 500;
      case Role.queen:
        return 900;
      case Role.king:
        return 0;
    }
  }

  static String _roleName(Role r) {
    switch (r) {
      case Role.pawn:
        return 'pawn';
      case Role.knight:
        return 'knight';
      case Role.bishop:
        return 'bishop';
      case Role.rook:
        return 'rook';
      case Role.queen:
        return 'queen';
      case Role.king:
        return 'king';
    }
  }

  static int _fileOf(Square sq) => sq.name.codeUnitAt(0) - 97;
  static int _rankOf(Square sq) => sq.name.codeUnitAt(1) - 49;

  static int _evaluate(Position pos) {
    if (pos.isCheckmate) return pos.turn == Side.white ? -30000 : 30000;
    if (pos.isStalemate || pos.isInsufficientMaterial) return 0;
    int score = 0;
    int nonPawn = 0;
    for (final sq in Square.values) {
      final p = pos.board.pieceAt(sq);
      if (p == null) continue;
      final base = _roleValue(p.role);
      if (p.role != Role.pawn && p.role != Role.king) nonPawn += base;
      final f = _fileOf(sq);
      final r = _rankOf(sq);
      final adv = p.color == Side.white ? r : 7 - r;
      final center = (f - 3.5).abs() + (r - 3.5).abs();
      int b = 0;
      switch (p.role) {
        case Role.pawn:
          b = adv * 8 + ((f == 3 || f == 4) && adv >= 2 ? 14 : 0);
        case Role.knight:
          b = ((4.5 - center) * 10).round();
        case Role.bishop:
          b = ((4.0 - center) * 6).round() + (adv >= 1 ? 8 : 0);
        case Role.rook:
          b = (adv == 6 ? 18 : 0) + ((f == 3 || f == 4) ? 6 : 0);
        case Role.queen:
          b = ((3.5 - center) * 2).round();
        case Role.king:
          b = nonPawn <= 2600
              ? ((4.0 - center) * 8).round()
              : (adv == 0 && (f <= 2 || f >= 6) ? 28 : -adv * 9);
      }
      final t = base + b;
      score += p.color == Side.white ? t : -t;
    }
    if (pos.isCheck) score += pos.turn == Side.white ? -15 : 15;
    return score;
  }

  static int _negamax(Position pos, int depth, int alpha, int beta) {
    if (pos.isCheckmate) return -30000 - depth;
    if (pos.isStalemate || pos.isInsufficientMaterial) return 0;
    if (depth == 0) {
      final raw = _evaluate(pos);
      return pos.turn == Side.white ? raw : -raw;
    }
    final moves = <NormalMove>[];
    for (final entry in pos.legalMoves.entries) {
      final isPawn = pos.board.roleAt(entry.key) == Role.pawn;
      for (final to in entry.value.squares) {
        final promo = isPawn &&
            ((pos.turn == Side.white && to.rank == Rank.eighth) ||
                (pos.turn == Side.black && to.rank == Rank.first));
        moves.add(NormalMove(from: entry.key, to: to, promotion: promo ? Role.queen : null));
      }
    }
    moves.sort((a, b) {
      final va = pos.board.pieceAt(a.to);
      final vb = pos.board.pieceAt(b.to);
      return (vb != null ? _roleValue(vb.role) : 0).compareTo(va != null ? _roleValue(va.role) : 0);
    });
    int best = -40000;
    final lim = math.min(moves.length, 22);
    for (int i = 0; i < lim; i++) {
      final v = -_negamax(pos.play(moves[i]), depth - 1, -beta, -alpha);
      if (v > best) best = v;
      if (v > alpha) alpha = v;
      if (alpha >= beta) break;
    }
    return best;
  }

  static (NormalMove?, int) _bestMoveFor(Position pos) {
    NormalMove? bestMv;
    int bestScore = -40000;
    for (final entry in pos.legalMoves.entries) {
      final isPawn = pos.board.roleAt(entry.key) == Role.pawn;
      for (final to in entry.value.squares) {
        final promo = isPawn &&
            ((pos.turn == Side.white && to.rank == Rank.eighth) ||
                (pos.turn == Side.black && to.rank == Rank.first));
        final mv = NormalMove(from: entry.key, to: to, promotion: promo ? Role.queen : null);
        final score = -_negamax(pos.play(mv), 1, -40000, 40000);
        if (score > bestScore) {
          bestScore = score;
          bestMv = mv;
        }
      }
    }
    return (bestMv, bestScore);
  }

  static int _accFromLoss(int avgLossCp) {
    // Smooth Chess.com-style expected points accuracy curve.
    final acc = 103.1668 * math.exp(-0.004354 * avgLossCp) - 3.1669;
    return acc.round().clamp(18, 99);
  }

  static Set<Shape> _buildHighlights({
    required Position before,
    required Position after,
    required NormalMove move,
    required NormalMove? bestMove,
    required ReviewMoveType type,
  }) {
    final shapes = <Shape>{};
    final movedNow = after.board.pieceAt(move.to);
    final mySide = before.turn;
    final oppSide = mySide.opposite;

    if (type == ReviewMoveType.blunder || type == ReviewMoveType.mistake || type == ReviewMoveType.miss) {
      shapes.add(Circle(color: type.color, orig: move.to));
      if (bestMove != null && (bestMove.from != move.from || bestMove.to != move.to)) {
        shapes.add(Arrow(color: ShapeColor.green.color, orig: bestMove.from, dest: bestMove.to));
      }
      return shapes;
    }

    // Highlight key center/attacked squares controlled by the moved piece!
    if (movedNow != null) {
      int added = 0;
      for (final sq in attacks(movedNow, move.to, after.board.occupied).squares) {
        final f = _fileOf(sq);
        final r = _rankOf(sq);
        final target = after.board.pieceAt(sq);
        if (target != null && target.color == oppSide) {
          shapes.add(Circle(color: ShapeColor.yellow.color, orig: sq));
          added++;
        } else if (f >= 2 && f <= 5 && r >= 2 && r <= 5 && added < 3) {
          shapes.add(Circle(color: ShapeColor.green.color, orig: sq));
          added++;
        }
        if (added >= 4) break;
      }
    }

    // Highlight a piece newly defended with a blue arrow!
    for (final sq in Square.values) {
      final ally = before.board.pieceAt(sq);
      if (ally == null || ally.color != mySide || ally.role == Role.king || sq == move.from) continue;
      final attackedBefore = before.board.attacksTo(sq, oppSide).squares.isNotEmpty;
      final defendedBefore = before.board.attacksTo(sq, mySide).squares.isNotEmpty;
      final defendedAfter = after.board.attacksTo(sq, mySide).squares.isNotEmpty;
      if (attackedBefore && !defendedBefore && defendedAfter) {
        shapes.add(Arrow(color: ShapeColor.blue.color, orig: move.to, dest: sq));
        break;
      }
    }
    return shapes;
  }

  static String _friendlyExplanation({
    required Position before,
    required Position after,
    required NormalMove move,
    required String san,
    required ReviewMoveType type,
    required String? bestSan,
    required int dropCp,
  }) {
    final mover = before.board.pieceAt(move.from);
    final victim = before.board.pieceAt(move.to);
    final mySide = before.turn;
    final oppSide = mySide.opposite;
    final isCastling = mover?.role == Role.king && (_fileOf(move.from) - _fileOf(move.to)).abs() == 2;
    final isAttacked = after.board.attacksTo(move.to, oppSide).squares.isNotEmpty;
    final isDefended = after.board.attacksTo(move.to, mySide).squares.isNotEmpty;

    if (after.isCheckmate) return 'Checkmate with $san! A clean finish.';
    if (type == ReviewMoveType.book) return '$san follows trusted opening theory and keeps your position harmonious.';
    if (type == ReviewMoveType.brilliant) {
      return 'Brilliant find! $san is a bold sacrifice that creates overwhelming initiative.';
    }
    if (type == ReviewMoveType.great) {
      return 'Great move! $san finds the key tactical resource at a turning point.';
    }
    if (type == ReviewMoveType.miss) {
      return 'A missed opportunity here — your opponent left an opening, and ${bestSan ?? "a stronger move"} kept the edge.';
    }
    if (type == ReviewMoveType.blunder || type == ReviewMoveType.mistake) {
      if (isAttacked && !isDefended && mover != null && mover.role != Role.pawn) {
        return 'Nice try, though $san leaves your ${_roleName(mover.role)} undefended on ${move.to.name}. ${bestSan != null ? "Look at the green arrow for $bestSan." : ""}';
      }
      final pawns = (dropCp / 100.0).toStringAsFixed(1);
      return '$san slips about $pawns pawns of advantage. ${bestSan != null ? "Consider the green arrow ($bestSan) instead." : "Keep an eye on loose squares."}';
    }
    if (type == ReviewMoveType.inaccuracy) {
      return '$san is playable, though a more active square kept slightly smoother control.';
    }
    if (isCastling) return 'Smart castling! Your king gets tucked away safely and your rook wakes up.';
    if (victim != null) return '$san captures the ${_roleName(victim.role)} on ${move.to.name} and simplifies cleanly.';
    if (after.isCheck) return '$san checks the king and grabs a useful tempo.';
    if (mover?.role == Role.knight || mover?.role == Role.bishop) {
      return 'Strong developing move! $san steps out to control key squares highlighted on the board.';
    }
    return '$san maintains solid harmony and keeps good control over the highlighted squares.';
  }

  Future<void> _runOfflineReview() async {
    final openingService = ref.read(openingServiceProvider);
    final result = <_ReviewPly>[];
    Position pos = Chess.initial;
    String curOpening = widget.openingName;
    int whiteLoss = 0;
    int whiteMoves = 0;
    int blackLoss = 0;
    int blackMoves = 0;
    ReviewMoveType prevType = ReviewMoveType.good;

    final total = math.min(widget.sanMoves.length, 90);
    for (int i = 0; i < total; i++) {
      final rawSan = widget.sanMoves[i];
      final parsed = pos.parseSan(rawSan);
      if (parsed is! NormalMove || !pos.isLegal(parsed)) break;

      final played = pos.makeSan(parsed);
      final after = played.$1;
      final san = played.$2;

      bool inBook = false;
      if (i < 16) {
        try {
          final hit = await openingService.fetchFromFen(after.fen);
          if (hit != null) {
            inBook = true;
            curOpening = '${hit.eco} · ${hit.name}';
          }
        } catch (_) {}
      }

      final (bestMv, bestScoreForMover) = inBook ? (parsed, 0) : _bestMoveFor(pos);
      final playedEvalForMover = inBook ? 0 : -_negamax(after, 1, -40000, 40000);
      final drop = inBook ? 0 : math.max(0, bestScoreForMover - playedEvalForMover);
      final sameBest = bestMv != null && bestMv.from == parsed.from && bestMv.to == parsed.to;

      final mover = pos.board.pieceAt(parsed.from);
      final victim = pos.board.pieceAt(parsed.to);
      final isSac = mover != null &&
          mover.role != Role.pawn &&
          (victim == null || _roleValue(victim.role) + 120 < _roleValue(mover.role));
      final enemyTakes = after.board.attacksTo(parsed.to, pos.turn.opposite).squares.isNotEmpty;

      ReviewMoveType type;
      if (inBook) {
        type = ReviewMoveType.book;
      } else if (drop <= 10 && sameBest && isSac && enemyTakes) {
        type = ReviewMoveType.brilliant;
      } else if (drop <= 18 && sameBest && (after.isCheck || victim != null)) {
        type = ReviewMoveType.great;
      } else if (drop <= 20 && sameBest) {
        type = ReviewMoveType.best;
      } else if (drop <= 45) {
        type = ReviewMoveType.excellent;
      } else if (drop <= 85) {
        type = ReviewMoveType.good;
      } else if ((prevType == ReviewMoveType.blunder || prevType == ReviewMoveType.mistake) && drop >= 160) {
        type = ReviewMoveType.miss;
      } else if (drop <= 135) {
        type = ReviewMoveType.inaccuracy;
      } else if (drop <= 250) {
        type = ReviewMoveType.mistake;
      } else {
        type = ReviewMoveType.blunder;
      }

      final bestSan = (!inBook && bestMv != null) ? pos.makeSan(bestMv).$2 : null;
      final evalWhite = _evaluate(after);
      final highlights = _buildHighlights(
        before: pos,
        after: after,
        move: parsed,
        bestMove: bestMv,
        type: type,
      );
      final explanation = _friendlyExplanation(
        before: pos,
        after: after,
        move: parsed,
        san: san,
        type: type,
        bestSan: bestSan,
        dropCp: drop,
      );

      if (!inBook) {
        if (pos.turn == Side.white) {
          whiteLoss += drop.clamp(0, 600);
          whiteMoves++;
        } else {
          blackLoss += drop.clamp(0, 600);
          blackMoves++;
        }
      }

      result.add(
        _ReviewPly(
          plyIndex: i,
          before: pos,
          after: after,
          move: parsed,
          san: san,
          type: type,
          evalWhiteCp: evalWhite,
          bestMove: bestMv,
          bestSan: bestSan,
          dropCp: drop,
          openingLabel: curOpening,
          explanation: explanation,
          highlights: highlights,
        ),
      );
      prevType = type;
      pos = after;

      if (i % 4 == 0 && mounted) {
        setState(() => _progress = (i + 1) / math.max(1, total));
        await Future<void>.delayed(Duration.zero);
      }
    }

    if (!mounted) return;
    setState(() {
      _plies = result;
      _analyzing = false;
      _cursor = result.isEmpty ? -1 : 0;
      _whiteAccuracy = whiteMoves == 0 ? 92 : _accFromLoss(whiteLoss ~/ whiteMoves);
      _blackAccuracy = blackMoves == 0 ? 92 : _accFromLoss(blackLoss ~/ blackMoves);
    });
    _syncBoard(playSound: false);
    _badgeAnim.forward(from: 0);
  }

  _ReviewPly? get _activePly => (_cursor >= 0 && _cursor < _plies.length) ? _plies[_cursor] : null;

  Position get _activePos => _activePly?.after ?? Chess.initial;

  void _syncBoard({bool playSound = true}) {
    final prefs = ref.read(boardPreferencesProvider);
    final ply = _activePly;
    final side = _retryMode && ply != null
        ? (ply.before.turn == Side.white ? PlayerSide.white : PlayerSide.black)
        : PlayerSide.none;
    final pos = _retryMode && ply != null ? ply.before : _activePos;
    final last = _retryMode ? null : ply?.move;
    final data = buildGameData(
      fen: pos.fen,
      variant: Variant.standard,
      position: pos,
      playerSide: side,
      lastMove: last,
      castlingMethod: prefs.castlingMethod,
      boardHighlights: prefs.boardHighlights,
    );
    if (_controller == null) {
      _controller = ChessboardController(game: data);
    } else {
      _controller!.updatePosition(data, resetPremove: true);
    }
    if (playSound && ply != null && !_retryMode) {
      ref.read(moveFeedbackServiceProvider).replayedMove(SanMove(ply.san, ply.move));
    }
    if (mounted) setState(() {});
  }

  void _goTo(int nextCursor, {bool speak = false}) {
    final clamped = nextCursor.clamp(-1, _plies.length - 1);
    setState(() {
      _cursor = clamped;
      _retryMode = false;
      _retryFeedback = '';
    });
    _syncBoard(playSound: clamped >= 0);
    _badgeAnim.forward(from: 0);
    final ply = _activePly;
    if ((speak || _voiceOn) && ply != null) {
      VoiceCoach.speak(ply.explanation, force: true, interrupt: true);
    }
  }

  void _toggleAutoPlay() {
    if (_autoPlaying) {
      _autoTimer?.cancel();
      setState(() => _autoPlaying = false);
      return;
    }
    if (_cursor >= _plies.length - 1) _goTo(-1);
    setState(() => _autoPlaying = true);
    _autoTimer = Timer.periodic(const Duration(milliseconds: 1450), (_) {
      if (!mounted || !_autoPlaying) return;
      if (_cursor >= _plies.length - 1) {
        _autoTimer?.cancel();
        setState(() => _autoPlaying = false);
        return;
      }
      _goTo(_cursor + 1);
    });
  }

  void _onRetryMove(Move rawMove) {
    final ply = _activePly;
    if (!_retryMode || ply == null || rawMove is! NormalMove) return;
    NormalMove candidate = rawMove;
    if (isPromotionPawnMove(ply.before, candidate)) {
      candidate = NormalMove(from: rawMove.from, to: rawMove.to, promotion: Role.queen);
    }
    if (!ply.before.isLegal(candidate)) {
      _syncBoard(playSound: false);
      return;
    }
    final isBest = ply.bestMove != null &&
        candidate.from == ply.bestMove!.from &&
        candidate.to == ply.bestMove!.to;
    if (isBest) {
      ref.read(soundServiceProvider).play(Sound.confirmation);
      setState(() {
        _retryMode = false;
        _retryFeedback = 'Awesome! ${ply.bestSan ?? "That"} was the strongest idea here!';
      });
      _syncBoard(playSound: false);
      if (_voiceOn) VoiceCoach.speak(_retryFeedback, force: true, interrupt: true);
    } else {
      ref.read(soundServiceProvider).play(Sound.error);
      setState(() {
        _retryFeedback = 'Close! Try looking for ${ply.bestSan ?? "another active move"} instead.';
      });
      _syncBoard(playSound: false);
    }
  }

  // Computes pixel offset for Chess.com-style floating badge on destination square!
  (double left, double top) _badgeOffsetForSquare(Square sq, double boardSize) {
    final cell = boardSize / 8.0;
    final f = _fileOf(sq);
    final r = _rankOf(sq);
    final col = _orientation == Side.white ? f : (7 - f);
    final row = _orientation == Side.white ? (7 - r) : r;
    return ((col + 1) * cell - 20, row * cell - 4);
  }

  double _evalWhiteFrac(int cp) => (0.5 + (cp.clamp(-900, 900) / 1800.0)).clamp(0.05, 0.95);

  String _formatEval(int cp) {
    if (cp.abs() >= 29000) return cp > 0 ? 'M' : '-M';
    final v = cp / 100.0;
    return v >= 0 ? '+${v.toStringAsFixed(1)}' : v.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(boardPreferencesProvider);
    final ply = _activePly;
    final evalCp = ply?.evalWhiteCp ?? 20;
    final evalFrac = _evalWhiteFrac(evalCp);
    final whiteBottom = _orientation == Side.white;
    final keyMoments = _plies
        .where(
          (p) =>
              p.type == ReviewMoveType.brilliant ||
              p.type == ReviewMoveType.great ||
              p.type == ReviewMoveType.mistake ||
              p.type == ReviewMoveType.miss ||
              p.type == ReviewMoveType.blunder,
        )
        .toList();

    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text('${widget.platformLabel} Game Review'),
        actions: [
          IconButton(
            tooltip: _voiceOn ? 'Mute Voice Review' : 'Read Explanations Aloud',
            icon: Icon(_voiceOn ? Icons.volume_up_outlined : Icons.volume_off_outlined),
            onPressed: () {
              final next = !_voiceOn;
              if (!next) VoiceCoach.stop();
              setState(() => _voiceOn = next);
            },
          ),
          IconButton(
            tooltip: 'Toggle Evaluation Bar',
            icon: Icon(_showEvalBar ? Icons.bar_chart_rounded : Icons.bar_chart_outlined),
            onPressed: () async {
              final next = !_showEvalBar;
              await StudioStore.setReviewShowEvalBar(next);
              if (mounted) setState(() => _showEvalBar = next);
            },
          ),
          IconButton(
            tooltip: 'Toggle On-Board Move Badges',
            icon: Icon(_showBadges ? Icons.verified_rounded : Icons.verified_outlined),
            onPressed: () async {
              final next = !_showBadges;
              await StudioStore.setReviewShowMoveBadges(next);
              if (mounted) setState(() => _showBadges = next);
            },
          ),
          IconButton(
            tooltip: 'Piece Style',
            icon: const Icon(Icons.extension_outlined),
            onPressed: () => Navigator.of(context).push(PieceSetScreen.buildRoute()),
          ),
        ],
      ),
      body: _analyzing
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    const Text(
                      'Reviewing every move offline...',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: _progress, minHeight: 6, color: const Color(0xFF629924)),
                  ],
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final evalW = _showEvalBar ? 22.0 : 0.0;
                final boardSize = math.min(constraints.maxWidth - 22 - evalW, 420.0);
                final badgePos = ply != null ? _badgeOffsetForSquare(ply.move.to, boardSize) : null;

                return ListView(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 28),
                  children: [
                    // Accuracy Header (Chess.com style)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(widget.whiteName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                Text('Accuracy: $_whiteAccuracy%', style: const TextStyle(fontSize: 11.5, color: Color(0xFF629924), fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                          Text(widget.resultLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(widget.blackName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                Text('Accuracy: $_blackAccuracy%', style: const TextStyle(fontSize: 11.5, color: Color(0xFF3692E7), fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Opening label
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        ply?.openingLabel ?? widget.openingName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Board + Animated Eval Bar + Floating On-Board Move Badge!
                    if (_controller != null)
                      Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_showEvalBar) ...[
                              _ReviewEvalBar(
                                height: boardSize,
                                whiteFraction: evalFrac,
                                label: _formatEval(evalCp),
                                whiteBottom: whiteBottom,
                              ),
                              const SizedBox(width: 6),
                            ],
                            SizedBox(
                              width: boardSize,
                              height: boardSize,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  BoardWidget(
                                    size: boardSize,
                                    orientation: _orientation,
                                    controller: _controller!,
                                    shapes: _retryMode ? const {} : (ply?.highlights ?? const {}),
                                    settings: prefs
                                        .toBoardSettings(Variant.standard, appBrightness: Theme.of(context).brightness)
                                        .copyWith(enablePremoves: false, borderRadius: Styles.boardBorderRadius),
                                    onMove: (move, {viaDragAndDrop}) => _onRetryMove(move),
                                  ),
                                  if (_showBadges && !_retryMode && ply != null && badgePos != null)
                                    Positioned(
                                      left: badgePos.$1.clamp(0.0, boardSize - 24),
                                      top: badgePos.$2.clamp(0.0, boardSize - 24),
                                      child: IgnorePointer(
                                        child: ScaleTransition(
                                          scale: CurvedAnimation(parent: _badgeAnim, curve: Curves.easeOutBack),
                                          child: Container(
                                            width: 24,
                                            height: 24,
                                            decoration: BoxDecoration(
                                              color: ply.type.color,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 1.8),
                                              boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              ply.type.symbol,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),

                    // Move Scrubber Slider
                    if (_plies.isNotEmpty)
                      Slider(
                        value: (_cursor + 1).toDouble(),
                        min: 0,
                        max: _plies.length.toDouble(),
                        divisions: _plies.length,
                        label: ply != null ? '${(ply.plyIndex ~/ 2) + 1}. ${ply.san}' : 'Start',
                        onChanged: (v) => _goTo(v.round() - 1),
                      ),

                    // Start / Prev / Play / Next / End Controls!
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Start',
                          icon: const Icon(Icons.first_page_rounded),
                          onPressed: _cursor >= 0 ? () => _goTo(-1) : null,
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Previous move',
                          icon: const Icon(Icons.chevron_left_rounded),
                          onPressed: _cursor >= 0 ? () => _goTo(_cursor - 1) : null,
                        ),
                        IconButton.filled(
                          tooltip: _autoPlaying ? 'Pause' : 'Auto-review',
                          icon: Icon(_autoPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                          onPressed: _toggleAutoPlay,
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Next move',
                          icon: const Icon(Icons.chevron_right_rounded),
                          onPressed: _cursor < _plies.length - 1 ? () => _goTo(_cursor + 1) : null,
                        ),
                        IconButton.filledTonal(
                          tooltip: 'End',
                          icon: const Icon(Icons.last_page_rounded),
                          onPressed: _cursor < _plies.length - 1 ? () => _goTo(_plies.length - 1) : null,
                        ),
                        IconButton.outlined(
                          tooltip: 'Flip board',
                          icon: const Icon(Icons.flip_camera_android_outlined, size: 20),
                          onPressed: () => setState(() => _orientation = _orientation.opposite),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Chess.com-style Coach Explanation Card + Retry Mistake
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (ply?.type.color ?? Theme.of(context).colorScheme.primary).withValues(alpha: 0.12),
                        border: Border.all(
                          color: (ply?.type.color ?? Theme.of(context).colorScheme.primary).withValues(alpha: 0.45),
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (ply != null) ...[
                                Icon(ply.type.icon, color: ply.type.color, size: 19),
                                const SizedBox(width: 6),
                                Text(
                                  '${(ply.plyIndex ~/ 2) + 1}${ply.plyIndex.isEven ? "." : "..."} ${ply.san} · ${ply.type.label}',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: ply.type.color),
                                ),
                              ] else
                                const Text('Starting Position', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                              const Spacer(),
                              if (ply != null)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Listen to explanation',
                                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                                  onPressed: () => VoiceCoach.speak(ply.explanation, force: true, interrupt: true),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _retryFeedback.isNotEmpty
                                ? _retryFeedback
                                : (_retryMode
                                    ? 'Your turn! Find a stronger move on the board from this position.'
                                    : (ply?.explanation ?? 'Tap Next or Play to walk through the game move by move.')),
                            style: const TextStyle(fontSize: 13, height: 1.35),
                          ),
                          if (ply != null &&
                              (ply.type == ReviewMoveType.blunder ||
                                  ply.type == ReviewMoveType.mistake ||
                                  ply.type == ReviewMoveType.miss)) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton.tonalIcon(
                                  icon: Icon(_retryMode ? Icons.close : Icons.replay_rounded, size: 16),
                                  label: Text(_retryMode ? 'Cancel Retry' : 'Retry Mistake'),
                                  onPressed: () {
                                    setState(() {
                                      _retryMode = !_retryMode;
                                      _retryFeedback = '';
                                    });
                                    _syncBoard(playSound: false);
                                  },
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.psychology_alt_outlined, size: 16),
                                  label: const Text('Open in Coach Mode'),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      CoachModeScreen.buildRoute(
                                        initialMoves: widget.sanMoves.take(ply.plyIndex).toList(),
                                        initialSide: ply.before.turn,
                                        focusOpeningTitle: ply.openingLabel,
                                        enableOpeningGuide: true,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Key Moments Strip
                    if (keyMoments.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('Key Moments', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 36,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final km in keyMoments)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  avatar: CircleAvatar(
                                    radius: 9,
                                    backgroundColor: km.type.color,
                                    child: Text(km.type.symbol, style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                                  ),
                                  label: Text('${(km.plyIndex ~/ 2) + 1}${km.plyIndex.isEven ? "." : "..."} ${km.san}', style: const TextStyle(fontSize: 11.5)),
                                  onPressed: () => _goTo(km.plyIndex),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],

                    // Tappable Full Move List
                    const SizedBox(height: 12),
                    const Text('All Moves (tap any move to jump)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final p in _plies)
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _goTo(p.plyIndex),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: _cursor == p.plyIndex
                                    ? p.type.color.withValues(alpha: 0.28)
                                    : p.type.color.withValues(alpha: 0.10),
                                border: Border.all(
                                  color: _cursor == p.plyIndex ? p.type.color : Colors.transparent,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${p.plyIndex.isEven ? "${(p.plyIndex ~/ 2) + 1}. " : ""}${p.san}${_showBadges ? " ${p.type.symbol}" : ""}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: _cursor == p.plyIndex ? FontWeight.w800 : FontWeight.w600,
                                  color: p.type.color,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class _ReviewEvalBar extends StatelessWidget {
  const _ReviewEvalBar({
    required this.height,
    required this.whiteFraction,
    required this.label,
    required this.whiteBottom,
  });

  final double height;
  final double whiteFraction;
  final String label;
  final bool whiteBottom;

  @override
  Widget build(BuildContext context) {
    final whiteHeight = (height * whiteFraction).clamp(16.0, height - 16.0);
    final blackHeight = height - whiteHeight;
    final whiteOnTop = !whiteBottom;
    final whiteAdv = whiteFraction >= 0.5;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 22,
        height: height,
        child: Stack(
          children: [
            Column(
              children: whiteOnTop
                  ? [
                      AnimatedContainer(duration: const Duration(milliseconds: 260), height: whiteHeight, width: 22, color: const Color(0xFFF2F2F2)),
                      Expanded(child: Container(width: 22, color: const Color(0xFF282828))),
                    ]
                  : [
                      AnimatedContainer(duration: const Duration(milliseconds: 260), height: blackHeight, width: 22, color: const Color(0xFF282828)),
                      Expanded(child: Container(width: 22, color: const Color(0xFFF2F2F2))),
                    ],
            ),
            Align(
              alignment: (whiteOnTop == whiteAdv) ? Alignment.topCenter : Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: whiteAdv ? const Color(0xFF1F1F1F) : Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
