import 'dart:async';

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lichess_mobile/src/db/openings_database.dart';
import 'package:lichess_mobile/src/model/common/chess.dart';
import 'package:lichess_mobile/src/model/settings/board_preferences.dart';
import 'package:lichess_mobile/src/service/move_feedback.dart';
import 'package:lichess_mobile/src/service/sound_service.dart';
import 'package:lichess_mobile/src/styles/styles.dart';
import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/utils/studio_store.dart';
import 'package:lichess_mobile/src/utils/voice_coach.dart';
import 'package:lichess_mobile/src/view/drills/coach_mode_screen.dart';
import 'package:lichess_mobile/src/view/drills/game_import_roadmap_screen.dart';
import 'package:lichess_mobile/src/view/drills/opening_roadmap_data.dart';
import 'package:lichess_mobile/src/view/settings/piece_set_screen.dart';
import 'package:lichess_mobile/src/widgets/board.dart';
import 'package:lichess_mobile/src/widgets/board_thumbnail.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';

String _stripSanMarks(String s) => s.replaceAll(RegExp(r'[+#!?]'), '');

/// Style-Based Opening Roadmap + Full Bundled ECO Database (3,600+ variations) + My Memorize Deck.
/// Every opening flows through 3 stages: 1) Voice Demo -> 2) Interactive Test -> 3) Add to Drill Deck.
class OpeningRoadmapScreen extends ConsumerStatefulWidget {
  const OpeningRoadmapScreen({this.initialTab = 0, super.key});

  final int initialTab;

  static Route<dynamic> buildRoute({int initialTab = 0}) {
    return buildScreenRoute(screen: OpeningRoadmapScreen(initialTab: initialTab));
  }

  @override
  ConsumerState<OpeningRoadmapScreen> createState() => _OpeningRoadmapScreenState();
}

