import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/utils/studio_store.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class _VideoItem {
  const _VideoItem({
    required this.id,
    required this.title,
    required this.channel,
    required this.category,
    required this.duration,
    required this.difficulty,
    required this.summary,
    required this.youtubeUrl,
    required this.lichessTag,
  });

  final String id;
  final String title;
  final String channel;
  final String category;
  final String duration;
  final String difficulty;
  final String summary;
  final String youtubeUrl;
  final String lichessTag;
}

const List<_VideoItem> _kVideos = [
  _VideoItem(
    id: 'vid-1',
    title: 'How to Think Like a Grandmaster in Middlegames',
    channel: 'Lichess Curated',
    category: 'Strategy',
    duration: '18:42',
    difficulty: 'Intermediate',
    summary: 'Step-by-step candidate move selection, imbalance checks, and long-term planning.',
    youtubeUrl: 'https://www.youtube.com/watch?v=OCSbzArwB10',
    lichessTag: 'strategy',
  ),
  _VideoItem(
    id: 'vid-2',
    title: 'Complete Italian Game Repertoire Explained',
    channel: 'Opening Lab',
    category: 'Openings',
    duration: '24:15',
    difficulty: 'Beginner',
    summary: 'Master Giuoco Piano plans, Fried Liver responses, and central d4 breaks.',
    youtubeUrl: 'https://www.youtube.com/watch?v=6IegDENuxU4',
    lichessTag: 'opening',
  ),
  _VideoItem(
    id: 'vid-3',
    title: 'The 5 Rook Endgames Every Player Must Know',
    channel: 'Endgame Academy',
    category: 'Endgames',
    duration: '21:08',
    difficulty: 'Intermediate',
    summary: 'Lucena bridge, Philidor defense, active rook rule, and cut-off king techniques.',
    youtubeUrl: 'https://www.youtube.com/watch?v=3v0Z5W8Z8kY',
    lichessTag: 'endgame',
  ),
  _VideoItem(
    id: 'vid-4',
    title: 'Greek Gift Sacrifice — When It Works & Fails',
    channel: 'Tactical Patterns',
    category: 'Tactics',
    duration: '14:55',
    difficulty: 'Intermediate',
    summary: 'Exact checklist for Bxh7+ sacrifices plus common defensive resources.',
    youtubeUrl: 'https://www.youtube.com/watch?v=2y_jDDX2c4w',
    lichessTag: 'tactics',
  ),
  _VideoItem(
    id: 'vid-5',
    title: 'Paul Morphy Opera Game Breakdown',
    channel: 'Classic Masterpieces',
    category: 'Master Games',
    duration: '12:30',
    difficulty: 'Beginner',
    summary: 'Rapid development, open files, and why every sacrifice works geometrically.',
    youtubeUrl: 'https://www.youtube.com/watch?v=Z_F8H_X-6wM',
    lichessTag: 'masters',
  ),
  _VideoItem(
    id: 'vid-6',
    title: 'Caro-Kann Defense: Play 1.e4 Safely',
    channel: 'Opening Lab',
    category: 'Openings',
    duration: '19:47',
    difficulty: 'Beginner',
    summary: 'Solid responses against Advance, Classical, Exchange, and Fantasy variations.',
    youtubeUrl: 'https://www.youtube.com/watch?v=rmbU97iftC8',
    lichessTag: 'opening',
  ),
  _VideoItem(
    id: 'vid-7',
    title: 'Opposition & Key Squares Made Effortless',
    channel: 'Endgame Academy',
    category: 'Endgames',
    duration: '16:20',
    difficulty: 'Beginner',
    summary: 'Stop blundering drawn king and pawn endgames using the square rule.',
    youtubeUrl: 'https://www.youtube.com/watch?v=mC4C3xK9o3Q',
    lichessTag: 'endgame',
  ),
  _VideoItem(
    id: 'vid-8',
    title: 'Deflection, Decoy & Overloaded Pieces',
    channel: 'Tactical Patterns',
    category: 'Tactics',
    duration: '22:11',
    difficulty: 'Advanced',
    summary: 'Spot hidden forcing combinations before your opponent consolidates.',
    youtubeUrl: 'https://www.youtube.com/watch?v=8IlJ3v8I4Z8',
    lichessTag: 'tactics',
  ),
];

/// Lichess Web-Mobile Video Library (exposed in Watch & More, intentionally excluded from Learn).
class VideoLibraryScreen extends StatefulWidget {
  const VideoLibraryScreen({super.key});

  static Route<dynamic> buildRoute() {
    return buildScreenRoute(screen: const VideoLibraryScreen());
  }

  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> {
  static const _categories = ['All', 'Saved', 'Openings', 'Tactics', 'Endgames', 'Master Games', 'Strategy'];
  String _selectedCat = 'All';
  String _query = '';
  List<String> _savedIds = const [];

  @override
  void initState() {
    super.initState();
    StudioStore.getSavedVideos().then((ids) {
      if (mounted) setState(() => _savedIds = ids);
    });
  }

  Future<void> _openUrl(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _kVideos.where((v) {
      if (_selectedCat == 'Saved' && !_savedIds.contains(v.id)) return false;
      if (_selectedCat != 'All' && _selectedCat != 'Saved' && v.category != _selectedCat) return false;
      if (_query.trim().isNotEmpty) {
        final hay = '${v.title} ${v.channel} ${v.category} ${v.summary}'.toLowerCase();
        if (!hay.contains(_query.trim().toLowerCase())) return false;
      }
      return true;
    }).toList();

    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: const Text('Video Library'),
        actions: [
          IconButton(
            tooltip: 'Open lichess.org/video',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => _openUrl('https://lichess.org/video'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search openings, tactics, endgames...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final cat = _categories[idx];
                final label = cat == 'Saved' ? 'Saved (${_savedIds.length})' : cat;
                return ChoiceChip(
                  label: Text(label),
                  selected: _selectedCat == cat,
                  onSelected: (_) => setState(() => _selectedCat = cat),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No matching videos found.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final v = filtered[idx];
                      final saved = _savedIds.contains(v.id);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      v.title,
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
                                    onPressed: () async {
                                      final next = await StudioStore.toggleSavedVideo(v.id);
                                      if (mounted) setState(() => _savedIds = next);
                                    },
                                  ),
                                ],
                              ),
                              Text(
                                '${v.channel} · ${v.category} · ${v.difficulty} · ${v.duration}',
                                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                              ),
                              const SizedBox(height: 6),
                              Text(v.summary, style: const TextStyle(fontSize: 13)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                children: [
                                  FilledButton.icon(
                                    icon: const Icon(Icons.play_arrow, size: 18),
                                    label: const Text('Watch Video'),
                                    onPressed: () => _openUrl(v.youtubeUrl),
                                  ),
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.public, size: 16),
                                    label: const Text('Lichess Videos'),
                                    onPressed: () => _openUrl('https://lichess.org/video?tags=${v.lichessTag}'),
                                  ),
                                ],
                              ),
                            ],
                          ),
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
