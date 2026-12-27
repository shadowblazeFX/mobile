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
import 'package:lichess_mobile/src/view/more/all_in_one_tools_screen.dart';
import 'package:lichess_mobile/src/view/settings/piece_set_screen.dart';
import 'package:lichess_mobile/src/widgets/board.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';

enum _CoachPersona {
  mentor('mentor', 'Gentle Mentor', 'Warm step-by-step guidance', Icons.psychology_alt_outlined),
  tactical('tactical', 'Tactical Hunter', 'Checks, captures & loose pieces', Icons.flash_on_outlined),
  opening('opening', 'Opening Guide', 'Center, development & castling', Icons.menu_book_outlined),
  endgame('endgame', 'Endgame Pro', 'Active king & passed pawns', Icons.workspace_premium_outlined);

  const _CoachPersona(this.id, this.label, this.tagline, this.icon);
  final String id;
  final String label;
  final String tagline;
  final IconData icon;

  static _CoachPersona fromId(String id) {
    for (final p in _CoachPersona.values) {
      if (p.id == id) return p;
    }
    return _CoachPersona.mentor;
  }
}

enum _BotLevel {
  beginner('Beginner', 1, 240),
  club('Club', 2, 70),
  strong('Strong', 2, 0);

  const _BotLevel(this.label, this.depth, this.noiseCp);
  final String label;
  final int depth;
  final int noiseCp;
}

class _HistoryEntry {
  const _HistoryEntry({
    required this.position,
    required this.san,
    required this.move,
  });

  final Position position;
  final String san;
  final NormalMove move;
}

class _PendingBlunder {
  const _PendingBlunder({
    required this.playerMove,
    required this.playerSan,
    required this.afterPlayer,
    required this.bestMove,
    required this.bestSan,
    required this.dropCp,
    required this.explanation,
  });

  final NormalMove playerMove;
  final String playerSan;
  final Position afterPlayer;
  final NormalMove? bestMove;
  final String? bestSan;
  final int dropCp;
  final String explanation;
}

/// Interactive Dr. Wolf-style live coaching mode on Lichess's official chessground board.
/// Features live opening detection, blunder interception with take-back, "Ask Coach for Idea"
/// arrows, selectable coach personalities, and spoken feedback via VoiceCoach.
class CoachModeScreen extends ConsumerStatefulWidget {
  const CoachModeScreen({super.key});

  static Route<dynamic> buildRoute() {
    return buildScreenRoute(screen: const CoachModeScreen());
  }

  @override
  ConsumerState<CoachModeScreen> createState() => _CoachModeScreenState();
}

class _CoachModeScreenState extends ConsumerState<CoachModeScreen> {
  final math.Random _rng = math.Random();
  ChessboardController? _controller;

  Position _pos = Chess.initial;
  Side _playerSide = Side.white;
  Side _orientation = Side.white;
  _CoachPersona _persona = _CoachPersona.mentor;
  _BotLevel _level = _BotLevel.club;
  bool _voiceEnabled = true;
  bool _interceptBlunders = true;
  bool _thinking = false;

