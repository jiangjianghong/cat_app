import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/models/record_presentation.dart';
import '../cat_profile_providers.dart';
import 'stored_photo.dart';

/// A sliver so rows stay lazy even inside a profile with a large header.
class RecordTimeline extends StatelessWidget {
  const RecordTimeline({
    required this.window,
    required this.onOpenRecord,
    required this.onLoadMore,
    super.key,
  });
  final HistoryWindow window;
  final ValueChanged<RecordPresentation> onOpenRecord;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final records = window.records;
    if (records.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 36),
          child: Center(child: Text('还没有记录，记下相伴的第一天吧')),
        ),
      );
    }
    return SliverList.builder(
      itemCount: records.length + 1,
      itemBuilder: (context, index) {
        if (index == records.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: window.hasMore
                  ? TextButton.icon(
                      onPressed: onLoadMore,
                      icon: const Icon(Icons.expand_more),
                      label: const Text('继续加载'),
                    )
                  : Text(
                      '已经是全部记录了',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
            ),
          );
        }
        final record = records[index];
        final date = record.occurredAt.toLocal();
        final previous = index == 0
            ? null
            : records[index - 1].occurredAt.toLocal();
        final newMonth =
            previous == null ||
            date.year != previous.year ||
            date.month != previous.month;
        final newDay = newMonth || date.day != previous.day;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (newMonth)
              Padding(
                padding: const EdgeInsets.only(top: 22, bottom: 12),
                child: Text(
                  '${date.year} 年 ${date.month} 月',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            if (newDay)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${date.month} 月 ${date.day} 日',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onOpenRecord(record),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2, right: 12),
                          child: Icon(
                            record.type.icon,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    record.type.label,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  Text(
                                    DateFormat('HH:mm').format(date),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                record.primarySummary,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (record.note != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                    record.note!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              if (record.photoPaths.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final path in record.photoPaths.take(
                                        3,
                                      ))
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: SizedBox.square(
                                            dimension: 56,
                                            child: StoredPhoto(path: path),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
