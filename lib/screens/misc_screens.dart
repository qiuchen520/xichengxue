import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/save_file.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

// ===========================================================================
// 回收站
// ===========================================================================

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  String _kind = 'all';

  IconData _icon(TrashKind k) => switch (k) {
        TrashKind.document => Icons.description_outlined,
        TrashKind.chapter => Icons.folder_outlined,
        TrashKind.outlineItem => Icons.format_list_bulleted_rounded,
        TrashKind.block => Icons.notes_rounded,
        TrashKind.annotation => Icons.chat_bubble_outline_rounded,
        TrashKind.proposal => Icons.rate_review_outlined,
        TrashKind.material => Icons.collections_bookmark_outlined,
        TrashKind.snapshot => Icons.history_rounded,
        TrashKind.skill => Icons.auto_awesome_outlined,
        TrashKind.skillPreset => Icons.bookmarks_outlined,
        TrashKind.requirementTemplate => Icons.assignment_outlined,
        TrashKind.planItem => Icons.task_alt_rounded,
        TrashKind.memory => Icons.psychology_alt_outlined,
        TrashKind.inspiration => Icons.lightbulb_outline_rounded,
        TrashKind.character => Icons.people_outline_rounded,
        TrashKind.timelineEvent => Icons.timeline_rounded,
        TrashKind.styleProfile => Icons.style_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final all = state.data.trash.toList()
      ..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    final kinds = <TrashKind>[];
    for (final t in all) {
      if (!kinds.contains(t.kind)) kinds.add(t.kind);
    }
    final list =
        all.where((t) => _kind == 'all' || t.kind.name == _kind).toList();
    final days = state.data.settings.trashAutoCleanDays;

    return Scaffold(
      appBar: AppBar(
        title: const Text('回收站'),
        actions: [
          if (all.isNotEmpty)
            TextButton(
              onPressed: () async {
                final ok = await confirmDialog(
                  context,
                  title: '清空回收站？',
                  message: '将彻底删除回收站里的 ${all.length} 项内容，不可恢复。',
                  confirmText: '清空',
                  danger: true,
                );
                if (ok) state.emptyTrash();
              },
              child: const Text('清空'),
            ),
        ],
      ),
      body: PageFrame(maxWidth: 960, child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Text(
              '删除的对象默认进这里（文档、章节、大纲项、正文块、批注、提案、素材、快照、Skill 等）。${days > 0 ? '超过 $days 天的条目会自动彻底清理（可在设置里改）。' : '自动清理已关闭。'}恢复时会回到原文档；文档被删除时其内部条目无法单独恢复。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text('全部 ${all.length}'),
                    selected: _kind == 'all',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _kind = 'all'),
                  ),
                ),
                for (final k in kinds)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                          '${k.label} ${all.where((t) => t.kind == k).length}'),
                      selected: _kind == k.name,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _kind = k.name),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyHint(
                    icon: Icons.delete_outline_rounded,
                    title: all.isEmpty ? '回收站是空的' : '这个筛选下没有内容',
                    subtitle: '删除后的内容会先来到这里，可随时恢复或彻底删除。',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                    children: [
                      for (final t in list)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.fromLTRB(11, 9, 6, 9),
                          decoration: BoxDecoration(
                            color: pal.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: pal.line),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: pal.cardAlt,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(_icon(t.kind),
                                    size: 18, color: pal.ink),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            t.title.isEmpty
                                                ? t.kind.label
                                                : t.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: pal.text),
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Pill(t.kind.label, color: pal.ink),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${t.projectTitle.isEmpty ? '' : '来自《${excerpt(t.projectTitle, 14)}》 · '}删除于 ${fmtTime(t.deletedAt, withYear: true)}',
                                      style: TextStyle(
                                          fontSize: 11, color: pal.muted),
                                    ),
                                    if (t.note.trim().isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(t.note,
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color: pal.muted,
                                                height: 1.45)),
                                      ),
                                  ],
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                    ),
                                    onPressed: () async {
                                      await state.restoreTrash(t.id);
                                    },
                                    child: const Text('恢复',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 28),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      foregroundColor: pal.bad,
                                    ),
                                    onPressed: () async {
                                      final ok = await confirmDialog(
                                        context,
                                        title: '彻底删除「${t.title}」？',
                                        message: '彻底删除后不可恢复。',
                                        confirmText: '彻底删除',
                                        danger: true,
                                      );
                                      if (ok) state.purgeTrash(t.id);
                                    },
                                    child: const Text('彻底删除',
                                        style: TextStyle(fontSize: 11.5)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      )),
    );
  }
}

