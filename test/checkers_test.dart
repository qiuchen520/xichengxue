import 'package:flutter_test/flutter_test.dart';
import 'package:xichengxue/models/models.dart';
import 'package:xichengxue/services/checkers.dart';

Project _project({String text = '', String genre = '记叙文', int wordCount = 100}) {
  return Project(
    id: 'p1',
    title: '测试作文',
    requirement: WritingRequirement(
      grade: '初二',
      genre: genre,
      wordCount: wordCount,
      topic: '那盏灯',
    ),
    chapters: [Chapter(id: 'c1', title: '正文')],
    blocks: [
      Block(id: 'b1', chapterId: 'c1', text: text, order: 0),
    ],
  );
}

void main() {
  test('错别字与半角标点能被发现并给出行内位置', () {
    final p = _project(text: '他迫不急待地跑过去,高兴地笑了。');
    final res = runLocalChecks(p);
    final typo = res.issues.where((i) => i.category == '错别字').toList();
    expect(typo, isNotEmpty);
    expect(typo.first.suggestion, '迫不及待');
    expect(typo.first.blockId, 'b1');
    expect(typo.first.start, greaterThanOrEqualTo(0));
    final punct = res.issues.where((i) => i.category == '标点').toList();
    expect(punct, isNotEmpty);
    expect(punct.first.suggestion, '，');
  });

  test('长句与重复虚词给出病句提示', () {
    final longSentence = '${'我' * 30}${'走' * 35}。';
    final res = runLocalChecks(_project(text: '$longSentence他的的确确来了。'));
    expect(res.issues.any((i) => i.category == '病句' && i.message.contains('偏长')), isTrue);
    expect(res.issues.any((i) => i.category == '病句' && i.message.contains('重复')), isTrue);
  });

  test('AI 味短语检测与风格问题', () {
    expect(
      detectAiFlavorPhrases('首先，我们要努力。综上所述，不难发现。'),
      ['首先', '综上所述', '不难发现'],
    );
    final res = runLocalChecks(
      _project(text: '首先，我们要努力；其次，要坚持；最后，不要放弃。'),
    );
    expect(res.issues.any((i) => i.category == '风格'), isTrue);
  });

  test('引用待核实与古诗缺出处', () {
    final p = _project(text: '“举头望明月，低头思故乡。”');
    p.blocks.first.type = BlockType.poem;
    p.citations.add(Citation(
      id: 'c1',
      blockId: 'b1',
      title: '静夜思',
      source: '',
      status: 'pending',
    ));
    final res = runLocalChecks(p);
    expect(res.issues.any((i) => i.category == '引用' && i.severity == Priority.must), isTrue);
    expect(res.issues.any((i) => i.category == '引用' && i.message.contains('古诗需标注出处')), isTrue);
  });

  test('checklist 与统计字段齐全', () {
    final p = _project(
      text: '那天傍晚，奶奶在厨房里忙碌。她的背影被灯光拉得很长，像一棵弯着腰的老树。我忽然发现，她的头发已经白了大半。',
    );
    final res = runLocalChecks(p);
    final labels = res.checklist.map((c) => c.label).toList();
    expect(labels, containsAll(['字数达标', '标题格式', '古诗引用', '段落充实', '修辞手法', '标点规范', '错别字检查']));
    expect(res.stats['charCount'], isA<int>());
    expect(res.stats['sentenceCount'], greaterThan(0));
    expect(res.stats['paragraphLengths'], isA<List>());
    expect(res.checklist.every((c) => c.id.isNotEmpty), isTrue);
  });

  test('议论文检查论点与论据', () {
    final p = _project(
      text: '我认为坚持是成功的关键。例如，王羲之练字，日复一日，终成大家。因此，我们要学会坚持。',
      genre: '议论文',
      wordCount: 500,
    );
    final res = runLocalChecks(p);
    final claim = res.checklist.firstWhere((c) => c.label == '论点明确');
    final evidence = res.checklist.firstWhere((c) => c.label == '论据充分');
    expect(claim.passed, isTrue);
    expect(evidence.passed, isTrue);
    final wordItem = res.checklist.firstWhere((c) => c.label == '字数达标');
    expect(wordItem.passed, isFalse);
  });
}
