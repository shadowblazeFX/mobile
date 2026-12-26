import 'dart:async';
import 'dart:math';
import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/utils/studio_store.dart';
import 'package:lichess_mobile/src/utils/voice_coach.dart';
import 'package:lichess_mobile/src/view/drills/drills_data.dart';
import 'package:lichess_mobile/src/view/drills/drills_hub_screen.dart';
import 'package:lichess_mobile/src/view/watch/video_library_screen.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class AllInOneStudioScreen extends StatelessWidget {
  const AllInOneStudioScreen({super.key});

  static Route<dynamic> buildRoute() {
    return buildScreenRoute(screen: const AllInOneStudioScreen());
  }

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, String, VoidCallback)>[
      (Icons.bookmark_outlined, 'Blunder Notebook', 'Saved mistakes & review queue', () {
        Navigator.of(context).push(buildScreenRoute(screen: const _BlunderNotebookScreen()));
      }),
      (Icons.bolt_outlined, 'Daily Warmup Queue', 'Mixed opening, middlegame & endgame set', () {
        Navigator.of(context).push(DrillsHubScreen.buildRoute(initialCategory: DrillCategory.opening));
      }),
      (Icons.menu_book_outlined, 'Repertoire Builder & PGN Export', 'Save lines & share PGN', () {
        Navigator.of(context).push(buildScreenRoute(screen: const _RepertoireScreen()));
      }),
      (Icons.grid_on_outlined, 'Coordinate Sprint (30s)', 'Fast board vision trainer with high score', () {
        Navigator.of(context).push(buildScreenRoute(screen: const _CoordinateSprintScreen()));
      }),
      (Icons.explore_outlined, 'Endgame Rulebook', 'Lucena, Philidor, Opposition & square rule', () {
        Navigator.of(context).push(buildScreenRoute(screen: const _EndgameGuideScreen()));
      }),
      (Icons.checklist_outlined, 'Tactical Pattern Checklist', 'Track fork, pin, skewer & mate mastery', () {
        Navigator.of(context).push(buildScreenRoute(screen: const _PatternChecklistScreen()));
      }),
      (Icons.record_voice_over_outlined, 'Voice Coach Settings', 'Toggle TTS voice & playback speed', () {
        Navigator.of(context).push(buildScreenRoute(screen: const _VoiceCoachSettingsScreen()));
      }),
      (Icons.video_library_outlined, 'Video Library (Outside Learn)', 'Curated lichess.org/video hub', () {
        Navigator.of(context).push(VideoLibraryScreen.buildRoute());
      }),
      (Icons.open_in_browser_outlined, 'Lichess Opening Explorer Web', 'Open lichess.org/opening', () {
        launchUrl(Uri.parse('https://lichess.org/opening'), mode: LaunchMode.externalApplication);
      }),
      (Icons.school_outlined, 'Endgame Practice Web', 'Open lichess.org/practice', () {
        launchUrl(Uri.parse('https://lichess.org/practice'), mode: LaunchMode.externalApplication);
      }),
    ];

    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('All-in-One Chess Tools')),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, idx) {
          final (icon, title, sub, onTap) = items[idx];
          return Card(
            child: ListTile(
              leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(sub),
              trailing: const Icon(Icons.chevron_right),
              onTap: onTap,
            ),
          );
        },
      ),
    );
  }
}

class _BlunderNotebookScreen extends StatefulWidget {
  const _BlunderNotebookScreen();

  @override
  State<_BlunderNotebookScreen> createState() => _BlunderNotebookScreenState();
}

class _BlunderNotebookScreenState extends State<_BlunderNotebookScreen> {
  List<Map<String, dynamic>> _notes = const [];

