import 'dart:async';
import 'package:binge_scroller/models/series.dart';
import 'package:binge_scroller/providers/video_state_provider.dart';
import 'package:binge_scroller/screens/library_screen.dart';
import 'package:binge_scroller/screens/video_feed_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

const _duration = Duration(seconds: 60);

class _FakePlayer {
  final String uri;
  // Without onCancel, cancel() returns a root-zone future that never completes
  // under fake async, and controllers would never finish disposing.
  final events = StreamController<VideoEvent>(onCancel: () async {});
  Duration position = Duration.zero;
  bool playing = false;
  double speed = 1;
  _FakePlayer(this.uri);
}

class _FakePlatform extends VideoPlayerPlatform {
  final players = <int, _FakePlayer>{};
  final failing = <String>{};
  int _nextId = 1;

  _FakePlayer named(String part) =>
      players.values.singleWhere((p) => p.uri.contains(part));
  Iterable<String> get playing => players.values
      .where((p) => p.playing)
      .map((p) => p.uri.split('/').last);

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final player = _FakePlayer(options.dataSource.uri!);
    players[_nextId] = player;
    if (failing.any(player.uri.contains)) {
      player.events.addError(PlatformException(code: 'x', message: 'no decoder'));
    } else {
      player.events.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: _duration,
        size: const Size(1080, 1920),
      ));
    }
    return _nextId++;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => players[id]!.events.stream;
  @override
  Future<void> dispose(int id) async => players.remove(id);
  @override
  Future<void> play(int id) async => players[id]!.playing = true;
  @override
  Future<void> pause(int id) async => players[id]!.playing = false;
  @override
  Future<void> seekTo(int id, Duration p) async => players[id]!.position = p;
  @override
  Future<Duration> getPosition(int id) async =>
      players[id]?.position ?? Duration.zero;
  @override
  Future<void> setPlaybackSpeed(int id, double s) async =>
      players[id]!.speed = s;
  @override
  Future<void> setLooping(int id, bool looping) async {}
  @override
  Future<void> setVolume(int id, double volume) async {}
  @override
  Future<void> setMixWithOthers(bool mix) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

List<Series> _library() => buildSeries('/r', [
      for (var i = 1; i <= 4; i++) '/r/Alpha/Alpha_S01E0${i}_Part001.mp4',
      for (var i = 1; i <= 4; i++) '/r/Beta/Beta_S01E0${i}_Part001.mp4',
    ]);

