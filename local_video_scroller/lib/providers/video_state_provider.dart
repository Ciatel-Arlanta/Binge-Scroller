import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/series.dart';
import '../services/video_service.dart';

/// Where the user left off in one series.
class SeriesProgress {
  final String path;
  final Duration position;
  final Duration duration;
  final DateTime updatedAt;

  const SeriesProgress({
    required this.path,
    required this.position,
    required this.duration,
    required this.updatedAt,
  });

  bool get atEnd =>
      duration > Duration.zero &&
      position >= duration - const Duration(seconds: 1);

  Map<String, dynamic> toJson() => {
        'path': path,
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory SeriesProgress.fromJson(Map<String, dynamic> json) => SeriesProgress(
        path: json['path'],
        position: Duration(milliseconds: json['positionMs']),
        duration: Duration(milliseconds: json['durationMs']),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(json['updatedAt']),
      );
}

class VideoStateProvider extends ChangeNotifier {
  static const _progressKey = 'series_progress_v1';
  static const _speedKey = 'playback_speed';
  static const _fillKey = 'fill_screen';
  static const _legacyPathKey = 'last_watched_path';
  static const _writeInterval = Duration(seconds: 5);
  static const speeds = [1.0, 1.25, 1.5, 2.0];

  final Future<List<Series>> Function() _loadSeries;
  final Map<String, SeriesProgress> _progress = {};
  late final Future<void> _prefsLoaded = _loadPrefs();
  late SharedPreferences _prefs;
  DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  List<Series> _scanned = [];
  List<Series> _series = [];
  bool _isLoading = true;
  double _speed = 1.0;
  bool _fillScreen = true;

  /// Most recently watched first, then the rest alphabetically.
  List<Series> get series => _series;
  bool get isLoading => _isLoading;
  double get speed => _speed;
  bool get fillScreen => _fillScreen;

  VideoStateProvider({Future<List<Series>> Function()? loadSeries})
      : _loadSeries = loadSeries ?? VideoService().getSeries {
    refresh();
  }

  Future<void> _loadPrefs() async {
    _prefs = await SharedPreferences.getInstance();
    _speed = _prefs.getDouble(_speedKey) ?? 1.0;
    _fillScreen = _prefs.getBool(_fillKey) ?? true;
    final saved = _prefs.getString(_progressKey);
    if (saved == null) return;
    try {
      (jsonDecode(saved) as Map<String, dynamic>).forEach((key, value) {
        _progress[key] = SeriesProgress.fromJson(value);
      });
    } catch (e) {
      debugPrint('Ignoring unreadable progress: $e');
    }
  }

  /// Re-scans the folder, picking up series added or removed since last time.
  Future<void> refresh() async {
    await _prefsLoaded;
    _scanned = await _loadSeries();
    _migrateLegacyProgress(_scanned);
    _isLoading = false;
    updateOrder();
  }

  /// Applies the latest progress to the library without re-scanning the disk.
  void updateOrder() {
    final watched = _scanned.where((s) => _progress.containsKey(s.key)).toList()
      ..sort((a, b) =>
          _progress[b.key]!.updatedAt.compareTo(_progress[a.key]!.updatedAt));
    final unwatched = _scanned.where((s) => !_progress.containsKey(s.key));

    _series = [...watched, ...unwatched];
    notifyListeners();
  }

  /// Older versions stored a single last-watched file for the whole library.
  void _migrateLegacyProgress(List<Series> loaded) {
    final path = _prefs.getString(_legacyPathKey);
    if (path == null) return;
    for (final s in loaded) {
      final index = s.indexOfPath(path);
      if (index == -1) continue;
      if (!_progress.containsKey(s.key)) {
        saveProgress(s, index, Duration.zero, Duration.zero);
        flush();
      }
      _prefs.remove(_legacyPathKey);
      return;
    }
  }

  bool isStarted(Series s) => _progress.containsKey(s.key);

  bool isFinished(Series s) =>
      currentIndex(s) == s.videos.length - 1 &&
      (_progress[s.key]?.atEnd ?? false);

  int currentIndex(Series s) {
    final saved = _progress[s.key];
    if (saved == null) return 0;
    final index = s.indexOfPath(saved.path);
    return index == -1 ? 0 : index;
  }

  /// Fraction of the series watched, from 0 to 1.
  double fractionWatched(Series s) {
    final saved = _progress[s.key];
    if (saved == null) return 0;
    final index = s.indexOfPath(saved.path);
    if (index == -1) return 0;
    final part = saved.duration > Duration.zero
        ? saved.position.inMilliseconds / saved.duration.inMilliseconds
        : 0.0;
    return ((index + part) / s.videos.length).clamp(0.0, 1.0);
  }

  /// Where playback should start. A finished series starts over.
  ({int index, Duration position}) resumePoint(Series s) {
    final saved = _progress[s.key];
    if (saved == null || isFinished(s)) {
      return (index: 0, position: Duration.zero);
    }
    final index = s.indexOfPath(saved.path);
    if (index == -1 || saved.atEnd) {
      return (index: index == -1 ? 0 : index, position: Duration.zero);
    }
    return (index: index, position: saved.position);
  }

  /// Called continuously during playback, so disk writes are throttled and
  /// listeners aren't notified. Call [flush] when playback stops.
  void saveProgress(Series s, int index, Duration position, Duration duration) {
    _progress[s.key] = SeriesProgress(
      path: s.videos[index].path,
      position: position,
      duration: duration,
      updatedAt: DateTime.now(),
    );
    if (DateTime.now().difference(_lastWrite) >= _writeInterval) flush();
  }

  Future<void> flush() async {
    _lastWrite = DateTime.now();
    await _prefs.setString(_progressKey, jsonEncode(_progress));
  }

  void cycleSpeed() {
    _speed = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
    _prefs.setDouble(_speedKey, _speed);
    notifyListeners();
  }

  void toggleFillScreen() {
    _fillScreen = !_fillScreen;
    _prefs.setBool(_fillKey, _fillScreen);
    notifyListeners();
  }
}
