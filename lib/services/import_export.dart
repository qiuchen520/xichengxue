import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/models.dart';
import 'diff.dart';

/// 导入解析出的块（尚未分配 id 与章节）。
class ImportedBlock {
  final BlockType type;
  final String text;

  const ImportedBlock({required this.type, required this.text});
}

/// 把 txt / md / docx 文件解析为块列表。
List<ImportedBlock> parseTextToBlocks(String filename, List<int> bytes) {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.docx')) {
    return _parseDocx(bytes);
  }
  final content = _decodeText(bytes);
  if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
    return _parseMarkdown(content);
  }
  return _parsePlainText(content);
}

String _decodeText(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } catch (_) {
    return latin1.decode(bytes, allowInvalid: true);
  }
}

List<ImportedBlock> _parsePlainText(String content) {
  final out = <ImportedBlock>[];
  final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final paragraphs = normalized.split(RegExp(r'\n\s*\n'));
  for (final p in paragraphs) {
    final t = p.trim();
    if (t.isEmpty) continue;
    out.add(ImportedBlock(type: BlockType.paragraph, text: t));
  }
  return out;
}

List<ImportedBlock> _parseMarkdown(String content) {
  final out = <ImportedBlock>[];
  final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');
  final listBuf = <String>[];
  final paraBuf = <String>[];

  void flushList() {
    if (listBuf.isNotEmpty) {
      out.add(ImportedBlock(type: BlockType.list, text: listBuf.join('\n')));
      listBuf.clear();
    }
  }

  void flushPara() {
    final t = paraBuf.join('\n').trim();
    if (t.isNotEmpty) {
      out.add(ImportedBlock(type: BlockType.paragraph, text: t));
    }
    paraBuf.clear();
  }

  for (final rawLine in lines) {
    final line = rawLine.trimRight();
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      flushList();
      flushPara();
      continue;
    }
    if (RegExp(r'^-{3,}$').hasMatch(trimmed) ||
        RegExp(r'^\*{3,}$').hasMatch(trimmed)) {
      flushList();
      flushPara();
      continue;
    }
    final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
    if (heading != null) {
      flushList();
      flushPara();
      final text = (heading.group(2) ?? '').trim();
      if (text.isNotEmpty) {
        out.add(ImportedBlock(type: BlockType.heading, text: text));
      }
      continue;
    }
    final quote = RegExp(r'^>\s?(.*)$').firstMatch(trimmed);
    if (quote != null) {
      flushList();
      flushPara();
      final text = (quote.group(1) ?? '').trim();
      if (text.isNotEmpty) {
        out.add(ImportedBlock(type: BlockType.quote, text: text));
      }
      continue;
    }
    final listItem = RegExp(r'^([-*+]|\d+[.)])\s+(.*)$').firstMatch(trimmed);
    if (listItem != null) {
      flushPara();
      final text = (listItem.group(2) ?? '').trim();
      if (text.isNotEmpty) listBuf.add(text);
      continue;
    }
    flushList();
    paraBuf.add(trimmed);
  }
  flushList();
  flushPara();
  return out;
}

List<ImportedBlock> _parseDocx(List<int> bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (e) {
    throw const FormatException('无法解析 docx 文件：不是有效的 ZIP 文档');
  }
  ArchiveFile? docFile;
  for (final f in archive.files) {
    if (f.name == 'word/document.xml') {
      docFile = f;
      break;
    }
  }
  if (docFile == null) {
    throw const FormatException('无法解析 docx 文件：缺少 word/document.xml');
  }
  final dynamic raw = docFile.content;
  if (raw is! List<int>) {
    throw const FormatException('无法解析 docx 文件：正文内容为空');
  }
  final xmlText = utf8.decode(raw, allowMalformed: true);
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xmlText);
  } catch (e) {
    throw const FormatException('无法解析 docx 文件：XML 格式错误');
  }

  final out = <ImportedBlock>[];
  for (final p in doc.findAllElements('w:p')) {
    final buf = StringBuffer();
    bool? isHeading;
    for (final node in p.descendantElements) {
      final name = node.name.local;
      if (name == 'pStyle') {
        final val = node.getAttribute('w:val') ?? '';
        if (RegExp(r'heading|title', caseSensitive: false).hasMatch(val) ||
            val.contains('标题')) {
          isHeading = true;
        }
      } else if (name == 't') {
        buf.write(node.innerText);
      } else if (name == 'br') {
        buf.write('\n');
      } else if (name == 'tab') {
        buf.write('\t');
      }
    }
    final text = buf.toString().trim();
    if (text.isEmpty) continue;
    out.add(ImportedBlock(
      type: isHeading == true ? BlockType.heading : BlockType.paragraph,
      text: text,
    ));
  }
  return out;
}

