import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

typedef NativePosterMenuData = ({
  String title,
  List<Map<String, Object>> actions,
  void Function(String) select,
});

/// UIKit receives the original touch, while Flutter only supplies the hit
/// poster, its actions and the preview image.
class NativePosterContextMenu extends StatefulWidget {
  const NativePosterContextMenu({
    super.key,
    required this.menu,
    required this.onFallback,
    required this.radius,
    required this.child,
  });

  final NativePosterMenuData Function() menu;
  final void Function(Offset?) onFallback;
  final double radius;
  final Widget child;

  @override
  State<NativePosterContextMenu> createState() =>
      _NativePosterContextMenuState();
}

class _NativePosterContextMenuState extends State<NativePosterContextMenu> {
  static const _channel = MethodChannel('org.moviepilot/poster_context_menu');
  static Future<bool>? _installation;
  static int _nextId = 0;
  static ({int id, void Function(String) select})? _selection;

  final _preview = GlobalKey();
  bool _installed = false;
  int? _id;
  int? _pointer;
  Offset? _origin;
  Timer? _previewTimer;

  static Future<bool> _install() async {
    _channel.setMethodCallHandler((call) async {
      final arguments = call.arguments;
      final selection = _selection;
      if (call.method == 'select' &&
          arguments is Map &&
          selection != null &&
          arguments['id'] == selection.id &&
          arguments['action'] is String) {
        _selection = null;
        selection.select(arguments['action'] as String);
      }
    });
    return await _send<bool>('install') ?? false;
  }

  static Future<T?> _send<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    final installing = _installation ??= _install();
    unawaited(
      installing.then((ready) {
        if (!ready && identical(_installation, installing)) {
          _installation = null;
        }
        if (ready && mounted) setState(() => _installed = true);
      }),
    );
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) {
      _cancel();
      return;
    }
    final box = _preview.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    final data = widget.menu();
    if (data.actions.isEmpty) return;

    final id = _id = ++_nextId;
    _pointer = event.pointer;
    _origin = event.position;
    _selection = (id: id, select: data.select);
    final origin = box.localToGlobal(Offset.zero);
    unawaited(
      _send<void>('prepare', {
        'id': id,
        'x': origin.dx,
        'y': origin.dy,
        'width': box.size.width,
        'height': box.size.height,
        'radius': widget.radius,
        'title': data.title,
        'actions': data.actions,
      }),
    );
    _previewTimer = Timer(
      const Duration(milliseconds: 80),
      () => unawaited(_capture(id, box)),
    );
  }

  Future<void> _capture(int id, RenderRepaintBoundary box) async {
    if (!box.attached) return;
    ui.Image? image;
    try {
      image = await box.toImage(pixelRatio: 2);
      if (!mounted || _pointer == null || _id != id) return;
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes != null && mounted && _pointer != null && _id == id) {
        await _send<void>('preview', {
          'id': id,
          'bytes': Uint8List.sublistView(bytes),
        });
      }
    } catch (_) {
      // UIKit can still display the menu if the poster image was unavailable.
    } finally {
      image?.dispose();
    }
  }

  void _cancel() {
    if (_pointer == null) return;
    _previewTimer?.cancel();
    _pointer = null;
    _origin = null;
    unawaited(_send<void>('cancel', _id));
  }

  @override
  void dispose() {
    _cancel();
    if (_selection?.id == _id) _selection = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_installed) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => widget.onFallback(null),
        onSecondaryTapDown: (event) => widget.onFallback(event.globalPosition),
        child: widget.child,
      );
    }
    return Semantics(
      onLongPress: () => widget.onFallback(null),
      child: Listener(
        onPointerDown: _down,
        onPointerMove: (event) {
          final origin = _origin;
          if (event.pointer == _pointer &&
              origin != null &&
              (event.position - origin).distance > 9) {
            _cancel();
          }
        },
        onPointerUp: (event) {
          if (event.pointer == _pointer) _cancel();
        },
        onPointerCancel: (event) {
          if (event.pointer == _pointer) _cancel();
        },
        behavior: HitTestBehavior.opaque,
        child: RepaintBoundary(key: _preview, child: widget.child),
      ),
    );
  }
}
