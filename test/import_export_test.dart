import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xichengxue/models/models.dart';
import 'package:xichengxue/services/import_export.dart';

Project _sample() {
  final p = Project(
    id: 'p1',
    title: '那盏灯',
    requirement: WritingRequirement(grade: '初二', genre: '记叙文', wordCount: 600),
    chapters: [Chapter(id: 'c1', title: '正文')],
    blocks: [
      Block(id: 'b1', chapterId: 'c1', text: '他很高兴。', order: 0),
    ],
    proposals: [
      RevisionProposal(
        id: 'pr1',
        kind: ProposalKind.rewrite,
        targetBlockId: 'b1',
        title: '改写',
        reason: '更具体',
        originalText: '他很高兴。',
        revisedText: '他特别高兴。',
      ),
    ],
    annotations: [
      Annotation(
        id: 'a1',
        targetId: 'b1',
        content: '他说，"好，走"',
        quote: '高兴',
      ),
    ],
  );
  return p;
}

void main() {
  test('Markdown 解析为块：标题 / 段落 / 引用 / 列表', () {
    final blocks = parseTextToBlocks(
      'a.md',
      utf8.encode('# 标题\n\n第一段\n继续\n\n> 引用\n\n- 一\n- 二\n\n## 小节\n结束'),
    );
    expect(blocks.map((b) => b.type).toList(), [
      BlockType.heading,
      BlockType.paragraph,
      BlockType.quote,
      BlockType.list,
      BlockType.heading,
      BlockType.paragraph,
    ]);
    expect(blocks[0].text, '标题');
    expect(blocks[1].text, contains('第一段'));
    expect(blocks[3].text, '一\n二');
    expect(blocks.last.text, '结束');
  });

  test('txt 按空行分段', () {
    final blocks = parseTextToBlocks('a.txt', utf8.encode('第一段\n\n\n第二段\n换行'));
    expect(blocks.length, 2);
    expect(blocks.first.text, '第一段');
    expect(blocks.last.text, contains('第二段'));
  });

  test('网页剪藏清洗', () {
    final cleaned = cleanClippedHtml(
      '<p>你好&nbsp;<b>世界</b></p><script>alert(1)</script><style>.a{}</style><p>第二段&amp;继续</p>',
    );
    expect(cleaned.contains('你好'), isTrue);
    expect(cleaned.contains('世界'), isTrue);
    expect(cleaned.contains('第二段&继续'), isTrue);
    expect(cleaned.contains('script'), isFalse);
    expect(cleaned.contains('alert'), isFalse);
  });

  test('批注 CSV 转义', () {
    final csv = annotationsToCsv(_sample());
    expect(csv.split('\n').first, startsWith('序号,类型,状态,目标'));
    expect(csv.contains('""好，走""'), isTrue);
    expect(csv.contains('高兴'), isTrue);
  });

  test('审阅包 Markdown 与 ZIP', () {
    final p = _sample();
    final md = buildReviewMarkdown(p);
    expect(md, contains('## 修订痕迹'));
    expect(md, contains('<u>特别</u>'));
    expect(md, contains('批注清单'));
    final zip = buildReviewZip(p);
    final archive = ZipDecoder().decodeBytes(zip);
    final names = archive.files.map((f) => f.name).toSet();
    expect(names, containsAll(['review.md', 'final.md', 'annotations.md', 'annotations.csv']));
  });

  test('备份 ZIP 往返', () {
    final p = _sample();
    final bytes = buildProjectBackupZip([p], config: {'themeMode': 'dark'});
    final bundle = parseProjectBackupZip(bytes);
    expect(bundle.projects.length, 1);
    expect(bundle.projects.first.title, '那盏灯');
    expect(bundle.projects.first.blocks.first.text, '他很高兴。');
    expect(bundle.config?['themeMode'], 'dark');
    expect(() => parseProjectBackupZip(utf8.encode('not a zip')), throwsFormatException);
  });

  test('正文 Markdown 导出', () {
    final md = projectToMarkdown(_sample());
    expect(md.contains('# 那盏灯'), isTrue);
    expect(md.contains('## 正文'), isTrue);
    expect(md.contains('他很高兴。'), isTrue);
  });
}
