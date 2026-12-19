import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xichengxue/models/models.dart';
import 'package:xichengxue/services/key_store.dart';
import 'package:xichengxue/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState(keyStore: MemoryKeyStore(), persist: false);
  await s.init();
  return s;
}

void main() {
  test('初始化会写入内置 Skill / 模板 / 路由', () async {
    final s = await _state();
    expect(s.data.skills.length, greaterThanOrEqualTo(18));
    expect(s.data.skillPresets, isNotEmpty);
    expect(s.data.requirementTemplates, isNotEmpty);
    expect(s.data.routes.length, AiTask.values.length);
    expect(s.data.projects, isEmpty);
    // v1.2：默认所有任务开启流式输出
    expect(s.data.settings.streamingMigrated, isTrue);
    expect(s.data.routes.every((r) => r.stream), isTrue);
  });

  test('项目、章节、正文与锁定：删除走提案，接受后进回收站可恢复', () async {
    final s = await _state();
    final p = s.createProject(title: '那盏灯');
    final ch = p.chapters.first;
    final b1 = s.addBlock(p.id, ch.id, text: '厨房的灯是暖黄色的。');
    final b2 = s.addBlock(p.id, ch.id, text: '外婆在灯下择菜。');
    expect(p.blocksOfChapter(ch.id).map((b) => b.id), [b1.id, b2.id]);
    expect(p.wordCount, greaterThan(10));

    // 锁定块不能生成删除提案
    s.toggleBlockLock(p.id, b1.id);
    expect(s.proposeDeleteBlock(p.id, b1.id), isNull);
    expect(p.pendingProposals, isEmpty);
    s.toggleBlockLock(p.id, b1.id);

    // 生成删除提案 → 接受 → 移到回收站
    final propId = s.proposeDeleteBlock(p.id, b2.id);
    expect(propId, isNotNull);
    expect(p.pendingProposals.length, 1);
    expect(s.applyProposal(p.id, propId!), isNull);
    expect(p.blockById(b2.id), isNull);
    expect(p.blocks.length, 1);
    expect(s.data.trash.any((t) => t.kind == TrashKind.block), isTrue);
    // 接受前自动快照
    expect(p.snapshots, isNotEmpty);

    // 从回收站恢复
    final trash = s.data.trash.firstWhere((t) => t.kind == TrashKind.block);
    await s.restoreTrash(trash.id);
    expect(p.blockById(b2.id), isNotNull);
    expect(s.data.trash.any((t) => t.id == trash.id), isFalse);
  });

  test('手改会使旧的非删除提案过期（冲突检测）', () async {
    final s = await _state();
    final p = s.createProject(title: '冲突测试');
    final b = s.addBlock(p.id, p.chapters.first.id, text: '他非常高兴。');
    // 构造一个模拟 AI 修订提案（仅测试用，实际由 AI 动作写入）
    p.proposals.insert(
      0,
      RevisionProposal(
        id: 'prop-test',
        kind: ProposalKind.rewrite,
        targetBlockId: b.id,
        originalText: '他非常高兴。',
        revisedText: '他高兴得跳了起来。',
        hunks: const [],
      ),
    );
    s.updateBlockText(p.id, b.id, '他今天很高兴。');
    expect(p.proposals.first.status, ProposalStatus.expired);
    expect(s.applyProposal(p.id, 'prop-test'), isNotNull);
  });

  test('快照：创建、修改、恢复、撤销本轮 AI 修改', () async {
    final s = await _state();
    final p = s.createProject(title: '快照测试');
    final b = s.addBlock(p.id, p.chapters.first.id, text: '第一版文字。');
    final snap = p.captureDoc();
    p.snapshots.insert(0, RevisionSnapshot(id: 'snap-a', title: '第一版', doc: snap));
    p.aiRoundSnapshotId = 'snap-a';
    s.updateBlockText(p.id, b.id, '第二版文字。');
    expect(p.blockById(b.id)!.text, '第二版文字。');
    s.undoAiRound(p.id);
    expect(p.blockById(b.id)!.text, '第一版文字。');
    expect(p.snapshots.length, greaterThanOrEqualTo(2));
  });

  test('大纲：增删、批量删除进回收站、只重生成变更项的目标判断', () async {
    final s = await _state();
    final p = s.createProject(title: '大纲测试');
    final a = s.addOutlineItem(p.id, text: '开头：写灯');
    final b = s.addOutlineItem(p.id, text: '经过：写外婆');
    final c = s.addOutlineItem(p.id, text: '结尾：写感悟');
    expect(p.sortedOutline().map((o) => o.id), [a.id, b.id, c.id]);
    s.updateOutlineItem(p.id, b.id, note: '太略，补细节');
    expect(p.outline.firstWhere((o) => o.id == b.id).edited, isTrue);
    final ids = s.batchDeleteOutlineItems(p.id, [b.id, c.id]);
    expect(ids.length, 2);
    expect(p.outline.length, 1);
    await s.restoreTrashBatch(ids);
    expect(p.outline.length, 3);
    // 重排：把第一项移到最后
    s.reorderOutline(p.id, 0, 2);
    expect(p.sortedOutline().last.id, a.id);
  });

  test('批注转待办、解决与删除', () async {
    final s = await _state();
    final p = s.createProject(title: '批注测试');
    final b = s.addBlock(p.id, p.chapters.first.id, text: '他很高兴。');
    final a = s.addAnnotation(p.id,
        targetId: b.id,
        quote: '很高兴',
        content: '改成动作描写',
        type: AnnotationType.mustFix);
    expect(a, isNotNull);
    s.convertAnnotationToPlan(p.id, a!.id);
    expect(p.planItems.any((i) => i.annotationId == a.id), isTrue);
    expect(p.planItems.first.priority, Priority.must);
    s.setAnnotationStatus(p.id, a.id, AnnotationStatus.resolved);
    expect(p.openAnnotations, isEmpty);
    s.deleteAnnotation(p.id, a.id);
    expect(p.annotations, isEmpty);
    expect(s.data.trash.any((t) => t.kind == TrashKind.annotation), isTrue);
  });

  test('上下文范围与记忆摘要', () async {
    final s = await _state();
    final p = s.createProject(title: '上下文测试');
    final b1 = s.addBlock(p.id, p.chapters.first.id, text: '第一块。');
    final b2 = s.addBlock(p.id, p.chapters.first.id, text: '第二块。');
    s.setScopeMode(p.id, 'selected');
    s.toggleScopeBlock(p.id, b1.id);
    expect(s.scopedBlocks(p).map((b) => b.id), [b1.id]);
    expect(s.scopeSummary(p), contains('1 个块'));
    s.setScopeMode(p.id, 'full');
    expect(s.scopedBlocks(p).length, 2);
    s.refreshMemories(p.id);
    expect(p.memories.any((m) => m.kind == 'chapter'), isTrue);
    expect(s.buildContext(p), contains('记忆摘要'));
    expect(p.blockById(b2.id), isNotNull);
  });

  test('厂商 / 模型 / 配置导入导出（脱敏）', () async {
    final s = await _state();
    final cfg = s.addProvider(
      name: 'DeepSeek',
      protocol: 'openai',
      baseUrl: 'https://api.deepseek.com/v1',
      apiKey: 'sk-test-secret',
      seedModels: ['deepseek-chat'],
    );
    expect(s.data.models.where((m) => m.providerId == cfg.id).length, 1);
    expect(s.hasApiKey(cfg.id), isTrue);
    s.addManualModel(cfg.id, modelId: 'my-model', displayName: '我的模型');
    expect(s.data.models.any((m) => m.id == 'my-model' && m.source == 'manual'), isTrue);
    // 重复手动添加不会覆盖
    s.addManualModel(cfg.id, modelId: 'my-model');
    expect(s.data.models.where((m) => m.id == 'my-model').length, 1);

    final exported = s.exportConfigJson();
    expect(exported.contains('sk-test-secret'), isFalse);
    final backup = s.exportProjectsZip([], includeConfig: true);
    s.importBackupBytes(backup);
    expect(s.data.providers.length, 1);

    s.updateRoute(
      s.routeFor(AiTask.outlineGenerate).copy()
        ..modelKey = '${cfg.id}::deepseek-chat'
        ..temperature = 0.9,
    );
    expect(s.routeFor(AiTask.outlineGenerate).temperature, 0.9);
    s.resetRoutes();
    expect(s.routeFor(AiTask.outlineGenerate).modelKey, isEmpty);

    s.deleteProvider(cfg.id);
    expect(s.data.providers, isEmpty);
    expect(s.data.models, isEmpty);
    expect(s.hasApiKey(cfg.id), isFalse);
  });

  test('备份导出与导入、项目删除与恢复', () async {
    final s = await _state();
    final p = s.createProject(title: '备份测试');
    s.addBlock(p.id, p.chapters.first.id, text: '正文内容。');
    final zip = s.exportProjectsZip([p.id], includeConfig: true);
    expect(zip.isNotEmpty, isTrue);
    // 删除后导入恢复
    final trashId = s.deleteProject(p.id);
    expect(trashId, isNotNull);
    expect(s.data.projects, isEmpty);
    s.importBackupBytes(zip);
    expect(s.data.projects.length, 1);
    expect(s.data.projects.first.blocks.first.text, '正文内容。');
  });

  test('清空全部数据', () async {
    final s = await _state();
    final p = s.createProject(title: '清空测试');
    s.addProvider(
        name: 'X', protocol: 'openai', baseUrl: 'https://x.test/v1', apiKey: 'k');
    await s.resetAll();
    expect(s.data.projects, isEmpty);
    expect(s.data.providers, isEmpty);
    expect(s.data.trash, isEmpty);
    expect(p.id, isNotEmpty);
  });
  test('按建议修改的目标块范围：跳过锁定/空块/表格', () async {
    final s = await _state();
    final p = s.createProject(title: '范围测试');
    final ch = p.chapters.first;
    final b1 = s.addBlock(p.id, ch.id, text: '第一块。');
    final b2 = s.addBlock(p.id, ch.id, text: '第二块。');
    final b3 = s.addBlock(p.id, ch.id, text: '锁定块。');
    s.toggleBlockLock(p.id, b3.id);
    s.addBlock(p.id, ch.id, text: '');
    s.addBlock(p.id, ch.id, text: '表格 | 内容', type: BlockType.table);
    expect(s.suggestTargets(p.id, scope: 'full').map((b) => b.id), [b1.id, b2.id]);
    expect(s.suggestTargets(p.id, scope: 'chapter', chapterId: ch.id).length, 2);
    expect(s.suggestTargets(p.id, scope: 'block', blockId: b1.id).map((b) => b.id), [b1.id]);
    expect(s.suggestTargets(p.id, scope: 'block', blockId: b3.id), isEmpty);
    final ch2 = s.addChapter(p.id, title: '第二章');
    final b4 = s.addBlock(p.id, ch2.id, text: '第二章内容。');
    expect(s.suggestTargets(p.id, scope: 'chapter', chapterId: ch2.id).map((b) => b.id), [b4.id]);
  });

  test('AI 对话记录：模型序列化与清空', () async {
    final s = await _state();
    final p = s.createProject(title: '对话测试');
    p.chatHistory.add(ChatMessage(id: 'm1', role: 'user', content: '开头怎么改？'));
    p.chatHistory.add(ChatMessage(id: 'm2', role: 'ai', content: '可以从一个画面切入。'));
    final copy = Project.fromJson(p.toJson());
    expect(copy.chatHistory.length, 2);
    expect(copy.chatHistory.first.role, 'user');
    expect(copy.chatHistory.last.content, '可以从一个画面切入。');
    s.clearChat(p.id);
    expect(p.chatHistory, isEmpty);
  });

  test('完整备份（含明文 API Key）：导出后可覆盖还原一切', () async {
    final s = await _state();
    final p = s.createProject(title: '完整备份测试');
    s.addBlock(p.id, p.chapters.first.id, text: '正文内容。');
    p.chatHistory.add(ChatMessage(id: 'msg-1', role: 'user', content: '帮我看看结尾'));
    p.chatHistory.add(ChatMessage(id: 'msg-2', role: 'ai', content: '结尾可以回扣那盏灯。'));
    final cfg = s.addProvider(
      name: 'DeepSeek',
      protocol: 'openai',
      baseUrl: 'https://api.deepseek.com/v1',
      apiKey: 'sk-plain-key-123',
      seedModels: ['deepseek-chat'],
    );
    s.addManualModel(cfg.id, modelId: 'my-model', displayName: '我的模型');
    s.addCustomSkill(name: '我的技能', description: '多用短句');
    s.addStyleProfile('我的风格', '奶奶的菜园不大，却被她收拾得整整齐齐。清晨的露水还挂在菜叶上。');
    p.chatModelKey = '${cfg.id}::deepseek-chat';
    p.chatDeepThink = true;
    s.updateSettings(s.data.settings.copy()
      ..fontScale = 1.2
      ..themeMode = 'dark'
      ..paletteId = 'violet');
    s.data.usage.add(UsageRecord(
      id: 'u-1',
      task: AiTask.chat,
      providerId: cfg.id,
      modelId: 'deepseek-chat',
      promptTokens: 10,
      completionTokens: 5,
      costUsd: 0.01,
    ));
    final bytes = s.exportFullBackupZip();
    expect(bytes.isNotEmpty, isTrue);

    await s.resetAll();
    expect(s.data.projects, isEmpty);
    expect(s.data.providers, isEmpty);
    expect(s.hasApiKey(cfg.id), isFalse);
    expect(s.data.settings.themeMode, isNot('dark'));

    s.importBackupBytes(bytes);
    expect(s.data.projects.length, 1);
    expect(s.data.projects.first.title, '完整备份测试');
    expect(s.data.projects.first.blocks.first.text, '正文内容。');
    expect(s.data.projects.first.chatHistory.length, 2);
    expect(s.data.projects.first.chatHistory.last.content, '结尾可以回扣那盏灯。');
    expect(s.data.providers.length, 1);
    expect(s.hasApiKey(cfg.id), isTrue);
    expect(s.apiKeyOf(cfg.id), 'sk-plain-key-123');
    expect(s.data.settings.fontScale, 1.2);
    expect(s.data.settings.themeMode, 'dark');
    expect(s.data.settings.paletteId, 'violet');
    expect(s.data.projects.first.chatModelKey, '${cfg.id}::deepseek-chat');
    expect(s.data.projects.first.chatDeepThink, isTrue);
    expect(s.data.models.any((m) => m.id == 'my-model'), isTrue);
    expect(s.data.skills.any((x) => x.name == '我的技能'), isTrue);
    expect(s.data.styleProfiles.any((x) => x.name == '我的风格'), isTrue);
    expect(s.data.usage.any((u) => u.id == 'u-1'), isTrue);
    expect(s.data.routes.length, AiTask.values.length);
  });
  test('AI 对话选项、勾选块范围与流式消息字段', () async {
    final s = await _state();
    final p = s.createProject(title: 'AI 选项测试');
    final ch = p.chapters.first;
    final b1 = s.addBlock(p.id, ch.id, text: '第一块。');
    final b2 = s.addBlock(p.id, ch.id, text: '第二块。');
    final b3 = s.addBlock(p.id, ch.id, text: '锁定块。');
    s.toggleBlockLock(p.id, b3.id);
    expect(
      s.suggestTargets(p.id, scope: 'selected', blockIds: [b1.id, b3.id, 'nope'])
          .map((b) => b.id),
      [b1.id],
    );
    expect(s.suggestTargets(p.id, scope: 'selected', blockIds: []), isEmpty);
    expect(
      s.suggestTargets(p.id, scope: 'selected', blockIds: [b1.id, b2.id]).length,
      2,
    );
    s.setChatOptions(p.id, modelKey: 'prov::model-x', deepThink: true);
    expect(p.chatModelKey, 'prov::model-x');
    expect(p.chatDeepThink, isTrue);
    expect(s.chatDraft(p.id), isNull);
    p.chatHistory.add(ChatMessage(
      id: 'm1',
      role: 'ai',
      content: '回复',
      reasoning: '思考过程',
      modelId: 'm',
      tokens: 12,
      costUsd: 0.001,
      deepThink: true,
      selectedBlockIds: [b1.id],
    ));
    final copy = Project.fromJson(p.toJson());
    expect(copy.chatModelKey, 'prov::model-x');
    expect(copy.chatDeepThink, isTrue);
    expect(copy.chatHistory.last.reasoning, '思考过程');
    expect(copy.chatHistory.last.modelId, 'm');
    expect(copy.chatHistory.last.tokens, 12);
    expect(copy.chatHistory.last.selectedBlockIds, [b1.id]);
    expect(copy.chatHistory.last.deepThink, isTrue);
  });
}
