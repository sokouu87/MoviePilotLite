import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/agent/models/agent_cache_models.dart';
import 'package:moviepilot_mobile/modules/agent/models/agent_models.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/hive_service.dart';

class AgentLocalCache {
  static const lastServerSessionKey = 'agent_last_server_session_id';
  static const lastClientSessionKey = 'agent_last_client_session_id';
  static const _keySeparator = '::';

  AgentLocalCache({
    Box<AgentSessionCache>? sessionBox,
    Box<AgentMessagesCacheEntry>? messagesBox,
    Box<String>? metaBox,
    String Function()? scopeKeyProvider,
  }) : _sessionBoxOverride = sessionBox,
       _messagesBoxOverride = messagesBox,
       _metaBoxOverride = metaBox,
       _scopeKeyProvider = scopeKeyProvider;

  final Box<AgentSessionCache>? _sessionBoxOverride;
  final Box<AgentMessagesCacheEntry>? _messagesBoxOverride;
  final Box<String>? _metaBoxOverride;
  final String Function()? _scopeKeyProvider;

  Future<({Box<AgentSessionCache> box, String scope})?> get _sessionCache =>
      _openScopedBox(
        _sessionBoxOverride,
        (hive) => hive.openAgentSessionCache(),
      );

  Future<({Box<AgentMessagesCacheEntry> box, String scope})?>
  get _messagesCache => _openScopedBox(
    _messagesBoxOverride,
    (hive) => hive.openAgentMessagesCache(),
  );

  Future<({Box<String> box, String scope})?> get _metaCache =>
      _openScopedBox(_metaBoxOverride, (hive) => hive.openAgentMetaCache());

  Future<({Box<T> box, String scope})?> _openScopedBox<T>(
    Box<T>? override,
    Future<Box<T>> Function(HiveService) open,
  ) async {
    final scope = _scopeKey;
    if (_usesAppScope && scope.isEmpty) return null;
    try {
      final box = override ?? await open(Get.find<HiveService>());
      return (box: box, scope: scope);
    } catch (error, stackTrace) {
      if (Get.isRegistered<AppLog>()) {
        Get.find<AppLog>().handle(
          error,
          stackTrace: stackTrace,
          message: '打开助手本地缓存失败',
        );
      }
      return null;
    }
  }

  bool get _usesAppScope =>
      _scopeKeyProvider == null && Get.isRegistered<AppService>();

  String get _scopeKey {
    final raw =
        _scopeKeyProvider?.call() ??
        (Get.isRegistered<AppService>()
            ? Get.find<AppService>().agentCacheScopeKey.value
            : '');
    return raw.trim();
  }

  String _scopedKey(String key, String scope) =>
      scope.isEmpty ? key : '$scope$_keySeparator$key';

  bool _matchesScope(dynamic key, String scope) {
    final text = key?.toString() ?? '';
    if (scope.isEmpty) return !text.contains(_keySeparator);
    return text.startsWith('$scope$_keySeparator');
  }

  Future<List<AgentSession>> loadSessions() async {
    final cache = await _sessionCache;
    if (cache == null || cache.scope != _scopeKey) return const [];
    final (:box, :scope) = cache;
    return box.keys
        .where((key) => _matchesScope(key, scope))
        .map(box.get)
        .whereType<AgentSessionCache>()
        .map((item) => item.toModel())
        .toList(growable: false);
  }

  Future<void> saveSessions(List<AgentSession> sessions) async {
    if (sessions.isEmpty) return;
    final cache = await _sessionCache;
    if (cache == null || cache.scope != _scopeKey) return;
    final (:box, :scope) = cache;
    final keepKeys = <String>{};
    for (final session in sessions) {
      final key = _scopedKey(session.sessionId, scope);
      keepKeys.add(key);
      await box.put(key, AgentSessionCache.fromModel(session));
    }
    final staleKeys = box.keys
        .where((key) => _matchesScope(key, scope))
        .map((key) => key.toString())
        .where((key) => !keepKeys.contains(key))
        .toList(growable: false);
    await box.deleteAll(staleKeys);
  }

  Future<List<AgentChatMessage>> loadMessages(String sessionKey) async {
    if (sessionKey.isEmpty) return const [];
    final cache = await _messagesCache;
    if (cache == null || cache.scope != _scopeKey) return const [];
    final (:box, :scope) = cache;
    final entry = box.get(_scopedKey(sessionKey, scope));
    if (entry == null || entry.messages.isEmpty) return const [];
    return entry.messages.map((item) => item.toModel()).toList(growable: false);
  }

  Future<void> saveMessages(
    String sessionKey,
    List<AgentChatMessage> messages,
  ) async {
    if (sessionKey.isEmpty) return;
    final cache = await _messagesCache;
    if (cache == null || cache.scope != _scopeKey) return;
    final (:box, :scope) = cache;
    final key = _scopedKey(sessionKey, scope);
    if (messages.isEmpty) {
      await box.delete(key);
      return;
    }
    await box.put(
      key,
      AgentMessagesCacheEntry(
        messages: messages
            .map(AgentChatMessageCache.fromModel)
            .toList(growable: false),
      ),
    );
  }

  Future<void> migrateMessages(String fromKey, String toKey) async {
    if (fromKey.isEmpty || toKey.isEmpty || fromKey == toKey) {
      return;
    }
    final cache = await _messagesCache;
    if (cache == null || cache.scope != _scopeKey) return;
    final (:box, :scope) = cache;
    final scopedFromKey = _scopedKey(fromKey, scope);
    final scopedToKey = _scopedKey(toKey, scope);
    final entry = box.get(scopedFromKey);
    if (entry == null) return;
    await box.put(scopedToKey, entry);
    await box.delete(scopedFromKey);
  }

  Future<void> saveLastSession({
    required String serverSessionId,
    required String clientSessionId,
  }) async {
    final cache = await _metaCache;
    if (cache == null || cache.scope != _scopeKey) return;
    final (:box, :scope) = cache;
    await box.put(_scopedKey(lastServerSessionKey, scope), serverSessionId);
    await box.put(_scopedKey(lastClientSessionKey, scope), clientSessionId);
  }

  Future<({String serverSessionId, String clientSessionId})?>
  loadLastSession() async {
    final cache = await _metaCache;
    if (cache == null || cache.scope != _scopeKey) return null;
    final (:box, :scope) = cache;
    final serverSessionId = box.get(_scopedKey(lastServerSessionKey, scope));
    if (serverSessionId == null || serverSessionId.isEmpty) return null;
    return (
      serverSessionId: serverSessionId,
      clientSessionId: box.get(_scopedKey(lastClientSessionKey, scope)) ?? '',
    );
  }
}
