import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/media_detail/services/douban_stills_service.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/image_cache_manager.dart';

part 'stills_viewer.dart';

typedef StillsLoader =
    Future<DoubanStillsPage> Function(int start, bool refresh);

class DoubanStillsSection extends StatefulWidget {
  const DoubanStillsSection({
    super.key,
    required this.imageScope,
    required this.load,
    required this.heading,
  });
  final String imageScope;
  final StillsLoader load;
  final Widget Function(String title) heading;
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
          if (_album.loading || !_started) return const SizedBox.shrink();
          return _album.error
              ? TextButton(onPressed: _album.retry, child: const Text('重试加载剧照'))
              : const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              widget.heading(_album.title),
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
                            PageRouteBuilder<void>(
                              opaque: false,
                              pageBuilder: (_, animation, _) => FadeTransition(
                                opacity: animation,
                                child: _StillsViewer(
                                  album: _album,
                                  initialPhoto: photo,
                                  imageScope: widget.imageScope,
                                ),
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
  String get title => 'TMDB 剧照';
  int _generation = 0;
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

  void retry() {
    ++_generation;
    next = 0;
    photos.clear();
    broken.clear();
    _pageByPhoto.clear();
    _freshUntil.clear();
    _refreshed.clear();
    loading = false;
    error = false;
    unawaited(loadNext(refresh: true));
    notifyListeners();
  }

  Future<void> loadNext({bool refresh = false}) async {
    final start = next;
    if (start == null || loading || _disposed) return;
    final generation = _generation;
    loading = true;
    error = false;
    try {
      final page = await fetch(start, refresh);
      if (_disposed || generation != _generation) return;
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
      if (_disposed || generation != _generation) return;
      error = true;
    } finally {
      if (!_disposed && generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void markBroken(DoubanStill photo) {
    if (_disposed || !photos.contains(photo) || !broken.add(photo.id)) return;
    if (visible.isEmpty) {
      next = null;
      error = true;
    }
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
    final generation = _generation;
    try {
      final page = await fetch(start, true);
      if (_disposed || generation != _generation) return;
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
  bool tryProxy = true,
}) {
  final original = full ? photo.large : photo.thumb;
  final app = tryProxy && Get.isRegistered<AppService>()
      ? Get.find<AppService>()
      : null;
  final proxy = app == null
      ? null
      : tmdbStillProxy(original, baseUrl: app.baseUrl, cookie: app.cookie);
  final url = proxy?.url ?? original;
  final size = full && photo.large != photo.thumb ? 'large' : 'thumb';
  final cacheKey = 'tmdb-still|$scope|${photo.id}|$size';
  return CachedNetworkImage(
    key: ValueKey(url),
    imageUrl: url,
    httpHeaders: proxy?.headers,
    cacheKey: tryProxy ? cacheKey : '$cacheKey|direct',
    cacheManager: AppImageCacheManager.instance,
    memCacheWidth: full ? null : 440,
    fit: full || contain ? BoxFit.contain : BoxFit.cover,
    placeholder: (_, _) => const ColoredBox(color: Color(0xFF26272A)),
    errorWidget: (_, _, _) {
      if (proxy != null) {
        return _image(
          photo,
          scope: scope,
          full: full,
          onError: onError,
          fallback: fallback,
          contain: contain,
          tryProxy: false,
        );
      }
      onError?.call();
      return fallback ?? const SizedBox.shrink();
    },
  );
}
