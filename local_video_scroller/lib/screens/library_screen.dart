import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/series.dart';
import '../providers/video_state_provider.dart';
import '../widgets/episode_sheet.dart';
import 'video_feed_screen.dart';

/// Home screen: every series in the BrokeBinge folder, last watched first.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Files are usually copied over while the app is in the background.
    if (state == AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      context.read<VideoStateProvider>().refresh();
    }
  }

  Future<void> _open(Series series, {int? startIndex}) async {
    final library = context.read<VideoStateProvider>();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoFeedScreen(series: series, startIndex: startIndex),
      ),
    );
    library.updateOrder();
  }

  Future<void> _pickEpisode(Series series) async {
    final library = context.read<VideoStateProvider>();
    final index = await showEpisodeSheet(
      context,
      series,
      currentIndex:
          library.isStarted(series) ? library.currentIndex(series) : null,
    );
    if (index != null && mounted) await _open(series, startIndex: index);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<VideoStateProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Binge Scroller'),
        backgroundColor: Colors.black,
      ),
      body: library.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: library.refresh,
              child: library.series.isEmpty
                  ? const _EmptyLibrary()
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: library.series.length,
                      itemBuilder: (context, i) {
                        final series = library.series[i];
                        return _SeriesTile(
                          series: series,
                          library: library,
                          onOpen: () => _open(series),
                          onEpisodes: () => _pickEpisode(series),
                        );
                      },
                    ),
            ),
    );
  }
}

class _SeriesTile extends StatelessWidget {
  final Series series;
  final VideoStateProvider library;
  final VoidCallback onOpen;
  final VoidCallback onEpisodes;

  const _SeriesTile({
    required this.series,
    required this.library,
    required this.onOpen,
    required this.onEpisodes,
  });

  String get _status {
    if (library.isFinished(series)) return 'Finished · Watch again';
    if (library.isStarted(series)) {
      final index = library.currentIndex(series);
      final episode = series.episodeAt(index);
      final part = episode.partCount > 1
          ? ' · Part ${index - episode.firstIndex + 1} of ${episode.partCount}'
          : '';
      return 'Continue ${episode.title}$part';
    }
    final count = series.episodes.length;
    return count == 1 ? '1 episode' : '$count episodes';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final started = library.isStarted(series);
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      onTap: onOpen,
      leading: CircleAvatar(
        radius: 24,
        backgroundColor: colors.primaryContainer,
        foregroundColor: colors.onPrimaryContainer,
        child: const Icon(Icons.play_arrow_rounded),
      ),
      title: Text(
        series.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_status, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (started) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: library.fractionWatched(series)),
          ],
        ],
      ),
      trailing: IconButton(
        tooltip: 'Episodes',
        icon: const Icon(Icons.format_list_bulleted),
        onPressed: onEpisodes,
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    // A scroll view so pull-to-refresh works on the empty screen too.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Container(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          padding: const EdgeInsets.all(32),
          alignment: Alignment.center,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.video_library_outlined, size: 64, color: Colors.grey),
              SizedBox(height: 16),
              Text('No videos yet', style: TextStyle(fontSize: 18)),
              SizedBox(height: 8),
              Text(
                'Copy your videos into Movies/BrokeBinge, with one folder per '
                'series, then pull down to refresh.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