  @override
  void initState() {
    super.initState();
    StudioStore.getBlunderNotes().then((list) {
      if (mounted) setState(() => _notes = list);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('Blunder Notebook')),
      body: _notes.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No saved reviews yet. Tap "Save to Notebook" inside any analyzed game review.'),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _notes.length,
              itemBuilder: (context, idx) {
                final n = _notes[idx];
                final solved = n['solved'] == true;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: IconButton(
                      icon: Icon(
                        solved ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: solved ? const Color(0xFF629924) : null,
                      ),
                      onPressed: () async {
                        final copy = List<Map<String, dynamic>>.from(_notes);
                        copy[idx] = {...n, 'solved': !solved};
                        await StudioStore.saveBlunderNotes(copy);
                        setState(() => _notes = copy);
                      },
                    ),
                    title: Text((n['title'] ?? 'Reviewed Game').toString()),
                    subtitle: Text((n['summary'] ?? '').toString()),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final copy = List<Map<String, dynamic>>.from(_notes)..removeAt(idx);
                        await StudioStore.saveBlunderNotes(copy);
                        setState(() => _notes = copy);
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _RepertoireScreen extends StatefulWidget {
  const _RepertoireScreen();

  @override
  State<_RepertoireScreen> createState() => _RepertoireScreenState();
}

class _RepertoireScreenState extends State<_RepertoireScreen> {
  final _nameCtrl = TextEditingController();
  final _pgnCtrl = TextEditingController();
  List<Map<String, dynamic>> _lines = const [];

  @override
  void initState() {
    super.initState();
    StudioStore.getRepertoireLines().then((l) {
      if (mounted) setState(() => _lines = l);
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pgnCtrl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _nameCtrl.text.trim();
    final pgn = _pgnCtrl.text.trim();
    if (name.isEmpty || pgn.isEmpty) return;
    final next = [
      <String, dynamic>{'name': name, 'pgn': pgn},
      ..._lines,
    ];
    await StudioStore.saveRepertoireLines(next);
    _nameCtrl.clear();
    _pgnCtrl.clear();
    if (mounted) setState(() => _lines = next);
  }

  @override
  Widget build(BuildContext context) {
    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('Repertoire Builder')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Opening line name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pgnCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'PGN moves (e.g. 1. e4 e5 2. Nf3 Nc6 3. Bc4)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save Line'),
            onPressed: _add,
          ),
          const SizedBox(height: 16),
          ..._lines.asMap().entries.map((entry) {
            final idx = entry.key;
            final l = entry.value;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text((l['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text((l['pgn'] ?? '').toString()),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(text: '${l['name']}\n${l['pgn']}'),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final copy = List<Map<String, dynamic>>.from(_lines)..removeAt(idx);
                        await StudioStore.saveRepertoireLines(copy);
                        setState(() => _lines = copy);
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _CoordinateSprintScreen extends StatefulWidget {
  const _CoordinateSprintScreen();

  @override
  State<_CoordinateSprintScreen> createState() => _CoordinateSprintScreenState();
}

class _CoordinateSprintScreenState extends State<_CoordinateSprintScreen> {
  static const _files = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];
  final _rng = Random();
  Timer? _timer;
  bool _running = false;
  int _timeLeft = 30;
  int _score = 0;
  int _best = 0;
  String _target = 'e4';

  @override
  void initState() {
    super.initState();
    StudioStore.getBestCoordScore().then((b) {
      if (mounted) setState(() => _best = b);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _nextTarget() => '${_files[_rng.nextInt(8)]}${1 + _rng.nextInt(8)}';

  void _start() {
    _timer?.cancel();
    setState(() {
      _running = true;
      _timeLeft = 30;
      _score = 0;
      _target = _nextTarget();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (_timeLeft <= 1) {
        t.cancel();
        await StudioStore.setBestCoordScore(_score);
        final best = await StudioStore.getBestCoordScore();
        if (mounted) {
          setState(() {
            _running = false;
            _timeLeft = 0;
            _best = best;
          });
        }
      } else {
        if (mounted) setState(() => _timeLeft--);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('Coordinate Sprint')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Score: $_score', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              Text('Time: ${_timeLeft}s', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              Text('Best: $_best', style: const TextStyle(fontSize: 16, color: Color(0xFFD89B2B))),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              _running ? _target : 'Ready',
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 12),
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
              itemCount: 64,
              itemBuilder: (context, idx) {
                final rank = 8 - (idx ~/ 8);
                final fileIdx = idx % 8;
                final sq = '${_files[fileIdx]}$rank';
                final isLight = (fileIdx + rank) % 2 == 1;
                return GestureDetector(
                  onTap: () {
                    if (!_running) return;
                    if (sq == _target) {
                      setState(() {
                        _score++;
                        _target = _nextTarget();
                      });
                    }
                  },
                  child: Container(
                    color: isLight ? const Color(0xFFF0D9B5) : const Color(0xFFB58863),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _start,
            child: Text(_running ? 'Restart Sprint' : 'Start 30s Sprint'),
          ),
        ],
      ),
    );
  }
}

class _EndgameGuideScreen extends StatelessWidget {
  const _EndgameGuideScreen();

  @override
  Widget build(BuildContext context) {
    final cards = <(String, String, String?)>[
      ('Rule of the Square', 'Check instantly if a king can catch a passed pawn by counting the square to promotion.', 'eg-opposition'),
      ('Lucena Position (Bridge)', 'Lift your rook to the 4th rank to shield vertical checks while the pawn promotes.', 'eg-lucena'),
      ('Philidor Defense (Draw)', 'Hold the 3rd/6th rank passively until the pawn advances, then check endlessly from behind.', 'eg-philidor'),
      ('Direct Opposition', 'Whoever does NOT have to move holds opposition and controls the entry squares.', 'eg-opposition'),
      ('Wrong-Color Rook Pawn', 'A bishop plus rook pawn draws if the defending king reaches the unguarded corner.', null),
      ('King & Rook Box Mate', 'Shrink the enemy king rectangle quietly before mating in direct opposition.', 'eg-kr-mate'),
    ];
    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('Endgame Rulebook')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: cards.length,
        itemBuilder: (context, idx) {
          final (title, rule, drillId) = cards[idx];
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(rule),
                  if (drillId != null) ...[
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                      onPressed: () => Navigator.of(context).push(
                        DrillsHubScreen.buildRoute(
                          initialCategory: DrillCategory.endgame,
                          initialDrillId: drillId,
                        ),
                      ),
                      child: const Text('Practice Drill'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PatternChecklistScreen extends StatefulWidget {
  const _PatternChecklistScreen();

  @override
  State<_PatternChecklistScreen> createState() => _PatternChecklistScreenState();
}

class _PatternChecklistScreenState extends State<_PatternChecklistScreen> {
  static const _patterns = [
    'Knight Fork & Royal Fork',
    'Pin & Relative Pin',
    'Skewer Along Open File',
    'Deflection & Overloaded Defender',
    'Discovered Attack / Double Check',
    'Back-Rank Mate Motif',
    'Smothered Mate (Philidor Legacy)',
    'Greek Gift Bxh7+ Sacrifice',
    'Opposition & Zugzwang',
    'Lucena Bridge & Philidor 3rd Rank',
  ];
  List<String> _checked = const [];

  @override
  void initState() {
    super.initState();
    StudioStore.getCheckedPatterns().then((l) {
      if (mounted) setState(() => _checked = l);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('Tactical Pattern Checklist')),
      body: ListView.builder(
        itemCount: _patterns.length,
        itemBuilder: (context, idx) {
          final p = _patterns[idx];
          final isChecked = _checked.contains(p);
          return CheckboxListTile(
            value: isChecked,
            title: Text(p),
            onChanged: (v) async {
              final next = Set<String>.from(_checked);
              if (v == true) {
                next.add(p);
              } else {
                next.remove(p);
              }
              await StudioStore.setCheckedPatterns(next.toList());
              setState(() => _checked = next.toList());
            },
          );
        },
      ),
    );
  }
}

class _VoiceCoachSettingsScreen extends StatefulWidget {
  const _VoiceCoachSettingsScreen();

  @override
  State<_VoiceCoachSettingsScreen> createState() => _VoiceCoachSettingsScreenState();
}

class _VoiceCoachSettingsScreenState extends State<_VoiceCoachSettingsScreen> {
  bool _enabled = true;
  double _rate = 1.0;

  @override
  void initState() {
    super.initState();
    VoiceCoach.isEnabled().then((e) {
      if (mounted) setState(() => _enabled = e);
    });
    VoiceCoach.getRate().then((r) {
      if (mounted) setState(() => _rate = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PlatformScaffold(
      appBar: PlatformAppBar(title: const Text('Voice Coach Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Enable Voice Coach (Android TTS)'),
            subtitle: const Text('Read game review notes and drill concepts aloud'),
            value: _enabled,
            onChanged: (v) async {
              await VoiceCoach.setEnabled(v);
              setState(() => _enabled = v);
            },
          ),
          const SizedBox(height: 12),
          Text('Speech Rate: ${_rate.toStringAsFixed(2)}x'),
          Slider(
            min: 0.7,
            max: 1.4,
            divisions: 7,
            value: _rate,
            onChanged: (v) async {
              await VoiceCoach.setRate(v);
              setState(() => _rate = v);
            },
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Test Voice Coach'),
            onPressed: () => VoiceCoach.speak(
              'Voice coach is active! Check your accuracy, blunders, and opening drills right inside Lichess Mobile.',
              rate: _rate,
            ),
          ),
        ],
      ),
    );
  }
}
