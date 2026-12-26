import 'package:collection/collection.dart';
import 'package:dartchess/dartchess.dart';
import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/utils/studio_store.dart';
import 'package:lichess_mobile/src/utils/voice_coach.dart';
import 'package:lichess_mobile/src/view/drills/drills_data.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';

String _pieceGlyph(Piece p) {
  return switch ((p.color, p.role)) {
    (Side.white, Role.king) => '♔',
    (Side.white, Role.queen) => '♕',
    (Side.white, Role.rook) => '♖',
    (Side.white, Role.bishop) => '♗',
    (Side.white, Role.knight) => '♘',
    (Side.white, Role.pawn) => '♙',
    (Side.black, Role.king) => '♚',
    (Side.black, Role.queen) => '♛',
    (Side.black, Role.rook) => '♜',
    (Side.black, Role.bishop) => '♝',
    (Side.black, Role.knight) => '♞',
    (Side.black, Role.pawn) => '♟',
  };
}

String _stripSan(String s) => s.replaceAll(RegExp(r'[+#!?]'), '');

/// Chessly-style Opening, Middlegame, and Endgame Mates Hub (outside Learn).
class DrillsHubScreen extends StatefulWidget {
  const DrillsHubScreen({this.initialCategory = DrillCategory.opening, this.initialDrillId, super.key});

  final DrillCategory initialCategory;
  final String? initialDrillId;

  static Route<dynamic> buildRoute({
    DrillCategory initialCategory = DrillCategory.opening,
    String? initialDrillId,
  }) {
    return buildScreenRoute(
      screen: DrillsHubScreen(
        initialCategory: initialCategory,
        initialDrillId: initialDrillId,
      ),
    );
  }

  @override
  State<DrillsHubScreen> createState() => _DrillsHubScreenState();
}

class _DrillsHubScreenState extends State<DrillsHubScreen> {
  late DrillCategory _category = widget.initialCategory;
  List<String> _mastered = const [];
  DrillDefinition? _active;
  Position? _pos;
  int _stepIdx = 0;
  Square? _selected;
  Square? _lastFrom;
  Square? _lastTo;
  int _hintTier = 0;
  int _streak = 0;
  bool _blindfold = false;
  bool _done = false;
  String _feedback = '';