  Move? _lastMove;
  NormalMove? _hintMove;
  _PendingBlunder? _pendingBlunder;
  String _openingLabel = 'Starting position';
  String _coachMessage =
      'Welcome! I will coach you live on every move. Play when ready, or tap "Ask Coach" for an idea.';
  final List<_HistoryEntry> _history = [];
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncBoard();
      _refreshOpening();
    });
  }

  @override
  void dispose() {
    _botTimer?.cancel();
    VoiceCoach.stop();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final styleId = await StudioStore.getCoachStyle();
    final voice = await VoiceCoach.isEnabled();
    if (!mounted) return;
    setState(() {
      _persona = _CoachPersona.fromId(styleId);
      _voiceEnabled = voice;
    });
  }

  bool get _canPlayerMove =>
      !_pos.isGameOver &&
      !_thinking &&
      _pendingBlunder == null &&
      _pos.turn == _playerSide;

  GameData _makeGameData() {
    final prefs = ref.read(boardPreferencesProvider);
    final side = _canPlayerMove
        ? (_playerSide == Side.white ? PlayerSide.white : PlayerSide.black)
        : PlayerSide.none;
    return buildGameData(
      fen: _pos.fen,
      variant: Variant.standard,
      position: _pos,
      playerSide: side,
      lastMove: _lastMove,
      castlingMethod: prefs.castlingMethod,
      boardHighlights: prefs.boardHighlights,
    );
  }

  void _syncBoard() {
    final data = _makeGameData();
    if (_controller == null) {
      _controller = ChessboardController(game: data);
    } else {
      _controller!.updatePosition(data, resetPremove: true);
    }
    if (mounted) setState(() {});
  }

  Future<void> _refreshOpening() async {
    try {
      final hit = await ref.read(openingServiceProvider).fetchFromFen(_pos.fen);
      if (!mounted || hit == null) return;
      setState(() => _openingLabel = '${hit.eco} · ${hit.name}');
    } catch (_) {
      // Opening DB lookup is best-effort.
    }
  }

  void _say(String text, {bool speak = true}) {
    if (!mounted) return;
    setState(() => _coachMessage = text);
    if (speak && _voiceEnabled) {
      VoiceCoach.speak(text, force: false);
    }
  }

  // ---- Lightweight Built-In Chess Engine & Coaching Analyzer ----

  static int _roleValue(Role role) {
    switch (role) {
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

  static int _fileOf(Square sq) => sq.name.codeUnitAt(0) - 97; // 0..7
  static int _rankOf(Square sq) => sq.name.codeUnitAt(1) - 49; // 0..7

  static String _roleName(Role role) {
    switch (role) {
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

  static int _evaluate(Position pos) {
    if (pos.isCheckmate) {
      return pos.turn == Side.white ? -30000 : 30000;
    }
    if (pos.isStalemate || pos.isInsufficientMaterial) {
      return 0;
    }
    int score = 0;
    int nonPawnMaterial = 0;
    for (final sq in Square.values) {
      final p = pos.board.pieceAt(sq);
      if (p == null) continue;
      final base = _roleValue(p.role);
      if (p.role != Role.pawn && p.role != Role.king) {
        nonPawnMaterial += base;
      }
      final f = _fileOf(sq);
      final r = _rankOf(sq);
      final rankForSide = p.color == Side.white ? r : (7 - r);
      final centerDist = (f - 3.5).abs() + (r - 3.5).abs();
      int bonus = 0;
      switch (p.role) {
        case Role.pawn:
          bonus = rankForSide * 8 + ((f == 3 || f == 4) && rankForSide >= 2 ? 14 : 0);
        case Role.knight:
          bonus = ((4.5 - centerDist) * 10).round();
        case Role.bishop:
          bonus = ((4.0 - centerDist) * 6).round() + (rankForSide >= 1 ? 8 : 0);
        case Role.rook:
          bonus = (rankForSide == 6 ? 18 : 0) + ((f == 3 || f == 4) ? 6 : 0);
        case Role.queen:
          bonus = ((3.5 - centerDist) * 2).round();
        case Role.king:
          if (nonPawnMaterial <= 2600) {
            bonus = ((4.0 - centerDist) * 8).round();
          } else {
            // Encourage castling / staying tucked on back rank early.
            bonus = rankForSide == 0 && (f <= 2 || f >= 6) ? 28 : -rankForSide * 10;
          }
      }
      final total = base + bonus;
      score += p.color == Side.white ? total : -total;
    }
    if (pos.isCheck) {
      score += pos.turn == Side.white ? -15 : 15;
    }
    return score;
  }

  static List<NormalMove> _legalMoves(Position pos) {
    final moves = <NormalMove>[];
    for (final entry in pos.legalMoves.entries) {
      final from = entry.key;
      final isPawn = pos.board.roleAt(from) == Role.pawn;
      for (final to in entry.value.squares) {
        final promotes = isPawn &&
            ((pos.turn == Side.white && to.rank == Rank.eighth) ||
                (pos.turn == Side.black && to.rank == Rank.first));
        moves.add(NormalMove(from: from, to: to, promotion: promotes ? Role.queen : null));
      }
    }
    moves.sort((a, b) => _moveOrderScore(pos, b).compareTo(_moveOrderScore(pos, a)));
    return moves;
  }

  static int _moveOrderScore(Position pos, NormalMove mv) {
    int s = 0;
    final victim = pos.board.pieceAt(mv.to);
    final attacker = pos.board.pieceAt(mv.from);
    if (victim != null && attacker != null) {
      s += 10 * _roleValue(victim.role) - _roleValue(attacker.role) + 50;
    }
    if (mv.promotion != null) s += 800;
    final f = _fileOf(mv.to);
    final r = _rankOf(mv.to);
    if (f >= 2 && f <= 5 && r >= 2 && r <= 5) s += 20;
    return s;
  }

  static int _negamax(Position pos, int depth, int alpha, int beta) {
    if (pos.isCheckmate) return -30000 - depth;
    if (pos.isStalemate || pos.isInsufficientMaterial) return 0;
    if (depth == 0) {
      final raw = _evaluate(pos);
      return pos.turn == Side.white ? raw : -raw;
    }
    final moves = _legalMoves(pos);
    final limit = moves.length > 26 ? 26 : moves.length;
    int best = -40000;
    for (int i = 0; i < limit; i++) {
      final next = pos.play(moves[i]);
      final val = -_negamax(next, depth - 1, -beta, -alpha);
      if (val > best) best = val;
      if (val > alpha) alpha = val;
      if (alpha >= beta) break;
    }
    return best;
  }

  (NormalMove?, int) _findBestMove(Position pos, {required int depth, int noiseCp = 0}) {
    final moves = _legalMoves(pos);
    if (moves.isEmpty) return (null, _evaluate(pos));
    final limit = moves.length > 32 ? 32 : moves.length;
    final scored = <(NormalMove, int)>[];
    int bestScore = -40000;
    NormalMove? bestMove;
    for (int i = 0; i < limit; i++) {
      final mv = moves[i];
      final next = pos.play(mv);
      final score = -_negamax(next, depth - 1, -40000, 40000);
      scored.add((mv, score));
      if (score > bestScore) {
        bestScore = score;
        bestMove = mv;
      }
    }
    if (noiseCp > 0 && scored.length > 1) {
      final pool = scored.where((e) => bestScore - e.$2 <= noiseCp).toList();
      if (pool.isNotEmpty) {
        final pick = pool[_rng.nextInt(pool.length)];
        return (pick.$1, pick.$2);
      }
    }
    return (bestMove, bestScore);
  }

  int _materialBalanceWhite() {
    int diff = 0;
    for (final sq in Square.values) {
      final p = _pos.board.pieceAt(sq);
      if (p == null) continue;
      final v = _roleValue(p.role) ~/ 100;
      diff += p.color == Side.white ? v : -v;
    }
    return diff;
  }

  String _explainMove(Position pos, NormalMove mv, String san) {
    final mover = pos.board.pieceAt(mv.from);
    final victim = pos.board.pieceAt(mv.to);
    final after = pos.play(mv);
    final isCastling = mover?.role == Role.king && (_fileOf(mv.from) - _fileOf(mv.to)).abs() == 2;
    final isCenter = _fileOf(mv.to) >= 2 && _fileOf(mv.to) <= 5 && _rankOf(mv.to) >= 2 && _rankOf(mv.to) <= 5;
    final piecesLeft = Square.values.where((sq) => pos.board.pieceAt(sq) != null).length;

    if (after.isCheckmate) return '$san delivers checkmate!';
    if (isCastling) return 'Try $san to castle, protect your king, and activate your rook.';
    if (victim != null) {
      final base = '$san wins the ${_roleName(victim.role)} on ${mv.to.name}.';
      if (_persona == _CoachPersona.tactical) return 'Sharp tactic! $base';
      return base;
    }
    if (after.isCheck) {
      return '$san gives check and forces your opponent onto the defensive.';
    }
    if (mover?.role == Role.pawn && isCenter) {
      return _persona == _CoachPersona.opening
          ? 'Opening principle: $san fights for central space and opens lines for your bishops.'
          : 'Play $san to control the center and gain room.';
    }
    if ((mover?.role == Role.knight || mover?.role == Role.bishop) &&
        ((pos.turn == Side.white && _rankOf(mv.from) == 0) ||
            (pos.turn == Side.black && _rankOf(mv.from) == 7))) {
      return 'Develop with $san so your minor piece joins the battle early.';
    }
    if (piecesLeft <= 12 && mover?.role == Role.king) {
      return 'Endgame idea: $san brings your king toward the center where it is a strong fighting piece.';
    }
    switch (_persona) {
      case _CoachPersona.mentor:
        return 'A calm, strong move is $san. It keeps your pieces coordinated and active.';
      case _CoachPersona.tactical:
        return 'Look at $san — it keeps tactical pressure and restricts counterplay.';
      case _CoachPersona.opening:
        return 'Follow up smoothly with $san to harmonize your setup.';
      case _CoachPersona.endgame:
        return 'Simplify and improve with $san for a cleaner position.';
    }
  }

  String _explainBlunder(Position before, NormalMove playerMove, String san, String? bestSan, int dropCp) {
    final after = before.play(playerMove);
    final dropPawns = (dropCp / 100.0).toStringAsFixed(1);
    if (after.isCheckmate) return '$san allows checkmate!';
    // Check if the moved piece can be immediately captured for gain.
    final mover = before.board.pieceAt(playerMove.from);
    final hint = bestSan != null ? ' Consider $bestSan instead.' : '';
    if (mover != null && mover.role != Role.pawn) {
      final enemyMoves = _legalMoves(after);
      final hangs = enemyMoves.any((m) => m.to == playerMove.to);
      if (hangs) {
        return 'Hold on! $san leaves your ${_roleName(mover.role)} vulnerable on ${playerMove.to.name} (about -$dropPawns).$hint';
      }
    }
    return 'Wait — $san loses roughly $dropPawns pawns of value.$hint Would you like to take it back?';
  }

  // ---- Move Handling & Bot Turn ----

  void _onPlayerMove(Move rawMove) {
    if (!_canPlayerMove || rawMove is! NormalMove) return;
    NormalMove candidate = rawMove;
    if (isPromotionPawnMove(_pos, candidate)) {
      candidate = NormalMove(from: rawMove.from, to: rawMove.to, promotion: Role.queen);
    }
    if (!_pos.isLegal(candidate)) {
      _syncBoard();
      return;
    }

    final playedTuple = _pos.makeSan(candidate);
    final nextPos = playedTuple.$1;
    final san = playedTuple.$2;

    if (_interceptBlunders && _history.length < 120) {
      final (bestMv, bestScoreForMover) = _findBestMove(_pos, depth: 2);
      final playedEvalAfter = -_negamax(nextPos, 1, -40000, 40000);
      final drop = bestScoreForMover - playedEvalAfter;
      final sameAsBest = bestMv != null && bestMv.from == candidate.from && bestMv.to == candidate.to;

      if (!sameAsBest && drop >= 220) {
        final bestSan = bestMv != null ? _pos.makeSan(bestMv).$2 : null;
        final reason = _explainBlunder(_pos, candidate, san, bestSan, drop);
        ref.read(soundServiceProvider).play(Sound.error);
        setState(() {
          _pendingBlunder = _PendingBlunder(
            playerMove: candidate,
            playerSan: san,
            afterPlayer: nextPos,
            bestMove: bestMv,
            bestSan: bestSan,
            dropCp: drop,
            explanation: reason,
          );
          _hintMove = bestMv;
          _coachMessage = reason;
        });
        if (_voiceEnabled) VoiceCoach.speak(reason, force: false);
        _syncBoard();
        return;
      }
    }

    _commitPlayerMove(candidate, san, nextPos);
  }

  void _commitPlayerMove(NormalMove move, String san, Position nextPos) {
    ref.read(moveFeedbackServiceProvider).playedMove(SanMove(san, move));
    setState(() {
      _history.add(_HistoryEntry(position: _pos, san: san, move: move));
      _pos = nextPos;
      _lastMove = move;
      _hintMove = null;
      _pendingBlunder = null;
    });
    _syncBoard();
    _refreshOpening();

    if (_checkGameOver()) return;

    _say('Good play with $san. Let me respond.', speak: false);
    _scheduleBotMove();
  }

  void _takeBackPendingBlunder() {
    ref.read(soundServiceProvider).play(Sound.confirmation);
    final best = _pendingBlunder?.bestMove;
    setState(() {
      _pendingBlunder = null;
      _hintMove = best;
    });
    _say('Smart take-back! Try finding a safer move${best != null ? ' — follow the green arrow for a hint.' : '.'}');
    _syncBoard();
  }

  void _keepPendingBlunder() {
    final pending = _pendingBlunder;
    if (pending == null) return;
    _commitPlayerMove(pending.playerMove, pending.playerSan, pending.afterPlayer);
  }

  void _scheduleBotMove() {
    _botTimer?.cancel();
    setState(() => _thinking = true);
    _syncBoard();
    _botTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted || _pos.isGameOver || _pos.turn == _playerSide) {
        if (mounted) setState(() => _thinking = false);
        return;
      }
      final (bestMv, _) = _findBestMove(
        _pos,
        depth: _level.depth,
        noiseCp: _level.noiseCp,
      );
      if (bestMv == null) {
        setState(() => _thinking = false);
        _checkGameOver();
        return;
      }
      final played = _pos.makeSan(bestMv);
      ref.read(moveFeedbackServiceProvider).replayedMove(
            SanMove(played.$2, bestMv),
          );
      setState(() {
        _history.add(_HistoryEntry(position: _pos, san: played.$2, move: bestMv));
        _pos = played.$1;
        _lastMove = bestMv;
        _thinking = false;
      });
      _syncBoard();
      _refreshOpening();

      if (!_checkGameOver()) {
        final comment = _coachCommentAfterOpponent(played.$2);
        _say(comment, speak: false);
      }
    });
  }

  String _coachCommentAfterOpponent(String opponentSan) {
    if (_pos.isCheck) {
      return 'Opponent played $opponentSan — check! Deal with the check first (capture, block, or move your king).';
    }
    if (opponentSan.contains('x')) {
      return 'Opponent captured with $opponentSan. Double-check your piece safety before responding.';
    }
    return 'Opponent played $opponentSan. Your turn — tap "Ask Coach" if you want a suggested plan.';
  }

  bool _checkGameOver() {
    if (!_pos.isGameOver) return false;
    ref.read(soundServiceProvider).play(Sound.confirmation);
    String msg;
    if (_pos.isCheckmate) {
      final winner = _pos.turn == Side.white ? Side.black : Side.white;
      msg = winner == _playerSide
          ? 'Checkmate! You won this coaching game. Tap New Game to practice again!'
          : 'Checkmate! Great fight — review the moves or try a new game.';
    } else if (_pos.isStalemate) {
      msg = 'Stalemate — the game is drawn.';
    } else {
      msg = 'Draw by insufficient material.';
    }
    _say(msg);
    return true;
  }

  void _askCoachForIdea() {
    if (!_canPlayerMove) return;
    final (bestMv, _) = _findBestMove(_pos, depth: 2);
    if (bestMv == null) return;
    final san = _pos.makeSan(bestMv).$2;
    final explanation = _explainMove(_pos, bestMv, san);
    setState(() => _hintMove = bestMv);
    _say(explanation, speak: true);
    _syncBoard();
  }

  void _undoPair() {
    if (_history.isEmpty || _thinking) return;
    _botTimer?.cancel();
    setState(() {
      _pendingBlunder = null;
      _hintMove = null;
      // Pop until it's the player's turn again (or empty).
      final target = _history.length >= 2 && _pos.turn == _playerSide
          ? _history.length - 2
          : _history.length - 1;
      final restored = _history[target];
      _history.removeRange(target, _history.length);
      _pos = restored.position;
      _lastMove = _history.isNotEmpty ? _history.last.move : null;
    });
    _syncBoard();
    _refreshOpening();
    _say('Moved back. Take your time and choose your next plan.', speak: false);
  }

  void _newGame({Side? side, _BotLevel? level}) {
    _botTimer?.cancel();
    VoiceCoach.stop();
    final nextSide = side ?? _playerSide;
    final nextLevel = level ?? _level;
    setState(() {
      _playerSide = nextSide;
      _orientation = nextSide;
      _level = nextLevel;
      _pos = Chess.initial;
      _lastMove = null;
      _hintMove = null;
      _pendingBlunder = null;
      _thinking = false;
      _history.clear();
      _openingLabel = 'Starting position';
      _coachMessage =
          'New game as ${nextSide == Side.white ? 'White' : 'Black'} vs ${nextLevel.label}. ${_persona.label} is ready!';
    });
    _syncBoard();
    if (nextSide == Side.black) {
      _scheduleBotMove();
    }
  }

  Set<Shape> _shapes() {
    final shapes = <Shape>{};
    final pending = _pendingBlunder;
    if (pending != null) {
      shapes.add(
        Arrow(
          color: ShapeColor.red.color,
          orig: pending.playerMove.from,
          dest: pending.playerMove.to,
        ),
      );
      if (pending.bestMove != null) {
        shapes.add(
          Arrow(
            color: ShapeColor.green.color,
            orig: pending.bestMove!.from,
            dest: pending.bestMove!.to,
          ),
        );
      }
      return shapes;
    }
    if (_hintMove != null) {
      shapes.add(
        Arrow(
          color: ShapeColor.green.color,
          orig: _hintMove!.from,
          dest: _hintMove!.to,
        ),
      );
    }
    return shapes;
  }

  String _moveListText() {
    if (_history.isEmpty) return 'No moves played yet';
    final buf = StringBuffer();
    for (int i = 0; i < _history.length; i++) {
      if (i.isEven) buf.write('${(i ~/ 2) + 1}. ');
      buf.write('${_history[i].san} ');
    }
    return buf.toString().trim();
  }

  Future<void> _showNewGameSheet() async {
    Side pickSide = _playerSide;
    _BotLevel pickLevel = _level;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('New Coaching Game', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 14),
                  const Text('Play as', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 8),
                  SegmentedButton<Side>(
                    segments: const [
                      ButtonSegment(value: Side.white, label: Text('White')),
                      ButtonSegment(value: Side.black, label: Text('Black')),
                    ],
                    selected: {pickSide},
                    onSelectionChanged: (s) => setSheetState(() => pickSide = s.first),
                  ),
                  const SizedBox(height: 14),
                  const Text('Opponent level', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 8),
                  SegmentedButton<_BotLevel>(
                    segments: [
                      for (final lvl in _BotLevel.values)
                        ButtonSegment(value: lvl, label: Text(lvl.label)),
                    ],
                    selected: {pickLevel},
                    onSelectionChanged: (s) => setSheetState(() => pickLevel = s.first),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Start Game'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _newGame(side: pickSide, level: pickLevel);
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(boardPreferencesProvider);
    final controller = _controller;
    final matDiff = _materialBalanceWhite();
    final matLabel = matDiff == 0
        ? 'Equal'
        : (matDiff > 0 ? 'White +$matDiff' : 'Black +${matDiff.abs()}');

    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: const Text('Coach Mode (Dr. Wolf Style)'),
        actions: [
          IconButton(
            tooltip: _voiceEnabled ? 'Mute Voice Coach' : 'Enable Voice Coach',
            icon: Icon(_voiceEnabled ? Icons.volume_up_outlined : Icons.volume_off_outlined),
            onPressed: () async {
              final next = !_voiceEnabled;
              await VoiceCoach.setEnabled(next);
              if (!next) VoiceCoach.stop();
              if (mounted) setState(() => _voiceEnabled = next);
            },
          ),
          IconButton(
            tooltip: 'Voice Studio Settings',
            icon: const Icon(Icons.record_voice_over_outlined),
            onPressed: () => Navigator.of(context).push(VoiceCoachSettingsScreen.buildRoute()),
          ),
          IconButton(
            tooltip: 'Piece & Board Style',
            icon: const Icon(Icons.extension_outlined),
            onPressed: () => Navigator.of(context).push(PieceSetScreen.buildRoute()),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final boardSize = math.min(constraints.maxWidth - 16, 440.0);
          return ListView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
            children: [
              // Coach Personality Strip
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final p in _CoachPersona.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: Icon(p.icon, size: 15),
                          label: Text(p.label, style: const TextStyle(fontSize: 12)),
                          selected: _persona == p,
                          onSelected: (_) async {
                            await StudioStore.setCoachStyle(p.id);
                            if (!mounted) return;
                            setState(() => _persona = p);
                            _say('${p.label} active: ${p.tagline}.', speak: false);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Opening & Material Info Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _openingLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        matLabel,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Official Chessground Board
              if (controller != null)
                Center(
                  child: BoardWidget(
                    size: boardSize,
                    orientation: _orientation,
                    controller: controller,
                    shapes: _shapes(),
                    settings: prefs
                        .toBoardSettings(Variant.standard, appBrightness: Theme.of(context).brightness)
                        .copyWith(enablePremoves: false, borderRadius: Styles.boardBorderRadius),
                    onMove: (move, {viaDragAndDrop}) => _onPlayerMove(move),
                  ),
                ),
              const SizedBox(height: 10),

              // Blunder Interceptor Banner (if triggered)
              if (_pendingBlunder != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE58F2A).withValues(alpha: 0.16),
                    border: Border.all(color: const Color(0xFFE58F2A).withValues(alpha: 0.6)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, color: Color(0xFFE58F2A), size: 20),
                          SizedBox(width: 6),
                          Text('Coach Pause — Blunder Warning', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(_pendingBlunder!.explanation, style: const TextStyle(fontSize: 13, height: 1.35)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              icon: const Icon(Icons.undo_rounded, size: 17),
                              label: const Text('Take Back'),
                              onPressed: _takeBackPendingBlunder,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _keepPendingBlunder,
                              child: const Text('Keep Move'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else
                // Coach Speech Bubble
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
                        child: Icon(_persona.icon, size: 19, color: Theme.of(context).colorScheme.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(_persona.label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                if (_thinking) ...[
                                  const SizedBox(width: 8),
                                  const SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(_coachMessage, style: const TextStyle(fontSize: 13, height: 1.35)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Speak coach note',
                        icon: const Icon(Icons.volume_up_outlined, size: 19),
                        onPressed: () => VoiceCoach.speak(_coachMessage, force: true),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 10),

              // Primary Coaching Actions
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.lightbulb_outline, size: 18),
                      label: const Text('Ask Coach'),
                      onPressed: _canPlayerMove ? _askCoachForIdea : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.undo_rounded, size: 18),
                      label: const Text('Undo'),
                      onPressed: _history.isNotEmpty && !_thinking ? _undoPair : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.flip_camera_android_outlined, size: 17),
                      label: const Text('Flip'),
                      onPressed: () {
                        setState(() => _orientation = _orientation.opposite);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('New Game'),
                      onPressed: _showNewGameSheet,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Blunder Interceptor Toggle
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                dense: true,
                title: const Text('Blunder Interceptor', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: const Text('Warn & offer take-back before losing material', style: TextStyle(fontSize: 11.5)),
                value: _interceptBlunders,
                onChanged: (v) => setState(() => _interceptBlunders = v),
              ),

              // Compact Move List
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _moveListText(),
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