/// 清洗网页剪藏内容：去脚本/样式/标签、解实体、压空行。
String cleanClippedHtml(String raw) {
  var s = raw;
  s = s.replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'</(p|div|li|h[1-6]|tr|blockquote)>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
  s = s.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '', radix: 16);
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
  s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '');
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
  s = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  s = s.replaceAll(RegExp(r'[ \t]+\n'), '\n');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

// ---------------------------------------------------------------------------
// 文档导出
// ---------------------------------------------------------------------------

String projectToMarkdown(Project project) {
  final buf = StringBuffer();
  buf.writeln('# ${project.title}');
  buf.writeln();
  final chapters = project.chapters.toList()..sort((a, b) => a.order.compareTo(b.order));
  for (final ch in chapters) {
    buf.writeln('## ${ch.title}');
    buf.writeln();
    for (final b in project.blocksOfChapter(ch.id)) {
      switch (b.type) {
        case BlockType.heading:
          buf.writeln('### ${b.text.trim()}');
          break;
        case BlockType.quote:
          for (final line in b.text.split('\n')) {
            buf.writeln('> $line');
          }
          break;
        case BlockType.poem:
          for (final line in b.text.split('\n')) {
            buf.writeln('  $line');
          }
          break;
        case BlockType.list:
          for (final line in b.text.split('\n')) {
            final t = line.trim();
            if (t.isEmpty) continue;
            buf.writeln(t.startsWith('- ') || t.startsWith('* ') ? t : '- $t');
          }
          break;
        case BlockType.table:
          buf.writeln(b.text);
          break;
        case BlockType.image:
          buf.writeln('[图片：${b.imagePath.isNotEmpty ? b.imagePath : b.text}]');
          break;
        case BlockType.paragraph:
          buf.writeln(b.text);
          break;
      }
      if (b.source.isNotEmpty && b.source != 'manual') {
        // 来源标签在正文中以脚注行保留
      }
      buf.writeln();
    }
  }
  return buf.toString().trimRight() + '\n';
}

String _excerpt(String text, [int n = 24]) {
  final t = text.replaceAll('\n', ' ').trim();
  return t.length <= n ? t : '${t.substring(0, n)}…';
}

String _blockLocation(Project project, String blockId) {
  final b = project.blockById(blockId);
  if (b == null) return blockId.isEmpty ? '全文' : '块 $blockId';
  return '「${_excerpt(b.text)}」';
}

String annotationsToMarkdown(Project project) {
  if (project.annotations.isEmpty) return '暂无批注。\n';
  final buf = StringBuffer();
  for (var i = 0; i < project.annotations.length; i++) {
    final a = project.annotations[i];
    final loc = a.targetType == 'outline'
        ? '大纲：${_excerpt(project.outline.where((o) => o.id == a.targetId).map((o) => o.text).join(' '))}'
        : _blockLocation(project, a.targetId);
    buf.writeln(
        '${i + 1}. [${a.type.label}/${a.status.label}] $loc：${a.content}');
    if (a.quote.trim().isNotEmpty) {
      buf.writeln('   - 选中文字：「${a.quote.trim()}」');
    }
    for (final r in a.replies) {
      buf.writeln('   - ${r.author == 'ai' ? 'AI' : '我'}：${r.text}');
    }
  }
  return buf.toString();
}

