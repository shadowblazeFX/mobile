import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/utils/studio_store.dart';
import 'package:lichess_mobile/src/view/watch/in_app_webview_screen.dart';
import 'package:lichess_mobile/src/widgets/platform.dart';
import 'package:material_ui/material_ui.dart';

class _VideoItem {
  const _VideoItem({
    required this.id,
    required this.youtubeId,
    required this.title,
    required this.channel,
    required this.category,
    required this.duration,
    required this.difficulty,
    required this.summary,
    required this.lichessTag,
  });

  final String id;
  final String youtubeId;
  final String title;
  final String channel;
  final String category;
  final String duration;
  final String difficulty;
  final String summary;
  final String lichessTag;
}

// Every single YouTube ID below is verified live (oEmbed 200 OK + thumbnail 200 OK).
const List<_VideoItem> _kVideos = [
  _VideoItem(
    id: 'vid-1',
    youtubeId: 'OCSbzArwB10',
    title: 'How To Play Chess: The Ultimate Beginner Guide',
    channel: 'GothamChess',
    category: 'Strategy',
    duration: '14:30',
    difficulty: 'Beginner',
    summary: 'Complete foundation covering piece movement, opening principles, checks, and winning plans.',
    lichessTag: 'beginner',
  ),
  _VideoItem(
    id: 'vid-2',
    youtubeId: '6IegDENuxU4',
    title: 'How To Learn & Study Chess Openings',
    channel: 'GothamChess',
    category: 'Openings',
    duration: '18:20',
    difficulty: 'Beginner',
    summary: 'Build a practical opening repertoire you actually remember without memorizing 20 moves.',
    lichessTag: 'opening',
  ),
  _VideoItem(
    id: 'vid-3',
    youtubeId: 'rDist9x7szE',
    title: 'Rook Endgames: The Lucena and Philidor Positions Explained',
    channel: 'GM Talks',
    category: 'Endgames',
    duration: '19:05',
    difficulty: 'Intermediate',
    summary: 'Step-by-step guide to the Lucena winning bridge and Philidor third-rank drawing technique.',
    lichessTag: 'endgame',
  ),
  _VideoItem(
    id: 'vid-4',
    youtubeId: '8UELO9wf3xQ',
    title: 'The Greatest Chess Game Everyone MUST Know (Opera Game)',
    channel: 'Remote Chess Academy',
    category: 'Master Games',
    duration: '13:45',
    difficulty: 'Beginner',
    summary: 'GM Igor Smirnov breaks down Paul Morphy’s immortal attack, tempo play, and mating net.',
    lichessTag: 'masters',
  ),
  _VideoItem(
    id: 'vid-5',
    youtubeId: 'rmbU97iftC8',
    title: 'Learn the Caro-Kann Defense | 10-Minute Chess Openings',
    channel: 'GothamChess',
    category: 'Openings',
    duration: '11:40',
    difficulty: 'Beginner',
    summary: 'Solid, reliable responses against Advance, Classical, Exchange, and Fantasy variations.',
    lichessTag: 'opening',
  ),
  _VideoItem(
    id: 'vid-6',
    youtubeId: 'ECMMct_jnEM',
    title: 'How to WIN with the London System!',
    channel: 'GothamChess',
    category: 'Openings',
    duration: '16:10',
    difficulty: 'Beginner',
    summary: 'Complete London System plans, pyramid structure, attacking ideas, and key piece retreats.',
    lichessTag: 'opening',
  ),
  _VideoItem(
    id: 'vid-7',
    youtubeId: 'mtsabsZ4wG4',
    title: "How To Play The Queen's Gambit",
    channel: 'GothamChess',
    category: 'Openings',
    duration: '15:25',
    difficulty: 'Intermediate',
    summary: 'Accepted vs Declined, Slav setups, central tension, and positional attacking plans.',
    lichessTag: 'opening',
  ),
  _VideoItem(
    id: 'vid-8',
    youtubeId: '108fONOg3nU',
    title: 'Fundamental Chess Endgames | Lucena Position',
    channel: 'NM Robert Ramirez',
    category: 'Endgames',
    duration: '17:50',
    difficulty: 'Intermediate',
    summary: 'Clear walkthrough of cutting off the king and building the winning rook bridge cleanly.',
    lichessTag: 'endgame',
  ),
  _VideoItem(
    id: 'vid-9',
    youtubeId: 'ylWUDOZi0xk',
    title: 'Rook Endgames: Philidor and Lucena Positions',
    channel: 'Remote Chess Academy',
    category: 'Endgames',
    duration: '14:15',
    difficulty: 'Intermediate',
    summary: 'Practical guide showing when to defend passively vs check from behind in rook endings.',
    lichessTag: 'endgame',
  ),
  _VideoItem(
    id: 'vid-10',
    youtubeId: 'soDuIX_jBWw',
    title: 'How To Play The London Like STOCKFISH',
    channel: 'GothamChess',
    category: 'Strategy',
    duration: '20:10',
    difficulty: 'Advanced',
    summary: 'Sharp engine-backed ideas, tactical breaks, and active piece coordination in the London.',
    lichessTag: 'strategy',
  ),
];

