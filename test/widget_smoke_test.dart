import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xichengxue/app.dart';
import 'package:xichengxue/services/key_store.dart';
import 'package:xichengxue/state/app_state.dart';

void main() {
  testWidgets('手机宽度下：首页 → 新建面板 → 编辑器四个页签可正常渲染', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final state = AppState(keyStore: MemoryKeyStore(), persist: false);
    await state.init();
    await tester.pumpWidget(XichengxueApp(state: state));
    await tester.pumpAndSettle();

    // 首页空态
    expect(find.text('曦城学'), findsWidgets);
    expect(find.text('新建'), findsWidgets);
    expect(find.textContaining('还没有文档'), findsOneWidget);

    // 打开新建面板
    await tester.tap(find.text('新建').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('新建文档'), findsWidgets);
    expect(find.text('从模板开始'), findsWidgets);
    // 关闭面板
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();

    // 新建一个项目后，首页出现「继续写作」与项目卡片
    state.createProject(title: '那盏灯');
    await tester.pumpAndSettle();
    expect(find.text('继续写作'), findsOneWidget);
    expect(find.textContaining('那盏灯'), findsWidgets);

    // 进入编辑器
    await tester.tap(find.text('继续写作'));
    await tester.pumpAndSettle();
    expect(find.text('审题'), findsWidgets);
    expect(find.text('写作要求'), findsWidgets);

    // 大纲页签
    await tester.tap(find.text('大纲').first);
    await tester.pumpAndSettle();
    expect(find.text('还没有大纲'), findsOneWidget);

    // 正文页签
    await tester.tap(find.text('正文').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有正文'), findsOneWidget);

    // 检查页签
    await tester.tap(find.text('检查').first);
    await tester.pumpAndSettle();
    expect(find.text('检查概览'), findsWidgets);
  });
  testWidgets('平板宽度：侧边导航、编辑器、AI 优化工作台与工具面板正常渲染', (tester) async {
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final state = AppState(keyStore: MemoryKeyStore(), persist: false);
    await state.init();
    state.createProject(title: '平板测试一');
    state.createProject(title: '平板测试二');
    await tester.pumpWidget(XichengxueApp(state: state));
    await tester.pumpAndSettle();

    // 宽屏使用左侧 NavigationRail，而不是底部 NavigationBar
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('继续写作'), findsOneWidget);
    expect(find.text('平板测试二'), findsWidgets);

    // 进入编辑器
    await tester.tap(find.text('继续写作'));
    await tester.pumpAndSettle();
    expect(find.text('审题'), findsWidgets);
    expect(find.text('写作要求'), findsWidgets);

    // 打开 AI 文档操作台（宽屏：左侧作文 + 右侧对话操作台）
    await tester.tap(find.byTooltip('AI 优化'));
    await tester.pumpAndSettle();
    expect(find.text('AI 文档操作台'), findsOneWidget);
    expect(find.text('作文'), findsOneWidget);
    expect(find.text('深度思考'), findsOneWidget);
    expect(find.text('自动选模型'), findsOneWidget);
    expect(find.textContaining('已勾选 0 /'), findsWidgets);
    expect(find.textContaining('边看文档、边聊、边让它改'), findsOneWidget);
    // 四种模式 + 上下文范围 + 筛选都在顶部
    expect(find.text('聊天'), findsWidgets);
    expect(find.text('建议'), findsWidgets);
    expect(find.text('编辑'), findsWidgets);
    expect(find.text('批阅'), findsWidgets);
    expect(find.textContaining('AI 正在看：'), findsWidgets);
    expect(find.text('只看提案'), findsOneWidget);
    expect(find.text('只看批阅'), findsOneWidget);
    expect(find.text('只看问题'), findsOneWidget);
    expect(find.text('只看消息'), findsOneWidget);
    // 切到聊天模式：写入项目设置
    await tester.tap(find.text('聊天').first);
    await tester.pumpAndSettle();
    expect(state.projectById(state.data.projects.first.id)!.chatMode, 'chat');
    // 切回编辑模式（默认）
    await tester.tap(find.text('编辑').first);
    await tester.pumpAndSettle();
    expect(state.projectById(state.data.projects.first.id)!.chatMode, 'edit');

    // 返回编辑器 → 正文页签：新工具条（无底部一排按钮）
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('正文').first);
    await tester.pumpAndSettle();
    expect(find.text('AI 优化'), findsOneWidget);
    expect(find.text('工具'), findsOneWidget);
    expect(find.text('变更地图'), findsNothing);

    // 打开工具面板
    await tester.tap(find.text('工具'));
    await tester.pumpAndSettle();
    expect(find.text('写作工具'), findsOneWidget);
    expect(find.text('批注'), findsOneWidget);
    expect(find.text('版本快照'), findsOneWidget);
  });

  testWidgets('换配色面板：选择后写入设置', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final state = AppState(keyStore: MemoryKeyStore(), persist: false);
    await state.init();
    await tester.pumpWidget(XichengxueApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('换配色'));
    await tester.pumpAndSettle();
    expect(find.text('换配色'), findsWidgets);
    expect(find.text('黛蓝'), findsOneWidget);
    expect(find.text('紫檀'), findsOneWidget);

    await tester.tap(find.text('黛蓝'));
    await tester.pumpAndSettle();
    expect(state.data.settings.paletteId, 'blue');
  });
}
