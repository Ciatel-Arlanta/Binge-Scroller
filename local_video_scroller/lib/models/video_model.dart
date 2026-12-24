final _digits = RegExp(r'\d+');

/// Key whose plain string order is case-insensitive and puts "Episode 2" before
/// "Episode 10".
String naturalSortKey(String s) =>
    s.toLowerCase().replaceAllMapped(_digits, (m) => m[0]!.padLeft(20, '0'));

class VideoModel {
  static final _namePattern =
      RegExp(r'(.+?)_S(\d+)E(\d+)_Part(\d+)\.mp4', caseSensitive: false);
  static final _separator = RegExp(r'[/\\]');

  final String path;
  final String showName;
  final int season;
  final int episode;
  final int part;
  final String displayName;

  /// False when the filename doesn't follow `Show_S01E02_Part003.mp4`, in which
  /// case season/episode/part are placeholders and [displayName] is the filename.
  final bool matched;

  // Cached because sorting a large library compares each video many times.
  late final String showSortKey = naturalSortKey(showName);
  late final String pathSortKey = naturalSortKey(path);

  VideoModel({
    required this.path,
    required this.showName,
    required this.season,
    required this.episode,
    required this.part,
    this.matched = true,
  }) : displayName = matched
            ? '$showName S${_pad(season, 2)}E${_pad(episode, 2)} Part${_pad(part, 3)}'
            : fileNameOf(path).replaceFirst(RegExp(r'\.[^.]*$'), '');

  static String _pad(int n, int width) => n.toString().padLeft(width, '0');

  static String fileNameOf(String path) => path.split(_separator).last;

  factory VideoModel.fromPath(String path) {
    final fileName = fileNameOf(path);
    final match = _namePattern.firstMatch(fileName);

    if (match != null) {
      return VideoModel(
        path: path,
        showName: match.group(1)!.replaceAll('_', ' '),
        season: int.parse(match.group(2)!),
        episode: int.parse(match.group(3)!),
        part: int.parse(match.group(4)!),
      );
    } else {
      // Fallback for files that don't match the expected pattern
      return VideoModel(
        path: path,
        showName: fileName.split('.').first,
        season: 1,
        episode: 1,
        part: 1,
        matched: false,
      );
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'path': path,
      'showName': showName,
      'season': season,
      'episode': episode,
      'part': part,
      'matched': matched,
    };
  }

  factory VideoModel.fromJson(Map<String, dynamic> json) {
    return VideoModel(
      path: json['path'],
      showName: json['showName'],
      season: json['season'],
      episode: json['episode'],
      part: json['part'],
      matched: json['matched'] ?? true,
    );
  }
}