String annotationsToCsv(Project project) {
  final buf = StringBuffer();
  buf.writeln('序号,类型,状态,目标,选中文字,批注内容,回复,创建时间');
  String esc(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  for (var i = 0; i < project.annotations.length; i++) {
    final a = project.annotations[i];
    final target = a.targetType == 'outline'
        ? '大纲: ${_excerpt(project.outline.where((o) => o.id == a.targetId).map((o) => o.text).join(' '))}'
        : '正文: ${_blockLocation(project, a.targetId)}';
    final replies = a.replies
        .map((r) => '${r.author == 'ai' ? 'AI' : '我'}: ${r.text}')
        .join(' | ');
    buf.writeln([
      '${i + 1}',
      esc(a.type.label),
      esc(a.status.label),
      esc(target),
      esc(a.quote),
      esc(a.content),
      esc(replies),
      esc(a.createdAt.toIso8601String()),
    ].join(','));
  }
  return buf.toString();
}

String _traceText(String original, String revised) {
  final segs = diffSegments(original, revised);
  final buf = StringBuffer();
  for (final s in segs) {
    if (s.deleted) {
      buf.write('~~${s.text}~~');
    } else if (s.inserted) {
      buf.write('<u>${s.text}</u>');
    } else {
      buf.write(s.text);
    }
  }
  return buf.toString();
}

/// 审阅包 Markdown：摘要 + 修订痕迹 + 批注清单 + 修改待办 + 最终正文。
String buildReviewMarkdown(Project project) {
  final buf = StringBuffer();
  buf.writeln('# 《${project.title}》审阅报告');
  buf.writeln();
  buf.writeln('- 导出时间：${DateTime.now().toIso8601String()}');
  buf.writeln('- 文体 / 年级：${project.requirement.genre} / ${project.requirement.grade}');
  buf.writeln('- 字数：${project.wordCount} 字（要求 ${project.requirement.wordCount} 字）');
  buf.writeln('- 章节 ${project.chapters.length} 个 · 正文块 ${project.blocks.length} 个');
  final accepted = project.proposals.where((p) => p.status == ProposalStatus.accepted || p.status == ProposalStatus.partial).length;
  buf.writeln('- 提案 ${project.proposals.length} 个（已接受/部分接受 $accepted 个）');
  buf.writeln('- 批注 ${project.annotations.length} 条（未解决 ${project.openAnnotations.length} 条）');
  buf.writeln();
  buf.writeln('## 修订痕迹');
  buf.writeln();
  if (project.proposals.isEmpty) {
    buf.writeln('暂无提案。');
  } else {
    buf.writeln('> 图例：`~~删除~~` 表示删去的原文，`<u>下划线</u>` 表示新增内容。');
    buf.writeln();
    var n = 0;
    for (final p in project.proposals) {
      n++;
      buf.writeln('### 提案 $n：${p.title.isEmpty ? p.kind.label : p.title}（${p.kind.label} / ${p.status.label}）');
      buf.writeln();
      buf.writeln('- 位置：${_blockLocation(project, p.targetBlockId)}');
      if (p.reason.trim().isNotEmpty) buf.writeln('- 理由：${p.reason.trim()}');
      buf.writeln('- 置信度：${(p.confidence * 100).round()}%');
      if (p.originalText.isNotEmpty || p.revisedText.isNotEmpty) {
        buf.writeln();
        buf.writeln(_traceText(p.originalText, p.revisedText));
      }
      buf.writeln();
    }
  }
  buf.writeln('## 批注清单');
  buf.writeln();
  buf.write(annotationsToMarkdown(project));
  buf.writeln();
  buf.writeln('## 修改待办');
  buf.writeln();
  if (project.planItems.isEmpty) {
    buf.writeln('暂无待办。');
  } else {
    for (final item in project.planItems) {
      buf.writeln('- [${item.done ? 'x' : ' '}] (${item.priority.label}) ${item.text}');
    }
  }
  buf.writeln();
  buf.writeln('## 最终正文');
  buf.writeln();
  buf.write(projectToMarkdown(project));
  return buf.toString();
}

Uint8List buildReviewZip(Project project) {
  final archive = Archive();
  void addText(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  addText('review.md', buildReviewMarkdown(project));
  addText('final.md', projectToMarkdown(project));
  addText('annotations.md', annotationsToMarkdown(project));
  addText('annotations.csv', annotationsToCsv(project));
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) throw const FormatException('ZIP 生成失败');
  return Uint8List.fromList(encoded);
}

// ---------------------------------------------------------------------------
// 备份 / 恢复
// ---------------------------------------------------------------------------

class BackupBundle {
  final List<Project> projects;
  final Map<String, dynamic>? config;

  /// 是否为完整备份（含设置、厂商、模型、明文 API Key、用量、回收站等）。
  final bool full;

  /// 完整备份的原始 JSON（由 AppState 还原全部数据）。
  final Map<String, dynamic> raw;

  const BackupBundle({
    required this.projects,
    this.config,
    this.full = false,
    this.raw = const <String, dynamic>{},
  });
}

/// 完整备份：把「一切」打包，含明文 API Key（不加密）。
/// 文件内含敏感凭据，请妥善保管，不要发给他人或上传到公开位置。
Uint8List buildFullBackupZip({
  required Map<String, dynamic> dataJson,
  required Map<String, String> apiKeys,
}) {
  final payload = <String, dynamic>{
    ...dataJson,
    'app': 'xichengxue',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'full': true,
    'note': '完整备份：包含全部项目、配置与明文 API Key（未加密），请妥善保管。',
    'apiKeys': apiKeys,
  };
  final bytes = utf8.encode(jsonEncode(payload));
  final archive = Archive();
  archive.addFile(ArchiveFile('backup.json', bytes.length, bytes));
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) throw const FormatException('ZIP 生成失败');
  return Uint8List.fromList(encoded);
}

