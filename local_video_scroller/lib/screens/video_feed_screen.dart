import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:preload_page_view/preload_page_view.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/series.dart';
import '../providers/video_state_provider.dart';
import '../widgets/episode_sheet.dart';
import '../widgets/video_player_widget.dart';

/// Vertical feed of one series, starting where the user left off unless
/// [startIndex] is given.
class VideoFeedScreen extends StatefulWidget {
  final Series series;
  final int? startIndex;
  const VideoFeedScreen({super.key, required this.series, this.startIndex});

  @override
  State<VideoFeedScreen> createState() => _VideoFeedScreenState();
}

class _VideoFeedScreenState extends State<VideoFeedScreen>
    with WidgetsBindingObserver {
  late final VideoStateProvider _library = context.read<VideoStateProvider>();
  late final PreloadPageController _pageController;
  late int _index;

  /// Applies to the first video only; cleared once the user moves on.
  Duration _startAt = Duration.zero;
  bool _inForeground = true;
  bool _sheetOpen = false;

  Series get _series => widget.series;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    final resume = _library.resumePoint(_series);
    _index = widget.startIndex ?? resume.index;
    if (_index == resume.index) _startAt = resume.position;
    _pageController = PreloadPageController(initialPage: _index);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WakelockPlus.disable().catchError((_) {});
    _library.flush();
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // inactive/hidden cover screen lock before paused fires.
    final inForeground = state == AppLifecycleState.resumed;
    if (inForeground == _inForeground) return;
    if (!inForeground) _library.flush();
    setState(() => _inForeground = inForeground);
  }

  void _onPageChanged(int index) {
    setState(() {
      _index = index;
      _startAt = Duration.zero;
    });
    _library.saveProgress(_series, index, Duration.zero, Duration.zero);
  }

  Future<void> _pickEpisode() async {
    setState(() => _sheetOpen = true);
    final index =
        await showEpisodeSheet(context, _series, currentIndex: _index);
    if (!mounted) return;
    setState(() => _sheetOpen = false);
    if (index != null && index != _index) _pageController.jumpToPage(index);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<VideoStateProvider>();
    return Scaffold(
      backgroundColor: Colors.black,
      body: PreloadPageView.builder(
        controller: _pageController,
        scrollDirection: Axis.vertical,
        itemCount: _series.videos.length,
        // One either side. Each open player holds a decoder and its own buffer.
        preloadPagesCount: 1,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) {
          final isLast = index == _series.videos.length - 1;
          return VideoPlayerWidget(
            key: ValueKey(_series.videos[index].path),
            video: _series.videos[index],
            isActive: index == _index,
            isVisible: _inForeground && !_sheetOpen,
            startAt: index == _index ? _startAt : Duration.zero,
            speed: settings.speed,
            fillScreen: settings.fillScreen,
            onProgress: (position, duration) =>
                _library.saveProgress(_series, index, position, duration),
            onVideoEnd: isLast
                ? null
                : () => _pageController.nextPage(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                    ),
            onBack: () => Navigator.of(context).maybePop(),
            onEpisodes: _pickEpisode,
            onCycleSpeed: _library.cycleSpeed,
            onToggleFill: _library.toggleFillScreen,
          );
        },
      ),
    );
  }
}