void main() {
  late _FakePlatform platform;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VideoPlayerPlatform.instance = platform = _FakePlatform();
  });

  // Fixed pumps rather than pumpAndSettle: a playing video never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openLibrary(WidgetTester tester) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      key: UniqueKey(),
      create: (_) => VideoStateProvider(loadSeries: () async => _library()),
      child: const MaterialApp(home: LibraryScreen()),
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tapVideo(WidgetTester tester) async {
    await tester.tapAt(const Offset(400, 200));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tapVideo(tester);
    await tester.tap(find.byTooltip('Back to library').hitTestable());
    await settle(tester);
  }

  testWidgets('each series resumes at its own part and position',
      (tester) async {
    await openLibrary(tester);
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E01_Part001.mp4']);

    await tester.fling(
        find.byType(VideoFeedScreen), const Offset(0, -400), 2000);
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E02_Part001.mp4']);
    platform.named('Alpha_S01E02').position = const Duration(seconds: 25);
    await settle(tester);
    await back(tester);

    await tester.tap(find.text('Beta'));
    await settle(tester);
    expect(platform.playing, ['Beta_S01E01_Part001.mp4']);
    platform.named('Beta_S01E01').position = const Duration(seconds: 40);
    await settle(tester);
    await back(tester);

    // Restart the app: only what reached disk survives.
    await close(tester);
    await openLibrary(tester);
    expect(find.text('Continue Season 1 · Episode 2'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Beta')).dy,
        lessThan(tester.getTopLeft(find.text('Alpha')).dy));

    await tester.tap(find.text('Alpha'));
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E02_Part001.mp4']);
    expect(platform.named('Alpha_S01E02').position,
        const Duration(seconds: 25));
    await close(tester);
  });

  testWidgets('auto-advances, including when rewatching a finished part',
      (tester) async {
    await openLibrary(tester);
    await tester.tap(find.text('Alpha'));
    await settle(tester);

    platform.named('E01').position = _duration;
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E02_Part001.mp4']);

    await tester.fling(
        find.byType(VideoFeedScreen), const Offset(0, 400), 2000);
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E01_Part001.mp4']);
    expect(platform.named('E01').position, Duration.zero);
    platform.named('E01').position = _duration;
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E02_Part001.mp4']);
    await close(tester);
  });

  testWidgets('finishing the last part marks the series finished',
      (tester) async {
    await openLibrary(tester);
    await tester.tap(find.byTooltip('Episodes').first);
    await settle(tester);
    await tester.tap(find.text('Season 1 · Episode 4'));
    await settle(tester);
    platform.named('E04').position = _duration;
    await settle(tester);
    expect(platform.playing, isEmpty);
    await tester.tap(find.byTooltip('Back to library').hitTestable());
    await settle(tester);
    expect(find.text('Finished · Watch again'), findsOneWidget);

    await tester.tap(find.text('Alpha'));
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E01_Part001.mp4']);
    await close(tester);
  });

  testWidgets('a manual pause survives leaving and returning to the app',
      (tester) async {
    await openLibrary(tester);
    await tester.tap(find.text('Alpha'));
    await settle(tester);

    void lifecycle(AppLifecycleState s) =>
        tester.binding.handleAppLifecycleStateChanged(s);

    lifecycle(AppLifecycleState.inactive);
    await settle(tester);
    expect(platform.playing, isEmpty);
    lifecycle(AppLifecycleState.resumed);
    await settle(tester);
    expect(platform.playing, hasLength(1));

    await tapVideo(tester);
    expect(platform.playing, isEmpty);
    lifecycle(AppLifecycleState.inactive);
    await settle(tester);
    lifecycle(AppLifecycleState.resumed);
    await settle(tester);
    expect(platform.playing, isEmpty);
    await close(tester);
  });

  testWidgets('skip, hold for 2x, scrub and speed controls', (tester) async {
    await openLibrary(tester);
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    final player = platform.named('E01')..position = const Duration(seconds: 30);
    await settle(tester);

    Future<void> doubleTap(Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(at);
      await settle(tester);
    }

    await doubleTap(const Offset(700, 200));
    expect(player.position, const Duration(seconds: 35));
    await doubleTap(const Offset(100, 200));
    expect(player.position, const Duration(seconds: 30));
    expect(player.playing, isTrue);

    final hold = await tester.startGesture(const Offset(400, 200));
    await settle(tester);
    expect(player.speed, 2);
    await hold.up();
    await settle(tester);
    expect(player.speed, 1);

    await tester.drag(
        find.byType(Slider).hitTestable(), const Offset(150, 0));
    await settle(tester);
    expect(player.position, greaterThan(const Duration(seconds: 35)));

    await tapVideo(tester);
    await tester.tap(find.text('1x').hitTestable());
    await settle(tester);
    await tapVideo(tester);
    expect(player.speed, 1.25);
    await close(tester);
  });

  testWidgets('a failed preload is retried when scrolled to', (tester) async {
    platform.failing.add('Alpha_S01E02');
    await openLibrary(tester);
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    platform.failing.clear();
    await tester.fling(
        find.byType(VideoFeedScreen), const Offset(0, -400), 2000);
    await settle(tester);
    expect(platform.playing, ['Alpha_S01E02_Part001.mp4']);
    await close(tester);
  });

  testWidgets('migrates the old single last-watched path', (tester) async {
    SharedPreferences.setMockInitialValues(
        {'last_watched_path': '/r/Beta_S01E03_Part001.mp4'});
    await openLibrary(tester);
    expect(find.text('Continue Season 1 · Episode 3'), findsOneWidget);
    await close(tester);
  });
}