Uint8List buildProjectBackupZip(List<Project> projects,
    {Map<String, dynamic>? config}) {
  final payload = <String, dynamic>{
    'app': 'xichengxue',
    'version': 1,
    'exportedAt': DateTime.now().toIso8601String(),
    'projects': projects.map((p) => p.toJson()).toList(),
    'config': config,
  };
  final bytes = utf8.encode(jsonEncode(payload));
  final archive = Archive();
  archive.addFile(ArchiveFile('backup.json', bytes.length, bytes));
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) throw const FormatException('ZIP 生成失败');
  return Uint8List.fromList(encoded);
}

BackupBundle parseProjectBackupZip(List<int> bytes) {
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const FormatException('不是有效的备份文件（ZIP 解析失败）');
  }
  ArchiveFile? file;
  for (final f in archive.files) {
    if (f.name == 'backup.json') {
      file = f;
      break;
    }
  }
  if (file == null) {
    throw const FormatException('备份文件缺少 backup.json');
  }
  final dynamic raw = file.content;
  if (raw is! List<int>) {
    throw const FormatException('备份文件内容为空');
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(utf8.decode(raw, allowMalformed: true));
  } catch (_) {
    throw const FormatException('备份文件 JSON 解析失败');
  }
  if (decoded is! Map) throw const FormatException('备份文件格式不正确');
  final map = Map<String, dynamic>.from(decoded);
  if (map['app'] != 'xichengxue') {
    throw const FormatException('不是曦城学的备份文件');
  }
  final rawProjects = map['projects'];
  if (rawProjects is! List) throw const FormatException('备份文件缺少项目列表');
  final projects = rawProjects
      .map((e) => Project.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  final cfgRaw = map['config'];
  final config = cfgRaw is Map ? Map<String, dynamic>.from(cfgRaw) : null;
  final full = map['full'] == true;
  return BackupBundle(
    projects: projects,
    config: config,
    full: full,
    raw: map,
  );
}

/// 脱敏后的配置导出（不含 API Key）。
Map<String, dynamic> sanitizedConfig({
  required List<ProviderConfig> providers,
  required List<ModelInfo> models,
  required List<TaskRoute> routes,
  required List<Skill> skills,
  required List<SkillPreset> skillPresets,
}) {
  return {
    'app': 'xichengxue',
    'version': 1,
    'exportedAt': DateTime.now().toIso8601String(),
    'providers': providers.map((p) => p.toJson()).toList(),
    'models': models.map((m) => m.toJson()).toList(),
    'routes': routes.map((r) => r.toJson()).toList(),
    'customSkills': skills.where((s) => !s.builtIn).map((s) => s.toJson()).toList(),
    'customPresets': skillPresets.where((p) => !p.builtIn).map((p) => p.toJson()).toList(),
    'note': 'API Key 不随配置导出，且不会写入任何日志。',
  };
}