  @override
  void initState() {
    super.initState();
    StudioStore.getMasteredDrills().then((list) {
      if (mounted) setState(() => _mastered = list);
    });
    if (widget.initialDrillId != null) {
      final found = kAllDrills.where((d) => d.id == widget.initialDrillId).firstOrNull;
      if (found != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _startDrill(found));
      }
    }
  }

  @override
  void dispose() {
    VoiceCoach.stop();
    super.dispose();
  }

  void _startDrill(DrillDefinition drill) {
    final setup = Setup.parseFen(drill.startFen);
    Position pos = Chess.fromSetup(setup);
    int idx = 0;
    Square? lf;
    Square? lt;
    String msg = 'Your turn! ${drill.concept}';

    if (pos.turn != drill.side && drill.line.isNotEmpty) {
      final mv = pos.parseSan(drill.line.first);
      if (mv is NormalMove) {
        lf = mv.from;
        lt = mv.to;
        pos = pos.play(mv);
        idx = 1;
        msg = 'Opponent played ${drill.line.first}. Find your best reply!';
      }
    }

    setState(() {
      _active = drill;
      _category = drill.category;
      _pos = pos;
      _stepIdx = idx;
      _selected = null;
      _lastFrom = lf;
      _lastTo = lt;
      _hintTier = 0;
      _done = false;
      _feedback = msg;
    });
  }

  Future<void> _tryMove(Square from, Square to) async {
    final drill = _active;
    final pos = _pos;
    if (drill == null || pos == null || _done) return;

    NormalMove candidate = NormalMove(from: from, to: to);
    final piece = pos.board.pieceAt(from);
    if (piece?.role == Role.pawn && (to.rank == Rank.eighth || to.rank == Rank.first)) {
      candidate = NormalMove(from: from, to: to, promotion: Role.queen);
    }

    if (!pos.isLegal(candidate)) {
      setState(() => _selected = null);
      return;
    }

    final playedTuple = pos.makeSan(candidate);
    final playedSan = playedTuple.$2;
    final expectedSan = drill.line[_stepIdx];

    if (_stripSan(playedSan) == _stripSan(expectedSan)) {
      var nextPos = playedTuple.$1;
      var nextIdx = _stepIdx + 1;

      setState(() {
        _pos = nextPos;
        _stepIdx = nextIdx;
        _selected = null;
        _lastFrom = from;
        _lastTo = to;
        _hintTier = 0;
        _streak++;
        _feedback = 'Great move: $playedSan!';
      });

      if (nextIdx >= drill.line.length) {
        await StudioStore.markDrillMastered(drill.id);
        final refreshed = await StudioStore.getMasteredDrills();
        if (mounted) {
          setState(() {
            _done = true;
            _mastered = refreshed;
            _feedback = 'Drill mastered! ${drill.concept}';
          });
        }
        VoiceCoach.speak('Well done! You completed ${drill.title}.');
        return;
      }

      await Future<void>.delayed(const Duration(milliseconds: 420));
      if (!mounted || _active?.id != drill.id) return;
      final replySan = drill.line[nextIdx];
      final replyMove = nextPos.parseSan(replySan);
      if (replyMove is NormalMove) {
        nextPos = nextPos.play(replyMove);
        nextIdx++;
        setState(() {
          _pos = nextPos;
          _stepIdx = nextIdx;
          _lastFrom = replyMove.from;
          _lastTo = replyMove.to;
          _feedback = nextIdx >= drill.line.length
              ? 'Line complete! ${drill.concept}'
              : 'Opponent replied $replySan. Keep going!';
        });
        if (nextIdx >= drill.line.length) {
          await StudioStore.markDrillMastered(drill.id);
          final refreshed = await StudioStore.getMasteredDrills();
          if (mounted) {
            setState(() {
              _done = true;
              _mastered = refreshed;
            });
          }
          VoiceCoach.speak('Line complete! Great work on ${drill.title}.');
        }
      }
    } else {
      setState(() {
        _selected = null;
        _streak = 0;
        _feedback = '$playedSan is not the drill move. Try again or tap Hint.';
      });
    }
  }

  Widget _buildInteractiveBoard(DrillDefinition drill, Position pos) {
    final flipped = drill.side == Side.black;
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: Colors.black45, width: 2)),
        child: GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
          itemCount: 64,
          itemBuilder: (context, idx) {
            final row = idx ~/ 8;
            final col = idx % 8;
            final rankIdx = flipped ? row : 7 - row;
            final fileIdx = flipped ? 7 - col : col;
            final sq = Square.fromCoords(File.values[fileIdx], Rank.values[rankIdx]);
            final piece = pos.board.pieceAt(sq);
            final isLight = (fileIdx + rankIdx) % 2 == 1;
            final isSelected = _selected == sq;
            final isLast = _lastFrom == sq || _lastTo == sq;

            Color bg = isLight ? const Color(0xFFF0D9B5) : const Color(0xFFB58863);
            if (isLast) bg = isLight ? const Color(0xFFCDD26A) : const Color(0xFFAAA23A);
            if (isSelected) bg = const Color(0xFFD8D97C);

            return GestureDetector(
              onTap: () {
                if (_done) return;
                if (_selected != null && _selected != sq) {
                  _tryMove(_selected!, sq);
                } else if (piece != null && piece.color == pos.turn) {
                  setState(() => _selected = sq);
                } else {
                  setState(() => _selected = null);
                }
              },
              child: Container(
                color: bg,
                alignment: Alignment.center,
                child: (!_blindfold && piece != null)
                    ? Text(
                        _pieceGlyph(piece),
                        style: TextStyle(
                          fontSize: 30,
                          height: 1.0,
                          color: piece.color == Side.white ? Colors.white : const Color(0xFF1A1A1A),
                          shadows: [
                            Shadow(
                              blurRadius: 2,
                              color: piece.color == Side.white ? Colors.black87 : Colors.white24,
                            ),
                          ],
                        ),
                      )
                    : null,
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final pos = _pos;

    if (active != null && pos != null) {
      final filtered = kAllDrills.where((d) => d.category == active.category).toList();
      return PlatformScaffold(
        appBar: PlatformAppBar(
          title: Text(active.title),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              VoiceCoach.stop();
              setState(() => _active = null);
            },
          ),
          actions: [
            IconButton(
              tooltip: _blindfold ? 'Show pieces' : 'Blindfold mode',
              icon: Icon(_blindfold ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _blindfold = !_blindfold),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${active.subtitle} · ${active.difficulty}', style: const TextStyle(fontSize: 12)),
                Text('Streak: $_streak', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFD89B2B))),
              ],
            ),
            const SizedBox(height: 10),
            _buildInteractiveBoard(active, pos),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(_feedback, style: const TextStyle(fontSize: 14)),
            ),
            if (_hintTier > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFD89B2B).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Hint 1: ${active.hintTier1}'),
                    if (_hintTier >= 2) Text('Hint 2: ${active.hintTier2}'),
                    if (_hintTier >= 3 && _stepIdx < active.line.length)
                      Text(
                        'Exact move: ${active.line[_stepIdx]}',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF81B64C)),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!_done)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.lightbulb_outline, size: 18),
                    label: Text(_hintTier == 0 ? 'Hint' : 'Hint ($_hintTier/3)'),
                    onPressed: () => setState(() => _hintTier = (_hintTier + 1).clamp(0, 3)),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                  onPressed: () => _startDrill(active),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                  label: const Text('Read Concept'),
                  onPressed: () => VoiceCoach.speak('${active.title}. ${active.concept}'),
                ),
                if (_done)
                  FilledButton.icon(
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('Next Drill'),
                    onPressed: () {
                      final cur = filtered.indexWhere((d) => d.id == active.id);
                      _startDrill(filtered[(cur + 1) % filtered.length]);
                    },
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final list = kAllDrills.where((d) => d.category == _category).toList();
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: const Text('Drills Hub'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Outside Learn · Spaced Repetition', style: TextStyle(fontSize: 12)),
                Text(
                  '${_mastered.length}/${kAllDrills.length} mastered',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF81B64C)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: DrillCategory.values.map((cat) {
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      label: Text(cat.label, style: const TextStyle(fontSize: 11)),
                      selected: _category == cat,
                      onSelected: (_) => setState(() => _category = cat),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: list.length,
              itemBuilder: (context, idx) {
                final d = list[idx];
                final done = _mastered.contains(d.id);
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(
                      done ? Icons.check_circle : Icons.play_circle_outline,
                      color: done ? const Color(0xFF629924) : const Color(0xFF3692E7),
                    ),
                    title: Text(d.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${d.subtitle} · ${d.difficulty}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _startDrill(d),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
