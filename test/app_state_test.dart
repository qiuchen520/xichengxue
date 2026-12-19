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
      ..paletteId = 'violet'
      ..proactivity = 'active');
    p.chatMode = 'review';
    p.reviews.add(ReviewRequest(
      id: 'rev-1',
      blockId: p.blocks.first.id,
      type: 'typo',
      issue: '测试批阅',
    ));
    p.questions.add(AiQuestion(
      id: 'q-1',
      turnId: 'msg-1',
      prompt: '测试问题',
      kind: 'fill',
      answer: ['测试回答'],
      status: 'answered',
    ));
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
    expect(s.data.settings.proactivity, 'active');
    expect(s.data.projects.first.chatMode, 'review');
    expect(s.data.projects.first.reviews.single.issue, '测试批阅');
    expect(s.data.projects.first.questions.single.answer, ['测试回答']);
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

  test('文档操作台：默认编辑模式，模式 / 主动程度持久化', () async {
    final s = await _state();
    final p = s.createProject(title: '操作台');
    expect(p.chatMode, 'edit');
    s.setChatMode(p.id, ChatMode.chat);
    expect(p.chatMode, 'chat');
    expect(Project.fromJson(p.toJson()).chatMode, 'chat');
    expect(chatModeParse('review'), ChatMode.review);
    s.setProactivity(Proactivity.active);
    expect(s.data.settings.proactivity, 'active');
    expect(s.data.settings.copy().proactivity, 'active');
    expect(proactivityParse(s.data.settings.proactivity), Proactivity.active);
  });

  test('批阅请求：接受自动替换并快照、引用标记已核实、过期自动拒绝', () async {
    final s = await _state();
    final p = s.createProject(title: '批阅测试');
    final ch = p.chapters.first;
    final b = s.addBlock(p.id, ch.id, text: '他迫不急待地跑过去。');
    p.citations.add(Citation(id: 'cit1', blockId: b.id, title: '静夜思', source: ''));
    p.reviews.add(ReviewRequest(
        id: 'r1',
        blockId: b.id,
        type: 'typo',
        issue: '错别字',
        quote: '迫不急待',
        replacement: '迫不及待'));
    p.reviews.add(ReviewRequest(
        id: 'r2', blockId: b.id, type: 'citation', issue: '引用待核实', citationId: 'cit1'));
    p.reviews.add(ReviewRequest(
        id: 'r3',
        blockId: b.id,
        type: 'logic',
        issue: '逻辑跳',
        quote: '不存在的片段',
        replacement: 'x'));
    p.reviews.add(ReviewRequest(
        id: 'r4', blockId: b.id, type: 'tone', issue: '口吻太成人'));
    expect(p.reviews.where((r) => r.pending).length, 4);

    expect(s.acceptReview(p.id, 'r1'), isNull);
    expect(b.text, '他迫不及待地跑过去。');
    expect(p.reviews.firstWhere((r) => r.id == 'r1').status, 'accepted');
    expect(p.snapshots, isNotEmpty);

    expect(s.acceptReview(p.id, 'r2'), isNull);
    expect(p.citations.single.status, 'verified');

    // 原文对不上：不替换，自动拒绝并说明原因
    expect(s.acceptReview(p.id, 'r3'), isNotNull);
    expect(p.reviews.firstWhere((r) => r.id == 'r3').status, 'rejected');

    // 只有提示没有改法：仅标记已处理，不改正文
    expect(s.acceptReview(p.id, 'r4'), isNull);
    expect(p.reviews.firstWhere((r) => r.id == 'r4').status, 'accepted');
    expect(b.text, '他迫不及待地跑过去。');
    expect(p.reviews.where((r) => r.pending), isEmpty);
    expect(s.acceptReview(p.id, 'r1'), isNotNull); // 已处理过
  });

  test('批阅请求：批量接受 / 拒绝，只处理待批阅', () async {
    final s = await _state();
    final p = s.createProject(title: '批量批阅');
    final ch = p.chapters.first;
    final b1 = s.addBlock(p.id, ch.id, text: '他迫不急待地跑过去。');
    final b2 = s.addBlock(p.id, ch.id, text: '她再接再励地读书。');
    p.reviews.add(ReviewRequest(
        id: 'r1',
        blockId: b1.id,
        type: 'typo',
        issue: '错别字1',
        quote: '迫不急待',
        replacement: '迫不及待'));
    p.reviews.add(ReviewRequest(
        id: 'r2',
        blockId: b2.id,
        type: 'typo',
        issue: '错别字2',
        quote: '再接再励',
        replacement: '再接再厉'));
    p.reviews.add(ReviewRequest(
        id: 'r3', blockId: b2.id, type: 'tone', issue: '口吻'));
    expect(s.acceptReviews(p.id, ['r1', 'r2', 'r3', 'nope']), 3);
    expect(p.blockById(b1.id)!.text, '他迫不及待地跑过去。');
    expect(p.blockById(b2.id)!.text, '她再接再厉地读书。');
    expect(p.reviews.where((r) => r.pending), isEmpty);

    p.reviews.add(ReviewRequest(id: 'r4', blockId: b1.id, type: 'logic', issue: '逻辑'));
    p.reviews.add(ReviewRequest(id: 'r5', blockId: b2.id, type: 'tone', issue: '口吻'));
    expect(s.rejectReviews(p.id, ['r4', 'r5', 'missing']), 2);
    expect(p.reviews.where((r) => r.id == 'r4').single.status, 'rejected');
    expect(s.rejectReviews(p.id, ['r4']), 0);
  });

  test('问题卡：回答 / 跳过 / 重答 / 持久化；提交后生成补充回答并恢复挂起任务', () async {
    final s = await _state();
    final p = s.createProject(title: '问题卡');
    final ch = p.chapters.first;
    s.addBlock(p.id, ch.id, text: '他迫不急待地跑过去。');
    p.questions.add(AiQuestion(
        id: 'q1', turnId: 'u1', prompt: '往哪个方向改？', kind: 'single', options: ['更具体', '更简洁']));
    p.questions.add(AiQuestion(
        id: 'q2', turnId: 'u1', prompt: '想保留哪句？', kind: 'multi', options: ['开头', '结尾']));
    p.questions.add(AiQuestion(id: 'q3', turnId: 'u1', prompt: '字数？', kind: 'fill'));
    p.questions.add(AiQuestion(
        id: 'q4', turnId: 'u1', prompt: '确认？', kind: 'confirm', options: ['是', '否']));
    p.questions.add(AiQuestion(id: 'q5', turnId: 'u1', prompt: '选素材', kind: 'material'));
    expect(p.questions.where((q) => q.status == 'pending').length, 5);

    s.setQuestionAnswer(p.id, 'q1', ['更具体']);
    s.setQuestionAnswer(p.id, 'q2', ['开头', '结尾']);
    s.setQuestionAnswer(p.id, 'q3', ['200 字左右']);
    s.setQuestionAnswer(p.id, 'q4', ['是']);
    expect(p.questions.first.status, 'answered');
    final copy = Project.fromJson(p.toJson());
    expect(copy.questions.length, 5);
    expect(copy.questions[1].answer, ['开头', '结尾']);
    expect(copy.questions[2].answer, ['200 字左右']);

    // 跳过 → 重新回答
    s.skipQuestion(p.id, 'q5');
    expect(p.questions.last.status, 'skipped');
    s.setQuestionAnswer(p.id, 'q5', ['素材一']);
    expect(p.questions.last.status, 'answered');
    // 修改答案
    s.setQuestionAnswer(p.id, 'q1', ['更简洁']);
    expect(p.questions.first.answer, ['更简洁']);
    expect(s.answersTextForTurn(p.id, 'u1'), contains('问：往哪个方向改？'));
    expect(s.answersTextForTurn(p.id, 'u1'), contains('答：更简洁'));
    expect(s.questionsForTurn(p.id, 'u1').length, 5);

    // 模拟挂起任务 + 原始用户消息：提交后未答的问题按跳过处理，任务自动恢复
    p.chatHistory.add(ChatMessage(
        id: 'u1', role: 'user', content: '帮我改这段', mode: 'edit', scope: 'chapter'));
    p.questions.add(AiQuestion(id: 'q6', turnId: 'u1', prompt: '没答的问题', kind: 'fill'));
    s.queue.insert(
        0,
        TaskQueueItem(
            id: 'job-wait',
            task: AiTask.chat,
            title: 'AI 对话 · 编辑',
            projectId: p.id,
            status: QueueStatus.waitingInput,
            turnId: 'u1'));
    await s.submitAnswers(p.id, 'u1');
    expect(p.questions.firstWhere((q) => q.id == 'q6').status, 'skipped');
    expect(
        p.chatHistory.any((m) =>
            m.role == 'user' &&
            m.content.contains('（回答 AI 的问题）') &&
            m.replyTo == 'u1'),
        isTrue);
    expect(s.queue.first.status, QueueStatus.waitingInput); // 测试里手动插入的任务没有重试函数，保持原状
  });

  test('取消等待：把该轮未回答的问题标记为跳过', () async {
    final s = await _state();
    final p = s.createProject(title: '取消等待');
    p.questions.add(AiQuestion(id: 'q1', turnId: 'u1', prompt: '问题', kind: 'fill'));
    s.queue.insert(
        0,
        TaskQueueItem(
            id: 'job-wait',
            task: AiTask.chat,
            title: 'AI 对话',
            projectId: p.id,
            status: QueueStatus.waitingInput,
            error: '等待你回答 1 个问题',
            turnId: 'u1'));
    s.cancelTask('job-wait');
    expect(s.queue.first.status, QueueStatus.cancelled);
    expect(s.queue.first.error, '已取消等待');
    expect(p.questions.first.status, 'skipped');
  });

  test('消息关联快照：可回滚到某条消息发送时的文档（AI 回复按所属回合回滚）', () async {
    final s = await _state();
    final p = s.createProject(title: '回滚测试');
    final ch = p.chapters.first;
    final b = s.addBlock(p.id, ch.id, text: '原始第一句。');
    final blockId = b.id;
    s.createSnapshot(p.id, title: '旧版本');
    final snapId = p.snapshots.first.id;
    p.chatHistory.add(ChatMessage(
        id: 'u1', role: 'user', content: '改一下', snapshotId: snapId));
    // 后续正文被改
    p.blockById(blockId)!.text = '后来改过的句子。';
    s.rollbackToMessage(p.id, 'u1');
    expect(p.blockById(blockId)!.text, '原始第一句。');

    // AI 回复没有自己的快照：通过 replyTo 找到所属用户消息的快照
    p.chatHistory.add(ChatMessage(id: 'a1', role: 'ai', content: '好的', replyTo: 'u1'));
    p.blockById(blockId)!.text = '又被改了。';
    s.rollbackToMessage(p.id, 'a1');
    expect(p.blockById(blockId)!.text, '原始第一句。');

    // 没有关联快照的消息：提示且不改动
    p.chatHistory.add(ChatMessage(id: 'u2', role: 'user', content: '没有快照'));
    p.blockById(blockId)!.text = '保持不变。';
    s.rollbackToMessage(p.id, 'u2');
    expect(p.blockById(blockId)!.text, '保持不变。');
  });
}
