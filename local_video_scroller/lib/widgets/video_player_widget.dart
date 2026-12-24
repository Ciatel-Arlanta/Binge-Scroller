import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/video_model.dart';

/// One page of the feed.
///
/// Tap to pause (which reveals the controls), double-tap either side to skip,
/// hold for 2x speed, drag the bar to seek.
class VideoPlayerWidget extends StatefulWidget {
  final VideoModel video;

  /// Whether this is the page being watched, rather than a preloaded neighbour.
  final bool isActive;

  /// False while the app is in the background or covered.
  final bool isVisible;
  final Duration startAt;
  final double speed;
  final bool fillScreen;
  final void Function(Duration position, Duration duration) onProgress;

  /// Null for the last video, which stops and shows the controls instead.
  final VoidCallback? onVideoEnd;
  final VoidCallback onBack;
  final VoidCallback onEpisodes;
  final VoidCallback onCycleSpeed;
  final VoidCallback onToggleFill;

  const VideoPlayerWidget({
    super.key,
    required this.video,
    required this.isActive,
    required this.isVisible,
    required this.startAt,
    required this.speed,
    required this.fillScreen,
    required this.onProgress,
    required this.onVideoEnd,
    required this.onBack,
    required this.onEpisodes,
    required this.onCycleSpeed,
    required this.onToggleFill,
  });

  @override
  State<VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<VideoPlayerWidget> {
  static const _skip = Duration(seconds: 5);
  static const _holdSpeed = 2.0;

  VideoPlayerController? _controller;
  bool _ready = false;
  bool _hasError = false;
  bool _hasEnded = false; // Latch so onVideoEnd fires once per playthrough
  bool _userPaused = false;
  bool _holding = false;
  Offset _doubleTapPosition = Offset.zero;

  /// Slider value while dragging, in milliseconds.
  double? _scrubMs;

  /// +1 or -1 while the skip indicator is showing.
  int _skipDirection = 0;
  Timer? _skipTimer;

  bool get _shouldPlay => widget.isActive && widget.isVisible && !_userPaused;

  @override
  void initState() {
    super.initState();
    _load(widget.startAt);
  }

  @override
  void didUpdateWidget(VideoPlayerWidget old) {
    super.didUpdateWidget(old);
    if (old.isActive != widget.isActive) {
      _userPaused = false;
      _holding = false;
      // A preload can fail when the device runs out of video decoders, so try
      // again now that this page is the one being watched.
      if (widget.isActive && _hasError) {
        _load(Duration.zero);
        return;
      }
    }
    if (old.isActive != widget.isActive ||
        old.isVisible != widget.isVisible ||
        old.speed != widget.speed) {
      _syncPlayback();
    }
  }

  @override
  void dispose() {
    _skipTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _load(Duration startAt) async {
    _controller?.dispose();
    final controller = VideoPlayerController.file(
      File(widget.video.path),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    _ready = false;
    _hasError = false;
    _hasEnded = false;

    // True once disposed or replaced by a newer load.
    bool stale() => !mounted || _controller != controller;
    try {
      await controller.initialize();
      if (stale()) return;
      if (startAt > Duration.zero) await controller.seekTo(startAt);
      if (stale()) return;
      controller.addListener(_onTick);
      setState(() => _ready = true);
      await _syncPlayback();
    } catch (e) {
      debugPrint('Error loading ${widget.video.path}: $e');
      if (!stale()) setState(() => _hasError = true);
    }
  }

  /// Makes the player match [_shouldPlay] and the chosen speed.
  Future<void> _syncPlayback() async {
    if (widget.isActive) {
      WakelockPlus.toggle(enable: _shouldPlay).catchError((_) {});
    }
    final controller = _controller;
    if (controller == null || !_ready || _hasError) return;
    try {
      if (_shouldPlay) {
        if (_hasEnded) {
          // Rewind before clearing the latch, or the old end position would
          // immediately count as finishing again.
          await controller.seekTo(Duration.zero);
          _hasEnded = false;
        }
        await controller.setPlaybackSpeed(_holding ? _holdSpeed : widget.speed);
        // State may have changed during the await.
        if (mounted && _controller == controller && _shouldPlay) {
          await controller.play();
        }
      } else {
        await controller.pause();
      }
    } catch (e) {
      debugPrint('Error updating playback state: $e');
    }
  }

  void _onTick() {
    if (!mounted) return;
    final value = _controller!.value;
    if (value.hasError) {
      if (!_hasError) setState(() => _hasError = true);
      return;
    }
    if (!widget.isActive || value.duration <= Duration.zero) return;

    widget.onProgress(value.position, value.duration);
    if (!_hasEnded && value.position >= value.duration) {
      _hasEnded = true;
      if (widget.onVideoEnd != null) {
        widget.onVideoEnd!();
      } else {
        setState(() => _userPaused = true);
        _syncPlayback();
      }
    }
  }

  void _togglePause() {
    setState(() => _userPaused = !_userPaused);
    _syncPlayback();
  }

  void _seekTo(Duration target) {
    final duration = _controller!.value.duration;
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    if (target < duration) _hasEnded = false;
    _controller!.seekTo(target);
  }

  void _onDoubleTap() {
    final forward = _doubleTapPosition.dx > context.size!.width / 2;
    final position = _controller!.value.position;
    _seekTo(forward ? position + _skip : position - _skip);
    setState(() => _skipDirection = forward ? 1 : -1);
    _skipTimer?.cancel();
    _skipTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _skipDirection = 0);
    });
  }