// ===========================================================================
// 备份与恢复
// ===========================================================================

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;

  String _stamp() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}';
  }

  String _safe(String s) {
    final t = s.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_').trim();
    return t.isEmpty ? '曦城学' : (t.length > 20 ? t.substring(0, 20) : t);
  }

  Future<void> _exportAll(AppState state,
      {required bool includeConfig}) async {
    if (state.data.projects.isEmpty) {
      showSnack(context, '还没有项目可导出');
      return;
    }
    try {
      final bytes = state.exportProjectsZip(
        state.data.projects.map((p) => p.id).toList(),
        includeConfig: includeConfig,
      );
      final r = await saveAndShareBytes(
        '曦城学-全部备份-${_stamp()}.zip',
        bytes,
        mimeType: 'application/zip',
      );
      if (mounted) showSnack(context, r);
    } catch (e) {
      if (mounted) showSnack(context, '导出失败：$e');
    }
  }

  Future<void> _exportOne(AppState state, Project p) async {
    try {
      final bytes = state.exportProjectsZip([p.id]);
      final r = await saveAndShareBytes(
        '${_safe(p.title)}-备份.zip',
        bytes,
        mimeType: 'application/zip',
      );
      if (mounted) showSnack(context, r);
    } catch (e) {
      if (mounted) showSnack(context, '导出失败：$e');
    }
  }

  Future<void> _import() async {
    final state = context.read<AppState>();
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      final bytes = f.bytes;
      if (bytes == null) {
        if (mounted) showSnack(context, '读取文件失败');
        return;
      }
      setState(() => _busy = true);
      state.importBackupBytes(bytes);
      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, '导入失败：${e is FormatException ? e.message : '文件格式不正确'}');
      }
    }
  }

  Future<void> _exportFull(AppState state) async {
    final ok = await confirmDialog(
      context,
      title: '导出完整备份（含明文 API Key）？',
      message:
          '备份会包含「一切」：全部项目、对话记录、设置、厂商、模型、路由、Skill、模板、风格、用量、日志、回收站，以及明文 API Key（不加密）。\n\n拿到文件的人可以冒用你的 API Key，请只保存在自己信任的位置，不要发给别人或上传公开处。',
      confirmText: '我知道了，导出',
    );
    if (!ok) return;
    try {
      final bytes = state.exportFullBackupZip();
      final r = await saveAndShareBytes(
        '曦城学-完整备份-${_stamp()}.zip',
        bytes,
        mimeType: 'application/zip',
      );
      if (mounted) showSnack(context, r);
    } catch (e) {
      if (mounted) showSnack(context, '导出失败：$e');
    }
  }

  Future<void> _importFull(AppState state) async {
    final ok = await confirmDialog(
      context,
      title: '导入完整备份（覆盖全部数据）？',
      message: '会覆盖当前全部项目、设置、厂商、模型、API Key、用量、日志与回收站，当前数据不可恢复（建议先导出当前备份）。',
      confirmText: '选择文件并覆盖',
      danger: true,
    );
    if (!ok) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final bytes = result.files.first.bytes;
      if (bytes == null) {
        if (mounted) showSnack(context, '读取文件失败');
        return;
      }
      setState(() => _busy = true);
      state.importBackupBytes(bytes);
      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, '导入失败：${e is FormatException ? e.message : '文件格式不正确'}');
      }
    }
  }

  Future<void> _copyConfig(AppState state) async {
    await Clipboard.setData(ClipboardData(text: state.exportConfigJson()));
    if (mounted) showSnack(context, '已复制脱敏配置（不含 API Key）');
  }

  Future<void> _importConfig(AppState state) async {
    final text = await promptContentDialog(
      context,
      title: '导入配置 JSON',
      hint: '粘贴脱敏配置 JSON；API Key 需在 API 设置里重新填写',
      minLines: 5,
      maxLines: 12,
    );
    if (text != null && text.trim().isNotEmpty) {
      state.importConfigJson(text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final projects = state.sortedProjects;
    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.accentSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.backup_outlined, size: 17, color: pal.accentDeep),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '备份包是标准 ZIP：包含每个项目的全部内容（章节/正文/大纲/批注/提案/快照/素材/记忆/卡片等），可选附带脱敏配置（不含 API Key）。换设备或清空数据后，用「导入恢复」即可还原；同一 ID 的项目会被覆盖恢复。',
                    style: TextStyle(
                        fontSize: 12, color: pal.accentDeep, height: 1.55),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('完整备份（一切，含明文 API Key）'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '导出「一切」：全部项目与对话记录、设置、厂商、模型、路由、Skill、模板、风格、用量、日志、回收站，以及明文 API Key（不加密，换设备后无需重新填 Key）。',
                  style: TextStyle(
                      fontSize: 12, color: pal.muted, height: 1.5),
                ),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.warn.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          size: 15, color: pal.warn),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '安全提示：完整备份里的 API Key 是明文。请只保存在自己信任的地方，不要发给别人、上传公开网盘或提交进仓库。',
                          style: TextStyle(
                              fontSize: 11.5, color: pal.warn, height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 9),
                FilledButton.icon(
                  onPressed: () => _exportFull(state),
                  icon: const Icon(Icons.archive_outlined, size: 18),
                  label: const Text('导出完整备份（ZIP，含 API Key）'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _importFull(state),
                  icon: const Icon(Icons.unarchive_outlined, size: 18),
                  label: const Text('导入完整备份（覆盖全部数据）'),
                ),
              ],
            ),
          ),
          const SectionTitle('导出备份（不含 Key）'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: () => _exportAll(state, includeConfig: true),
                  icon: const Icon(Icons.archive_outlined, size: 18),
                  label: const Text('导出全部项目 + 脱敏配置（ZIP）'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _exportAll(state, includeConfig: false),
                  icon: const Icon(Icons.folder_zip_outlined, size: 18),
                  label: const Text('仅导出全部项目（ZIP）'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _copyConfig(state),
                        icon: const Icon(Icons.content_copy_rounded, size: 16),
                        label: const Text('复制脱敏配置 JSON'),
                        style: OutlinedButton.styleFrom(
                          textStyle: const TextStyle(fontSize: 12.5),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _importConfig(state),
                        icon: const Icon(Icons.file_download_outlined, size: 16),
                        label: const Text('导入配置 JSON'),
                        style: OutlinedButton.styleFrom(
                          textStyle: const TextStyle(fontSize: 12.5),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SectionTitle('导入恢复'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _import,
                  icon: _busy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.unarchive_outlined, size: 18),
                  label: Text(_busy ? '正在导入…' : '选择备份 ZIP 导入恢复'),
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.accentSoft,
                    foregroundColor: pal.accentDeep,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '普通备份：项目按 ID 合并恢复；完整备份（含明文 API Key）会覆盖当前全部数据。',
                  style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
                ),
              ],
            ),
          ),
          SectionTitle('单个项目备份（共 ${projects.length} 个）'),
          if (projects.isEmpty)
            AppCard(
              child: Text('还没有项目。',
                  style: TextStyle(fontSize: 12.5, color: pal.muted)),
            )
          else
            for (final p in projects)
              Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.fromLTRB(11, 8, 6, 8),
                decoration: BoxDecoration(
                  color: pal.card,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: pal.line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.text)),
                          Text(
                            '${p.wordCount} 字 · ${p.snapshots.length} 个快照 · ${fmtRelative(p.updatedAt)}更新',
                            style: TextStyle(fontSize: 11, color: pal.muted),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _exportOne(state, p),
                      icon: const Icon(Icons.archive_outlined, size: 15),
                      label: const Text('备份',
                          style: TextStyle(fontSize: 12)),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      )),
    );
  }
}

