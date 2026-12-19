import '../models/models.dart';
import 'checkers.dart';

// ---------------------------------------------------------------------------
// 文档操作台纯逻辑：块引用解析、本地批阅请求、对话/批阅清单导出
// ---------------------------------------------------------------------------

/// 从消息文本里解析【块N】/[块N]/@块N（N 为正文块 1 起始序号），返回块 id。
List<String> parseBlockRefs(String content, List<Block> sortedBlocks) {
  final out = <String>[];
  final re = RegExp(r'[【\[@]\s*块\s*(\d+)\s*[】\]]');
  for (final m in re.allMatches(content)) {
    final n = int.tryParse(m.group(1) ?? '');
    if (n == null || n < 1 || n > sortedBlocks.length) continue;
    final id = sortedBlocks[n - 1].id;
    if (!out.contains(id)) out.add(id);
  }
  return out;
}

/// 块序号（1 起始）；找不到返回 0。
int blockIndexOf(List<Block> sortedBlocks, String blockId) {
  final i = sortedBlocks.indexWhere((b) => b.id == blockId);
  return i < 0 ? 0 : i + 1;
}

/// 上下文范围的中文说明。
String chatScopeLabel(String scope) => switch (scope) {
      'current' => '当前块',
      'selected' => '选中块+素材',
      'chapter' => '当前章节',
      _ => '全文',
    };

/// 根据选区文字找出对应的块（用于选区浮动条「问 AI / 让 AI 批阅 / 加批注」）。
List<Block> blocksForSelection(List<Block> blocks, String selection) {
  final sel = selection.trim();
  if (sel.isEmpty) return const [];
  final out = <Block>[];
  for (final b in blocks) {
    final t = b.text.trim();
    if (t.isEmpty) continue;
    if (sel.contains(t) || t.contains(sel)) {
      out.add(b);
      continue;
    }
    // 长段落只选中一行时：选区包含块内的某一行（≥4 字）也算命中。
    final lines = t
        .split(RegExp(r'[\n。！？；]'))
        .map((e) => e.trim())
        .where((e) => e.length >= 4);
    if (lines.any((l) => sel.contains(l))) out.add(b);
  }
  return out;
}

/// 该模型是否具备推理/思考能力（用于「深度思考」提示）。
bool modelSupportsDeepThink(ModelInfo? m) {
  if (m == null) return false;
  return m.capabilities.contains('reasoning') ||
      RegExp(r'reasoner|r1|o1|o3|o4|gpt-5|qwq|thinking')
          .hasMatch(m.id.toLowerCase());
}

/// 把本地规则检查结果转成批阅请求（错别字/标点 → typo；引用 → citation；风格 → tone）。
/// [onlyObvious] 为 true 时只收「必须改」的明显问题（正常主动程度用）。
List<ReviewRequest> reviewsFromLocalChecks(
  Project project, {
  List<String>? blockIds,
  bool onlyObvious = false,
  String turnId = '',
}) {
  final sorted = project.sortedBlocks();
  final idSet = blockIds?.toSet();
  final out = <ReviewRequest>[];
  final seen = <String>{};
  String keyOf(String blockId, String type, String issue, String quote) =>
      '$blockId|$type|${issue.trim()}|$quote';
  for (final issue in runLocalChecks(project).issues) {
    if (issue.blockId.isEmpty) continue;
    if (idSet != null && !idSet.contains(issue.blockId)) continue;
    if (onlyObvious && issue.severity != Priority.must) continue;
    final b = project.blockById(issue.blockId);
    if (b == null || b.isLocked || b.text.trim().isEmpty) continue;
    var type = '';
    var quote = '';
    var replacement = '';
    var citationId = '';
    switch (issue.category) {
      case '错别字':
      case '标点':
        type = 'typo';
        if (issue.start >= 0 &&
            issue.end > issue.start &&
            issue.end <= b.text.length &&
            issue.suggestion.isNotEmpty) {
          quote = b.text.substring(issue.start, issue.end);
          replacement = issue.suggestion;
        } else {
          continue;
        }
        break;
      case '引用':
        type = 'citation';
        for (final c in project.citations) {
          if (c.blockId == issue.blockId && c.status != 'verified') {
            citationId = c.id;
            break;
          }
        }
        break;
      case '风格':
        if (onlyObvious) continue;
        type = 'tone';
        break;
      default:
        continue;
    }
    final key = keyOf(issue.blockId, type, issue.message, quote);
    if (!seen.add(key)) continue;
    out.add(ReviewRequest(
      id: newId('rev'),
      blockId: issue.blockId,
      type: type,
      issue: issue.message,
      quote: quote,
      replacement: replacement,
      reason: type == 'citation'
          ? '引用需要核实来源；确认后点接受会标记为已核实。'
          : (type == 'tone'
              ? '模板化/成人腔偏重；可让 AI 在对话里改写，或自己动手删改。'
              : '本地规则检查：${issue.message}'),
      citationId: citationId,
      source: 'local',
      turnId: turnId,
    ));
  }
  return out;
}

