import 'package:flutter_test/flutter_test.dart';
import 'package:xichengxue/models/models.dart';
import 'package:xichengxue/services/collab.dart';

Project _project() => Project(
      id: 'p1',
      title: '那盏灯',
      chapters: [Chapter(id: 'c1', title: '正文')],
      blocks: [
        Block(id: 'b1', chapterId: 'c1', text: '他迫不急待地跑过去。', order: 0),
        Block(
            id: 'b2',
            chapterId: 'c1',
            text: '首先，我要努力；其次，我要坚持；最后，我要成功。',
            order: 1),
        Block(id: 'b3', chapterId: 'c1', text: '外婆在灯下择菜。', order: 2),
      ],
      citations: [],
    );

void main() {
  test('对话里的【块N】引用能解析成块 id（越界忽略、去重）', () {
    final p = _project();
    final sorted = p.sortedBlocks();
    expect(parseBlockRefs('第【块2】段太啰嗦，【块1】可以保留。', sorted),
        ['b2', 'b1']);
    expect(parseBlockRefs('再提到【块2】和[块3]以及@块9', sorted), ['b2', 'b3']);
    expect(parseBlockRefs('没有提到任何块', sorted), isEmpty);
    expect(blockIndexOf(sorted, 'b2'), 2);
    expect(blockIndexOf(sorted, 'nope'), 0);
    expect(chatScopeLabel('current'), '当前块');
    expect(chatScopeLabel('selected'), '选中块+素材');
  });

  test('选区 → 块：整块、片段、跨块选区和无匹配', () {
    final blocks = _project().sortedBlocks();
    expect(blocksForSelection(blocks, '外婆在灯下择菜。').map((b) => b.id), ['b3']);
    expect(blocksForSelection(blocks, '外婆在灯下').map((b) => b.id), ['b3']);
    expect(blocksForSelection(blocks, '他迫不急待地跑过去。\n首先，我要努力').map((b) => b.id),
        ['b1', 'b2']);
    expect(blocksForSelection(blocks, '完全无关的文字'), isEmpty);
    expect(blocksForSelection(blocks, '   '), isEmpty);
  });

  test('本地规则 → 批阅请求：错别字可自动替换，引用待核实，口吻仅提示', () {
    final p = _project();
    p.citations.add(Citation(
      id: 'cit1',
      blockId: 'b3',
      title: '静夜思',
      source: '',
      status: 'pending',
    ));
    final all = reviewsFromLocalChecks(p, onlyObvious: false);
    final typo = all.firstWhere((r) => r.type == 'typo');
    expect(typo.blockId, 'b1');
    expect(typo.quote, '迫不急待');
    expect(typo.replacement, '迫不及待');
    expect(typo.status, 'pending');
    final cite = all.firstWhere((r) => r.type == 'citation');
    expect(cite.blockId, 'b3');
    expect(cite.citationId, 'cit1');
    expect(cite.quote, isEmpty);
    expect(all.any((r) => r.type == 'tone' && r.blockId == 'b2'), isTrue);

    // 正常主动程度只收「必须改」的明显问题（错别字 / 缺来源引用）
    final obvious = reviewsFromLocalChecks(p, onlyObvious: true);
    expect(obvious.any((r) => r.type == 'typo'), isTrue);
    expect(obvious.any((r) => r.type == 'tone'), isFalse);
    // 限定块范围
    final onlyB2 = reviewsFromLocalChecks(p, blockIds: ['b2']);
    expect(onlyB2.every((r) => r.blockId == 'b2'), isTrue);
  });

  test('对话 / 批阅与问答清单可导出为 Markdown', () {
    final p = _project();
    p.chatHistory.add(ChatMessage(
      id: 'u1',
      role: 'user',
      content: '把【块2】改得简洁一点',
      mode: 'edit',
      scope: 'current',
      snapshotId: 'snap1',
    ));
    p.chatHistory.add(ChatMessage(
      id: 'a1',
      role: 'ai',
      content: '好的，我把【块2】拆成短句。',
      mode: 'edit',
      replyTo: 'u1',
      reasoning: '先看原句再决定怎么拆',
      modelId: 'm1',
      tokens: 12,
      proposalIds: ['prop1'],
      questionIds: ['q1'],
      tools: [
        ToolCall(
          id: 't1',
          name: '生成修订提案',
          status: 'success',
          summary: '生成 1 个修订提案（待接受）',
        ),
      ],
    ));
    p.questions.add(AiQuestion(
      id: 'q1',
      turnId: 'u1',
      prompt: '想更口语还是更书面？',
      kind: 'single',
      options: ['口语', '书面'],
      answer: ['口语'],
      status: 'answered',
    ));
    p.reviews.add(ReviewRequest(
      id: 'r1',
      blockId: 'b1',
      type: 'typo',
      issue: '疑似错别字：「迫不急待」应为「迫不及待」',
      quote: '迫不急待',
      replacement: '迫不及待',
      reason: '本地规则检查',
    ));
    p.proposals.add(RevisionProposal(
      id: 'prop1',
      kind: ProposalKind.suggest,
      targetBlockId: 'b2',
      title: '拆成短句',
      reason: '句子偏长',
      originalText: p.blockById('b2')!.text,
      revisedText: '首先，我要努力。其次，我要坚持。',
      status: ProposalStatus.pending,
    ));
    final chat = chatToMarkdown(p);
    expect(chat, contains('# 《那盏灯》AI 对话记录'));
    expect(chat, contains('【块2】'));
    expect(chat, contains('想更口语还是更书面？'));
    expect(chat, contains('回答：口语'));
    expect(chat, contains('提案：拆成短句'));
    expect(chat, contains('思考过程（折叠，不属于正文）'));
    expect(chat, contains('工具调用'));
    final reviews = reviewsToMarkdown(p);
    expect(reviews, contains('批阅请求与问答清单'));
    expect(reviews, contains('原文片段：迫不急待'));
    expect(reviews, contains('建议改为：迫不及待'));
    expect(reviews, contains('位置：块 1'));
    expect(reviews, contains('AI 问题与回答'));
    expect(reviews, contains('回答：口语'));
  });

  test('新字段往返序列化：模式 / 状态 / 引用 / 工具 / 问题 / 批阅 / 主动程度', () {
    final p = _project();
    p.chatMode = 'review';
    p.questions.add(AiQuestion(
      id: 'q1',
      turnId: 'u1',
      prompt: '往哪个方向改？',
      kind: 'multi',
      options: ['更具体', '更简洁'],
      allowCustom: true,
      answer: ['更具体'],
      status: 'answered',
    ));
    p.reviews.add(ReviewRequest(
      id: 'r1',
      blockId: 'b1',
      type: 'tone',
      issue: '口吻偏成人',
      quote: '迫不急待',
      reason: '太书面',
      source: 'ai',
      turnId: 'u1',
    ));
    p.chatHistory.add(ChatMessage(
      id: 'a1',
      role: 'ai',
      content: '回复【块1】',
      mode: 'review',
      status: 'cancelled',
      error: '已取消',
      replyTo: 'u1',
      scope: 'selected',
      chapterId: 'c1',
      focusBlockId: 'b1',
      snapshotId: 'snap1',
      skipPlan: true,
      refBlockIds: ['b1'],
      proposalIds: ['prop1'],
      questionIds: ['q1'],
      tools: [
        ToolCall(
          id: 't1',
          name: 'AI 批阅',
          status: 'failed',
          summary: 'AI 批阅失败',
          error: '网络超时',
        ),
      ],
    ));
    final copy = Project.fromJson(p.toJson());
    expect(copy.chatMode, 'review');
    expect(copy.questions.single.kind, 'multi');
    expect(copy.questions.single.answer, ['更具体']);
    expect(copy.questions.single.allowCustom, isTrue);
    expect(copy.reviews.single.type, 'tone');
    expect(copy.reviews.single.source, 'ai');
    expect(copy.reviews.single.turnId, 'u1');
    final m = copy.chatHistory.single;
    expect(m.mode, 'review');
    expect(m.status, 'cancelled');
    expect(m.error, '已取消');
    expect(m.replyTo, 'u1');
    expect(m.scope, 'selected');
    expect(m.chapterId, 'c1');
    expect(m.focusBlockId, 'b1');
    expect(m.snapshotId, 'snap1');
    expect(m.skipPlan, isTrue);
    expect(m.refBlockIds, ['b1']);
    expect(m.proposalIds, ['prop1']);
    expect(m.questionIds, ['q1']);
    expect(m.tools.single.name, 'AI 批阅');
    expect(m.tools.single.status, 'failed');
    expect(m.tools.single.error, '网络超时');

    final settings = AppSettings.fromJson(
        AppSettings(proactivity: 'active').toJson());
    expect(settings.proactivity, 'active');
    expect(proactivityParse('nope'), Proactivity.normal);
    expect(chatModeParse('nope'), ChatMode.edit);
  });

  test('深度思考支持判断：带 reasoning 能力或推理模型名才算支持', () {
    ModelInfo m(String id, [List<String> caps = const []]) =>
        ModelInfo(id: id, displayName: id, providerId: 'p', capabilities: caps);
    expect(modelSupportsDeepThink(m('deepseek-reasoner')), isTrue);
    expect(modelSupportsDeepThink(m('o3-mini')), isTrue);
    expect(modelSupportsDeepThink(m('custom', ['reasoning'])), isTrue);
    expect(modelSupportsDeepThink(m('deepseek-chat')), isFalse);
    expect(modelSupportsDeepThink(null), isFalse);
  });
}
