import '../models/models.dart';
import 'diff.dart';

/// 本地离线检查结果。
class LocalCheckResult {
  final List<CheckIssue> issues;
  final List<ChecklistItem> checklist;
  final Map<String, dynamic> stats;

  const LocalCheckResult({
    required this.issues,
    required this.checklist,
    required this.stats,
  });
}

/// 常见错别字词表（错 → 对）。
const Map<String, String> typoMap = {
  '迫不急待': '迫不及待',
  '再接再励': '再接再厉',
  '变本加利': '变本加厉',
  '走头无路': '走投无路',
  '按步就班': '按部就班',
  '别出新裁': '别出心裁',
  '不径而走': '不胫而走',
  '谈笑风声': '谈笑风生',
  '默守成规': '墨守成规',
  '滥芋充数': '滥竽充数',
  '世外桃园': '世外桃源',
  '金榜提名': '金榜题名',
  '穿流不息': '川流不息',
  '美仑美奂': '美轮美奂',
  '黄梁美梦': '黄粱美梦',
  '汗流夹背': '汗流浃背',
  '兴高彩烈': '兴高采烈',
  '无精打彩': '无精打采',
  '按耐不住': '按捺不住',
  '一诺千斤': '一诺千金',
};

/// 常见的模板化 / AI 味表达。
const List<String> aiFlavorWords = [
  '首先',
  '其次',
  '最后',
  '综上所述',
  '总而言之',
  '不难发现',
  '值得注意的是',
  '在这个',
  '不仅',
  '更是',
  '让我们一起',
  '随着',
  '不可否认',
  '众所周知',
  '显而易见',
  '与此同时',
];

/// 返回命中的不同 AI 味短语（按在文本中首次出现的位置排序）。
List<String> detectAiFlavorPhrases(String text) {
  final hits = <String>[];
  for (final w in aiFlavorWords) {
    if (text.contains(w) && !hits.contains(w)) hits.add(w);
  }
  hits.sort((a, b) => text.indexOf(a).compareTo(text.indexOf(b)));
  return hits;
}

const Map<String, String> _asciiToFullWidth = {
  ',': '，',
  '.': '。',
  ';': '；',
  ':': '：',
  '?': '？',
  '!': '！',
};

final RegExp _cjkRe = RegExp(r'[\u4e00-\u9fff]');
final RegExp _repeatRe =
    RegExp(r'(的的|了了|是是|在在|和和|就就|也也|而而|着着|把把|被被|很很|都都|又又|还还)');
final RegExp _argumentClaimRe =
    RegExp(r'(认为|应当|应该|必须|因此|由此可见|总之|我们要|我认为|我觉得)');
final RegExp _argumentEvidenceRe =
    RegExp(r'(例如|比如|因为|数据显示|据统计|曾经|有位|有人|俗话说|正如)');
final RegExp _narrativeRe =
    RegExp(r'(那天|记得|后来|这时|清晨|傍晚|夜里|小时候|奶奶|爷爷|妈妈|爸爸|老师|朋友|同学|我)');
final RegExp _metaphorRe = RegExp(r'(像|仿佛|犹如|宛如|好似|好像|如同|似的|似乎)');
final RegExp _personifyRe =
    RegExp(r'(风儿|小草|花儿|阳光|月光|雨点|云朵|树叶|小鸟|星星)(在)?(笑|唱|跳|招手|点头|诉说|低语|眨眼)');
final RegExp _poemRe = RegExp(r'(《[^》]{1,20}》|「[^」]{1,30}」|“[^”]{4,40}”)');

