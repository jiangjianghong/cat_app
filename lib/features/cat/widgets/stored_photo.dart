import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';

class StoredPhoto extends ConsumerWidget {
  const StoredPhoto({
    required this.path,
    this.fit = BoxFit.cover,
    this.fallback,
    super.key,
  });
  final String path;
  final BoxFit fit;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(child: fallback ?? const Icon(Icons.broken_image_outlined)),
    );
    return ref
        .watch(storedPhotoBytesProvider(path))
        .when(
          loading: () => ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          error: (_, _) => placeholder,
          data: (bytes) => bytes == null
              ? placeholder
              : Image.memory(
                  bytes,
                  fit: fit,
                  cacheWidth: fit == BoxFit.cover ? 512 : null,
                  errorBuilder: (_, _, _) => placeholder,
                ),
        );
  }
}
