import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/import_export.dart';
import '../services/diff.dart';
import '../services/save_file.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/diff_view.dart';

// ===========================================================================
// 批注面板
// ===========================================================================

Future<void> showAnnotationsPanel(
  BuildContext context,
  String projectId, {
  void Function(String blockId)? onJump,
}) {
  return showAppSheet<void>(
    context,
    title: '批注',
    heightFactor: 0.9,
    builder: (ctx) =>
        _AnnotationsPanel(projectId: projectId, onJump: onJump),
  );
}

class _AnnotationsPanel extends StatefulWidget {
  final String projectId;
  final void Function(String blockId)? onJump;

  const _AnnotationsPanel({required this.projectId, this.onJump});

  @override
  State<_AnnotationsPanel> createState() => _AnnotationsPanelState();
}

class _AnnotationsPanelState extends State<_AnnotationsPanel> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const EmptyHint(title: '文档不存在');
    final all = p.annotations.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final list = all.where((a) {
      switch (_filter) {
        case 'open':
          return a.status == AnnotationStatus.open;
        case 'must':
          return a.type == AnnotationType.mustFix;
        case 'mine':
          return a.author == 'user';
        default:
          return true;
      }
    }).toList();

    String loc(Annotation a) {
      if (a.targetType == 'outline') {
        final o = p.outline.where((x) => x.id == a.targetId).toList();
        return o.isEmpty ? '大纲（已删除）' : '大纲：${excerpt(o.first.text, 18)}';
      }
      final b = p.blockById(a.targetId);
      return b == null ? '正文块（已删除）' : '正文：${excerpt(b.text, 18)}';
    }

    return Column(
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final f in const [
                ('all', '全部'),
                ('open', '未解决'),
                ('must', '必须改'),
                ('mine', '我的'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text('${f.$2}${f.$1 == 'all' ? ' ${all.length}' : ''}'),
                    selected: _filter == f.$1,
                    onSelected: (_) => setState(() => _filter = f.$1),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              const SizedBox(width: 4),
              ActionChip(
                avatar: Icon(Icons.table_chart_outlined,
                    size: 15, color: pal.accentDeep),
                label: const Text('导出 CSV'),
                onPressed: () async {
                  final bytes =
                      Uint8List.fromList(utf8.encode(annotationsToCsv(p)));
                  final r = await saveAndShareBytes(
                      '${excerpt(p.title, 12)}-批注清单.csv', bytes,
                      mimeType: 'text/csv');
                  if (mounted) showSnack(context, r);
                },
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: Icon(Icons.article_outlined,
                    size: 15, color: pal.accentDeep),
                label: const Text('导出 MD'),
                onPressed: () async {
                  final bytes =
                      Uint8List.fromList(utf8.encode(annotationsToMarkdown(p)));
                  final r = await saveAndShareBytes(
                      '${excerpt(p.title, 12)}-批注清单.md', bytes,
                      mimeType: 'text/markdown');
                  if (mounted) showSnack(context, r);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const EmptyHint(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: '还没有批注',
                  subtitle: '在正文块编辑里选中文字后点「批注」，或在块菜单里添加。批注可让 AI 先确认理解再给提案，也可转成待办。',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    for (final a in list) _card(context, state, p, a, loc(a)),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, AppState state, Project p, Annotation a,
      String loc) {
    final pal = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(
                a.type.label,
                color: a.type == AnnotationType.mustFix ? pal.bad : pal.warn,
              ),
              const SizedBox(width: 5),
              Pill(
                a.status.label,
                color: a.status == AnnotationStatus.open ? pal.accentDeep : pal.good,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  loc,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: pal.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (a.quote.trim().isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: BoxDecoration(
                color: pal.card,
                borderRadius: BorderRadius.circular(8),
                border: Border(left: BorderSide(color: pal.accent, width: 3)),
              ),
              child: Text(
                '「${a.quote.trim()}」',
                style: TextStyle(fontSize: 12, color: pal.muted, height: 1.45),
              ),
            ),
          Text(a.content,
              style: TextStyle(fontSize: 13.5, color: pal.text, height: 1.55)),
          for (final r in a.replies)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Pill(r.author == 'ai' ? 'AI' : '我',
                      color: r.author == 'ai' ? pal.accentDeep : pal.ink),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      r.text,
                      style: TextStyle(
                          fontSize: 12.5, color: pal.text, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              if (a.targetType == 'block' && p.blockById(a.targetId) != null)
                _act(context, 'AI 整改', Icons.auto_fix_high_rounded, () {
                  state.askAnnotationAi(widget.projectId, a.id);
                  Navigator.of(context).pop();
                }),
              _act(context, '回复', Icons.reply_rounded, () async {
                final t = await promptDialog(context,
                    title: '回复批注', hint: '补充说明或继续问 AI');
                if (t != null && t.trim().isNotEmpty) {
                  state.addAnnotationReply(widget.projectId, a.id, t.trim());
                }
              }),
              if (a.targetType == 'block')
                _act(context, '转待办', Icons.add_task_rounded, () {
                  state.convertAnnotationToPlan(widget.projectId, a.id);
                }),
              _act(
                context,
                a.status == AnnotationStatus.open ? '解决' : '重新打开',
                a.status == AnnotationStatus.open
                    ? Icons.check_circle_outline_rounded
                    : Icons.undo_rounded,
                () => state.setAnnotationStatus(
                    widget.projectId,
                    a.id,
                    a.status == AnnotationStatus.open
                        ? AnnotationStatus.resolved
                        : AnnotationStatus.open),
              ),
              if (a.targetType == 'block' && widget.onJump != null)
                _act(context, '跳转', Icons.my_location_rounded, () {
                  Navigator.of(context).pop();
                  widget.onJump!(a.targetId);
                }),
              _act(context, '删除', Icons.delete_outline_rounded, () async {
                final ok = await confirmDialog(
                  context,
                  title: '删除这条批注？',
                  message: '删除后可在回收站恢复。',
                  confirmText: '删除',
                  danger: true,
                );
                if (ok) state.deleteAnnotation(widget.projectId, a.id);
              }, danger: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _act(BuildContext context, String label, IconData icon,
      VoidCallback onTap, {bool danger = false}) {
    final pal = context.pal;
    final c = danger ? pal.bad : pal.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: danger ? pal.bad.withValues(alpha: .07) : pal.card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: danger ? pal.bad.withValues(alpha: .3) : pal.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 3),
            Text(label,
                style: TextStyle(
                    fontSize: 11.5, color: c, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 修改计划 / 待办面板
// ===========================================================================

Future<void> showPlanPanel(
  BuildContext context,
  String projectId, {
  void Function(String blockId)? onJump,
}) {
  return showAppSheet<void>(
    context,
    title: '修改计划 / 待办',
    heightFactor: 0.9,
    builder: (ctx) => _PlanPanel(projectId: projectId, onJump: onJump),
  );
}

class _PlanPanel extends StatelessWidget {
  final String projectId;
  final void Function(String blockId)? onJump;

  const _PlanPanel({required this.projectId, this.onJump});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(projectId);
    if (p == null) return const EmptyHint(title: '文档不存在');
    final items = p.planItems.toList()
      ..sort((a, b) {
        final c = a.priority.rank.compareTo(b.priority.rank);
        if (c != 0) return c;
        return b.createdAt.compareTo(a.createdAt);
      });
    final done = items.where((i) => i.done).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: items.isEmpty ? 0 : done / items.length,
                        minHeight: 6,
                        backgroundColor: pal.line,
                        valueColor: AlwaysStoppedAnimation(pal.good),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('$done / ${items.length} 已完成',
                      style: TextStyle(fontSize: 12, color: pal.muted)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        state.generateReviewPlanAction(projectId),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: const Text('AI 生成修改计划'),
                    style: FilledButton.styleFrom(
                      backgroundColor: pal.accentSoft,
                      foregroundColor: pal.accentDeep,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final t = await promptDialog(context,
                          title: '添加自定义待办', hint: '如：第二段补一个细节描写');
                      if (t == null || t.trim().isEmpty) return;
                      state.addPlanItem(projectId, text: t.trim());
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('添加'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const EmptyHint(
                  icon: Icons.task_alt_rounded,
                  title: '还没有修改计划',
                  subtitle: '让 AI 读一遍全文，按「必须改 / 建议改 / 可选」生成可执行的修改计划；每条可勾掉、跳转到对应块，批注也可以转成待办。',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  children: [
                    for (final item in items)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                        decoration: BoxDecoration(
                          color: item.done
                              ? pal.bg.withValues(alpha: .55)
                              : pal.bg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: pal.line),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Checkbox(
                              value: item.done,
                              onChanged: (_) =>
                                  state.togglePlanDone(projectId, item.id),
                              visualDensity: VisualDensity.compact,
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: () =>
                                    state.togglePlanDone(projectId, item.id),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 7),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.text,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          height: 1.5,
                                          color: item.done
                                              ? pal.muted
                                              : pal.text,
                                          decoration: item.done
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 5,
                                        runSpacing: 3,
                                        children: [
                                          Pill(
                                            item.priority.label,
                                            color: item.priority == Priority.must
                                                ? pal.bad
                                                : item.priority == Priority.should
                                                    ? pal.warn
                                                    : pal.muted,
                                          ),
                                          if (item.source == 'annotation')
                                            Pill('来自批注', color: pal.accentDeep),
                                          if (item.blockId.isNotEmpty &&
                                              p.blockById(item.blockId) != null)
                                            Pill('可跳转', color: pal.ink),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.blockId.isNotEmpty &&
                                    p.blockById(item.blockId) != null &&
                                    onJump != null)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '跳转到对应块',
                                    icon: Icon(Icons.my_location_rounded,
                                        size: 17, color: pal.accentDeep),
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      onJump!(item.blockId);
                                    },
                                  ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: '删除',
                                  icon: Icon(Icons.close_rounded,
                                      size: 17, color: pal.muted),
                                  onPressed: () async {
                                    final ok = await confirmDialog(
                                      context,
                                      title: '删除这条待办？',
                                      message: '删除后可在回收站恢复。',
                                      confirmText: '删除',
                                      danger: true,
                                    );
                                    if (ok) {
                                      state.deletePlanItem(projectId, item.id);
                                    }
                                  },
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
    );
  }
}

// ===========================================================================
// 版本快照面板
// ===========================================================================

Future<void> showSnapshotsPanel(BuildContext context, String projectId) {
  return showAppSheet<void>(
    context,
    title: '版本快照',
    heightFactor: 0.9,
    builder: (ctx) => _SnapshotsPanel(projectId: projectId),
  );
}

class _SnapshotsPanel extends StatelessWidget {
  final String projectId;

  const _SnapshotsPanel({required this.projectId});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(projectId);
    if (p == null) return const EmptyHint(title: '文档不存在');
    final snaps = p.snapshots.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    String triggerLabel(String t) => switch (t) {
          'manual' => '手动',
          'beforeAccept' => '接受提案前',
          'beforeAi' => 'AI 修改前',
          'beforeRefine' => '精修前',
          _ => '自动',
        };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '接受提案、AI 整改、精修前都会自动保存快照；可命名、对比当前、恢复或撤销本轮 AI 修改。自动快照只保留最近 ${state.data.settings.keepRecentSnapshots} 个。',
                style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final t = await promptDialog(context,
                          title: '保存快照', hint: '如：一稿 / 交给老师前');
                      if (t == null) return;
                      state.createSnapshot(projectId, title: t);
                    },
                    icon: const Icon(Icons.camera_roll_outlined, size: 16),
                    label: const Text('保存快照'),
                    style: FilledButton.styleFrom(
                      backgroundColor: pal.accentSoft,
                      foregroundColor: pal.accentDeep,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: p.aiRoundSnapshotId.isEmpty &&
                            !p.snapshots.any((s) =>
                                s.trigger == 'beforeAi' ||
                                s.trigger == 'beforeRefine')
                        ? null
                        : () {
                            state.undoAiRound(projectId);
                            Navigator.of(context).pop();
                          },
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('撤销本轮 AI 修改'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: snaps.isEmpty
              ? const EmptyHint(
                  icon: Icons.history_rounded,
                  title: '还没有快照',
                  subtitle: '接受修订提案前会自动保存快照；也可以随时手动保存一个版本。',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    for (final s in snaps)
                      Container(
                        margin: const EdgeInsets.only(bottom: 9),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: pal.bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: pal.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: pal.card,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Icon(
                                    s.trigger == 'manual'
                                        ? Icons.bookmark_rounded
                                        : Icons.history_rounded,
                                    size: 16,
                                    color: pal.accentDeep,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: pal.text),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${fmtTime(s.createdAt, withYear: true)} · ${triggerLabel(s.trigger)} · ${s.doc.blocks.length} 块 / ${s.doc.outline.length} 大纲项',
                                        style: TextStyle(
                                            fontSize: 11, color: pal.muted),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (s.note.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(s.note,
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: pal.muted,
                                        height: 1.45)),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: [
                                _miniAct(context, '恢复', Icons.restore_rounded,
                                    () async {
                                  final ok = await confirmDialog(
                                    context,
                                    title: '恢复到「${s.title}」？',
                                    message:
                                        '当前正文、大纲、批注会被替换；恢复前会自动保存一个快照，可再恢复回来。待审阅提案若与快照不一致会标记过期。',
                                    confirmText: '恢复',
                                  );
                                  if (!ok) return;
                                  state.restoreSnapshot(projectId, s.id);
                                  if (context.mounted) Navigator.pop(context);
                                }),
                                _miniAct(context, '对比当前', Icons.compare_rounded,
                                    () async {
                                  await showAppSheet<void>(
                                    context,
                                    title: '快照对比：${s.title}',
                                    heightFactor: 0.9,
                                    builder: (_) => _SnapshotCompare(
                                      projectId: projectId,
                                      snapshotId: s.id,
                                    ),
                                  );
                                }),
                                _miniAct(context, '重命名', Icons.edit_outlined,
                                    () async {
                                  final t = await promptDialog(context,
                                      title: '重命名快照', initial: s.title);
                                  if (t != null && t.trim().isNotEmpty) {
                                    state.renameSnapshot(projectId, s.id, t.trim());
                                  }
                                }),
                                _miniAct(context, '删除', Icons.delete_outline_rounded,
                                    () async {
                                  final ok = await confirmDialog(
                                    context,
                                    title: '删除快照「${s.title}」？',
                                    message:
                                        '删除后仅可从回收站恢复；彻底删除后不可恢复。建议至少保留最近几个版本。',
                                    confirmText: '删除',
                                    danger: true,
                                  );
                                  if (ok) state.deleteSnapshot(projectId, s.id);
                                }, danger: true),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _miniAct(BuildContext context, String label, IconData icon,
      VoidCallback onTap, {bool danger = false}) {
    final pal = context.pal;
    final c = danger ? pal.bad : pal.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: danger ? pal.bad.withValues(alpha: .07) : pal.card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: danger ? pal.bad.withValues(alpha: .3) : pal.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 3),
            Text(label,
                style: TextStyle(
                    fontSize: 11.5, color: c, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _SnapshotCompare extends StatelessWidget {
  final String projectId;
  final String snapshotId;

  const _SnapshotCompare({
    required this.projectId,
    required this.snapshotId,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(projectId);
    final snap = p?.snapshotById(snapshotId);
    if (p == null || snap == null) return const EmptyHint(title: '快照不存在');
    final entries = <Widget>[];
    final snapBlocks = {for (final b in snap.doc.blocks) b.id: b};
    final curBlocks = {for (final b in p.blocks) b.id: b};
    var changed = 0;
    for (final b in p.sortedBlocks()) {
      final old = snapBlocks[b.id];
      if (old == null) {
        changed++;
        entries.add(_diffCard(context, '新增块', [DiffSegment(b.text, inserted: true)]));
      } else if (old.text != b.text) {
        changed++;
        entries.add(_diffCard(context, '修改块', null,
            original: old.text, revised: b.text));
      }
    }
    for (final b in snap.doc.blocks) {
      if (!curBlocks.containsKey(b.id)) {
        changed++;
        entries.add(_diffCard(context, '已删除块', [DiffSegment(b.text, deleted: true)]));
      }
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
      children: [
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: pal.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '快照「${snap.title}」：${snap.doc.blocks.length} 块 · 当前：${p.blocks.length} 块 · 共 $changed 处不同',
            style: TextStyle(
                fontSize: 12.5,
                color: pal.accentDeep,
                fontWeight: FontWeight.w600,
                height: 1.45),
          ),
        ),
        const SizedBox(height: 10),
        if (changed == 0)
          const EmptyHint(
            icon: Icons.check_circle_outline_rounded,
            title: '与当前版本一致',
            subtitle: '这个快照之后没有文字变化。',
          )
        else
          ...entries,
      ],
    );
  }

  Widget _diffCard(BuildContext context, String label, List<DiffSegment>? segs,
      {String? original, String? revised}) {
    final pal = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pill(label, color: pal.ink),
          const SizedBox(height: 8),
          if (segs != null)
            SelectableText.rich(
              TextSpan(
                style: TextStyle(fontSize: 14, height: 1.7, color: pal.text),
                children: [
                  for (final s in segs)
                    TextSpan(
                      text: s.text,
                      style: s.deleted
                          ? TextStyle(
                              color: pal.bad,
                              decoration: TextDecoration.lineThrough)
                          : s.inserted
                              ? TextStyle(
                                  color: pal.good,
                                  decoration: TextDecoration.underline)
                              : null,
                    ),
                ],
              ),
            )
          else
            InlineDiffView(
              original: original ?? '',
              revised: revised ?? '',
              showLegend: false,
            ),
        ],
      ),
    );
  }
}

// ===========================================================================
// 记忆摘要面板
// ===========================================================================

Future<void> showMemoriesPanel(BuildContext context, String projectId) {
  return showAppSheet<void>(
    context,
    title: '长文记忆 / 摘要缓存',
    heightFactor: 0.88,
    builder: (ctx) => _MemoriesPanel(projectId: projectId),
  );
}

class _MemoriesPanel extends StatelessWidget {
  final String projectId;

  const _MemoriesPanel({required this.projectId});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(projectId);
    if (p == null) return const EmptyHint(title: '文档不存在');
    String kindLabel(String k) => switch (k) {
          'chapter' => '章节',
          'character' => '人物',
          'argument' => '立意',
          _ => k,
        };
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '送 AI 时只带相关摘要 + 当前块，避免整篇反复送模型；摘要可在上方「上下文范围」里一键关闭。刷新会重建自动摘要，手写摘要会保留。',
                style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => state.refreshMemories(projectId),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('刷新自动摘要'),
                    style: FilledButton.styleFrom(
                      backgroundColor: pal.accentSoft,
                      foregroundColor: pal.accentDeep,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final title = await promptDialog(context,
                          title: '新增摘要', hint: '标题，如：人物关系 / 我的立意');
                      if (title == null || title.trim().isEmpty) return;
                      final content = await promptContentDialog(context,
                          title: '摘要内容', hint: '写给 AI 看的关键信息');
                      if (content == null || content.trim().isEmpty) return;
                      state.addMemory(projectId,
                          title: title.trim(), content: content.trim());
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('手写'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: p.memories.isEmpty
              ? const EmptyHint(
                  icon: Icons.psychology_alt_outlined,
                  title: '还没有摘要',
                  subtitle: '点「刷新自动摘要」按章节 / 人物 / 立意生成，或手写一条；也可以直接编辑、删除。',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    for (final m in p.memories)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: pal.bg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: pal.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Pill(kindLabel(m.kind), color: pal.ink),
                                const SizedBox(width: 5),
                                if (!m.auto) Pill('手写', color: pal.accentDeep),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    m.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: pal.text),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: '编辑',
                                  icon: Icon(Icons.edit_outlined,
                                      size: 16, color: pal.muted),
                                  onPressed: () async {
                                    final t = await promptContentDialog(
                                      context,
                                      title: '编辑摘要：${m.title}',
                                      initial: m.content,
                                      minLines: 2,
                                      maxLines: 6,
                                    );
                                    if (t != null) {
                                      state.updateMemory(projectId, m.id,
                                          content: t);
                                    }
                                  },
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: '删除',
                                  icon: Icon(Icons.close_rounded,
                                      size: 16, color: pal.muted),
                                  onPressed: () async {
                                    final ok = await confirmDialog(
                                      context,
                                      title: '删除该摘要？',
                                      message: '删除后可在回收站恢复；自动摘要刷新时可能重新生成。',
                                      confirmText: '删除',
                                      danger: true,
                                    );
                                    if (ok) {
                                      state.deleteMemory(projectId, m.id);
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(m.content,
                                style: TextStyle(
                                    fontSize: 12.5,
                                    color: pal.text,
                                    height: 1.55)),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ===========================================================================
// 素材面板
// ===========================================================================

Future<void> showMaterialsPanel(
  BuildContext context,
  String projectId, {
  void Function(String blockId)? onJump,
}) {
  return showAppSheet<void>(
    context,
    title: '素材与引用',
    heightFactor: 0.92,
    builder: (ctx) => _MaterialsPanel(projectId: projectId, onJump: onJump),
  );
}

class _MaterialsPanel extends StatefulWidget {
  final String projectId;
  final void Function(String blockId)? onJump;

  const _MaterialsPanel({required this.projectId, this.onJump});

  @override
  State<_MaterialsPanel> createState() => _MaterialsPanelState();
}

class _MaterialsPanelState extends State<_MaterialsPanel> {
  String _cat = 'all';

  Future<void> _add(BuildContext context, AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _MaterialDialog(projectId: widget.projectId),
    );
    if (ok == true && mounted) showSnack(context, '素材已保存');
  }

  Future<void> _clip(BuildContext context, AppState state) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final title = await promptDialog(context,
        title: '剪藏 / 网页摘录', hint: '素材标题，如：关于坚持的名言');
    if (title == null || title.trim().isEmpty) return;
    final raw = await promptContentDialog(context,
        title: '粘贴网页或片段',
        hint: '可直接粘贴带 HTML 标签的片段，会自动清洗格式',
        minLines: 4,
        maxLines: 10);
    if (raw == null || raw.trim().isEmpty) return;
    final cleaned = cleanClippedHtml(raw);
    if (cleaned.isEmpty) {
      if (mounted) showSnack(context, '清洗后没有可用内容');
      return;
    }
    state.addMaterial(
      widget.projectId,
      category: 'case',
      title: title.trim(),
      content: cleaned,
      source: '剪藏',
      verified: false,
    );
    if (mounted) showSnack(context, '已清洗并加入素材库（默认待核实）');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const EmptyHint(title: '文档不存在');
    final mats = p.materials.where((m) => _cat == 'all' || m.category == _cat).toList();
    final pendingCites =
        p.citations.where((c) => c.status == 'pending').toList();

    return Column(
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final f in const [
                ('all', '全部'),
                ('poem', '古诗'),
                ('quote', '名言'),
                ('case', '案例'),
                ('data', '数据'),
                ('image', '图片'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _cat == f.$1,
                    onSelected: (_) => setState(() => _cat = f.$1),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              const SizedBox(width: 4),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 16, color: pal.accentDeep),
                label: const Text('添加素材'),
                onPressed: () => _add(context, state),
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: Icon(Icons.content_paste_rounded,
                    size: 15, color: pal.accentDeep),
                label: const Text('剪藏'),
                onPressed: () => _clip(context, state),
              ),
            ],
          ),
        ),
        if (pendingCites.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: pal.warn.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.warn.withValues(alpha: .3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('引用溯源：${pendingCites.length} 处引用待核实',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pal.warn)),
                const SizedBox(height: 4),
                for (final c in pendingCites)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '《${c.title}》${c.source.isEmpty ? '（缺来源）' : ' · ${c.source}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: pal.warn),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () =>
                            state.setCitationVerified(widget.projectId, c.id, true),
                        child: const Text('标记已核实',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        Expanded(
          child: mats.isEmpty
              ? EmptyHint(
                  icon: Icons.collections_bookmark_outlined,
                  title: '素材库还是空的',
                  subtitle: '古诗、名言、案例、数据、图片都可以放进来；插入前会先预览全文、来源与适配理由，插入后自动加来源标签并标记「待核实 / 已核实」。',
                  action: FilledButton.icon(
                    onPressed: () => _add(context, state),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('添加第一条素材'),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    for (final m in mats)
                      Container(
                        margin: const EdgeInsets.only(bottom: 9),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: pal.bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: pal.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Pill(materialCategoryLabel(m.category),
                                    color: pal.ink),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    m.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: pal.text),
                                  ),
                                ),
                                Pill(
                                  m.verified ? '已核实' : '待核实',
                                  color: m.verified ? pal.good : pal.warn,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              excerpt(m.content, 70),
                              style: TextStyle(
                                  fontSize: 12.5, color: pal.text, height: 1.55),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '来源：${m.source.isEmpty ? '未填写' : m.source}${m.note.isEmpty ? '' : ' · ${m.note}'}',
                              style: TextStyle(fontSize: 11, color: pal.muted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: [
                                _chip(context, '预览并插入', Icons.add_circle_outline_rounded,
                                    () async {
                                  final b = await showDialog<Block?>(
                                    context: context,
                                    builder: (_) => _MaterialPreviewDialog(
                                      projectId: widget.projectId,
                                      materialId: m.id,
                                    ),
                                  );
                                  if (b != null && mounted) {
                                    Navigator.of(context).pop();
                                    widget.onJump?.call(b.id);
                                  }
                                }, primary: true),
                                _chip(context, 'AI 适配', Icons.auto_awesome_outlined,
                                    () async {
                                  final r = await state.askMaterialFit(
                                      widget.projectId, m.id);
                                  if (!mounted) return;
                                  if (r != null) {
                                    await showDialog<void>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: Text('素材适配：${m.title}'),
                                        content: Text(r,
                                            style: TextStyle(
                                                fontSize: 13.5,
                                                height: 1.6,
                                                color: ctx.pal.text)),
                                        actions: [
                                          FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx),
                                            child: const Text('知道了'),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                }),
                                _chip(context, '删除', Icons.delete_outline_rounded,
                                    () async {
                                  final ok = await confirmDialog(
                                    context,
                                    title: '删除素材「${m.title}」？',
                                    message: '已插入正文的引用不会自动删除；素材会移入回收站。',
                                    confirmText: '删除',
                                    danger: true,
                                  );
                                  if (ok) {
                                    state.deleteMaterial(widget.projectId, m.id);
                                  }
                                }, danger: true),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _chip(BuildContext context, String label, IconData icon,
      VoidCallback onTap, {bool danger = false, bool primary = false}) {
    final pal = context.pal;
    final c = danger ? pal.bad : (primary ? pal.accentDeep : pal.ink);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: primary
              ? pal.accentSoft
              : (danger ? pal.bad.withValues(alpha: .07) : pal.card),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: danger
                  ? pal.bad.withValues(alpha: .3)
                  : (primary ? pal.accent.withValues(alpha: .4) : pal.line)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 3),
            Text(label,
                style: TextStyle(
                    fontSize: 11.5, color: c, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _MaterialDialog extends StatefulWidget {
  final String projectId;

  const _MaterialDialog({required this.projectId});

  @override
  State<_MaterialDialog> createState() => _MaterialDialogState();
}

class _MaterialDialogState extends State<_MaterialDialog> {
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _source = TextEditingController();
  final _note = TextEditingController();
  String _cat = 'case';
  bool _verified = true;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _source.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AlertDialog(
      title: const Text('添加素材'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in const ['poem', 'quote', 'case', 'data', 'image'])
                    ChoiceChip(
                      label: Text(materialCategoryLabel(c)),
                      selected: _cat == c,
                      onSelected: (_) => setState(() => _cat = c),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: '标题'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _content,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: '内容',
                  hintText: '古诗写正文；名言写句子；案例/数据写完整事实',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _source,
                decoration: const InputDecoration(
                  labelText: '来源（古诗/名言/数据必填）',
                  hintText: '如：《论语》· 孔子 / 某报道 2024',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  hintText: '适合哪类话题、怎么用',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('来源已核实', style: TextStyle(fontSize: 13.5, color: pal.text)),
                subtitle: Text('不核实也行，插入后会标「待核实」',
                    style: TextStyle(fontSize: 11.5, color: pal.muted)),
                value: _verified,
                onChanged: (v) => setState(() => _verified = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('取消', style: TextStyle(color: pal.muted)),
        ),
        FilledButton(
          onPressed: () {
            if (_title.text.trim().isEmpty) {
              showSnack(context, '请填写素材标题');
              return;
            }
            context.read<AppState>().addMaterial(
                  widget.projectId,
                  category: _cat,
                  title: _title.text.trim(),
                  content: _content.text.trim(),
                  source: _source.text.trim(),
                  note: _note.text.trim(),
                  verified: _verified,
                );
            Navigator.pop(context, true);
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _MaterialPreviewDialog extends StatelessWidget {
  final String projectId;
  final String materialId;

  const _MaterialPreviewDialog({
    required this.projectId,
    required this.materialId,
  });

  String _fitReason(Project p, MaterialItem m) {
    final topic = p.requirement.topic.trim();
    final text = '${m.title} ${m.content} ${m.note}';
    final reasons = <String>[];
    if (topic.isNotEmpty && text.contains(topic)) {
      reasons.add('与题目「$topic」直接相关');
    }
    if (p.requirement.genre.contains('议论') && (m.category == 'case' || m.category == 'data' || m.category == 'quote')) {
      reasons.add('议论文可用作论据/道理论证');
    }
    if (p.requirement.genre.contains('记叙') && m.category == 'poem') {
      reasons.add('记叙文引用古诗可增加文采');
    }
    if (m.source.trim().isEmpty) {
      reasons.add('缺少来源，插入后会标记为待核实');
    } else if (!m.verified) {
      reasons.add('来源尚未核实，请自行确认准确性');
    }
    if (reasons.isEmpty) reasons.add('可作为素材备选，请结合上下文判断是否贴切');
    return reasons.join('；');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(projectId);
    final list = p?.materials.where((m) => m.id == materialId).toList() ?? [];
    if (p == null || list.isEmpty) {
      return AlertDialog(
        title: const Text('素材不存在'),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        ],
      );
    }
    final m = list.first;
    return AlertDialog(
      title: Text('预览素材：${m.title}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 5,
                children: [
                  Pill(materialCategoryLabel(m.category), color: pal.ink),
                  Pill(m.verified ? '来源已核实' : '待核实',
                      color: m.verified ? pal.good : pal.warn),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                m.content.isEmpty ? m.title : m.content,
                style: TextStyle(fontSize: 14, height: 1.7, color: pal.text),
              ),
              const SizedBox(height: 10),
              Text('来源：${m.source.isEmpty ? '未填写' : m.source}',
                  style: TextStyle(fontSize: 12.5, color: pal.muted)),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: pal.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('适配理由（自动判断，仅供参考）',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: pal.accentDeep)),
                    const SizedBox(height: 3),
                    Text(_fitReason(p, m),
                        style: TextStyle(
                            fontSize: 12.5,
                            color: pal.accentDeep,
                            height: 1.55)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('取消', style: TextStyle(color: pal.muted)),
        ),
        FilledButton.icon(
          onPressed: () {
            final b = state.insertMaterial(projectId, materialId);
            Navigator.pop(context, b);
          },
          icon: const Icon(Icons.add_rounded, size: 17),
          label: const Text('插入到正文末尾'),
        ),
      ],
    );
  }
}

// ===========================================================================
// 灵感箱
// ===========================================================================

Future<void> showInspirationsPanel(BuildContext context, String projectId) {
  return showAppSheet<void>(
    context,
    title: '灵感箱',
    heightFactor: 0.82,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final p = state.projectById(projectId);
      if (p == null) return const EmptyHint(title: '文档不存在');
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: TextField(
              decoration: InputDecoration(
                hintText: '随手记下一个想法、例子或句子，回车保存…',
                isDense: true,
                suffixIcon: Icon(Icons.add_rounded, color: pal.accentDeep),
              ),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) state.addInspiration(projectId, v.trim());
              },
            ),
          ),
          Expanded(
            child: p.inspirations.isEmpty
                ? const EmptyHint(
                    icon: Icons.lightbulb_outline_rounded,
                    title: '灵感箱是空的',
                    subtitle: '写作中随时记下想法、例子、句子；之后可一键插入正文块。',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    children: [
                      for (final c in p.inspirations)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: pal.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.text,
                                  style: TextStyle(
                                      fontSize: 13.5,
                                      color: pal.text,
                                      height: 1.55)),
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Text(fmtRelative(c.createdAt),
                                      style: TextStyle(
                                          fontSize: 11, color: pal.muted)),
                                  if (c.used) ...[
                                    const SizedBox(width: 6),
                                    Pill('已用', color: pal.good),
                                  ],
                                  const Spacer(),
                                  TextButton.icon(
                                    onPressed: () {
                                      state.insertInspirationAsBlock(projectId, c.id);
                                      Navigator.pop(ctx);
                                      showSnack(context, '已插入为新的正文块');
                                    },
                                    icon: const Icon(Icons.add_rounded, size: 15),
                                    label: const Text('插入正文',
                                        style: TextStyle(fontSize: 12)),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(Icons.close_rounded,
                                        size: 16, color: pal.muted),
                                    onPressed: () =>
                                        state.deleteInspiration(projectId, c.id),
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
      );
    },
  );
}

// ===========================================================================
// 人物卡
// ===========================================================================

Future<void> showCharactersPanel(BuildContext context, String projectId) {
  Future<void> add(BuildContext ctx, AppState state) async {
    final name = await promptDialog(ctx, title: '新增人物卡', hint: '姓名 / 称呼，如：外婆');
    if (name == null || name.trim().isEmpty) return;
    final role = await promptDialog(ctx, title: '身份 / 关系（可留空）', hint: '如：我的外婆');
    final traits = await promptDialog(ctx, title: '性格 / 外貌关键词（可留空）', hint: '如：倔强、手上有裂口');
    final desc = await promptDialog(ctx, title: '相关细节（可留空）', hint: '如：总在厨房留一盏灯');
    state.addCharacter(projectId,
        name: name.trim(),
        role: role ?? '',
        traits: traits ?? '',
        description: desc ?? '');
  }

  return showAppSheet<void>(
    context,
    title: '人物卡',
    heightFactor: 0.82,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final p = state.projectById(projectId);
      if (p == null) return const EmptyHint(title: '文档不存在');
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text('记叙文 / 小说用：人物身份、性格、细节；会进入 AI 上下文（可在「上下文范围」关闭）。',
                      style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45)),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => add(ctx, state),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('新增'),
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.accentSoft,
                    foregroundColor: pal.accentDeep,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: p.characters.isEmpty
                ? const EmptyHint(
                    icon: Icons.people_outline_rounded,
                    title: '还没有人物卡',
                    subtitle: '把主要人物的身份、性格、外貌与关键细节记下来，写人时 AI 更容易写具体、不跑偏。',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    children: [
                      for (final c in p.characters)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: pal.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(c.name,
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: pal.text)),
                                  if (c.role.trim().isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Pill(c.role, color: pal.ink),
                                  ],
                                  const Spacer(),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '插入正文',
                                    icon: Icon(Icons.add_circle_outline_rounded,
                                        size: 17, color: pal.accentDeep),
                                    onPressed: () {
                                      state.insertCharacterAsBlock(projectId, c.id);
                                      Navigator.pop(ctx);
                                    },
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(Icons.close_rounded,
                                        size: 16, color: pal.muted),
                                    onPressed: () =>
                                        state.deleteCharacter(projectId, c.id),
                                  ),
                                ],
                              ),
                              if (c.traits.trim().isNotEmpty)
                                Text('性格/外貌：${c.traits}',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: pal.text,
                                        height: 1.5)),
                              if (c.description.trim().isNotEmpty)
                                Text('细节：${c.description}',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: pal.muted,
                                        height: 1.5)),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

// ===========================================================================
// 时间线
// ===========================================================================

Future<void> showTimelinePanel(BuildContext context, String projectId) {
  Future<void> add(BuildContext ctx, AppState state) async {
    final time = await promptDialog(ctx, title: '时间点（可留空）', hint: '如：去年深秋 / 周六傍晚');
    final title = await promptDialog(ctx, title: '事件标题', hint: '如：外婆冒雨来送伞');
    if (title == null || title.trim().isEmpty) return;
    final desc = await promptDialog(ctx, title: '事件细节（可留空）', hint: '发生了什么、关键细节');
    state.addTimelineEvent(projectId,
        time: time ?? '', title: title.trim(), description: desc ?? '');
  }

  return showAppSheet<void>(
    context,
    title: '事件时间线',
    heightFactor: 0.82,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final p = state.projectById(projectId);
      if (p == null) return const EmptyHint(title: '文档不存在');
      final events = p.timeline.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text('记叙文 / 小说用：按时间理清事件先后与因果，避免前后矛盾。',
                      style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45)),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => add(ctx, state),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('新增事件'),
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.accentSoft,
                    foregroundColor: pal.accentDeep,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: events.isEmpty
                ? const EmptyHint(
                    icon: Icons.timeline_rounded,
                    title: '还没有时间线事件',
                    subtitle: '把关键事件按时间记下来：时间、事件、细节。可一键插入正文。',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    children: [
                      for (var i = 0; i < events.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: pal.line),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Column(
                                children: [
                                  Container(
                                    width: 22,
                                    height: 22,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: pal.accentSoft,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text('${i + 1}',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: pal.accentDeep)),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (events[i].time.trim().isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(right: 6),
                                            child: Pill(events[i].time,
                                                color: pal.ink),
                                          ),
                                        Expanded(
                                          child: Text(
                                            events[i].title,
                                            style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: pal.text),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (events[i].description.trim().isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(events[i].description,
                                            style: TextStyle(
                                                fontSize: 12.5,
                                                color: pal.muted,
                                                height: 1.5)),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: '插入正文',
                                icon: Icon(Icons.add_circle_outline_rounded,
                                    size: 17, color: pal.accentDeep),
                                onPressed: () {
                                  state.insertTimelineAsBlock(
                                      projectId, events[i].id);
                                  Navigator.pop(ctx);
                                },
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(Icons.close_rounded,
                                    size: 16, color: pal.muted),
                                onPressed: () => state.deleteTimelineEvent(
                                    projectId, events[i].id),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

// ===========================================================================
// 变更地图
// ===========================================================================

Future<void> showChangeMapPanel(
  BuildContext context,
  String projectId, {
  void Function(String blockId)? onJump,
}) {
  return showAppSheet<void>(
    context,
    title: '变更地图',
    heightFactor: 0.82,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final p = state.projectById(projectId);
      if (p == null) return const EmptyHint(title: '文档不存在');
      final blocks = p.sortedBlocks();
      final rows = <Widget>[];
      for (var i = 0; i < blocks.length; i++) {
        final b = blocks[i];
        if (b.type == BlockType.image) continue;
        final props = p.proposals
            .where((x) =>
                x.targetBlockId == b.id && x.status == ProposalStatus.pending)
            .toList();
        final anns = p.annotationsFor(b.id)
            .where((a) => a.status == AnnotationStatus.open)
            .toList();
        if (props.isEmpty && anns.isEmpty && !b.isLocked) continue;
        rows.add(InkWell(
          onTap: () {
            Navigator.pop(ctx);
            onJump?.call(b.id);
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: pal.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: pal.cardAlt,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text('${i + 1}',
                      style: TextStyle(fontSize: 11, color: pal.muted)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(excerpt(b.text, 22),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: pal.text)),
                ),
                const SizedBox(width: 6),
                Wrap(
                  spacing: 4,
                  children: [
                    if (b.isLocked) Pill('锁', color: pal.warn, icon: Icons.lock_rounded),
                    if (props.any((x) => x.kind == ProposalKind.deleteBlock))
                      Pill('删 ${props.where((x) => x.kind == ProposalKind.deleteBlock).length}',
                          color: pal.bad),
                    if (props.any((x) => x.kind != ProposalKind.deleteBlock))
                      Pill('改 ${props.where((x) => x.kind != ProposalKind.deleteBlock).length}',
                          color: pal.accent),
                    if (anns.isNotEmpty)
                      Pill('批 ${anns.length}', color: pal.warn),
                  ],
                ),
              ],
            ),
          ),
        ));
      }
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Text('正文右侧细条：每格一个块', style: TextStyle(fontSize: 11.5, color: pal.muted)),
                const Spacer(),
                Pill('锁', color: pal.warn),
                const SizedBox(width: 4),
                Pill('待审阅改动', color: pal.accent),
                const SizedBox(width: 4),
                Pill('删除提案', color: pal.bad),
                const SizedBox(width: 4),
                Pill('批注', color: pal.warn),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const EmptyHint(
                    icon: Icons.map_outlined,
                    title: '没有需要标记的块',
                    subtitle: 'AI 改动、删除提案、批注与锁定块会出现在这里，点击可跳转到对应块。',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                    children: rows,
                  ),
          ),
        ],
      );
    },
  );
}


// ===========================================================================
// 写作工具入口（替代正文底部一排按钮，集中到一个面板）
// ===========================================================================

Future<void> showToolsSheet(
  BuildContext context,
  String projectId, {
  required void Function(String key) onOpen,
  void Function(String blockId)? onJump,
}) {
  return showAppSheet<void>(
    context,
    title: '写作工具',
    heightFactor: 0.7,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final p = state.projectById(projectId);
      if (p == null) return const EmptyHint(title: '文档不存在');
      final undone = p.planItems.where((i) => !i.done).length;
      final items = <({String key, IconData icon, String label, String? badge})>[
        (
          key: 'ann',
          icon: Icons.chat_bubble_outline_rounded,
          label: '批注',
          badge: p.openAnnotations.isEmpty ? null : '${p.openAnnotations.length}'
        ),
        (
          key: 'plan',
          icon: Icons.task_alt_rounded,
          label: '修改计划',
          badge: undone == 0 ? null : '$undone'
        ),
        (
          key: 'snap',
          icon: Icons.history_rounded,
          label: '版本快照',
          badge: p.snapshots.isEmpty ? null : '${p.snapshots.length}'
        ),
        (
          key: 'mem',
          icon: Icons.psychology_alt_outlined,
          label: '记忆摘要',
          badge: p.memories.isEmpty ? null : '${p.memories.length}'
        ),
        (
          key: 'mat',
          icon: Icons.collections_bookmark_outlined,
          label: '素材与引用',
          badge: p.materials.isEmpty ? null : '${p.materials.length}'
        ),
        (
          key: 'ins',
          icon: Icons.lightbulb_outline_rounded,
          label: '灵感箱',
          badge: p.inspirations.isEmpty ? null : '${p.inspirations.length}'
        ),
        (
          key: 'char',
          icon: Icons.people_outline_rounded,
          label: '人物卡',
          badge: p.characters.isEmpty ? null : '${p.characters.length}'
        ),
        (
          key: 'time',
          icon: Icons.timeline_rounded,
          label: '时间线',
          badge: p.timeline.isEmpty ? null : '${p.timeline.length}'
        ),
        (key: 'map', icon: Icons.map_outlined, label: '变更地图', badge: null),
      ];
      final width = MediaQuery.sizeOf(ctx).width;
      final cols = width >= 600 ? 4 : 3;
      return GridView.count(
        crossAxisCount: cols,
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.02,
        children: [
          for (final it in items)
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onOpen(it.key);
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: pal.bg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: pal.line),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: pal.accentSoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(it.icon,
                                  size: 20, color: pal.accentDeep),
                            ),
                            const SizedBox(height: 6),
                            Text(it.label,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: pal.text)),
                          ],
                        ),
                      ),
                      if (it.badge != null)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: pal.accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              it.badge!,
                              style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
