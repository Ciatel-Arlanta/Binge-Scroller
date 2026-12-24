import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/series.dart';

class VideoService {
  static const String _defaultDirectory = 'BrokeBinge';

  Future<Directory> getVideoDirectory() async {
    if (Platform.isAndroid) {
      // App-specific Movies path looks like:
      // /storage/emulated/0/Android/data/<pkg>/files/Movies
      // Strip from /Android/ onward to reach the shared primary volume,
      // then use shared Movies/BrokeBinge (matches README / USB workflow).
      final dirs =
          await getExternalStorageDirectories(type: StorageDirectory.movies);
      if (dirs != null && dirs.isNotEmpty) {
        final appPath = dirs.first.path;
        // Shared primary volume is everything before the app-specific Android/ segment.
        if (appPath.contains('/Android/')) {
          final root = appPath.split('/Android/').first; // e.g. /storage/emulated/0
          final targetDir = Directory('$root/Movies/$_defaultDirectory');
          if (!await targetDir.exists()) {
            try {
              await targetDir.create(recursive: true);
            } catch (_) {
              // May fail without write permission; listing still works if
              // the user created the folder via USB.
            }
          }
          debugPrint('Looking for videos in: ${targetDir.path}');
          return targetDir;
        }
        debugPrint(
          'Unexpected external storage path (no /Android/ segment): $appPath',
        );
      }
    }

    // Fallback for other platforms
    final appDir = await getApplicationDocumentsDirectory();
    final targetDir = Directory('${appDir.path}/$_defaultDirectory');

    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    return targetDir;
  }

  /// Scans the library folder and everything inside it.
  Future<List<Series>> getSeries() async {
    try {
      final directory = await getVideoDirectory();
      return scan(directory);
    } catch (e) {
      debugPrint('Error getting videos: $e');
      return [];
    }
  }

  @visibleForTesting
  static Future<List<Series>> scan(Directory root) async {
    if (!await root.exists()) return [];
    final paths = await root
        .list(recursive: true)
        // One unreadable subfolder shouldn't hide the rest of the library.
        .handleError((Object e) => debugPrint('Skipping unreadable entry: $e'))
        .where((e) => e is File && e.path.toLowerCase().endsWith('.mp4'))
        .map((e) => e.path)
        .toList();
    return buildSeries(root.path, paths);
  }
}
