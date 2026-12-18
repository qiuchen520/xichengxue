import 'dart:typed_data';

import '../models/models.dart';

/// 差异展示粒度。
enum DiffGranularity { block, sentence, word }

/// 行内差异片段，用于「插入下划线 / 删除线 / 替换底色」渲染。
class DiffSegment {
  final String text;
  final bool inserted;
  final bool deleted;

  const DiffSegment(this.text, {this.inserted = false, this.deleted = false});
}

/// 一组一起接受/拒绝的 hunk（块级/句级/词级分组的结果）。
class HunkGroup {
  final List<ChangeHunk> hunks;

  const HunkGroup(this.hunks);

  bool get isEmpty => hunks.isEmpty;

  HunkState get state {
    if (hunks.isEmpty) return HunkState.pending;
    if (hunks.every((h) => h.state == HunkState.accepted)) {
      return HunkState.accepted;
    }
    if (hunks.every((h) => h.state == HunkState.rejected)) {
      return HunkState.rejected;
    }
    return HunkState.pending;
  }
}

class _Op {
  final String type; // equal | insert | delete
  final String text;
  const _Op(this.type, this.text);
}

bool _isLatin(int r) =>
    (r >= 48 && r <= 57) ||
    (r >= 65 && r <= 90) ||
    (r >= 97 && r <= 122) ||
    r == 95;

bool _isSpace(int r) => r == 32 || r == 9 || r == 10 || r == 13;

List<String> _tokenize(String s) {
  final tokens = <String>[];
  final rs = s.runes.toList();
  var i = 0;
  while (i < rs.length) {
    final r = rs[i];
    if (_isLatin(r)) {
      var j = i;
      while (j < rs.length && _isLatin(rs[j])) {
        j++;
      }
      tokens.add(String.fromCharCodes(rs.sublist(i, j)));
      i = j;
    } else if (_isSpace(r)) {
      var j = i;
      while (j < rs.length && _isSpace(rs[j])) {
        j++;
      }
      tokens.add(String.fromCharCodes(rs.sublist(i, j)));
      i = j;
    } else {
      tokens.add(String.fromCharCodes([r]));
      i++;
    }
  }
  return tokens;
}

List<_Op> _lcsOps(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  if (n == 0) {
    return [for (final t in b) _Op('insert', t)];
  }
  if (m == 0) {
    return [for (final t in a) _Op('delete', t)];
  }
  final dp = List<Int32List>.generate(n + 1, (_) => Int32List(m + 1));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      if (a[i] == b[j]) {
        dp[i][j] = dp[i + 1][j + 1] + 1;
      } else {
        dp[i][j] = dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1];
      }
    }
  }
  final ops = <_Op>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      ops.add(_Op('equal', a[i]));
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      ops.add(_Op('delete', a[i]));
      i++;
    } else {
      ops.add(_Op('insert', b[j]));
      j++;
    }
  }
  while (i < n) {
    ops.add(_Op('delete', a[i]));
    i++;
  }
  while (j < m) {
    ops.add(_Op('insert', b[j]));
    j++;
  }
  return ops;
}

List<_Op> _diffTokens(String a, String b) {
  final ta = _tokenize(a);
  final tb = _tokenize(b);
  // 超长文本退化为整块替换，避免 O(n²) 卡顿。
  if (ta.length * tb.length > 810000) {
    return [
      for (final t in ta) _Op('delete', t),
      for (final t in tb) _Op('insert', t),
    ];
  }
  return _lcsOps(ta, tb);
}

