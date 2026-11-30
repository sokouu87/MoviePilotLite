import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:moviepilot_mobile/modules/agent/models/agent_cache_models.dart';
import 'package:moviepilot_mobile/modules/agent/models/agent_models.dart';
import 'package:moviepilot_mobile/modules/agent/services/agent_local_cache.dart';
import 'package:moviepilot_mobile/services/hive_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const sessionBox = 'agentSessionCache';
  const messagesBox = 'agentMessagesCache';
  const metaBox = 'agentMetaCache';
  const scope = 'https://mp.example.test|1';

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('mplite_hive_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      pathChannel,
      (_) async => directory.path,
    );
    addTearDown(() async {
      Get.reset();
      messenger.setMockMethodCallHandler(pathChannel, null);
      await Hive.close();
      await directory.delete(recursive: true);
    });
  });

  test('首次启动立即打开登录箱，首次并发使用助手时打开助手箱', () async {
    final hive = await Get.putAsync(() => HiveService().init());
    final cache = AgentLocalCache(scopeKeyProvider: () => scope);

    expect(hive.loginProfileBox.isOpen, isTrue);
    expect(Hive.isBoxOpen(sessionBox), isFalse);
    expect(Hive.isBoxOpen(messagesBox), isFalse);
    expect(Hive.isBoxOpen(metaBox), isFalse);

    final results = await Future.wait<Object?>([
      cache.loadSessions(),
      cache.loadSessions(),
      cache.loadMessages('session'),
      cache.loadLastSession(),
    ]);
    expect(results, [isEmpty, isEmpty, isEmpty, isNull]);
    expect(Hive.isBoxOpen(sessionBox), isTrue);
    expect(Hive.isBoxOpen(messagesBox), isTrue);
    expect(Hive.isBoxOpen(metaBox), isTrue);
  });

  test('助手首次打开时能读取既有数据，并按帐号隔离', () async {
    await HiveService().init();
    final sessions = await Hive.openBox<AgentSessionCache>(sessionBox);
    final messages = await Hive.openBox<AgentMessagesCacheEntry>(messagesBox);
    final meta = await Hive.openBox<String>(metaBox);
    const sessionId = 'previous-session';
    await sessions.put(
      '$scope::$sessionId',
      AgentSessionCache(
        sessionId: sessionId,
        clientSessionId: 'client',
        title: '旧会话',
        messageCount: 1,
      ),
    );
    await messages.put(
      '$scope::$sessionId',
      AgentMessagesCacheEntry(
        messages: [
          AgentChatMessageCache(
            id: 'message',
            role: 'assistant',
            content: '旧消息',
            createdAt: DateTime.utc(2026),
            status: AgentMessageStatus.done.name,
          ),
        ],
      ),
    );
    await meta.put(
      '$scope::${AgentLocalCache.lastServerSessionKey}',
      sessionId,
    );
    await meta.put('$scope::${AgentLocalCache.lastClientSessionKey}', 'client');
    await Hive.close();

    await Get.putAsync(() => HiveService().init());
    var activeScope = scope;
    final cache = AgentLocalCache(scopeKeyProvider: () => activeScope);
    expect(Hive.isBoxOpen(sessionBox), isFalse);

    final superseded = cache.loadSessions();
    activeScope = 'https://mp.example.test|2';
    expect(await superseded, isEmpty);
    expect(await cache.loadSessions(), isEmpty);
    expect(await cache.loadMessages(sessionId), isEmpty);
    expect(await cache.loadLastSession(), isNull);

    activeScope = scope;
    expect((await cache.loadSessions()).single.title, '旧会话');
    expect((await cache.loadMessages(sessionId)).single.content, '旧消息');
    expect(await cache.loadLastSession(), (
      serverSessionId: sessionId,
      clientSessionId: 'client',
    ));
  });

  test('助手缓存打开失败后，下一次访问仍可重试', () async {
    await Get.putAsync(() => HiveService().init());
    final incompatibleBox = await Hive.openBox<int>(metaBox);
    final cache = AgentLocalCache(scopeKeyProvider: () => scope);
    expect(await cache.loadLastSession(), isNull);

    await incompatibleBox.close();
    await cache.saveLastSession(
      serverSessionId: 'server',
      clientSessionId: 'client',
    );
    expect(await cache.loadLastSession(), (
      serverSessionId: 'server',
      clientSessionId: 'client',
    ));
  });
}
