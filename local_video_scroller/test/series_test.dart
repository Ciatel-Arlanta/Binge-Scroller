import 'dart:io';
import 'package:binge_scroller/models/series.dart';
import 'package:binge_scroller/services/video_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('folders become series, including nested season folders', () {
    final series = buildSeries('/r', [
      '/r/Dark/Season 2/Dark_S02E01_Part001.mp4',
      '/r/Dark/Season 1/Dark_S01E01_Part002.mp4',
      '/r/Dark/Season 1/Dark_S01E01_Part001.mp4',
      '/r/Arcane/Arcane_S01E01_Part001.mp4',
    ]);
    expect(series.map((s) => s.name), ['Arcane', 'Dark']);
    final dark = series.last;
    expect(dark.videos.map((v) => (v.season, v.part)), [(1, 1), (1, 2), (2, 1)]);
    expect(dark.episodes.map((e) => (e.title, e.firstIndex, e.partCount)), [
      ('Season 1 · Episode 1', 0, 2),
      ('Season 2 · Episode 1', 2, 1),
    ]);
  });

  test('loose files group by show and merge with a folder of that name', () {
    final series = buildSeries('/r', [
      '/r/My_Show_S01E01_Part001.mp4',
      '/r/My_Show/My_Show_S01E02_Part001.mp4',
      '/r/Other_S01E01_Part001.mp4',
      '/r/holiday.mp4',
      '/r/party.mp4',
    ]);
    expect(
      {for (final s in series) s.name: s.videos.length},
      {'My Show': 2, 'Other': 1, 'Other videos': 2},
    );
  });

  test('unrecognised filenames sort naturally as separate episodes', () {
    final s = buildSeries('/r', [
      '/r/Anime/Episode 10.mp4',
      '/r/Anime/Episode 2.mp4',
      '/r/Anime/Episode 1.mp4',
    ]).single;
    expect(s.episodes.map((e) => e.title),
        ['Episode 1', 'Episode 2', 'Episode 10']);
  });

  test('indexOfPath finds moved files but not ambiguous names', () {
    final s = buildSeries('/r', [
      '/r/A/S1/01.mp4',
      '/r/A/S2/01.mp4',
      '/r/A/S2/02.mp4',
    ]).single;
    expect(s.indexOfPath('/r/02.mp4'), 2);
    expect(s.indexOfPath('/r/01.mp4'), -1);
    expect(s.indexOfPath('/r/A/S2/01.mp4'), 1);
  });

  test('scan reads subfolders from disk and ignores other files', () async {
    final root = await Directory.systemTemp.createTemp('binge_test');
    addTearDown(() => root.delete(recursive: true));
    for (final name in ['A/A_S01E01_Part001.MP4', 'A/notes.txt', 'b.mp4']) {
      await File('${root.path}/$name').create(recursive: true);
    }
    final series = await VideoService.scan(root);
    expect(series.map((s) => s.name), ['A', 'Other videos']);
    expect(series.first.videos.single.matched, isTrue);
  });
}