/// 基于 token 的 LCS，生成块内变更 hunk（行内细粒度）。
List<ChangeHunk> buildHunks(String original, String revised,
    {String idPrefix = 'h'}) {
  if (original == revised) return [];
  final ops = _diffTokens(original, revised);
  final hunks = <ChangeHunk>[];
  var offset = 0;
  var i = 0;
  var index = 0;
  while (i < ops.length) {
    if (ops[i].type == 'equal') {
      offset += ops[i].text.length;
      i++;
      continue;
    }
    final start = offset;
    final origBuf = StringBuffer();
    final revBuf = StringBuffer();
    while (i < ops.length && ops[i].type != 'equal') {
      if (ops[i].type == 'delete') {
        origBuf.write(ops[i].text);
        offset += ops[i].text.length;
      } else {
        revBuf.write(ops[i].text);
      }
      i++;
    }
    final origText = origBuf.toString();
    final revText = revBuf.toString();
    final kind = origText.isEmpty
        ? HunkKind.insert
        : (revText.isEmpty ? HunkKind.delete : HunkKind.replace);
    hunks.add(ChangeHunk(
      id: '$idPrefix${index++}',
      kind: kind,
      originalText: origText,
      revisedText: revText,
      start: start,
      end: offset,
    ));
  }
  return hunks;
}

/// 行内高亮片段：删除段与新增段分别标出。
List<DiffSegment> diffSegments(String original, String revised) {
  if (original == revised) {
    return original.isEmpty ? [] : [DiffSegment(original)];
  }
  final ops = _diffTokens(original, revised);
  final out = <DiffSegment>[];
  String? curType;
  final buf = StringBuffer();
  void flush() {
    if (curType != null && buf.isNotEmpty) {
      out.add(DiffSegment(
        buf.toString(),
        inserted: curType == 'insert',
        deleted: curType == 'delete',
      ));
    }
    buf.clear();
    curType = null;
  }

  for (final op in ops) {
    if (op.type != curType) {
      flush();
      curType = op.type;
    }
    buf.write(op.text);
  }
  flush();
  return out;
}

/// 把 acceptedHunkIds 对应的 hunk 应用到原文，返回新文本。
String applyHunks(
    String original, List<ChangeHunk> hunks, Set<String> acceptedHunkIds) {
  final accepted = hunks
      .where((h) => acceptedHunkIds.contains(h.id))
      .toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  var result = original;
  for (final h in accepted) {
    final s = h.start.clamp(0, result.length);
    final e = h.end.clamp(s, result.length);
    result = result.substring(0, s) + h.revisedText + result.substring(e);
  }
  return result;
}

const String _sentenceEnders = '。！？!?；;…\n';
const String _sentenceClosers = '”’」』）)》】"\'';

/// 句子起止偏移（标点归前一句）。
List<({int start, int end})> sentenceSpans(String text) {
  final spans = <({int start, int end})>[];
  var start = 0;
  var i = 0;
  while (i < text.length) {
    if (_sentenceEnders.contains(text[i])) {
      i++;
      while (i < text.length &&
          (_sentenceEnders.contains(text[i]) ||
              _sentenceClosers.contains(text[i]))) {
        i++;
      }
      if (text.substring(start, i).trim().isNotEmpty) {
        spans.add((start: start, end: i));
      }
      start = i;
      continue;
    }
    i++;
  }
  if (start < text.length && text.substring(start).trim().isNotEmpty) {
    spans.add((start: start, end: text.length));
  }
  return spans;
}

/// 按展示粒度把 hunk 分组：块级全部一组、词级逐个、句级按所在句子。
List<HunkGroup> groupHunks(
    List<ChangeHunk> hunks, String original, DiffGranularity granularity) {
  if (hunks.isEmpty) return [];
  if (granularity == DiffGranularity.block) {
    return [HunkGroup(List<ChangeHunk>.of(hunks))];
  }
  if (granularity == DiffGranularity.word) {
    return hunks.map((h) => HunkGroup([h])).toList();
  }
  final spans = sentenceSpans(original);
  final map = <int, List<ChangeHunk>>{};
  for (final h in hunks) {
    var idx = -1;
    for (var k = 0; k < spans.length; k++) {
      if (h.start >= spans[k].start && h.start < spans[k].end) {
        idx = k;
        break;
      }
    }
    if (idx == -1 && spans.isNotEmpty) {
      for (var k = spans.length - 1; k >= 0; k--) {
        if (spans[k].start <= h.start) {
          idx = k;
          break;
        }
      }
    }
    if (idx == -1) idx = 1000000 + h.start;
    map.putIfAbsent(idx, () => []).add(h);
  }
  final keys = map.keys.toList()..sort();
  return [for (final k in keys) HunkGroup(map[k]!)];
}