// ===========================================================================
// 个人风格库
// ===========================================================================

class StyleLibraryScreen extends StatelessWidget {
  const StyleLibraryScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final ok = await showAppSheet<bool>(
      context,
      title: '从旧作文提取风格',
      heightFactor: 0.85,
      builder: (_) => const _StyleAddSheet(),
    );
    if (ok == true && context.mounted) {
      showSnack(context, '已加入风格库，可在「审题 → 个人风格参考」里启用');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    return Scaffold(
      appBar: AppBar(
        title: const Text('个人风格库'),
        actions: [
          IconButton(
            tooltip: '添加风格',
            onPressed: () => _add(context),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.accentSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline_rounded, size: 16, color: pal.accentDeep),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '上传或粘贴你以前的作文，本机自动提取常用句式、语气与节奏特征（句子长短、情绪外露程度、比喻使用、人称习惯等）。默认只存本机、不启用；在「审题 → 个人风格参考」选中后，精修/改写时才会把风格样本与特征发给 AI。',
                    style: TextStyle(
                        fontSize: 12, color: pal.accentDeep, height: 1.55),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('共 ${state.data.styleProfiles.length} 个风格',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => _add(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('从旧作文提取'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final s in state.data.styleProfiles)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: pal.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: pal.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(s.name,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: pal.text)),
                      const SizedBox(width: 6),
                      if (s.builtIn) Pill('内置', color: pal.muted),
                      if (!s.builtIn) Pill('我的', color: pal.accentDeep),
                      const Spacer(),
                      if (!s.builtIn)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '删除风格',
                          icon: Icon(Icons.delete_outline_rounded,
                              size: 18, color: pal.muted),
                          onPressed: () async {
                            final ok = await confirmDialog(
                              context,
                              title: '删除风格「${s.name}」？',
                              message: '使用该风格的文档会改为不启用风格；删除后可移入回收站恢复。',
                              confirmText: '删除',
                              danger: true,
                            );
                            if (ok) state.deleteStyleProfile(s.id);
                          },
                        ),
                    ],
                  ),
                  if (s.features.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final f in s.features)
                          Pill(f, color: pal.ink, icon: Icons.auto_awesome_rounded),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: pal.bg,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Text(
                      excerpt(s.sample, 160),
                      style: TextStyle(
                          fontSize: 12.5, color: pal.muted, height: 1.6),
                    ),
                  ),
                ],
              ),
            ),
        ],
      )),
    );
  }
}

