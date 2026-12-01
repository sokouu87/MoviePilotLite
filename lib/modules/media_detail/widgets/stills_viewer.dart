part of 'douban_stills_section.dart';

class _StillsViewer extends StatefulWidget {
  const _StillsViewer({
    required this.album,
    required this.initialPhoto,
    required this.imageScope,
  });
  final _StillsAlbum album;
  final DoubanStill initialPhoto;
  final String imageScope;
  @override
  State<_StillsViewer> createState() => _StillsViewerState();
}

class _StillsViewerState extends State<_StillsViewer>
    with SingleTickerProviderStateMixin {
  Offset _offset = Offset.zero;
  Offset _releaseOffset = Offset.zero;
  late final AnimationController _return;

  void _track(Offset offset) {
    if (_return.isAnimating) _return.stop();
    setState(() => _offset = offset);
  }

  void _release() {
    if (_offset == Offset.zero) return;
    _releaseOffset = _offset;
    _return.forward(from: 0);
  }

  late List<DoubanStill> _photos = widget.album.visible;
  late int _index = _photos
      .indexWhere((p) => p.id == widget.initialPhoto.id)
      .clamp(0, _photos.length);
  late final _pages = PageController(initialPage: _index);
  late final Timer _hintTimer;
  bool _showHint = true;
  @override
  void initState() {
    super.initState();
    _return =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 180),
        )..addListener(() {
          setState(
            () => _offset =
                _releaseOffset * (1 - Curves.easeOut.transform(_return.value)),
          );
        });
    _hintTimer = Timer(const Duration(milliseconds: 2500), () {
      setState(() => _showHint = false);
    });
    widget.album.addListener(_update);
    _loadNearEnd();
  }

  void _update() {
    final current = _photos.elementAtOrNull(_index)?.id;
    final updated = widget.album.visible;
    final keep = updated.indexWhere((p) => p.id == current);
    final index = updated.isEmpty
        ? 0
        : keep >= 0
        ? keep
        : _index.clamp(0, updated.length - 1);
    final moved = index != _index;
    setState(() {
      _photos = updated;
      _index = index;
    });
    if (moved && updated.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients && _photos.isNotEmpty) {
          _pages.jumpToPage(_index);
        }
      });
    }
  }

  Future<void> _openGrid() async {
    final selected = await showModalBottomSheet<DoubanStill>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.black,
      showDragHandle: false,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 1,
        minChildSize: .85,
        builder: (context, scroll) => ListenableBuilder(
          listenable: widget.album,
          builder: (context, _) {
            final photos = widget.album.visible;
            return Column(
              children: [
                ListTile(
                  title: const Text(
                    '全部剧照',
                    style: TextStyle(color: Colors.white),
                  ),
                  trailing: CloseButton(
                    color: Colors.white,
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    controller: scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(8),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 144,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                    itemCount:
                        photos.length + (widget.album.next != null ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == photos.length) {
                        if (!widget.album.error && !widget.album.loading) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (context.mounted && !widget.album.error) {
                              unawaited(widget.album.loadNext());
                            }
                          });
                        }
                        return widget.album.error
                            ? IconButton(
                                tooltip: '重试加载剧照',
                                onPressed: widget.album.loadNext,
                                icon: const Icon(
                                  Icons.refresh,
                                  color: Colors.white,
                                ),
                              )
                            : const Center(child: CircularProgressIndicator());
                      }
                      final photo = photos[i];
                      return Semantics(
                        label: '浏览第 ${i + 1} 张剧照',
                        button: true,
                        child: InkWell(
                          onTap: () => Navigator.pop(context, photo),
                          child: _image(
                            photo,
                            scope: widget.imageScope,
                            full: false,
                            onError: () => scheduleMicrotask(
                              () => widget.album.markBroken(photo),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (!mounted || selected == null || !_pages.hasClients) return;
    // 相册可能刚加载了新页，等待底层 PageView 更新滚动范围。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients) return;
      final target = _photos.indexWhere((p) => p.id == selected.id);
      if (target < 0) return;
      _pages.jumpToPage(target);
      setState(() => _index = target);
      _loadNearEnd();
    });
  }

  void _loadNearEnd() {
    if (_photos.isNotEmpty &&
        _index >= _photos.length - 2 &&
        !widget.album.error) {
      unawaited(widget.album.loadNext());
    }
  }

  @override
  void dispose() {
    _hintTimer.cancel();
    _return.dispose();
    widget.album.removeListener(_update);
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = (1 - _offset.distance / 360).clamp(0.18, 1.0);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: opacity),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(color: Colors.white),
        leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
        title: Text(
          _photos.isEmpty
              ? widget.album.title
              : '${widget.album.title} · ${_index + 1}',
        ),
        actions: [
          if (_photos.isNotEmpty)
            IconButton(
              tooltip: '全部剧照',
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: _openGrid,
            ),
          if (widget.album.error && _index >= _photos.length - 2)
            IconButton(
              onPressed: widget.album.loadNext,
              tooltip: '重试加载剧照',
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _photos.isEmpty
            ? Center(
                child: TextButton(
                  onPressed: widget.album.retry,
                  child: const Text('重试加载剧照'),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Transform.translate(
                    offset: _offset,
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: _photos.length,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (index) {
                        if (index >= _photos.length) return;
                        setState(() {
                          _index = index;
                        });
                        _loadNearEnd();
                      },
                      itemBuilder: (context, i) {
                        final p = _photos[i];
                        final fallback = Center(
                          child: TextButton(
                            onPressed: widget.album.retry,
                            child: const Text('重试加载剧照'),
                          ),
                        );
                        return _ZoomableStill(
                          key: ValueKey(p.id),
                          onDrag: (offset) {
                            if (i == _index) _track(offset);
                          },
                          onCancelDrag: () {
                            if (i == _index) _release();
                          },
                          onSwipe: (delta, dismiss) {
                            if (i != _index) return;
                            if (dismiss) {
                              Navigator.of(context).pop();
                              return;
                            }
                            final target = i + (delta.dx < 0 ? 1 : -1);
                            if (target >= 0 && target < _photos.length) {
                              _pages.animateToPage(
                                target,
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOut,
                              );
                            }
                          },
                          child: _image(
                            p,
                            scope: widget.imageScope,
                            full: true,
                            onError: () => scheduleMicrotask(
                              () => widget.album.refreshIfExpired(p),
                            ),
                            fallback: _image(
                              p,
                              scope: widget.imageScope,
                              full: false,
                              contain: true,
                              fallback: fallback,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 8,
                    child: IgnorePointer(
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: _showHint
                              ? const DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(12),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      '横滑图片翻页 · 从边缘滑动退出',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ZoomableStill extends StatefulWidget {
  const _ZoomableStill({
    super.key,
    required this.onDrag,
    required this.onCancelDrag,
    required this.onSwipe,
    required this.child,
  });
  final ValueChanged<Offset> onDrag;
  final VoidCallback onCancelDrag;
  final void Function(Offset delta, bool dismiss) onSwipe;
  final Widget child;
  @override
  State<_ZoomableStill> createState() => _ZoomableStillState();
}

class _ZoomableStillState extends State<_ZoomableStill> {
  final _transform = TransformationController();
  bool _zoomed = false;
  final _pointers = <int>{};
  Offset? _origin;
  bool _onPhoto = false;
  bool? _dismiss;

  void _down(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length != 1 || _zoomed) {
      _cancelDrag();
      return;
    }
    _origin = event.position;
    final box = context.findRenderObject() as RenderBox;
    final local = box.globalToLocal(event.position);
    // 满屏照片也保留两侧退出区域。
    _onPhoto = local.dx >= 32 && local.dx <= box.size.width - 32;
    if (!_onPhoto) return;
    final hit = BoxHitTestResult();
    box.hitTest(hit, position: local);
    for (final entry in hit.path) {
      final image = entry.target;
      if (image is! RenderImage || image.image == null) continue;
      final pixels = image.image!;
      final fitted = applyBoxFit(
        image.fit ?? BoxFit.contain,
        Size(pixels.width.toDouble(), pixels.height.toDouble()),
        image.size,
      ).destination;
      _onPhoto = Alignment.center
          .inscribe(fitted, Offset.zero & image.size)
          .contains(image.globalToLocal(event.position));
      break;
    }
  }

  void _move(PointerMoveEvent event) {
    final origin = _origin;
    if (_pointers.length != 1 || origin == null || _zoomed) return;
    final delta = event.position - origin;
    if (delta.distance < 16 && _dismiss == null) return;
    _dismiss ??= !_onPhoto || delta.dx.abs() <= delta.dy.abs() * 1.6;
    if (_dismiss == true) widget.onDrag(delta);
  }

  void _cancelDrag() {
    if (_dismiss == true) widget.onCancelDrag();
    _origin = null;
    _dismiss = null;
  }

  void _up(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    final origin = _origin;
    final dismiss = _dismiss;
    if (origin != null && !_zoomed && dismiss != null) {
      final delta = event.position - origin;
      final threshold = dismiss
          ? (context.size!.shortestSide * .15).clamp(64.0, 110.0)
          : 64.0;
      if (delta.distance >= threshold) {
        _origin = null;
        _dismiss = null;
        widget.onSwipe(delta, dismiss);
        return;
      }
    }
    _cancelDrag();
  }

  Offset _tap = Offset.zero;
  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _updateZoom() {
    final value = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (_zoomed != value) {
      setState(() => _zoomed = value);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: (event) {
      _pointers.remove(event.pointer);
      _cancelDrag();
    },
    child: GestureDetector(
      onDoubleTapDown: (d) => _tap = d.localPosition,
      onDoubleTap: () {
        _transform.value = _zoomed
            ? Matrix4.identity()
            : (Matrix4.identity()
                ..setEntry(0, 0, 2.0)
                ..setEntry(1, 1, 2.0)
                ..setTranslationRaw(-_tap.dx, -_tap.dy, 0));
        _updateZoom();
      },
      child: InteractiveViewer(
        transformationController: _transform,
        panEnabled: _zoomed,
        onInteractionUpdate: (_) => _updateZoom(),
        child: SizedBox.expand(child: widget.child),
      ),
    ),
  );
}