String _stamp(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// 导出对话记录（含提案状态、问题与回答、工具调用），Markdown。
String chatToMarkdown(Project project) {
  final sorted = project.sortedBlocks();
  final b = StringBuffer();
  b.writeln('# 《${project.title}》AI 对话记录');
  b.writeln();
  b.writeln('- 导出时间：${_stamp(DateTime.now())}');
  b.writeln('- 消息数：${project.chatHistory.length}');
  b.writeln();
  for (final m in project.chatHistory) {
    final isUser = m.role == 'user';
    final modeLabel = chatModeParse(m.mode).label;
    b.writeln('## ${isUser ? '我' : 'AI'}（$modeLabel${isUser ? '' : ' · ${msgStatusLabel(m.status)}'}）');
    b.writeln();
    b.writeln('- 时间：${_stamp(m.createdAt)}');
    if (m.reasoning.trim().isNotEmpty) {
      b.writeln('- 思考过程（折叠，不属于正文）：');
      b.writeln('  > ${m.reasoning.trim().replaceAll('\n', '\n  > ')}');
    }
    if (!isUser && m.modelId.isNotEmpty) {
      b.writeln('- 模型：${m.modelId}${m.tokens > 0 ? ' · ${m.tokens} tokens' : ''}');
    }
    b.writeln();
    b.writeln(m.content.trim().isEmpty ? '（空）' : m.content.trim());
    b.writeln();
    for (final pid in m.proposalIds) {
      final prop = project.proposals.where((x) => x.id == pid).toList();
      if (prop.isEmpty) continue;
      final x = prop.first;
      final idx = blockIndexOf(sorted, x.targetBlockId);
      b.writeln('### 提案：${x.title.isEmpty ? x.kind.label : x.title}（${idx > 0 ? '块$idx' : '目标已删除'} · 状态：${x.status.label}）');
      b.writeln();
      b.writeln('- 理由：${x.reason}');
      b.writeln('- 原文：${x.originalText}');
      b.writeln('- 改为：${x.revisedText}');
      b.writeln();
    }
    for (final qid in m.questionIds) {
      final qs = project.questions.where((x) => x.id == qid).toList();
      if (qs.isEmpty) continue;
      final q = qs.first;
      b.writeln('- 问题（${questionKindLabel(q.kind)}）：${q.prompt}');
      b.writeln('  - 回答：${q.status == 'pending' ? '（待回答）' : (q.status == 'skipped' ? '（已跳过）' : q.answerText)}');
    }
    if (m.tools.isNotEmpty) {
      b.writeln();
      b.writeln('*工具调用：${m.tools.map((t) => '${t.name}（${t.status == 'success' ? '成功' : (t.status == 'failed' ? '失败：${t.error}' : t.status)}）').join('；')}*');
    }
    b.writeln();
    b.writeln('---');
    b.writeln();
  }
  return b.toString();
}

/// 导出批阅请求清单 + 问题与回答清单，Markdown。
String reviewsToMarkdown(Project project) {
  final sorted = project.sortedBlocks();
  final b = StringBuffer();
  b.writeln('# 《${project.title}》批阅请求与问答清单');
  b.writeln();
  b.writeln('- 导出时间：${_stamp(DateTime.now())}');
  b.writeln();
  b.writeln('## 一、批阅请求');
  b.writeln();
  if (project.reviews.isEmpty) {
    b.writeln('（暂无批阅请求）');
  }
  final sortedReviews = [...project.reviews]
    ..sort((x, y) {
      final xp = x.status == 'pending';
      final yp = y.status == 'pending';
      if (xp != yp) return xp ? -1 : 1;
      return y.createdAt.compareTo(x.createdAt);
    });
  for (final r in sortedReviews) {
    final idx = blockIndexOf(sorted, r.blockId);
    b.writeln('### [${r.typeLabel}] ${r.issue}');
    b.writeln();
    b.writeln('- 状态：${r.statusLabel}${r.source == 'ai' ? ' · AI 批阅' : ' · 本地规则'}');
    if (idx > 0) b.writeln('- 位置：块 $idx');
    if (r.quote.isNotEmpty) {
      b.writeln('- 原文片段：${r.quote}');
      b.writeln('- 建议改为：${r.replacement.isEmpty ? '（无自动改法，需人工处理）' : r.replacement}');
    }
    if (r.reason.isNotEmpty) b.writeln('- 说明：${r.reason}');
    b.writeln();
  }
  b.writeln('## 二、AI 问题与回答');
  b.writeln();
  if (project.questions.isEmpty) {
    b.writeln('（暂无问题）');
  }
  for (final q in project.questions) {
    b.writeln('### [${questionKindLabel(q.kind)}] ${q.prompt}');
    b.writeln();
    if (q.options.isNotEmpty) b.writeln('- 选项：${q.options.join(' / ')}');
    b.writeln('- 回答：${q.status == 'pending' ? '（待回答）' : (q.status == 'skipped' ? '（已跳过）' : q.answerText)}');
    b.writeln();
  }
  return b.toString();
}
