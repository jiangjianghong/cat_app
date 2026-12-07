import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/record_type.dart';
import '../../data/providers.dart';

/// Presentation timing is local to the successful save chain.
const tileSaveRollDuration = Duration(milliseconds: 240);

final tilePresentationProvider = Provider<TilePresentationController>((ref) {
  final controller = TilePresentationController();
  ref.onDispose(controller.dispose);
  return controller;
});

/// A mounted grid receives this only after the final overlapping hold ends.
class TilePresentationRequest {
  TilePresentationRequest({required this.baselines, required this.animate});

  final Map<RecordType, Object> baselines;
  final bool animate;
}

typedef TilePresenter = Future<bool> Function(TilePresentationRequest request);

class _Surface {
  _Surface(this.catId, this.revisions, this.present);

  final String catId;
  final Map<RecordType, Object> revisions;
  final TilePresenter present;
}

class _HeldSurface {
  final Map<RecordType, Object> baselines = {};
  final Set<RecordType> committed = {};
}

class _Hold {
  final Set<TilePresentationLease> leases = {};
  final Map<Object, _HeldSurface> surfaces = {};
  final Completer<bool> completed = Completer<bool>();
  bool animate = false;
}

/// Freezes only an already visible source cat; streams continue receiving data.
/// A grid acknowledges the fresh batch and its real rolling animations.
class TilePresentationController extends ChangeNotifier {
  final Map<Object, _Surface> _surfaces = {};
  final Map<String, _Hold> _holds = {};
  final Set<_Hold> _settling = {};
  bool _disposed = false;

  bool isHeld(String catId) => _holds.containsKey(catId);

  void attach(
    Object owner, {
    required String catId,
    required Map<RecordType, Object> revisions,
    required TilePresenter present,
  }) {
    if (_disposed) return;
    _surfaces[owner] = _Surface(catId, revisions, present);
  }

  void detach(Object owner) => _surfaces.remove(owner);

  TilePresentationLease acquire(TileKey key) {
    if (_disposed) return TilePresentationLease._(null, key, null);
    final matches = _surfaces.entries.where(
      (entry) =>
          entry.value.catId == key.catId &&
          entry.value.revisions.containsKey(key.type),
    );
    if (matches.isEmpty) return TilePresentationLease._(null, key, null);
    final hold = _holds.putIfAbsent(key.catId, _Hold.new);
    final lease = TilePresentationLease._(this, key, hold);
    hold.leases.add(lease);
    for (final entry in matches) {
      final surface = hold.surfaces.putIfAbsent(entry.key, _HeldSurface.new);
      surface.baselines.putIfAbsent(
        key.type,
        () => entry.value.revisions[key.type]!,
      );
    }
    notifyListeners();
    return lease;
  }

  Future<bool> _release(
    TilePresentationLease lease, {
    required bool committed,
    required bool animate,
  }) {
    final hold = lease._hold!;
    if (_disposed || !hold.leases.remove(lease)) return hold.completed.future;
    if (committed) {
      hold.animate = hold.animate || animate;
      for (final surface in hold.surfaces.values) {
        if (surface.baselines.containsKey(lease.key.type)) {
          surface.committed.add(lease.key.type);
        }
      }
    }
    if (hold.leases.isNotEmpty) return hold.completed.future;
    _holds.remove(lease.key.catId);
    _settling.add(hold);
    final presentations = <Future<bool>>[];
    for (final entry in hold.surfaces.entries) {
      final surface = _surfaces[entry.key];
      if (entry.value.committed.isEmpty) {
        continue;
      }
      if (surface == null || surface.catId != lease.key.catId) {
        presentations.add(Future.value(false));
        continue;
      }
      presentations.add(
        Future<bool>.sync(
          () => surface.present(
            TilePresentationRequest(
              baselines: {
                for (final type in entry.value.committed)
                  type: entry.value.baselines[type]!,
              },
              animate: hold.animate,
            ),
          ),
        ),
      );
    }
    notifyListeners();
    unawaited(
      Future.wait(presentations).then(
        (results) {
          _settling.remove(hold);
          if (!hold.completed.isCompleted) {
            hold.completed.complete(results.every((result) => result));
          }
        },
        onError: (Object _, StackTrace _) {
          _settling.remove(hold);
          if (!hold.completed.isCompleted) hold.completed.complete(false);
        },
      ),
    );
    return hold.completed.future;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final hold in [..._holds.values, ..._settling]) {
      if (!hold.completed.isCompleted) hold.completed.complete(false);
    }
    _holds.clear();
    _settling.clear();
    _surfaces.clear();
    super.dispose();
  }
}

class TilePresentationLease {
  TilePresentationLease._(this._controller, this.key, this._hold);

  final TilePresentationController? _controller;
  final TileKey key;
  final _Hold? _hold;
  Future<bool>? _released;

  Future<bool> release({bool committed = false, bool animate = false}) =>
      _released ??=
          _controller?._release(this, committed: committed, animate: animate) ??
          Future.value(true);
}
