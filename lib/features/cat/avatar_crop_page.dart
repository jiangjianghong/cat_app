import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../data/photo/photo_store.dart';
import 'avatar_image_processor.dart';

/// A temporary route carrying image bytes; it is intentionally not a URL route.
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({required this.photo, super.key});

  final PendingPhoto photo;

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  static const int _syncDecodeThresholdBytes = 256 * 1024;

  AvatarSource? _source;
  Uint8List? _previewBytes;
  double _zoom = 1;
  Offset _offset = Offset.zero;
  double _extent = 1;
  double? _lastExtent;
  double _startZoom = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;
  bool _loading = false;
  bool _rendering = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (kIsWeb || widget.photo.bytes.length <= _syncDecodeThresholdBytes) {
      try {
        final PreparedAvatarPreview prepared = prepareAvatarPreviewSync(
          widget.photo.bytes,
        );
        _source = prepared.source;
        _previewBytes = prepared.previewBytes;
      } on Object {
        _error = '无法读取这张图片，请选择其他图片';
      }
    } else {
      _loading = true;
      unawaited(_loadAsync());
    }
  }

  Future<void> _loadAsync() async {
    try {
      final PreparedAvatarPreview prepared = await prepareAvatarPreviewAsync(
        widget.photo.bytes,
      );
      if (!mounted) return;
      setState(() {
        _source = prepared.source;
        _previewBytes = prepared.previewBytes;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _error = '无法读取这张图片，请选择其他图片';
        _loading = false;
      });
    }
  }

  double get _coverScale =>
      math.max(_extent / _source!.width, _extent / _source!.height);

  Offset _clamp(Offset offset, double zoom) {
    final double scale = _coverScale * zoom;
    final double maxDx = math.max(0, (_source!.width * scale - _extent) / 2);
    final double maxDy = math.max(0, (_source!.height * scale - _extent) / 2);
    return Offset(
      offset.dx.clamp(-maxDx, maxDx),
      offset.dy.clamp(-maxDy, maxDy),
    );
  }

  void _setZoom(double zoom) {
    if (_rendering) return;
    setState(() {
      final double next = zoom.clamp(1, 6);
      _offset = _clamp(_offset * (next / _zoom), next);
      _zoom = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '取消裁剪',
          onPressed: _rendering ? null : () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
        title: const Text('调整头像'),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _source == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error ?? '无法读取这张图片，请选择其他图片'),
                ),
              )
            : Column(
                children: <Widget>[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    child: Text('拖动调整位置，双指或滚轮缩放'),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder:
                          (BuildContext context, BoxConstraints constraints) {
                            final double nextExtent = math.max(
                              1,
                              math.min(
                                360,
                                math.min(
                                  constraints.maxWidth - 48,
                                  constraints.maxHeight - 16,
                                ),
                              ),
                            );
                            if (_lastExtent != null &&
                                _lastExtent! > 0 &&
                                (_lastExtent! - nextExtent).abs() > 0.01) {
                              _offset = _offset * (nextExtent / _lastExtent!);
                            }
                            _lastExtent = nextExtent;
                            _extent = nextExtent;
                            final Offset offset = _clamp(_offset, _zoom);
                            return Center(
                              child: Listener(
                                onPointerSignal: (PointerSignalEvent event) {
                                  if (event is PointerScrollEvent &&
                                      !_rendering) {
                                    GestureBinding
                                        .instance
                                        .pointerSignalResolver
                                        .register(event, (
                                          PointerSignalEvent _,
                                        ) {
                                          _setZoom(
                                            _zoom *
                                                math.exp(
                                                  -event.scrollDelta.dy / 400,
                                                ),
                                          );
                                        });
                                  }
                                },
                                child: GestureDetector(
                                  onScaleStart: _rendering
                                      ? null
                                      : (ScaleStartDetails details) {
                                          _startZoom = _zoom;
                                          _startOffset = offset;
                                          _startFocal =
                                              details.localFocalPoint -
                                              Offset(_extent / 2, _extent / 2);
                                        },
                                  onScaleUpdate: _rendering
                                      ? null
                                      : (ScaleUpdateDetails details) {
                                          final double zoom =
                                              (_startZoom * details.scale)
                                                  .clamp(1, 6);
                                          final double ratio =
                                              zoom / _startZoom;
                                          final Offset focal =
                                              details.localFocalPoint -
                                              Offset(_extent / 2, _extent / 2);
                                          setState(() {
                                            _zoom = zoom;
                                            _offset = _clamp(
                                              _startOffset * ratio +
                                                  focal -
                                                  _startFocal * ratio,
                                              zoom,
                                            );
                                          });
                                        },
                                  child: AvatarCropViewport(
                                    source: _source!,
                                    previewBytes: _previewBytes!,
                                    extent: _extent,
                                    coverScale: _coverScale,
                                    zoom: _zoom,
                                    offset: offset,
                                  ),
                                ),
                              ),
                            );
                          },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          tooltip: '缩小头像',
                          onPressed: _rendering || _zoom <= 1
                              ? null
                              : () => _setZoom(_zoom - 0.25),
                          icon: const Icon(Icons.remove),
                        ),
                        Expanded(
                          child: Slider(
                            value: _zoom,
                            min: 1,
                            max: 6,
                            semanticFormatterCallback: (double value) =>
                                '缩放 ${(value * 100).round()}%',
                            onChanged: _rendering ? null : _setZoom,
                          ),
                        ),
                        IconButton(
                          tooltip: '放大头像',
                          onPressed: _rendering || _zoom >= 6
                              ? null
                              : () => _setZoom(_zoom + 0.25),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _rendering ? null : _confirm,
                        icon: const Icon(Icons.check),
                        label: Text(_rendering ? '正在处理…' : '使用头像'),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _confirm() async {
    if (_rendering || _source == null) return;
    setState(() {
      _rendering = true;
      _error = null;
    });
    final AvatarCropRect crop = sourceCropRect(
      sourceSize: Size(_source!.width.toDouble(), _source!.height.toDouble()),
      cropExtent: _extent,
      totalScale: _coverScale * _zoom,
      imageCenterOffset: _clamp(_offset, _zoom),
    );
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final PendingPhoto result =
          kIsWeb || widget.photo.bytes.length <= _syncDecodeThresholdBytes
          ? renderAvatarCrop(source: _source!, crop: crop)
          : await renderAvatarCropAsync(source: _source!, crop: crop);
      if (mounted) Navigator.of(context).pop(result);
    } on Object {
      if (mounted) {
        setState(() {
          _rendering = false;
          _error = '图片处理失败，请重试或选择其他图片';
        });
      }
    }
  }
}

/// Exposes the visible transform so interaction tests can verify coverage.
class AvatarCropViewport extends StatelessWidget {
  const AvatarCropViewport({
    required this.source,
    required this.previewBytes,
    required this.extent,
    required this.coverScale,
    required this.zoom,
    required this.offset,
    super.key,
  });

  final AvatarSource source;
  final Uint8List previewBytes;
  final double extent;
  final double coverScale;
  final double zoom;
  final Offset offset;

  double get totalScale => coverScale * zoom;

  @override
  Widget build(BuildContext context) {
    final double width = source.width * totalScale;
    final double height = source.height * totalScale;
    return Semantics(
      label: '头像裁剪区域，可拖动和缩放',
      image: true,
      child: SizedBox.square(
        dimension: extent,
        child: ClipOval(
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned(
                left: (extent - width) / 2 + offset.dx,
                top: (extent - height) / 2 + offset.dy,
                width: width,
                height: height,
                child: Image.memory(
                  previewBytes,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 2,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