LocalCheckResult runLocalChecks(Project project) {
  final issues = <CheckIssue>[];
  final blocks = project.sortedBlocks();
  final requirement = project.requirement;
  final isArgument = requirement.genre.contains('议论');

  void addIssue({
    required Priority severity,
    required String category,
    required String message,
    String blockId = '',
    int start = -1,
    int end = -1,
    String suggestion = '',
  }) {
    issues.add(CheckIssue(
      id: newId('loc'),
      severity: severity,
      category: category,
      message: message,
      blockId: blockId,
      start: start,
      end: end,
      suggestion: suggestion,
      source: 'local',
    ));
  }

  var sentenceCount = 0;
  var sentenceChars = 0;
  var longestSentence = 0;
  var poemCount = 0;

  for (final b in blocks) {
    if (b.type == BlockType.image || b.text.trim().isEmpty) continue;
    final text = b.text;

    // 1) 错别字
    for (final entry in typoMap.entries) {
      final wrong = entry.key;
      var from = 0;
      while (true) {
        final idx = text.indexOf(wrong, from);
        if (idx < 0) break;
        addIssue(
          severity: Priority.must,
          category: '错别字',
          message: '疑似错别字：「$wrong」应为「${entry.value}」',
          blockId: b.id,
          start: idx,
          end: idx + wrong.length,
          suggestion: entry.value,
        );
        from = idx + wrong.length;
      }
    }

    // 2) 标点（中文语境里的半角标点，按 UTF-16 偏移记录）
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '.' && i + 2 < text.length && text[i + 1] == '.' && text[i + 2] == '.') {
        addIssue(
          severity: Priority.should,
          category: '标点',
          message: '中文里省略号建议用「……」',
          blockId: b.id,
          start: i,
          end: i + 3,
          suggestion: '……',
        );
        i += 2;
        continue;
      }
      final full = _asciiToFullWidth[ch];
      if (full == null) continue;
      if (ch == '.' && i > 0 && i + 1 < text.length &&
          RegExp(r'\d').hasMatch(text[i - 1]) &&
          RegExp(r'\d').hasMatch(text[i + 1])) {
        continue; // 小数
      }
      final prev = i > 0 ? text[i - 1] : '';
      final next = i + 1 < text.length ? text[i + 1] : '';
      final nearCjk = _cjkRe.hasMatch(prev) || _cjkRe.hasMatch(next);
      if (!nearCjk) continue;
      addIssue(
        severity: Priority.should,
        category: '标点',
        message: '中文句子里的「$ch」建议改为全角「$full」',
        blockId: b.id,
        start: i,
        end: i + 1,
        suggestion: full,
      );
    }

    // 3) 句子级检查
    final spans = sentenceSpans(text);
    String? prevStart;
    for (final sp in spans) {
      final raw = text.substring(sp.start, sp.end);
      final s = raw.trim();
      if (s.isEmpty) continue;
      sentenceCount++;
      sentenceChars += s.length;
      if (s.length > longestSentence) longestSentence = s.length;
      if (s.length > 60) {
        addIssue(
          severity: Priority.should,
          category: '病句',
          message: '句子偏长（${s.length} 字），建议拆分或删减',
          blockId: b.id,
          start: sp.start,
          end: sp.end,
        );
      }
      if (s.length >= 6) {
        final head = s.substring(0, 4);
        if (prevStart == head) {
          addIssue(
            severity: Priority.optional,
            category: '句式',
            message: '相邻两句开头重复「$head」，可换一种起句',
            blockId: b.id,
            start: sp.start,
            end: sp.start + 4,
          );
        }
        prevStart = head;
      }
      if (sp.start == 0) {
        final head0 = s.length >= 6 ? s.substring(0, 4) : s;
        prevStart = head0;
      }
    }

    // 4) 重复虚词
    for (final m in _repeatRe.allMatches(text)) {
      addIssue(
        severity: Priority.optional,
        category: '病句',
        message: '疑似重复用字「${m.group(0)}」',
        blockId: b.id,
        start: m.start,
        end: m.end,
      );
    }

    // 5) 段落过长
    if (text.length > 250 && b.type == BlockType.paragraph) {
      addIssue(
        severity: Priority.optional,
        category: '格式',
        message: '段落偏长（${text.length} 字），建议分段',
        blockId: b.id,
      );
    }

    // 6) AI 味
    final flavors = detectAiFlavorPhrases(text);
    if (flavors.length >= 2) {
      addIssue(
        severity: Priority.optional,
        category: '风格',
        message: '模板化表达偏多（AI 味较重）：${flavors.join('、')}',
        blockId: b.id,
      );
    }

    // 7) 古诗 / 引用
    if (b.type == BlockType.poem) {
      poemCount++;
      final hasCiteSource = project.citations
          .any((c) => c.blockId == b.id && c.source.trim().isNotEmpty);
      if (!hasCiteSource && !text.contains('——')) {
        addIssue(
          severity: Priority.should,
          category: '引用',
          message: '古诗需标注出处（作者/篇名）',
          blockId: b.id,
        );
      }
    }
    if (_poemRe.hasMatch(text)) poemCount++;
  }

  // 8) 引用溯源
  for (final c in project.citations) {
    if (c.status != 'pending') continue;
    if (c.source.trim().isEmpty) {
      addIssue(
        severity: Priority.must,
        category: '引用',
        message: '引用《${c.title}》缺少来源，请补全出处',
        blockId: c.blockId,
      );
    } else {
      addIssue(
        severity: Priority.should,
        category: '引用',
        message: '引用《${c.title}》待核实来源（${c.source}）',
        blockId: c.blockId,
      );
    }
  }

  // 9) 统计
  final paragraphLengths = <int>[];
  var paragraphCount = 0;
  for (final b in blocks) {
    if (b.type == BlockType.image) continue;
    final n = countWords(b.text);
    paragraphLengths.add(n);
    if (b.type == BlockType.paragraph && b.text.trim().isNotEmpty) {
      paragraphCount++;
    }
  }
  final stats = <String, dynamic>{
    'charCount': project.wordCount,
    'paragraphCount': paragraphCount,
    'sentenceCount': sentenceCount,
    'avgSentenceLen': sentenceCount == 0
        ? 0.0
        : double.parse((sentenceChars / sentenceCount).toStringAsFixed(1)),
    'longestSentence': longestSentence,
    'paragraphLengths': paragraphLengths,
    'blockCount': blocks.length,
    'chapterCount': project.chapters.length,
  };

  // 10) checklist
  final checklist = <ChecklistItem>[];
  void check(String category, String label, bool passed, String detail) {
    checklist.add(ChecklistItem(
      id: newId('chk'),
      category: category,
      label: label,
      passed: passed,
      detail: detail,
    ));
  }

  final wordCount = project.wordCount;
  final reqWords = requirement.wordCount;
  final wordOk = reqWords <= 0 || wordCount >= (reqWords * 0.9).round();
  check(
    '要求',
    '字数达标',
    wordOk,
    reqWords <= 0
        ? '当前 $wordCount 字（未设置目标字数）'
        : '当前 $wordCount 字 / 要求 $reqWords 字',
  );

  final fullText = blocks.map((b) => b.text).join('\n');
  if (isArgument) {
    final hasClaim = _argumentClaimRe.hasMatch(fullText);
    final hasEvidence = _argumentEvidenceRe.hasMatch(fullText);
    check('要求', '文体要求', hasClaim, '议论文：${hasClaim ? '检测到论点标志' : '未检测到明确论点标志'}（启发式，仅供参考）');
    check('论证', '论点明确', hasClaim, hasClaim ? '检测到论点标志句' : '建议在开头或段首亮明中心论点');
    check('论证', '论据充分', hasEvidence, hasEvidence ? '检测到举例/引用等论据标志' : '建议补充事例、名言或数据作为论据');
  } else {
    final hasNarrative = _narrativeRe.hasMatch(fullText);
    check('要求', '文体要求', hasNarrative || requirement.genre == '考试作文', '${requirement.genre}：${hasNarrative ? '检测到叙事要素' : '未检测到明显叙事要素'}（启发式，仅供参考）');
    check('论证', '论点明确', true, '非议论文，不适用');
    check('论证', '论据充分', true, '非议论文，不适用');
  }

  final titleBlock = blocks.where((b) => b.type == BlockType.heading && b.text.trim().isNotEmpty).toList();
  check(
    '要求',
    '标题格式',
    titleBlock.isNotEmpty,
    titleBlock.isNotEmpty ? '标题：${titleBlock.first.text.trim()}' : '未检测到标题块，建议把题目设为「标题」块',
  );
  check(
    '要求',
    '古诗引用',
    poemCount > 0,
    poemCount > 0 ? '检测到 $poemCount 处古诗/引用' : '未检测到古诗或引用（可选，视题目要求）',
  );

  final firstBlock = blocks.where((b) => b.text.trim().isNotEmpty).toList();
  check(
    '结构',
    '段落充实',
    paragraphCount >= 3 || wordCount < 150,
    '有效段落 $paragraphCount 个',
  );
  check(
    '结构',
    '结构完整',
    firstBlock.isNotEmpty && firstBlock.first.text.trim().isNotEmpty && firstBlock.last.text.trim().isNotEmpty,
    firstBlock.isEmpty ? '正文为空' : '首尾块均有内容',
  );

  final hasMetaphor = _metaphorRe.hasMatch(fullText);
  final hasPersonify = _personifyRe.hasMatch(fullText);
  final hasParallel = RegExp(r'；[^。！？]{4,}；').hasMatch(fullText);
  final rhet = <String>[
    if (hasMetaphor) '比喻',
    if (hasPersonify) '拟人',
    if (hasParallel) '排比',
  ];
  check(
    '语言',
    '修辞手法',
    rhet.isNotEmpty,
    rhet.isNotEmpty ? '检测到：${rhet.join('、')}' : '未检测到明显比喻/拟人/排比，可适当加入',
  );

  final punctIssues = issues.where((i) => i.category == '标点').length;
  final typoIssues = issues.where((i) => i.category == '错别字').length;
  check('语言', '标点规范', punctIssues == 0, punctIssues == 0 ? '未发现半角标点问题' : '发现 $punctIssues 处标点问题');
  check('语言', '错别字检查', typoIssues == 0, typoIssues == 0 ? '未发现常见错别字' : '发现 $typoIssues 处疑似错别字');

  final pendingCites = project.citations.where((c) => c.status == 'pending').length;
  check(
    '引用',
    '引用来源核实',
    pendingCites == 0,
    pendingCites == 0 ? '引用均已核实或无引用' : '$pendingCites 处引用待核实来源',
  );

  return LocalCheckResult(issues: issues, checklist: checklist, stats: stats);
}
