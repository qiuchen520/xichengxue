import 'package:flutter_test/flutter_test.dart';
import 'package:xichengxue/models/models.dart';
import 'package:xichengxue/services/diff.dart';

void main() {
  test('相同文本没有 hunk', () {
    expect(buildHunks('你好', '你好'), isEmpty);
    expect(diffSegments('你好', '你好'), hasLength(1));
    expect(applyHunks('你好', const [], {}), '你好');
  });

  test('纯插入：start == end，应用后得到新文本', () {
    const a = '他高兴。';
    const b = '他特别高兴。';
    final hunks = buildHunks(a, b);
    expect(hunks, hasLength(1));
    expect(hunks.first.kind, HunkKind.insert);
    expect(hunks.first.start, hunks.first.end);
    expect(hunks.first.revisedText, '特别');
    expect(applyHunks(a, hunks, {hunks.first.id}), b);
    expect(applyHunks(a, hunks, {}), a);
  });

  test('替换一个词：合并为一个 replace hunk', () {
    const a = '他很高兴。';
    const b = '他特别高兴。';
    final hunks = buildHunks(a, b);
    expect(hunks, hasLength(1));
    expect(hunks.first.kind, HunkKind.replace);
    expect(hunks.first.originalText, '很');
    expect(hunks.first.revisedText, '特别');
    expect(applyHunks(a, hunks, {hunks.first.id}), b);
  });

  test('多处修改：部分接受只应用选中的 hunk', () {
    const a = '今天我去公园';
    const b = '昨天我去了公园';
    final hunks = buildHunks(a, b);
    expect(hunks.length, greaterThanOrEqualTo(2));
    final all = hunks.map((h) => h.id).toSet();
    expect(applyHunks(a, hunks, all), b);
    // 只接受最后一个（插入“了”）
    final last = hunks.last;
    expect(last.kind, HunkKind.insert);
    expect(last.revisedText, '了');
    expect(applyHunks(a, hunks, {last.id}), '今天我去了公园');
  });

  test('纯删除', () {
    const a = '他非常高兴。';
    const b = '他高兴。';
    final hunks = buildHunks(a, b);
    expect(hunks, hasLength(1));
    expect(hunks.first.kind, HunkKind.delete);
    expect(hunks.first.originalText, '非常');
    expect(applyHunks(a, hunks, {hunks.first.id}), b);
  });

  test('diffSegments 拼接后分别等于原文与新文', () {
    const a = '春风吹绿了柳树。';
    const b = '春风轻轻吹绿了岸边的柳树。';
    final segs = diffSegments(a, b);
    final orig = segs.where((s) => !s.inserted).map((s) => s.text).join();
    final rev = segs.where((s) => !s.deleted).map((s) => s.text).join();
    expect(orig, a);
    expect(rev, b);
    expect(segs.any((s) => s.inserted), isTrue);
  });

  test('sentenceSpans 按标点切句', () {
    final spans = sentenceSpans('你好。今天天气不错！真的吗？');
    expect(spans.length, 3);
    expect(spans.first.start, 0);
    expect(spans.last.end, '你好。今天天气不错！真的吗？'.length);
    expect(sentenceSpans(''), isEmpty);
  });

  test('groupHunks 三种粒度', () {
    const a = '今天我去公园。我很高兴。';
    const b = '昨天我去了公园。我很开心。';
    final hunks = buildHunks(a, b);
    expect(groupHunks(hunks, a, DiffGranularity.block).length, 1);
    expect(groupHunks(hunks, a, DiffGranularity.word).length, hunks.length);
    final bySentence = groupHunks(hunks, a, DiffGranularity.sentence);
    expect(bySentence.length, 2);
    expect(bySentence.every((g) => g.state == HunkState.pending), isTrue);
  });
}
