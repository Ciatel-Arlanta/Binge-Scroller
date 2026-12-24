import 'package:flutter/material.dart';
import '../models/series.dart';

/// Lets the user pick an episode. Resolves to the index of its first part, or
/// null if dismissed.
Future<int?> showEpisodeSheet(
  BuildContext context,
  Series series, {
  int? currentIndex,
}) {
  const rowHeight = 64.0;
  final current = currentIndex == null
      ? -1
      : series.episodes.indexWhere((e) => e.contains(currentIndex));

  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              series.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemExtent: rowHeight,
              controller: ScrollController(
                // Open with the current episode in view, one row from the top.
                initialScrollOffset:
                    current > 1 ? (current - 1) * rowHeight : 0,
              ),
              itemCount: series.episodes.length,
              itemBuilder: (context, i) {
                final episode = series.episodes[i];
                return ListTile(
                  selected: i == current,
                  leading: Icon(
                    i == current
                        ? Icons.play_circle_fill
                        : Icons.play_circle_outline,
                  ),
                  title: Text(
                    episode.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: episode.partCount > 1
                      ? Text('${episode.partCount} parts')
                      : null,
                  onTap: () => Navigator.of(context).pop(episode.firstIndex),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
