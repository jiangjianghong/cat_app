import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/motion.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';

enum TileMotionRole { grid, tile, drawerRow, drawerHandle }

typedef _AnchorKey = ({String catId, RecordType? type, TileMotionRole role});

final tileFlightProvider = Provider<TileFlightCoordinator>((ref) {
  final coordinator = TileFlightCoordinator();
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

class TileFlightTicket {
  TileFlightTicket._(this.key, this.generation);

  final TileKey key;
  final int generation;
}

/// Only presentation state lives here. Repository success remains the caller's
/// responsibility; a ticket merely reserves a reveal for the incoming card.
class TileFlightCoordinator extends ChangeNotifier {
  final Map<_AnchorKey, GlobalKey> _anchors = <_AnchorKey, GlobalKey>{};
  final Map<TileKey, int> _arrivals = <TileKey, int>{};
  final Map<TileKey, int> _landings = <TileKey, int>{};
  final Map<int, ({String catId, VoidCallback cancel})> _flights = {};
  int _generation = 0;
  bool _disposed = false;

  bool isArriving(TileKey key) => _arrivals.containsKey(key);
  int landingFor(TileKey key) => _landings[key] ?? 0;
  bool hasGrid(String catId) => _anchors.containsKey((
    catId: catId,
    type: null,
    role: TileMotionRole.grid,
  ));

  void _register(_AnchorKey key, GlobalKey anchor) => _anchors[key] = anchor;

  void _unregister(_AnchorKey key, GlobalKey anchor) {
    if (identical(_anchors[key], anchor)) _anchors.remove(key);
  }

  Rect? rectFor(String catId, RecordType? type, TileMotionRole role) {
    final context =
        _anchors[(catId: catId, type: type, role: role)]?.currentContext;
    final object = context?.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      object.getTransformTo(null),
      Offset.zero & object.size,
    );
    if (!rect.isFinite || rect.isEmpty) return null;
    return rect;
  }

  TileFlightTicket prepareArrival(TileKey key) {
    final ticket = TileFlightTicket._(key, ++_generation);
    _arrivals[key] = ticket.generation;
    notifyListeners();
    return ticket;
  }

  bool _isCurrent(TileFlightTicket ticket) =>
      !_disposed && _arrivals[ticket.key] == ticket.generation;

  void cancelArrival(TileFlightTicket ticket, {bool landed = false}) {
    if (!_isCurrent(ticket)) return;
    _arrivals.remove(ticket.key);
    if (landed) _landings[ticket.key] = ticket.generation;
    notifyListeners();
  }

  Future<void> flyToTile({
    required BuildContext context,
    required TileFlightTicket ticket,
    required Rect? source,
  }) async {
    if (!_isCurrent(ticket)) return;
    if (source == null ||
        !context.mounted ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      cancelArrival(ticket);
      return;
    }
    // Wait for the committed database stream and actual slot layout, bounded by
    // rendered frames. Never manufacture a destination from screen dimensions.
    for (int frame = 0; frame < 12 && _isCurrent(ticket); frame++) {
      await SchedulerBinding.instance.endOfFrame;
      if (!context.mounted || !_isCurrent(ticket)) break;
      final target = rectFor(
        ticket.key.catId,
        ticket.key.type,
        TileMotionRole.tile,
      );
      if (target == null) continue;
      final anchorContext =
          _anchors[(
                catId: ticket.key.catId,
                type: ticket.key.type,
                role: TileMotionRole.tile,
              )]
              ?.currentContext;
      if (anchorContext != null) {
        // The last slot may be below the viewport. Reveal that real slot before
        // landing instead of flying to a made-up visible point.
        unawaited(
          Scrollable.ensureVisible(
            anchorContext,
            alignment: 0.65,
            duration: AppDurations.transition,
            curve: AppCurves.emphasized,
          ),
        );
      }
      await _fly(
        context: context,
        catId: ticket.key.catId,
        type: ticket.key.type,
        source: source,
        destination: (_) =>
            rectFor(ticket.key.catId, ticket.key.type, TileMotionRole.tile),
      );
      cancelArrival(ticket, landed: true);
      return;
    }
    cancelArrival(ticket);
  }

  Future<void> flyToDrawer({
    required BuildContext context,
    required TileKey key,
    required Rect? source,
  }) async {
    if (source == null || _disposed || !context.mounted) return;
    Rect? destination(BuildContext targetContext) {
      final row = rectFor(key.catId, key.type, TileMotionRole.drawerRow);
      final viewport = Offset.zero & MediaQuery.sizeOf(targetContext);
      if (row != null && viewport.contains(row.center)) return row;
      return rectFor(key.catId, null, TileMotionRole.drawerHandle);
    }

    if (destination(context) == null) return;
    await _fly(
      context: context,
      catId: key.catId,
      type: key.type,
      source: source,
      destination: destination,
    );
  }

  Future<void> _fly({
    required BuildContext context,
    required String catId,
    required RecordType type,
    required Rect source,
    required Rect? Function(BuildContext overlayContext) destination,
  }) async {
    if (_disposed ||
        !context.mounted ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final id = ++_generation;
    final completion = Completer<void>();
    late final OverlayEntry entry;
    bool removed = false;
    void finish() {
      if (removed) return;
      removed = true;
      _flights.remove(id);
      if (entry.mounted) entry.remove();
      entry.dispose();
      completion.complete();
    }

    entry = OverlayEntry(
      builder: (_) => _FlyingTileIcon(
        type: type,
        source: source,
        destination: destination,
        sourceTickerEnabled: TickerMode.getValuesNotifier(context),
        onFinished: finish,
      ),
    );
    _flights[id] = (catId: catId, cancel: finish);
    overlay.insert(entry);
    await completion.future;
  }

  void cancelCat(String catId) {
    if (_disposed) return;
    for (final flight in _flights.values.toList()) {
      if (flight.catId == catId) flight.cancel();
    }
    final hadArrivals = _arrivals.keys.any((key) => key.catId == catId);
    _arrivals.removeWhere((key, _) => key.catId == catId);
    if (hadArrivals) notifyListeners();
  }

  @override
  void dispose() {
    for (final flight in _flights.values.toList()) {
      flight.cancel();
    }
    _disposed = true;
    _arrivals.clear();
    _anchors.clear();
    super.dispose();
  }
}

/// Measures the real transformed bounds, and gives an incoming tile its final
/// spring bounce. It remains in the layout while its icon is in the overlay.
class TileMotionAnchor extends ConsumerStatefulWidget {
  const TileMotionAnchor({
    required this.catId,
    required this.role,
    required this.child,
    this.type,
    super.key,
  });

  final String catId;
  final RecordType? type;
  final TileMotionRole role;
  final Widget child;

  @override
  ConsumerState<TileMotionAnchor> createState() => _TileMotionAnchorState();
}

class _TileMotionAnchorState extends ConsumerState<TileMotionAnchor>
    with SingleTickerProviderStateMixin {
  final _anchor = GlobalKey();
  late final _coordinator = ref.read(tileFlightProvider);
  late final AnimationController _bounce = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  int _landing = 0;

  _AnchorKey get _anchorKey =>
      (catId: widget.catId, type: widget.type, role: widget.role);

  TileKey? get _tileKey =>
      widget.type == null ? null : (catId: widget.catId, type: widget.type!);

  @override
  void initState() {
    super.initState();
    _coordinator._register(_anchorKey, _anchor);
    _coordinator.addListener(_onMotion);
    if (_tileKey case final key?) {
      _landing = _coordinator.landingFor(key);
    }
  }

  @override
  void didUpdateWidget(covariant TileMotionAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catId == widget.catId &&
        oldWidget.type == widget.type &&
        oldWidget.role == widget.role) {
      return;
    }
    _coordinator._unregister((
      catId: oldWidget.catId,
      type: oldWidget.type,
      role: oldWidget.role,
    ), _anchor);
    _coordinator._register(_anchorKey, _anchor);
    _bounce.stop();
    _bounce.value = 1;
    if (_tileKey case final key?) {
      _landing = _coordinator.landingFor(key);
    }
  }

  void _onMotion() {
    if (!mounted || widget.role != TileMotionRole.tile) return;
    final key = _tileKey;
    if (key == null) return;
    final landing = _coordinator.landingFor(key);
    if (landing != _landing) {
      _landing = landing;
      if (!MediaQuery.disableAnimationsOf(context) &&
          TickerMode.valuesOf(context).enabled) {
        _bounce.animateWith(SpringSimulation(AppCurves.spring, 0.84, 1, 0));
      }
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _bounce.stop();
      _bounce.value = 1;
    }
  }

  @override
  void dispose() {
    _coordinator._unregister(_anchorKey, _anchor);
    _coordinator.removeListener(_onMotion);
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = _tileKey;
    final hidden =
        widget.role == TileMotionRole.tile &&
        key != null &&
        _coordinator.isArriving(key);
    return RepaintBoundary(
      key: _anchor,
      child: IgnorePointer(
        ignoring: hidden,
        child: Opacity(
          opacity: hidden ? 0 : 1,
          child: AnimatedBuilder(
            animation: _bounce,
            child: widget.child,
            builder: (context, child) =>
                Transform.scale(scale: _bounce.value, child: child),
          ),
        ),
      ),
    );
  }
}

class _FlyingTileIcon extends StatefulWidget {
  const _FlyingTileIcon({
    required this.type,
    required this.source,
    required this.destination,
    required this.sourceTickerEnabled,
    required this.onFinished,
  });

  final RecordType type;
  final Rect source;
  final Rect? Function(BuildContext overlayContext) destination;
  final ValueListenable<TickerModeData> sourceTickerEnabled;
  final VoidCallback onFinished;

  @override
  State<_FlyingTileIcon> createState() => _FlyingTileIconState();
}

class _FlyingTileIconState extends State<_FlyingTileIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flight =
      AnimationController(vsync: this, duration: AppDurations.transition)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onFinished();
        });

  @override
  void initState() {
    super.initState();
    widget.sourceTickerEnabled.addListener(_checkTicker);
    _flight.forward();
  }

  void _checkTicker() {
    if (!widget.sourceTickerEnabled.value.enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFinished();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFinished();
      });
    }
  }

  @override
  void dispose() {
    widget.sourceTickerEnabled.removeListener(_checkTicker);
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _flight,
        child: RepaintBoundary(
          child: Material(
            key: const ValueKey('tile-flying-icon'),
            shape: const CircleBorder(),
            elevation: 5,
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Icon(
                widget.type.icon,
                color: Theme.of(context).colorScheme.primary,
                size: 25,
              ),
            ),
          ),
        ),
        builder: (context, child) {
          final target = widget.destination(context);
          if (target == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) widget.onFinished();
            });
            return const SizedBox.shrink();
          }
          final overlay = Overlay.of(context).context.findRenderObject();
          final begin = widget.source.center;
          final end = target.center;
          final progress = AppCurves.smooth.transform(_flight.value);
          final arc = math.min(140.0, (end - begin).distance * 0.35 + 32);
          final global =
              Offset.lerp(begin, end, progress)! -
              Offset(0, 4 * arc * progress * (1 - progress));
          final local = overlay is RenderBox
              ? overlay.globalToLocal(global)
              : global;
          return Stack(
            children: <Widget>[
              Positioned(
                left: local.dx - 22,
                top: local.dy - 22,
                width: 44,
                height: 44,
                child: Transform.rotate(
                  angle: 0.12 * math.sin(math.pi * progress),
                  child: child,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