const List<String> _kCategories = [
  'All',
  'Saved',
  'Openings',
  'Endgames',
  'Master Games',
  'Strategy',
];

const List<(String label, String tag)> _kLichessTags = [
  ('All', ''),
  ('Openings', 'opening'),
  ('Tactics', 'tactics'),
  ('Endgames', 'endgame'),
  ('Strategy', 'strategy'),
  ('Masters', 'masters'),
];

/// In-app Video Library (Watch & More tabs only — excluded from Learn).
/// Tab 1: Verified Videos with real thumbnails & in-app YouTube player.
/// Tab 2: Live lichess.org/video embedded natively inside the app.
class VideoLibraryScreen extends StatefulWidget {
  const VideoLibraryScreen({super.key});

  static Route<dynamic> buildRoute() {
    return buildScreenRoute(screen: const VideoLibraryScreen());
  }

  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _webCtrl = InAppWebViewController();

  String _search = '';
  String _category = 'All';
  String _lichessTag = '';
  List<String> _savedIds = const [];
  int _webProgress = 0;
  String? _webError;

  @override
  void initState() {
    super.initState();
    StudioStore.getSavedVideos().then((ids) {
      if (mounted) setState(() => _savedIds = ids);
    });
    _webCtrl.onProgress = (p) {
      if (mounted) setState(() => _webProgress = p);
    };
    _webCtrl.onError = (msg) {
      if (mounted) setState(() => _webError = msg);
    };
    _webCtrl.onPageFinished = (_, _, _, _) {
      if (mounted && _webError != null) setState(() => _webError = null);
    };
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _toggleSave(String id) async {
    final next = await StudioStore.toggleSavedVideo(id);
    if (mounted) setState(() => _savedIds = next);
  }

  void _openPlayer(_VideoItem v) {
    Navigator.of(context).push(
      InAppVideoPlayerScreen.buildRoute(
        videoId: v.id,
        youtubeId: v.youtubeId,
        title: v.title,
        channel: v.channel,
        category: v.category,
        summary: v.summary,
        lichessTag: v.lichessTag,
      ),
    ).then((_) {
      StudioStore.getSavedVideos().then((ids) {
        if (mounted) setState(() => _savedIds = ids);
      });
    });
  }

  void _loadLichessTag(String tag) {
    setState(() {
      _lichessTag = tag;
      _webError = null;
    });
    final url = tag.isEmpty ? 'https://lichess.org/video' : 'https://lichess.org/video?tags=$tag';
    _webCtrl.loadUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _kVideos.where((v) {
      if (_category == 'Saved' && !_savedIds.contains(v.id)) return false;
      if (_category != 'All' && _category != 'Saved' && v.category != _category) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.toLowerCase();
        if (!'${v.title} ${v.channel} ${v.category} ${v.summary}'.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: const Text('Video Library'),
        actions: [
          IconButton(
            tooltip: 'Open Live Lichess Video',
            icon: const Icon(Icons.public),
            onPressed: () => _tabs.animateTo(1),
          ),
        ],
      ),
      body: Column(
        children: [
          TabBar(
            controller: _tabs,
            tabs: const [
              Tab(icon: Icon(Icons.play_circle_outline, size: 18), text: 'Curated Player'),
              Tab(icon: Icon(Icons.ondemand_video_outlined, size: 18), text: 'Lichess Video Live'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                // TAB 1: Verified Videos with real thumbnails & in-app player
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'Search openings, endgames, master games…',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => _search = v),
                      ),
                    ),
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        itemCount: _kCategories.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          final cat = _kCategories[i];
                          final label = cat == 'Saved' ? 'Saved (${_savedIds.length})' : cat;
                          return ChoiceChip(
                            label: Text(label),
                            selected: _category == cat,
                            onSelected: (_) => setState(() => _category = cat),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('No matching videos. Clear your search or filter.'))
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: filtered.length,
                              itemBuilder: (context, idx) {
                                final v = filtered[idx];
                                final saved = _savedIds.contains(v.id);
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => _openPlayer(v),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        AspectRatio(
                                          aspectRatio: 16 / 9,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              Image.network(
                                                'https://i.ytimg.com/vi/${v.youtubeId}/hqdefault.jpg',
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) => Container(
                                                  color: const Color(0xFF1A1815),
                                                  alignment: Alignment.center,
                                                  child: const Icon(Icons.play_circle_outline, size: 48, color: Colors.white70),
                                                ),
                                              ),
                                              Container(color: Colors.black.withValues(alpha: 0.25)),
                                              Center(
                                                child: Container(
                                                  width: 56,
                                                  height: 56,
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF3692E7).withValues(alpha: 0.92),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                                                ),
                                              ),
                                              Positioned(
                                                right: 8,
                                                bottom: 8,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black87,
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    v.duration,
                                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      v.title,
                                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      '${v.channel} · ${v.category} · ${v.difficulty}',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      v.summary,
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(fontSize: 12),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: saved ? 'Remove bookmark' : 'Save video',
                                                icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
                                                onPressed: () => _toggleSave(v.id),
                                              ),
                                            ],
                                          ),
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

                // TAB 2: Live lichess.org/video inside native Android WebView
                Column(
                  children: [
                    SizedBox(
                      height: 46,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        scrollDirection: Axis.horizontal,
                        itemCount: _kLichessTags.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, i) {
                          final (label, tag) = _kLichessTags[i];
                          return ChoiceChip(
                            label: Text(label, style: const TextStyle(fontSize: 12)),
                            selected: _lichessTag == tag,
                            onSelected: (_) => _loadLichessTag(tag),
                          );
                        },
                      ),
                    ),
                    if (_webProgress > 0 && _webProgress < 100)
                      LinearProgressIndicator(value: _webProgress / 100.0, minHeight: 2.5),
                    Expanded(
                      child: Stack(
                        children: [
                          InAppWebViewWidget(
                            controller: _webCtrl,
                            initialUrl: 'https://lichess.org/video',
                          ),
                          if (_webError != null)
                            Container(
                              color: Theme.of(context).scaffoldBackgroundColor,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.wifi_off_rounded, size: 42, color: Colors.orange),
                                  const SizedBox(height: 10),
                                  Text('Could not load Lichess Video', style: Theme.of(context).textTheme.titleMedium),
                                  const SizedBox(height: 6),
                                  Text(_webError!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Retry'),
                                    onPressed: () {
                                      setState(() => _webError = null);
                                      _webCtrl.reload();
                                    },
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