class _OpeningRoadmapScreenState extends ConsumerState<OpeningRoadmapScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 4,
    initialIndex: widget.initialTab.clamp(0, 3),
    vsync: this,
  );

  OpeningStyle _style = OpeningStyle.aggressive;
  String _sideFilter = 'all'; // 'all' | 'w' | 'b'
  String _ecoFilter = 'ALL';
  String _dbSearch = '';
  List<Map<String, dynamic>> _dbResults = const [];
  bool _dbLoading = false;
  List<Map<String, dynamic>> _deck = const [];
  List<String> _mastered = const [];
  Map<String, Map<String, dynamic>> _progress = const {};

  @override
  void initState() {
    super.initState();
    _loadState();
    _searchDb('');
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadState() async {
    final styleId = await StudioStore.getOpeningStyle();
    final deck = await StudioStore.getOpeningDrillDeck();
    final mastered = await StudioStore.getMasteredDrills();
    final progress = await StudioStore.getOpeningProgress();
    if (!mounted) return;
    setState(() {
      _style = OpeningStyle.values.firstWhere(
        (s) => s.id == styleId,
        orElse: () => OpeningStyle.aggressive,
      );
      _deck = deck;
      _mastered = mastered;
      _progress = progress;
    });
  }

  Future<void> _searchDb(String query) async {
    setState(() => _dbLoading = true);
    try {
      final db = await ref.read(openingsDatabaseProvider.future);
      final q = query.trim();
      final whereParts = <String>[];
      final args = <Object?>[];

      if (_ecoFilter != 'ALL') {
        whereParts.add('eco LIKE ?');
        args.add('$_ecoFilter%');
      }
      if (q.isNotEmpty) {
        whereParts.add('(name LIKE ? OR eco LIKE ? OR pgn LIKE ?)');
        args.addAll(['%$q%', '%$q%', '%$q%']);
      }

      final rows = await db.query(
        'openings',
        columns: ['eco', 'name', 'pgn'],
        where: whereParts.isEmpty ? null : whereParts.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'eco ASC, name ASC',
        limit: 80,
      );
      if (mounted) {
        setState(() {
          _dbResults = rows.map((r) => Map<String, dynamic>.from(r)).toList();
          _dbLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _dbLoading = false);
    }
  }

  List<String> _parsePgnMoves(String pgn) {
    return pgn
        .replaceAll(RegExp(r'\d+\.+'), ' ')
        .split(RegExp(r'\s+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty && !['1-0', '0-1', '1/2-1/2', '*'].contains(t))
        .toList();
  }

  RoadmapOpening _openingFromDbRow(Map<String, dynamic> row, Side side) {
    final eco = row['eco'] as String? ?? 'A00';
    final name = row['name'] as String? ?? 'Opening';
    final pgn = row['pgn'] as String? ?? '';
    final moves = _parsePgnMoves(pgn);
    return RoadmapOpening(
      id: 'eco_${eco}_${name.hashCode}',
      style: _style,
      side: side,
      eco: eco,
      title: name,
      family: 'ECO $eco',
      difficulty: 'All Levels',
      line: moves,
      overview: 'Official Lichess Opening ($eco): $name. Learn via Voice Demo, pass the Test, then memorize it in your Drill Deck.',
      stepNotes: List.generate(moves.length, (i) {
        final num = (i ~/ 2) + 1;
        final who = i.isEven ? 'White' : 'Black';
        return '$who plays $num${i.isEven ? '.' : '...'} ${moves[i]} in the $name.';
      }),
      trapTip: 'Practice both sides to recognize tactical deviations immediately.',
    );
  }

  void _launchTrainer(RoadmapOpening opening, {int initialStage = 0}) {
    Navigator.of(context).push(
      OpeningTrainerScreen.buildRoute(opening: opening, initialStage: initialStage),
    ).then((_) => _loadState());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roadmapList = kRoadmapOpenings.where((o) {
      if (o.style != _style) return false;
      if (_sideFilter == 'w' && o.side != Side.white) return false;
      if (_sideFilter == 'b' && o.side != Side.black) return false;
      return true;
    }).toList();

    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: const Text('Easy Opening Guide'),
        actions: [
          IconButton(
            tooltip: 'Fetch Lichess / Chess.com Games',
            icon: const Icon(Icons.cloud_download_outlined),
            onPressed: () => Navigator.of(context)
                .push(GameImportRoadmapScreen.buildRoute())
                .then((_) => _loadState()),
          ),
          IconButton(
            tooltip: 'Piece style',
            icon: const Icon(Icons.extension_outlined),
            onPressed: () => Navigator.of(context).push(PieceSetScreen.buildRoute()),
          ),
        ],
      ),
      body: Column(
        children: [
          TabBar(
            controller: _tabs,
            tabs: [
              const Tab(icon: Icon(Icons.account_tree_outlined, size: 18), text: 'Tree'),
              const Tab(icon: Icon(Icons.route_outlined, size: 18), text: 'Roadmap'),
              const Tab(icon: Icon(Icons.search_outlined, size: 18), text: 'Explore'),
              Tab(icon: const Icon(Icons.bookmark_added_outlined, size: 18), text: 'Deck (${_deck.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                // TAB 0: Interactive Move-1 Opening Tree (White e4/d4/c4/Nf3 & Black defenses)
                _OpeningTreeTab(
                  progress: _progress,
                  onDeckChanged: _loadState,
                ),
                // TAB 1: Style-Based Roadmap
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Text(
                      'Step 1: Pick a Style (Beginner-Friendly!)',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: OpeningStyle.values.map((st) {
                        return ChoiceChip(
                          label: Text(st.label, style: const TextStyle(fontSize: 12)),
                          selected: _style == st,
                          onSelected: (_) async {
                            setState(() => _style = st);
                            await StudioStore.setOpeningStyle(st.id);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.auto_awesome, size: 18, color: Color(0xFF3692E7)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_style.tagline, style: const TextStyle(fontSize: 12))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final (id, lbl) in [('all', 'All Sides'), ('w', 'White'), ('b', 'Black')])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: Text(lbl, style: const TextStyle(fontSize: 11.5)),
                              selected: _sideFilter == id,
                              onSelected: (_) => setState(() => _sideFilter = id),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Step 2: Tap any line -> Voice Demo -> Test -> Add to Drill',
                      style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    ...roadmapList.asMap().entries.map((entry) {
                      final i = entry.key;
                      final o = entry.value;
                      final inDeck = _deck.any((d) => d['id'] == o.id);
                      final done = _mastered.contains(o.id);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: done
                                ? const Color(0xFF629924)
                                : const Color(0xFF3692E7).withValues(alpha: 0.2),
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: done ? Colors.white : const Color(0xFF3692E7),
                              ),
                            ),
                          ),
                          title: Text('${o.title} (${o.eco})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          subtitle: Text(
                            '${o.side == Side.white ? "White" : "Black"} · ${o.difficulty} · ${o.family}\n${o.pgnPreview}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          isThreeLine: true,
                          trailing: Icon(
                            done
                                ? Icons.check_circle
                                : inDeck
                                    ? Icons.bookmark
                                    : Icons.chevron_right,
                            color: done ? const Color(0xFF629924) : (inDeck ? const Color(0xFFD89B2B) : null),
                          ),
                          onTap: () => _launchTrainer(o, initialStage: 0),
                        ),
                      );
                    }),
                  ],
                ),

                // TAB 2: Full Bundled SQLite ECO Openings Database (3,600+ lines)
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'Search all openings (Fried Liver, Najdorf, King\'s Gambit, C57…)',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) {
                          _dbSearch = v;
                          _searchDb(v);
                        },
                      ),
                    ),
                    SizedBox(
                      height: 40,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final code in ['ALL', 'A', 'B', 'C', 'D', 'E'])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(code == 'ALL' ? 'All ECO' : 'ECO $code', style: const TextStyle(fontSize: 11.5)),
                                selected: _ecoFilter == code,
                                onSelected: (_) {
                                  setState(() => _ecoFilter = code);
                                  _searchDb(_dbSearch);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_dbLoading) const LinearProgressIndicator(minHeight: 2),
                    Expanded(
                      child: _dbResults.isEmpty && !_dbLoading
                          ? const Center(child: Text('No openings matched your search.'))
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                              itemCount: _dbResults.length,
                              itemBuilder: (context, idx) {
                                final row = _dbResults[idx];
                                final eco = row['eco'] as String? ?? '';
                                final name = row['name'] as String? ?? '';
                                final pgn = row['pgn'] as String? ?? '';
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    title: Text('$eco · $name', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                                    subtitle: Text(pgn, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                                    trailing: const Icon(Icons.play_arrow_rounded, color: Color(0xFF3692E7)),
                                    onTap: () {
                                      showModalBottomSheet<void>(
                                        context: context,
                                        builder: (ctx) => SafeArea(
                                          child: Wrap(
                                            children: [
                                              ListTile(
                                                title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                                subtitle: Text('$eco · $pgn'),
                                              ),
                                              ListTile(
                                                leading: const Icon(Icons.circle_outlined),
                                                title: const Text('Learn & Drill as White'),
                                                onTap: () {
                                                  Navigator.pop(ctx);
                                                  _launchTrainer(_openingFromDbRow(row, Side.white));
                                                },
                                              ),
                                              ListTile(
                                                leading: const Icon(Icons.circle),
                                                title: const Text('Learn & Drill as Black'),
                                                onTap: () {
                                                  Navigator.pop(ctx);
                                                  _launchTrainer(_openingFromDbRow(row, Side.black));
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),

                // TAB 3: Personal Memorize Drill Deck
                _deck.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Your Drill Deck is empty.\nOpen any line from Roadmap or All ECO DB, watch the Voice Demo, pass the Test, then tap "Add to Drill Deck".',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _deck.length,
                        itemBuilder: (context, idx) {
                          final item = _deck[idx];
                          final id = item['id'] as String? ?? '';
                          final side = (item['side'] == 'b' || item['side'] == 'black') ? Side.black : Side.white;
                          final moves = (item['line'] as List<dynamic>? ?? []).map((e) => e.toString()).toList();
                          final op = RoadmapOpening(
                            id: id,
                            style: _style,
                            side: side,
                            eco: item['eco'] as String? ?? '',
                            title: item['title'] as String? ?? 'Opening Line',
                            family: item['family'] as String? ?? 'Drill Deck',
                            difficulty: item['difficulty'] as String? ?? 'Saved',
                            line: moves,
                            overview: item['overview'] as String? ?? '',
                            stepNotes: (item['stepNotes'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
                            trapTip: item['trapTip'] as String? ?? '',
                          );
                          final reps = item['reps'] as int? ?? 0;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              leading: const Icon(Icons.bolt_rounded, color: Color(0xFFD89B2B)),
                              title: Text('${op.title} (${op.eco})', style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text('${side == Side.white ? "White" : "Black"} · Reviewed $reps times\n${op.pgnPreview}'),
                              isThreeLine: true,
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  await StudioStore.removeOpeningDrill(id);
                                  _loadState();
                                },
                              ),
                              onTap: () => _launchTrainer(op, initialStage: 1),
                            ),
                          );
                        },
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 3-Stage Step-by-Step Trainer:
/// Stage 0: Voice Demo (auto walkthrough with green arrow & spoken coach script)
/// Stage 1: Interactive Test (play from memory on real chessground board with hints)
/// Stage 2: Memorize & Add to Drill Deck (spaced repetition deck)
class OpeningTrainerScreen extends ConsumerStatefulWidget {
  const OpeningTrainerScreen({
    required this.opening,
    this.initialStage = 0,
    super.key,
  });

  final RoadmapOpening opening;
  final int initialStage;

  static Route<dynamic> buildRoute({required RoadmapOpening opening, int initialStage = 0}) {
    return buildScreenRoute(
      screen: OpeningTrainerScreen(opening: opening, initialStage: initialStage),
    );
  }

  @override
  ConsumerState<OpeningTrainerScreen> createState() => _OpeningTrainerScreenState();
}

class _OpeningTrainerScreenState extends ConsumerState<OpeningTrainerScreen> {
  late int _stage = widget.initialStage; // 0 demo | 1 test | 2 added
  ChessboardController? _controller;
  Position _pos = Chess.initial;
  int _ply = 0;
  Move? _lastMove;
  bool _playingDemo = false;
  Timer? _demoTimer;
  int _hintTier = 0;
  int _mistakes = 0;
  bool _testDone = false;
  bool _inDeck = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _checkDeck();
    _resetBoardForStage(_stage);
  }

  @override
  void dispose() {
    _demoTimer?.cancel();
    _controller?.dispose();
    VoiceCoach.stop();
    super.dispose();
  }

  Future<void> _checkDeck() async {
    final deck = await StudioStore.getOpeningDrillDeck();
    if (mounted) {
      setState(() => _inDeck = deck.any((e) => e['id'] == widget.opening.id));
    }
  }

  GameData _gameData(Position pos, {required bool allowPlay, Move? last}) {
    final prefs = ref.read(boardPreferencesProvider);
    final side = allowPlay
        ? (pos.turn == Side.white ? PlayerSide.white : PlayerSide.black)
        : PlayerSide.none;
    return buildGameData(
      fen: pos.fen,
      variant: Variant.standard,
      position: pos,
      playerSide: side,
      lastMove: last,
      castlingMethod: prefs.castlingMethod,
      boardHighlights: prefs.boardHighlights,
    );
  }

  void _syncBoard(Position pos, {required bool allowPlay, Move? last}) {
    final data = _gameData(pos, allowPlay: allowPlay, last: last);
    if (_controller == null) {
      _controller = ChessboardController(game: data);
    } else {
      _controller!.updatePosition(data, resetPremove: true);
    }
  }

  Position _positionAtPly(int targetPly) {
    Position p = Chess.initial;
    for (var i = 0; i < targetPly && i < widget.opening.line.length; i++) {
      final mv = p.parseSan(widget.opening.line[i]);
      if (mv is NormalMove) p = p.play(mv);
    }
    return p;
  }

  Move? _moveAtPly(int targetPly) {
    if (targetPly <= 0 || targetPly > widget.opening.line.length) return null;
    final p = _positionAtPly(targetPly - 1);
    final mv = p.parseSan(widget.opening.line[targetPly - 1]);
    return mv is NormalMove ? mv : null;
  }

  void _resetBoardForStage(int stage) {
    _demoTimer?.cancel();
    VoiceCoach.stop();
    if (stage == 0) {
      final p = Chess.initial;
      _syncBoard(p, allowPlay: false, last: null);
      setState(() {
        _stage = 0;
        _pos = p;
        _ply = 0;
        _lastMove = null;
        _playingDemo = false;
        _hintTier = 0;
        _testDone = false;
        _message = 'Tap "Play Voice Demo" to watch & hear every move explained step by step.';
      });
    } else {
      Position p = Chess.initial;
      int ply = 0;
      Move? last;
      String msg = 'Your turn! Play the first move for White.';
      if (widget.opening.side == Side.black && widget.opening.line.isNotEmpty) {
        final mv = p.parseSan(widget.opening.line.first);
        if (mv is NormalMove) {
          p = p.play(mv);
          last = mv;
          ply = 1;
          msg = 'Opponent played ${widget.opening.line.first}. Play your Black response!';
        }
      }
      _syncBoard(p, allowPlay: true, last: last);
      setState(() {
        _stage = 1;
        _pos = p;
        _ply = ply;
        _lastMove = last;
        _playingDemo = false;
        _hintTier = 0;
        _mistakes = 0;
        _testDone = false;
        _message = msg;
      });
    }
  }

  void _stepDemoTo(int targetPly, {bool speak = true}) {
    final clamped = targetPly.clamp(0, widget.opening.line.length);
    final p = _positionAtPly(clamped);
    final mv = _moveAtPly(clamped);
    if (mv != null) {
      ref.read(moveFeedbackServiceProvider).replayedMove(
            SanMove(widget.opening.line[clamped - 1], mv),
          );
    }
    _syncBoard(p, allowPlay: false, last: mv);
    final note = clamped == 0
        ? widget.opening.overview
        : widget.opening.noteForPly(clamped - 1);
    setState(() {
      _pos = p;
      _ply = clamped;
      _lastMove = mv;
      _message = clamped == 0
          ? widget.opening.overview
          : '${(clamped - 1) ~/ 2 + 1}${(clamped - 1).isEven ? "." : "..."} ${widget.opening.line[clamped - 1]} — $note';
    });
    if (speak) {
      VoiceCoach.speak(note, force: true);
    }
  }

  void _toggleDemoAutoPlay() {
    if (_playingDemo) {
      _demoTimer?.cancel();
      VoiceCoach.stop();
      setState(() => _playingDemo = false);
      return;
    }
    if (_ply >= widget.opening.line.length) {
      _stepDemoTo(0, speak: false);
    }
    setState(() => _playingDemo = true);
    _stepDemoTo(_ply + 1, speak: true);
    _demoTimer = Timer.periodic(const Duration(milliseconds: 3400), (t) {
      if (!mounted || !_playingDemo) {
        t.cancel();
        return;
      }
      if (_ply >= widget.opening.line.length) {
        t.cancel();
        setState(() {
          _playingDemo = false;
          _message = 'Demo complete! Tap "Start Test" to prove you know it.';
        });
        return;
      }
      _stepDemoTo(_ply + 1, speak: true);
    });
  }

  Set<Shape> _boardShapes() {
    if (_stage == 0 && _ply < widget.opening.line.length) {
      final mv = _pos.parseSan(widget.opening.line[_ply]);
      if (mv is NormalMove) {
        return {Arrow(color: ShapeColor.green.color, orig: mv.from, dest: mv.to)};
      }
    } else if (_stage == 1 && !_testDone && _hintTier >= 1 && _ply < widget.opening.line.length) {
      final mv = _pos.parseSan(widget.opening.line[_ply]);
      if (mv is NormalMove) {
        return _hintTier == 1
            ? {Circle(color: ShapeColor.yellow.color, orig: mv.from)}
            : {Arrow(color: ShapeColor.green.color, orig: mv.from, dest: mv.to)};
      }
    }
    return const {};
  }

  Future<void> _onTestMove(Move rawMove) async {
    if (_stage != 1 || _testDone || rawMove is! NormalMove) return;
    if (!_pos.isLegal(rawMove)) {
      _syncBoard(_pos, allowPlay: true, last: _lastMove);
      return;
    }
    final played = _pos.makeSan(rawMove);
    final expected = widget.opening.line[_ply];

    if (_stripSanMarks(played.$2) == _stripSanMarks(expected)) {
      var nextPos = played.$1;
      var nextPly = _ply + 1;
      ref.read(moveFeedbackServiceProvider).playedMove(SanMove(played.$2, rawMove));
      final doneNow = nextPly >= widget.opening.line.length;
      _syncBoard(nextPos, allowPlay: !doneNow, last: rawMove);
      setState(() {
        _pos = nextPos;
        _ply = nextPly;
        _lastMove = rawMove;
        _hintTier = 0;
        _message = 'Correct: ${played.$2}! ${widget.opening.noteForPly(nextPly - 1)}';
      });
      if (doneNow) {
        _finishTest();
        return;
      }

      await Future<void>.delayed(const Duration(milliseconds: 420));
      if (!mounted || _stage != 1) return;
      final replySan = widget.opening.line[nextPly];
      final replyMv = nextPos.parseSan(replySan);
      if (replyMv is NormalMove) {
        final after = nextPos.makeSan(replyMv);
        nextPos = after.$1;
        nextPly++;
        ref.read(moveFeedbackServiceProvider).replayedMove(SanMove(after.$2, replyMv));
        final doneAfter = nextPly >= widget.opening.line.length;
        _syncBoard(nextPos, allowPlay: !doneAfter, last: replyMv);
        setState(() {
          _pos = nextPos;
          _ply = nextPly;
          _lastMove = replyMv;
          _message = doneAfter
              ? 'Opponent played $replySan — Test passed!'
              : 'Opponent played $replySan. Find your next move!';
        });
        if (doneAfter) _finishTest();
      }
    } else {
      ref.read(soundServiceProvider).play(Sound.error);
      _syncBoard(_pos, allowPlay: true, last: _lastMove);
      setState(() {
        _mistakes++;
        _message = '${played.$2} is not the line move. Try again or tap Hint.';
      });
    }
  }

  Future<void> _finishTest() async {
    ref.read(soundServiceProvider).play(Sound.confirmation);
    await StudioStore.markDrillMastered(widget.opening.id);
    if (!mounted) return;
    setState(() {
      _testDone = true;
      _stage = 2;
      _message = 'Test passed with $_mistakes mistake(s)! Save it to your Drill Deck to memorize it forever.';
    });
    VoiceCoach.speak('Excellent! You passed ${widget.opening.title}. Add it to your drill deck to memorize it.', force: true);
  }

  Future<void> _addToDeck() async {
    final op = widget.opening;
    await StudioStore.upsertOpeningDrill({
      'id': op.id,
      'eco': op.eco,
      'title': op.title,
      'family': op.family,
      'difficulty': op.difficulty,
      'side': op.side == Side.black ? 'b' : 'w',
      'line': op.line,
      'overview': op.overview,
      'stepNotes': op.stepNotes,
      'trapTip': op.trapTip,
      'reps': 1,
    });
    if (!mounted) return;
    setState(() => _inDeck = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added "${op.title}" to your Drill Deck!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(boardPreferencesProvider);
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();

    final op = widget.opening;
    final pct = op.line.isEmpty ? 0.0 : (_ply / op.line.length).clamp(0.0, 1.0);

    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text('${op.title} (${op.eco})'),
        actions: [
          IconButton(
            tooltip: 'Piece style',
            icon: const Icon(Icons.extension_outlined),
            onPressed: () => Navigator.of(context).push(PieceSetScreen.buildRoute()),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boardSize = (constraints.maxWidth - 16).clamp(240.0, 520.0);
            return ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              children: [
                // 3-Stage Stepper Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      _StagePill(label: '1. Voice Demo', active: _stage == 0, done: _stage > 0, onTap: () => _resetBoardForStage(0)),
                      const SizedBox(width: 6),
                      _StagePill(label: '2. Test', active: _stage == 1, done: _testDone, onTap: () => _resetBoardForStage(1)),
                      const SizedBox(width: 6),
                      _StagePill(label: '3. Drill Deck', active: _stage == 2, done: _inDeck, onTap: _addToDeck),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: pct, minHeight: 5, color: const Color(0xFF629924)),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: BoardWidget(
                    size: boardSize,
                    orientation: op.side,
                    controller: controller,
                    shapes: _boardShapes(),
                    settings: prefs
                        .toBoardSettings(Variant.standard, appBrightness: Theme.of(context).brightness)
                        .copyWith(enablePremoves: false, borderRadius: Styles.boardBorderRadius),
                    onMove: (move, {viaDragAndDrop}) => _onTestMove(move),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _testDone
                          ? const Color(0xFF629924).withValues(alpha: 0.16)
                          : Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(_message, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (int i = 0; i < op.line.length; i++)
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: _stage == 0 ? () => _stepDemoTo(i + 1) : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: (_ply == i + 1
                                      ? const Color(0xFF629924)
                                      : Theme.of(context).colorScheme.surfaceContainerHigh)
                                  .withValues(alpha: _ply == i + 1 ? 0.28 : 0.9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${i.isEven ? "${(i ~/ 2) + 1}. " : ""}${op.line[i]}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: _ply == i + 1 ? FontWeight.w800 : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_stage == 0) ...[
                        FilledButton.icon(
                          icon: Icon(_playingDemo ? Icons.pause : Icons.play_arrow_rounded),
                          label: Text(_playingDemo ? 'Pause Demo' : 'Play Voice Demo'),
                          onPressed: _toggleDemoAutoPlay,
                        ),
                        OutlinedButton(
                          onPressed: _ply > 0 ? () => _stepDemoTo(0) : null,
                          child: const Text('|< Start'),
                        ),
                        OutlinedButton(
                          onPressed: _ply > 0 ? () => _stepDemoTo(_ply - 1) : null,
                          child: const Text('< Prev'),
                        ),
                        OutlinedButton(
                          onPressed: _ply < op.line.length ? () => _stepDemoTo(_ply + 1) : null,
                          child: const Text('Next >'),
                        ),
                        OutlinedButton(
                          onPressed: _ply < op.line.length ? () => _stepDemoTo(op.line.length) : null,
                          child: const Text('End >|'),
                        ),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.quiz_outlined, size: 18),
                          label: const Text('Start Test'),
                          onPressed: () => _resetBoardForStage(1),
                        ),
                      ] else if (_stage == 1) ...[
                        OutlinedButton.icon(
                          icon: const Icon(Icons.lightbulb_outline, size: 18),
                          label: Text(_hintTier == 0 ? 'Hint' : _hintTier == 1 ? 'Show Arrow' : 'Arrow On'),
                          onPressed: () => setState(() => _hintTier = (_hintTier + 1).clamp(0, 2)),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Retry'),
                          onPressed: () => _resetBoardForStage(1),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.record_voice_over_outlined, size: 18),
                          label: const Text('Voice Demo'),
                          onPressed: () => _resetBoardForStage(0),
                        ),
                      ] else ...[
                        FilledButton.icon(
                          icon: Icon(_inDeck ? Icons.check : Icons.bookmark_add_outlined),
                          label: Text(_inDeck ? 'Saved in Drill Deck' : 'Add to Drill Deck'),
                          onPressed: _inDeck ? null : _addToDeck,
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Test Again'),
                          onPressed: () => _resetBoardForStage(1),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD89B2B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('Trap / Tip: ${op.trapTip}', style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StagePill extends StatelessWidget {
  const _StagePill({
    required this.label,
    required this.active,
    required this.done,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? const Color(0xFF3692E7)
        : done
            ? const Color(0xFF629924).withValues(alpha: 0.25)
            : Theme.of(context).colorScheme.surfaceContainerHigh;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : null,
            ),
          ),
        ),
      ),
    );
  }
}


class _TreeBranch {
  const _TreeBranch({
    required this.san,
    required this.variations,
    required this.sampleEco,
    required this.sampleName,
    required this.isSharp,
  });

  final String san;
  final int variations;
  final String sampleEco;
  final String sampleName;
  final bool isSharp;
}

/// Interactive Opening Tree:
/// Pick White (1.e4, 1.d4, 1.c4, 1.Nf3) or Black (vs 1.e4: Sicilian/Caro-Kann/French/e5,
/// vs 1.d4: QGD/KID/Slav/Nimzo), see how many variations/problems exist ahead, filter
/// Solid vs Sharp book styles, and launch straight into Coach Mode with Opening Guide!
class _OpeningTreeTab extends ConsumerStatefulWidget {
  const _OpeningTreeTab({
    required this.progress,
    required this.onDeckChanged,
  });

  final Map<String, Map<String, dynamic>> progress;
  final VoidCallback onDeckChanged;

  @override
  ConsumerState<_OpeningTreeTab> createState() => _OpeningTreeTabState();
}

class _OpeningTreeTabState extends ConsumerState<_OpeningTreeTab> {
  Side _side = Side.white;
  List<String> _moves = [];
  String _styleFilter = 'all'; // 'all' | 'solid' | 'sharp'
  bool _loading = false;
  int _totalVariations = 0;
  String _currentName = 'Starting Position';
  String _currentEco = '';
  List<_TreeBranch> _branches = const [];

  @override
  void initState() {
    super.initState();
    _queryTree();
  }

  static bool _isSharp(String name) {
    final l = name.toLowerCase();
    return l.contains('gambit') ||
        l.contains('attack') ||
        l.contains('fried liver') ||
        l.contains('dragon') ||
        l.contains('traxler') ||
        l.contains('najdorf') ||
        l.contains('counter') ||
        l.contains('evans') ||
        l.contains('smith-morra') ||
        l.contains('budapest') ||
        l.contains('sicilian');
  }

  static String _toPgn(List<String> moves) {
    if (moves.isEmpty) return '';
    final b = StringBuffer();
    for (int i = 0; i < moves.length; i++) {
      if (i.isEven) b.write('${(i ~/ 2) + 1}. ');
      b.write('${moves[i]} ');
    }
    return b.toString().trim();
  }

  static List<String> _tokens(String pgn) {
    return pgn
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && !RegExp(r'^\d+\.+$').hasMatch(t))
        .toList();
  }

  Position _currentPos() {
    Position p = Chess.initial;
    for (final s in _moves) {
      final mv = p.parseSan(s);
      if (mv is NormalMove) p = p.play(mv);
    }
    return p;
  }

  Future<void> _queryTree() async {
    setState(() => _loading = true);
    try {
      final db = await ref.read(openingsDatabaseProvider.future);
      final prefix = _toPgn(_moves);
      final rows = prefix.isEmpty
          ? await db.rawQuery('SELECT eco, name, pgn FROM openings')
          : await db.query(
              'openings',
              columns: ['eco', 'name', 'pgn'],
              where: 'pgn LIKE ?',
              whereArgs: ['$prefix%'],
            );

      int total = 0;
      String exactName = _moves.isEmpty ? 'Starting Position' : _currentName;
      String exactEco = _moves.isEmpty ? '' : _currentEco;
      final Map<String, ({int n, String eco, String name, bool sharp})> grouped = {};

      for (final r in rows) {
        final pgn = (r['pgn'] as String? ?? '').trim();
        final eco = (r['eco'] as String? ?? '').trim();
        final name = (r['name'] as String? ?? '').trim();
        final toks = _tokens(pgn);
        if (toks.length < _moves.length) continue;
        bool ok = true;
        for (int i = 0; i < _moves.length; i++) {
          if (toks[i] != _moves[i]) {
            ok = false;
            break;
          }
        }
        if (!ok) continue;
        total++;
        if (toks.length == _moves.length) {
          exactName = name;
          exactEco = eco;
          continue;
        }
        final next = toks[_moves.length];
        final prev = grouped[next];
        final sharp = _isSharp(name);
        if (prev == null) {
          grouped[next] = (n: 1, eco: eco, name: name, sharp: sharp);
        } else {
          grouped[next] = (
            n: prev.n + 1,
            eco: prev.eco,
            name: prev.name,
            sharp: prev.sharp || sharp,
          );
        }
      }

      final branches = grouped.entries
          .map(
            (e) => _TreeBranch(
              san: e.key,
              variations: e.value.n,
              sampleEco: e.value.eco,
              sampleName: e.value.name,
              isSharp: e.value.sharp,
            ),
          )
          .toList()
        ..sort((a, b) => b.variations.compareTo(a.variations));

      if (mounted) {
        setState(() {
          _loading = false;
          _totalVariations = total;
          _currentName = exactName;
          _currentEco = exactEco;
          _branches = branches;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setLine(List<String> moves, {Side? side}) {
    setState(() {
      if (side != null) _side = side;
      _moves = List<String>.from(moves);
    });
    _queryTree();
  }

  void _pushMove(String san) {
    setState(() => _moves = [..._moves, san]);
    _queryTree();
  }

  void _popMove() {
    if (_moves.isEmpty) return;
    setState(() => _moves = _moves.sublist(0, _moves.length - 1));
    _queryTree();
  }

  Future<void> _saveCurrentToDeck() async {
    if (_moves.isEmpty) return;
    final id = 'tree_${_moves.join("_")}';
    await StudioStore.upsertOpeningDrill({
      'id': id,
      'title': _currentName,
      'eco': _currentEco,
      'side': _side == Side.white ? 'w' : 'b',
      'line': _moves,
      'family': 'Opening Tree',
      'difficulty': '$_totalVariations variations',
      'overview': 'Branch from your Opening Tree: $_toPgn(_moves)',
    });
    widget.onDeckChanged();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved branch to your Drill Deck!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pos = _currentPos();
    final key = _currentEco.isNotEmpty ? '$_currentEco:$_currentName' : _currentName;
    final stats = widget.progress[key];
    final cleanCount = stats?['clean'] as int? ?? 0;
    final mistakeCount = stats?['mistakes'] as int? ?? 0;

    final shownBranches = _branches.where((b) {
      if (_styleFilter == 'solid') return !b.isSharp;
      if (_styleFilter == 'sharp') return b.isSharp;
      return true;
    }).toList();

    final quickPaths = _side == Side.white
        ? <({String label, List<String> moves})>[
            (label: '1. e4', moves: ['e4']),
            (label: '1. d4', moves: ['d4']),
            (label: '1. c4', moves: ['c4']),
            (label: '1. Nf3', moves: ['Nf3']),
            (label: 'Italian', moves: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4']),
            (label: 'London', moves: ['d4', 'd5', 'Bf4']),
          ]
        : <({String label, List<String> moves})>[
            (label: 'vs e4: Sicilian', moves: ['e4', 'c5']),
            (label: 'vs e4: Caro-Kann', moves: ['e4', 'c6']),
            (label: 'vs e4: French', moves: ['e4', 'e6']),
            (label: 'vs e4: 1...e5', moves: ['e4', 'e5']),
            (label: 'vs d4: QGD', moves: ['d4', 'd5', 'c4', 'e6']),
            (label: 'vs d4: KID', moves: ['d4', 'Nf6', 'c4', 'g6']),
          ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Side selector (White or Black)
        SegmentedButton<Side>(
          segments: const [
            ButtonSegment(value: Side.white, label: Text('Play as White')),
            ButtonSegment(value: Side.black, label: Text('Play as Black')),
          ],
          selected: {_side},
          onSelectionChanged: (s) => setState(() => _side = s.first),
        ),
        const SizedBox(height: 10),

        // Quick-start root branches
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final qp in quickPaths)
              ActionChip(
                label: Text(qp.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                onPressed: () => _setLine(qp.moves),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Live Board Preview + Variation/Problem Count Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BoardThumbnail(
                  size: 108,
                  orientation: _side,
                  fen: pos.fen,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _currentEco.isNotEmpty ? '$_currentEco · $_currentName' : _currentName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _moves.isEmpty ? 'Pick your first move below' : _toPgn(_moves),
                        style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$_totalVariations lines you may face next',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF629924)),
                      ),
                      if (cleanCount > 0 || mistakeCount > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Coach progress: $cleanCount clean · $mistakeCount mistakes',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Actions: Practice in Coach Mode, Back, Reset, Save to Deck
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.psychology_alt_outlined, size: 18),
              label: const Text('Practice in Coach Mode'),
              onPressed: () {
                Navigator.of(context).push(
                  CoachModeScreen.buildRoute(
                    initialMoves: _moves,
                    initialSide: _side,
                    focusOpeningTitle: _currentName,
                    enableOpeningGuide: true,
                  ),
                ).then((_) => widget.onDeckChanged());
              },
            ),
            if (_moves.isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('Back'),
                onPressed: _popMove,
              ),
            if (_moves.isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Reset'),
                onPressed: () => _setLine([]),
              ),
            if (_moves.isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                label: const Text('Add to Deck'),
                onPressed: _saveCurrentToDeck,
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Book Move Style Filter (Solid vs Sharp)
        Row(
          children: [
            const Expanded(
              child: Text('Next Book Moves', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
            ),
            for (final st in [('all', 'All'), ('solid', 'Solid'), ('sharp', 'Sharp')])
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(st.$2, style: const TextStyle(fontSize: 11)),
                  selected: _styleFilter == st.$1,
                  onSelected: (_) => setState(() => _styleFilter = st.$1),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),

        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (shownBranches.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('End of indexed theory here — tap "Practice in Coach Mode" to continue playing and drilling!'),
            ),
          )
        else
          for (final b in shownBranches.take(20))
            Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: (b.isSharp ? const Color(0xFFE58F2A) : const Color(0xFF3692E7))
                      .withValues(alpha: 0.16),
                  child: Icon(
                    b.isSharp ? Icons.local_fire_department_outlined : Icons.shield_outlined,
                    size: 17,
                    color: b.isSharp ? const Color(0xFFE58F2A) : const Color(0xFF3692E7),
                  ),
                ),
                title: Text(
                  '${_moves.length.isEven ? "${(_moves.length ~/ 2) + 1}." : "${(_moves.length ~/ 2) + 1}..."} ${b.san}  (${b.variations} variations)',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                subtitle: Text(
                  '${b.isSharp ? "Sharp / Tactical" : "Solid / Mainline"} · ${b.sampleName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _pushMove(b.san),
              ),
            ),
      ],
    );
  }
}
