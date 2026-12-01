import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/agent/controllers/agent_controller.dart';
import 'package:moviepilot_mobile/modules/agent/models/agent_models.dart';
import 'package:moviepilot_mobile/modules/agent/repositories/agent_repository.dart';
import 'package:moviepilot_mobile/modules/agent/services/agent_local_cache.dart';
import 'package:moviepilot_mobile/modules/index.dart';
import 'package:moviepilot_mobile/modules/login/models/login_response.dart';
import 'package:moviepilot_mobile/modules/main_tab.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/ios_widget_navigation_service.dart';
import 'package:moviepilot_mobile/utils/prefs_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RestrictedCalendar extends GetxController
    implements MultifunctionController {
  @override
  bool get canAccessSubscribe => false;

  @override
  Future<void> refreshDashboard({bool force = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ChatRepository implements AgentRepositoryContract {
  @override
  Future<List<AgentSession>> fetchSessions({
    int page = 1,
    int count = 30,
  }) async => [];

  @override
  Future<List<AgentChatMessage>> fetchSessionMessages(String sessionId) async =>
      [];

  @override
  Future<Stream<AgentStreamEvent>> sendMessage({
    required String text,
    required String sessionId,
    String? clientSessionId,
  }) async => Stream.fromIterable(const [
    AgentStreamEvent(type: 'start', sessionId: 'test-chat'),
    AgentStreamEvent(type: 'delta', content: '这是测试回复'),
  ]);
}

class _EmptyChatCache extends AgentLocalCache {
  @override
  Future<List<AgentSession>> loadSessions() async => [];

  @override
  Future<void> saveSessions(List<AgentSession> sessions) async {}

  @override
  Future<({String serverSessionId, String clientSessionId})?>
  loadLastSession() async => null;

  @override
  Future<void> saveMessages(
    String sessionKey,
    List<AgentChatMessage> messages,
  ) async {}

  @override
  Future<void> migrateMessages(String fromKey, String toKey) async {}

  @override
  Future<void> saveLastSession({
    required String serverSessionId,
    required String clientSessionId,
  }) async {}
}

void main() {
  setUp(() {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    Get.put(AppLog());
    Get.put(AppService());
    Get.put(IosWidgetNavigationService());
    Get.put<MultifunctionController>(_RestrictedCalendar());
  });

  tearDown(() {
    Get.reset();
    Get.testMode = false;
  });

  testWidgets('不可用时 AI 仍有固定入口，点按不创建会话', (tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: Index(initialTab: MainTab.calendar)),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.sparkles), findsNothing);
    await tester.tap(find.byTooltip('AI'));
    await tester.pumpAndSettle();
    expect(find.text('当前服务器未启用 AI Agent'), findsOneWidget);
    expect(Get.isRegistered<AgentController>(), isFalse);
  });

  testWidgets('AI 底栏可进入聊天，切换保留草稿和会话且键盘避让底栏', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final app = Get.find<AppService>();
    app.saveProfile(
      'https://server.example',
      const LoginResponse(
        accessToken: 'token',
        tokenType: 'bearer',
        userId: 1,
        userName: 'alice',
        level: 1,
        permissions: {},
      ),
    );
    app.applyUserGlobalConfig({
      'AI_AGENT_ENABLE': true,
      'AI_AGENT_HIDE_ENTRY': true,
    });
    Get.put(
      AgentController(
        repository: _ChatRepository(),
        localCache: _EmptyChatCache(),
      ),
      permanent: true,
    );
    await tester.pumpWidget(
      const GetMaterialApp(home: Index(initialTab: MainTab.calendar)),
    );
    await tester.pumpAndSettle();
    final ai = find.byTooltip('AI');
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(find.text('Agent 对话'), findsOneWidget);
    expect(find.byTooltip('返回'), findsNothing);

    final controller = Get.find<AgentController>();
    controller.modelChoices.assignAll(const [
      AgentModelChoice(
        id: 'test-sol',
        label: '测试模型',
        thinkingLevels: ['auto', 'high'],
      ),
    ]);
    expect(find.byIcon(CupertinoIcons.text_bubble), findsNothing);
    expect(find.text('测试模型'), findsNothing);
    await tester.tap(find.byTooltip('模型与思考'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试模型'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高'));
    await tester.pumpAndSettle();
    expect(controller.selectedModel.value?.id, 'test-sol');
    expect(controller.selectedThinkingLevel.value, 'high');
    expect(find.text('快捷命令'), findsOneWidget);
    await tester.tap(find.text('服务器默认'));
    Navigator.of(tester.element(find.text('思考程度'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('思考程度'), findsNothing);

    final input = find.byType(TextField);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.hide();
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.enterText(input, '草稿内容');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(input).dy, lessThan(tester.getTopLeft(ai).dy));
    await tester.tap(find.byTooltip('日历'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(find.text('草稿内容'), findsOneWidget);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.byTooltip('历史会话'));
    await tester.pumpAndSettle();
    expect(find.text('历史会话').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(18, 176));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('发送消息'));
    await tester.pumpAndSettle();
    expect(find.text('草稿内容').hitTestable(), findsOneWidget);
    expect(find.text('这是测试回复').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('日历'));
    await tester.pumpAndSettle();
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(find.text('这是测试回复').hitTestable(), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getInt(kIndexLastTabKey),
      MainTab.ai.preferenceId,
    );
  });
}