class _StyleAddSheet extends StatefulWidget {
  const _StyleAddSheet();

  @override
  State<_StyleAddSheet> createState() => _StyleAddSheetState();
}

class _StyleAddSheetState extends State<_StyleAddSheet> {
  final _name = TextEditingController();
  final _sample = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _sample.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'md', 'markdown'],
        withData: true,
      );
      if (r == null || r.files.isEmpty) return;
      final f = r.files.first;
      final bytes = f.bytes;
      if (bytes == null) return;
      String text;
      try {
        text = utf8.decode(bytes);
      } catch (_) {
        text = latin1.decode(bytes, allowInvalid: true);
      }
      if (!mounted) return;
      setState(() {
        _sample.text = text.trim();
        if (_name.text.trim().isEmpty) {
          _name.text = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
        }
      });
    } catch (_) {
      if (mounted) showSnack(context, '读取文件失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final state = context.watch<AppState>();
    final features = state.extractStyleFeatures(_sample.text);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '风格名称',
                  hintText: '如：我的记叙文风格',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('旧作文样本',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: pal.text)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.file_open_outlined, size: 15),
                    label: const Text('从文件读取 txt/md'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              TextField(
                controller: _sample,
                minLines: 6,
                maxLines: 12,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: '粘贴一篇你自己写的旧作文（片段也可以），本机自动提取风格特征…',
                ),
              ),
              const SizedBox(height: 10),
              Text('识别到的特征（实时预览，可保存后用于精修）',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: pal.muted)),
              const SizedBox(height: 5),
              if (_sample.text.trim().isEmpty)
                Text('输入样本后这里会显示自动提取的特征。',
                    style: TextStyle(fontSize: 12, color: pal.muted))
              else
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final f in features) Pill(f, color: pal.ink),
                  ],
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          decoration: BoxDecoration(
            color: pal.card,
            border: Border(top: BorderSide(color: pal.line)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: () {
                      if (_sample.text.trim().length < 20) {
                        showSnack(context, '样本太短（至少 20 字）');
                        return;
                      }
                      state.addStyleProfile(_name.text.trim(), _sample.text);
                      Navigator.pop(context, true);
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('保存到风格库'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// 设置
// ===========================================================================

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _editBudget(BuildContext context, AppState state) async {
    final input = await promptDialog(
      context,
      title: '月度预算（美元，0 表示不提醒）',
      initial: state.data.settings.monthlyBudgetUsd.toStringAsFixed(2),
    );
    if (input == null) return;
    final v = double.tryParse(input.trim());
    if (v == null || v < 0) {
      if (context.mounted) showSnack(context, '请输入不小于 0 的数字');
      return;
    }
    final s = state.data.settings.copy()..monthlyBudgetUsd = v;
    state.updateSettings(s);
  }

  String _stamp() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}';
  }

  Future<void> _exportFull(BuildContext context, AppState state) async {
    final ok = await confirmDialog(
      context,
      title: '导出完整备份（含明文 API Key）？',
      message:
          '备份会包含「一切」：全部项目、对话记录、设置、厂商、模型、路由、Skill、模板、风格、用量、日志、回收站，以及明文 API Key（不加密，换设备后无需重新填 Key）。\n\n拿到文件的人可以冒用你的 API Key，请只保存在自己信任的位置，不要发给别人或上传公开处。',
      confirmText: '我知道了，导出',
    );
    if (!ok) return;
    try {
      final bytes = state.exportFullBackupZip();
      final r = await saveAndShareBytes(
        '曦城学-完整备份-${_stamp()}.zip',
        bytes,
        mimeType: 'application/zip',
      );
      if (context.mounted) showSnack(context, r);
    } catch (e) {
      if (context.mounted) showSnack(context, '导出失败：$e');
    }
  }

  Future<void> _importFull(BuildContext context, AppState state) async {
    final ok = await confirmDialog(
      context,
      title: '导入完整备份（覆盖全部数据）？',
      message: '会覆盖当前全部项目、设置、厂商、模型、API Key、用量、日志与回收站，当前数据不可恢复（建议先导出当前备份）。',
      confirmText: '选择文件并覆盖',
      danger: true,
    );
    if (!ok) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final bytes = result.files.first.bytes;
      if (bytes == null) {
        if (context.mounted) showSnack(context, '读取文件失败');
        return;
      }
      if (!context.mounted) return;
      state.importBackupBytes(bytes);
      showSnack(context, '导入完成：已恢复完整备份（含明文 API Key）');
    } catch (e) {
      if (context.mounted) {
        showSnack(context, '导入失败：${e is FormatException ? e.message : '文件格式不正确'}');
      }
    }
  }

  Widget _paletteChip(
      BuildContext context, AppState state, PaletteSpec spec, bool selected) {
    final pal = context.pal;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        final ns = state.data.settings.copy()..paletteId = spec.id;
        state.updateSettings(ns);
        showSnack(context, '已切换配色：${spec.name}');
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? spec.accentSoft : pal.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? spec.accent.withValues(alpha: .65) : pal.line,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: spec.accent,
                shape: BoxShape.circle,
                border: Border.all(color: spec.ink, width: 2),
              ),
            ),
            const SizedBox(width: 5),
            Text(spec.name,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: pal.text)),
            if (selected) ...[
              const SizedBox(width: 3),
              Icon(Icons.check_rounded, size: 13, color: spec.accentDeep),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final s = state.data.settings;

    Widget card({required String title, required Widget child}) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: pal.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: pal.text)),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
        children: [
          card(
            title: '外观与无障碍',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('主题',
                    style: TextStyle(fontSize: 12, color: pal.muted)),
                const SizedBox(height: 5),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'system', label: Text('跟随系统')),
                    ButtonSegment(value: 'light', label: Text('浅色')),
                    ButtonSegment(value: 'dark', label: Text('深色')),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) {
                    final ns = s.copy()..themeMode = v.first;
                    state.updateSettings(ns);
                  },
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle:
                        WidgetStateProperty.all(const TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('配色', style: TextStyle(fontSize: 12, color: pal.muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final spec in palettePresets)
                      _paletteChip(context, state, spec, s.paletteId == spec.id),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('字号',
                        style: TextStyle(fontSize: 12.5, color: pal.text)),
                    const Spacer(),
                    Text('${(s.fontScale * 100).round()}%',
                        style: TextStyle(
                            fontSize: 12,
                            color: pal.accentDeep,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
                Slider(
                  value: s.fontScale.clamp(0.85, 1.4),
                  min: 0.85,
                  max: 1.4,
                  divisions: 11,
                  label: '${(s.fontScale * 100).round()}%',
                  onChanged: (v) {
                    final ns = s.copy()..fontScale = double.parse(v.toStringAsFixed(2));
                    state.updateSettings(ns);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('高对比模式',
                      style: TextStyle(fontSize: 13.5, color: pal.text)),
                  subtitle: Text('更强的文字/背景对比与边框，适合强光下阅读',
                      style: TextStyle(fontSize: 11.5, color: pal.muted)),
                  value: s.highContrast,
                  onChanged: (v) {
                    final ns = s.copy()..highContrast = v;
                    state.updateSettings(ns);
                  },
                ),
                const SizedBox(height: 6),
                Text('AI 主动程度',
                    style: TextStyle(fontSize: 12.5, color: pal.text)),
                const SizedBox(height: 5),
                SegmentedButton<Proactivity>(
                  segments: const [
                    ButtonSegment(value: Proactivity.quiet, label: Text('安静')),
                    ButtonSegment(value: Proactivity.normal, label: Text('正常')),
                    ButtonSegment(value: Proactivity.active, label: Text('积极')),
                  ],
                  selected: {proactivityParse(s.proactivity)},
                  onSelectionChanged: (v) =>
                      state.setProactivity(v.first),
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle:
                        WidgetStateProperty.all(const TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${proactivityParse(s.proactivity).hint}。在「AI 文档操作台」顶部也能随时切换。',
                  style: TextStyle(
                      fontSize: 11.5, color: pal.muted, height: 1.45),
                ),
              ],
            ),
          ),
          card(
            title: '预算与用量',
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '月度预算 ${fmtUsd(s.monthlyBudgetUsd)} · 本月已用 ${fmtUsd(state.monthSpend)}',
                        style: TextStyle(fontSize: 12.5, color: pal.text),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _editBudget(context, state),
                      child: const Text('修改'),
                    ),
                  ],
                ),
                Text(
                  '超出预算时首页与统计页会提醒，不会强制拦截请求；可在「成本与预算」查看每次用量。',
                  style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
                ),
              ],
            ),
          ),
          card(
            title: '模型路由',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'auto', label: Text('自动')),
                    ButtonSegment(value: 'cost', label: Text('成本优先')),
                    ButtonSegment(value: 'quality', label: Text('质量优先')),
                  ],
                  selected: {s.routingMode},
                  onSelectionChanged: (v) {
                    final ns = s.copy()..routingMode = v.first;
                    state.updateSettings(ns);
                  },
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle:
                        WidgetStateProperty.all(const TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 6),
                Text('按任务指定主备模型、温度、top_p、max_tokens 与流式开关，请到「我的 → 任务路由」。',
                    style:
                        TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45)),
              ],
            ),
          ),
          card(
            title: '回收站与快照',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('回收站自动清理',
                          style: TextStyle(fontSize: 13, color: pal.text)),
                    ),
                    DropdownButton<int>(
                      value: [0, 7, 14, 30, 60, 90].contains(s.trashAutoCleanDays)
                          ? s.trashAutoCleanDays
                          : 30,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('不自动清理')),
                        DropdownMenuItem(value: 7, child: Text('7 天后清理')),
                        DropdownMenuItem(value: 14, child: Text('14 天后清理')),
                        DropdownMenuItem(value: 30, child: Text('30 天后清理')),
                        DropdownMenuItem(value: 60, child: Text('60 天后清理')),
                        DropdownMenuItem(value: 90, child: Text('90 天后清理')),
                      ],
                      onChanged: (v) {
                        final ns = s.copy()..trashAutoCleanDays = v ?? 30;
                        state.updateSettings(ns);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('自动快照保留',
                        style: TextStyle(fontSize: 13, color: pal.text)),
                    const Spacer(),
                    Text('最近 ${s.keepRecentSnapshots} 个',
                        style: TextStyle(
                            fontSize: 12,
                            color: pal.accentDeep,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
                Slider(
                  value: s.keepRecentSnapshots.clamp(5, 50).toDouble(),
                  min: 5,
                  max: 50,
                  divisions: 9,
                  label: '${s.keepRecentSnapshots} 个',
                  onChanged: (v) {
                    final ns = s.copy()..keepRecentSnapshots = v.round();
                    state.updateSettings(ns);
                  },
                ),
                Text('只裁剪自动快照（接受提案前、AI 修改前、精修前）；你手动命名的快照会一直保留。',
                    style:
                        TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45)),
              ],
            ),
          ),
          card(
            title: '完整备份（一切，含明文 API Key）',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '把「一切」一键导出：全部项目与对话记录、设置、厂商、模型、路由、Skill、模板、个人风格、用量、日志、回收站，以及明文 API Key（不加密，导入后无需重新填 Key）。',
                  style: TextStyle(
                      fontSize: 12.5, color: pal.text, height: 1.55),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.warn.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          size: 15, color: pal.warn),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '安全提示：完整备份里的 API Key 是明文。请只保存在自己信任的位置，不要发给别人、上传公开网盘或提交进仓库。',
                          style: TextStyle(
                              fontSize: 11.5, color: pal.warn, height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () => _exportFull(context, state),
                  icon: const Icon(Icons.archive_outlined, size: 18),
                  label: const Text('导出完整备份（ZIP，含 API Key）'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _importFull(context, state),
                  icon: const Icon(Icons.unarchive_outlined, size: 18),
                  label: const Text('导入完整备份（覆盖全部数据）'),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BackupScreen()),
                    ),
                    child: const Text('更多：不含 Key 的单项目备份 / 脱敏配置 →',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ),
          ),
          card(
            title: '关于与数据',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('曦城学 1.2.0 · Flutter（Android + Web 同一套代码）',
                    style: TextStyle(fontSize: 12.5, color: pal.text)),
                const SizedBox(height: 4),
                Text(
                  '所有数据只保存在本机（Android 应用内存储 / 浏览器本地存储）。清空数据会删除全部项目、配置、API Key、用量与回收站，操作不可恢复，建议先在「备份与恢复」导出备份。',
                  style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: '清空全部本机数据？',
                      message: '将删除全部项目、厂商配置、API Key、模型、路由、用量与回收站，且不可恢复。建议先导出备份。',
                      confirmText: '全部清空',
                      danger: true,
                    );
                    if (ok) await state.resetAll();
                  },
                  icon: const Icon(Icons.delete_forever_outlined, size: 17),
                  label: const Text('清空全部数据'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: pal.bad,
                    side: BorderSide(color: pal.bad.withValues(alpha: .4)),
                  ),
                ),
              ],
            ),
          ),
        ],
      )),
    );
  }
}
