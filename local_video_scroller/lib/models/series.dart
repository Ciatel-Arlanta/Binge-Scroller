import 'video_model.dart';

/// A run of consecutive parts belonging to one episode within a [Series].
class Episode {
  final String title;
  final int firstIndex;
  final int partCount;

  const Episode(this.title, this.firstIndex, this.partCount);

  bool contains(int index) =>
      index >= firstIndex && index < firstIndex + partCount;
}

class Series {
  /// Identifies the series in saved progress. Based on the name, so progress
  /// survives moving loose files into a folder of the same name.
  final String key;
  final String name;

  /// In viewing order. Never empty.
  final List<VideoModel> videos;
  late final List<Episode> episodes = _groupEpisodes(videos);

  Series({required this.key, required this.name, required this.videos});

  Episode episodeAt(int index) => episodes.firstWhere((e) => e.contains(index));

  /// Position of [path] in [videos], or -1. Falls back to a unique filename
  /// match so progress survives files being moved between folders.
  int indexOfPath(String path) {
    final exact = videos.indexWhere((v) => v.path == path);
    if (exact != -1) return exact;
    final name = VideoModel.fileNameOf(path);
    bool sameName(VideoModel v) => VideoModel.fileNameOf(v.path) == name;
    return videos.where(sameName).length == 1 ? videos.indexWhere(sameName) : -1;
  }
}

/// Groups files into series: each top-level folder under [root] is one series
/// (nested folders included), and loose files are grouped by show name.
List<Series> buildSeries(String root, Iterable<String> paths) {
  final names = <String, String>{};
  final groups = <String, List<VideoModel>>{};

  for (final path in paths) {
    final video = VideoModel.fromPath(path);
    final segments = path
        .substring(root.length)
        .split(RegExp(r'[/\\]'))
        .where((s) => s.isNotEmpty)
        .toList();

    final String key;
    final String name;
    if (segments.length > 1) {
      name = segments.first.replaceAll('_', ' ').trim();
      key = name.toLowerCase();
    } else if (video.matched) {
      name = video.showName;
      key = name.toLowerCase();
    } else {
      name = 'Other videos';
      key = ''; // Can't collide with a folder name.
    }
    names.putIfAbsent(key, () => name);
    groups.putIfAbsent(key, () => []).add(video);
  }

  return [
    for (final entry in groups.entries)
      Series(
        key: entry.key,
        name: names[entry.key]!,
        videos: entry.value..sort(_compareVideos),
      ),
  ]..sort((a, b) => naturalSortKey(a.name).compareTo(naturalSortKey(b.name)));
}

int _compareVideos(VideoModel a, VideoModel b) {
  if (a.matched != b.matched) return a.matched ? -1 : 1;
  if (a.matched) {
    var c = a.showSortKey.compareTo(b.showSortKey);
    if (c == 0) c = a.season.compareTo(b.season);
    if (c == 0) c = a.episode.compareTo(b.episode);
    if (c == 0) c = a.part.compareTo(b.part);
    if (c != 0) return c;
  }
  return a.pathSortKey.compareTo(b.pathSortKey);
}

List<Episode> _groupEpisodes(List<VideoModel> videos) {
  final multipleShows = videos
          .where((v) => v.matched)
          .map((v) => v.showName.toLowerCase())
          .toSet()
          .length >
      1;

  bool sameEpisode(VideoModel a, VideoModel b) =>
      a.matched &&
      b.matched &&
      a.showName.toLowerCase() == b.showName.toLowerCase() &&
      a.season == b.season &&
      a.episode == b.episode;

  final episodes = <Episode>[];
  var start = 0;
  for (var i = 1; i <= videos.length; i++) {
    if (i < videos.length && sameEpisode(videos[start], videos[i])) continue;
    final v = videos[start];
    final label = 'Season ${v.season} · Episode ${v.episode}';
    episodes.add(Episode(
      !v.matched
          ? v.displayName
          : multipleShows
              ? '${v.showName} · $label'
              : label,
      start,
      i - start,
    ));
    start = i;
  }
  return episodes;
}