  void _setHolding(bool holding) {
    if (_holding == holding || (holding && !_shouldPlay)) return;
    setState(() => _holding = holding);
    _syncPlayback();
  }

  static String _format(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final rest = '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
    return d.inHours > 0 ? '${d.inHours}:$rest' : rest;
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) return _buildError();
    if (!_ready) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    final size = _controller!.value.size;
    final isPortrait = size.height >= size.width;
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          // Filling the screen with a landscape video would crop most of it.
          fit: widget.fillScreen && isPortrait ? BoxFit.cover : BoxFit.contain,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: VideoPlayer(_controller!),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePause,
          onDoubleTapDown: (d) => _doubleTapPosition = d.localPosition,
          onDoubleTap: _onDoubleTap,
          onLongPressStart: (_) => _setHolding(true),
          onLongPressEnd: (_) => _setHolding(false),
          onLongPressCancel: () => _setHolding(false),
        ),
        if (_skipDirection != 0)
          IgnorePointer(
            child: Align(
              alignment: Alignment(_skipDirection * 0.6, 0),
              child: _Pill(
                icon: _skipDirection > 0
                    ? Icons.fast_forward
                    : Icons.fast_rewind,
                label: _skipDirection > 0 ? '+5s' : '-5s',
              ),
            ),
          ),
        if (_holding)
          const IgnorePointer(
            child: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: _Pill(icon: Icons.fast_forward, label: '2x'),
              ),
            ),
          ),
        if (_userPaused) ...[
          const IgnorePointer(
            child: Center(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 96,
                color: Colors.white70,
              ),
            ),
          ),
          _buildTopBar(),
          _buildSideButtons(isPortrait),
        ],
        // Updates 10 times a second; keep that from repainting the whole page.
        RepaintBoundary(child: _buildSeekBar()),
      ],
    );
  }

  Widget _buildTopBar() {
    return Align(
      alignment: Alignment.topCenter,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black87, Colors.transparent],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back to library',
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: widget.onBack,
              ),
              Expanded(
                child: Text(
                  widget.video.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
              const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSideButtons(bool isPortrait) {
    final speed = widget.speed == widget.speed.roundToDouble()
        ? widget.speed.toStringAsFixed(0)
        : widget.speed.toString();
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SideButton(
                icon: Icons.format_list_bulleted,
                label: 'Episodes',
                onPressed: widget.onEpisodes,
              ),
              _SideButton(
                icon: Icons.speed,
                label: '${speed}x',
                onPressed: widget.onCycleSpeed,
              ),
              if (isPortrait)
                _SideButton(
                  icon: widget.fillScreen
                      ? Icons.fullscreen_exit
                      : Icons.fullscreen,
                  label: widget.fillScreen ? 'Fit' : 'Fill',
                  onPressed: widget.onToggleFill,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeekBar() {
    return Align(
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black54],
          ),
        ),
        child: SafeArea(
          top: false,
          child: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: _controller!,
            builder: (context, value, _) {
              final max = value.duration.inMilliseconds.toDouble();
              final current =
                  (_scrubMs ?? value.position.inMilliseconds.toDouble()).clamp(
                    0.0,
                    max,
                  );
              const timeStyle = TextStyle(color: Colors.white, fontSize: 12);
              return Row(
                children: [
                  const SizedBox(width: 16),
                  Text(
                    _format(Duration(milliseconds: current.round())),
                    style: timeStyle,
                  ),
                  Expanded(
                    // Slider fills the available height, which would otherwise
                    // cover the whole video and swallow its gestures.
                    child: SizedBox(
                      height: 48,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: RoundSliderThumbShape(
                            enabledThumbRadius: _scrubMs != null ? 8 : 5,
                          ),
                          activeTrackColor: Colors.red,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Colors.red,
                        ),
                        child: Slider(
                          max: max,
                          value: current,
                          semanticFormatterCallback: (ms) =>
                              _format(Duration(milliseconds: ms.round())),
                          onChanged: (ms) => setState(() => _scrubMs = ms),
                          onChangeEnd: (ms) {
                            _seekTo(Duration(milliseconds: ms.round()));
                            setState(() => _scrubMs = null);
                          },
                        ),
                      ),
                    ),
                  ),
                  Text(_format(value.duration), style: timeStyle),
                  const SizedBox(width: 16),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, color: Colors.white, size: 48),
          const SizedBox(height: 16),
          const Text(
            "Couldn't play this video",
            style: TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 8),
          Text(
            widget.video.displayName,
            style: const TextStyle(color: Colors.white70),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              _load(Duration.zero);
              setState(() {}); // Show the spinner while it loads.
            },
            child: const Text('Try again'),
          ),
          TextButton(
            onPressed: widget.onBack,
            child: const Text('Back to library'),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Pill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 24),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _SideButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  const _SideButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        minimumSize: const Size(72, 64),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
