import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:moviepilot_mobile/modules/media_detail/services/douban_stills_service.dart';
import 'package:moviepilot_mobile/utils/image_cache_manager.dart';
import 'package:moviepilot_mobile/utils/open_url.dart';

typedef StillsLoader =
    Future<DoubanStillsPage> Function(int start, bool refresh);

class DoubanStillsSection extends StatefulWidget {
  const DoubanStillsSection({
    super.key,
    required this.subject,
    required this.imageScope,
    required this.load,
    required this.heading,
  });
  final String subject;
  final String imageScope;
  final StillsLoader load;
  final Widget heading;
  @override
  State<DoubanStillsSection> createState() => _DoubanStillsSectionState();
}

class _DoubanStillsSectionState extends State<DoubanStillsSection> {
  late final _album = _StillsAlbum(widget.load);
  ScrollPosition? _position;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (_position != position) {
      _position?.removeListener(_checkPosition);
      _position = position;
      _position?.addListener(_checkPosition);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPosition());
  }

  void _checkPosition() {
    if (!mounted || _started) return;
    final box = context.findRenderObject();
    if (box == null || !box.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    final position = _position;
    if (position != null && viewport != null && position.hasContentDimensions) {
      final top = viewport.getOffsetToReveal(box, 0).offset - position.pixels;
      if (top > position.viewportDimension + 100 || top < -150) return;
    }
    _started = true;
    _position?.removeListener(_checkPosition);
    unawaited(_album.loadNext());
  }

  void _openDouban() => WebUtil.open(
    url: 'https://movie.douban.com/subject/${widget.subject}/photos?type=S',
  );

  @override
  void dispose() {
    _position?.removeListener(_checkPosition);
    _album.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _album,
      builder: (context, _) {
        final photos = _album.visible;
        if (photos.isEmpty) {
          if (_album.broken.isEmpty && !_album.error) {
            if ((_album.next ?? 0) > 0) {
              return TextButton(
                onPressed: _album.loadNext,
                child: const Text('查看更多剧照'),
              );
            }
            return const SizedBox.shrink();
          }
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_album.broken.isNotEmpty && _album.next != null)
                TextButton(
                  onPressed: _album.loadNext,
                  child: const Text('查看更多剧照'),
                ),
              TextButton.icon(
                onPressed: _openDouban,
                icon: const Icon(Icons.photo_library_outlined, size: 17),
                label: const Text('去豆瓣看剧照'),
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
              ),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              widget.heading,
              SizedBox(
                height: 88,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification.metrics.axis == Axis.horizontal &&
                        notification.metrics.extentAfter < 100 &&
                        !_album.error) {
                      unawaited(_album.loadNext());
                    }
                    return false;
                  },
                  child: ListView.separated(
                    cacheExtent: 0,
                    scrollDirection: Axis.horizontal,
                    itemCount: photos.length + (_album.next != null ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      if (i == photos.length) {
                        return IconButton(
                          tooltip: _album.error ? '重试加载剧照' : '更多剧照',
                          onPressed: _album.loading ? null : _album.loadNext,
                          icon: Icon(
                            _album.error ? Icons.refresh : Icons.chevron_right,
                            color: Colors.white70,
                          ),
                        );
                      }
                      final photo = photos[i];
                      return Semantics(
                        button: true,
                        label: '查看第 ${i + 1} 张剧照',
                        child: InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _StillsViewer(
                                album: _album,
                                initialPhoto: photo,
                                imageScope: widget.imageScope,
                                openDouban: _openDouban,
                              ),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: SizedBox(
                              width: 132,
                              height: 88,
                              child: _image(
                                photo,
                                scope: widget.imageScope,
                                full: false,
                                onError: () {
                                  scheduleMicrotask(() {
                                    if (mounted) _album.markBroken(photo);
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StillsAlbum extends ChangeNotifier {
  _StillsAlbum(this.fetch);
  final StillsLoader fetch;
  final photos = <DoubanStill>[];
  final broken = <String>{};
  final _pageByPhoto = <String, int>{};
  final _freshUntil = <int, DateTime>{};
  final _refreshed = <int>{};
  bool _disposed = false;
  bool loading = false;
  bool error = false;
  int? next = 0;
  List<DoubanStill> get visible =>
      photos.where((p) => !broken.contains(p.id)).toList();

  Future<void> loadNext() async {
    final start = next;
    if (start == null || loading || _disposed) return;
    loading = true;
    error = false;
    try {
      final page = await fetch(start, false);
      if (_disposed) return;
      final ids = photos.map((p) => p.id).toSet();
      photos.addAll(page.photos.where((p) => ids.add(p.id)));
      for (final p in page.photos) {
        _pageByPhoto[p.id] = start;
      }
      if (!page.fromCache) {
        _freshUntil[start] = DateTime.now().add(stillsListCacheDuration);
      }
      next = page.nextStart;
    } catch (_) {
      error = true;
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  void markBroken(DoubanStill photo) {
    if (_disposed || !photos.contains(photo) || !broken.add(photo.id)) return;
    notifyListeners();
    refreshIfExpired(photo);
  }

  void refreshIfExpired(DoubanStill photo) {
    if (_disposed) return;
    final start = _pageByPhoto[photo.id];
    if (start != null &&
        _freshUntil[start]?.isAfter(DateTime.now()) != true &&
        _refreshed.add(start)) {
      unawaited(_refreshLinks(start));
    }
  }

  Future<void> _refreshLinks(int start) async {
    try {
      final page = await fetch(start, true);
      if (_disposed) return;
      final fresh = {for (final p in page.photos) p.id: p};
      for (var i = 0; i < photos.length; i++) {
        final previous = photos[i];
        final updated = fresh[previous.id];
        if (updated == null || updated == previous) continue;
        photos[i] = updated;
        broken.remove(updated.id);
      }
      notifyListeners();
    } catch (_) {
      /* 保留其余可用图片。 */
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Widget _image(
  DoubanStill photo, {
  required String scope,
  required bool full,
  VoidCallback? onError,
  Widget? fallback,
  bool contain = false,
}) {
  return CachedNetworkImage(
    key: ValueKey(full ? photo.large : photo.thumb),
    imageUrl: full ? photo.large : photo.thumb,
    cacheKey:
        'douban-still|$scope|${photo.id}|${full && photo.large != photo.thumb ? 'large' : 'thumb'}',
    cacheManager: AppImageCacheManager.instance,
    memCacheWidth: full ? null : 440,
    fit: full || contain ? BoxFit.contain : BoxFit.cover,
    placeholder: (_, _) => const ColoredBox(color: Color(0xFF26272A)),
    errorWidget: (_, _, _) {
      onError?.call();
      return fallback ?? const SizedBox.shrink();
    },
  );
}

class _StillsViewer extends StatefulWidget {
  const _StillsViewer({
    required this.album,
    required this.initialPhoto,
    required this.imageScope,
    required this.openDouban,
  });
  final _StillsAlbum album;
  final DoubanStill initialPhoto;
  final String imageScope;
  final VoidCallback openDouban;
  @override
  State<_StillsViewer> createState() => _StillsViewerState();
}

class _StillsViewerState extends State<_StillsViewer> {
  late List<DoubanStill> _photos = widget.album.visible;
  late int _index = _photos
      .indexWhere((p) => p.id == widget.initialPhoto.id)
      .clamp(0, _photos.length);
  late final _pages = PageController(initialPage: _index);
  bool _zoomed = false;
  @override
  void initState() {
    super.initState();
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
      if (keep == -1) _zoomed = false;
    });
    if (moved && updated.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients && _photos.isNotEmpty) {
          _pages.jumpToPage(_index);
        }
      });
    }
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
    widget.album.removeListener(_update);
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(color: Colors.white),
        leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
        title: Text(_photos.isEmpty ? '剧照' : '剧照 · ${_index + 1}'),
        actions: [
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
                  onPressed: widget.openDouban,
                  child: const Text('去豆瓣看剧照'),
                ),
              )
            : PageView.builder(
                controller: _pages,
                itemCount: _photos.length,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                onPageChanged: (index) {
                  if (index >= _photos.length) return;
                  setState(() {
                    _index = index;
                    _zoomed = false;
                  });
                  _loadNearEnd();
                },
                itemBuilder: (context, i) {
                  final p = _photos[i];
                  final fallback = Center(
                    child: TextButton(
                      onPressed: widget.openDouban,
                      child: const Text('去豆瓣看剧照'),
                    ),
                  );
                  return _ZoomableStill(
                    key: ValueKey(p.id),
                    onZoom: (v) {
                      if (mounted && i == _index && _zoomed != v) {
                        setState(() => _zoomed = v);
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
    );
  }
}

class _ZoomableStill extends StatefulWidget {
  const _ZoomableStill({super.key, required this.onZoom, required this.child});
  final ValueChanged<bool> onZoom;
  final Widget child;
  @override
  State<_ZoomableStill> createState() => _ZoomableStillState();
}

class _ZoomableStillState extends State<_ZoomableStill> {
  final _transform = TransformationController();
  bool _zoomed = false;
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
      widget.onZoom(value);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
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
  );
}
