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
  testWidgets('平板宽度：侧边导航、双列文档、编辑器与 AI 对话入口正常渲染', (tester) async {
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

    // 进入编辑器（宽屏页签内容居中限宽）
    await tester.tap(find.text('继续写作'));
    await tester.pumpAndSettle();
    expect(find.text('审题'), findsWidgets);
    expect(find.text('写作要求'), findsWidgets);

    // 打开 AI 写作对话
    await tester.tap(find.byTooltip('AI 写作对话'));
    await tester.pumpAndSettle();
    expect(find.text('AI 写作对话'), findsWidgets);
    expect(find.textContaining('和 AI 聊聊这篇作文'), findsOneWidget);

    // 返回编辑器 → 正文页签：向 AI 提建议入口可见
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('正文').first);
    await tester.pumpAndSettle();
    expect(find.text('向 AI 提建议'), findsOneWidget);
    await tester.tap(find.text('向 AI 提建议'));
    await tester.pumpAndSettle();
    expect(find.text('向 AI 提修改建议'), findsWidgets);
    expect(find.textContaining('你的修改建议'), findsOneWidget);
  });
}
