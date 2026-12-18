import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class OutlineTab extends StatefulWidget {
  final String projectId;
  final VoidCallback onGoBody;

  const OutlineTab({
    super.key,
    required this.projectId,
    required this.onGoBody,
  });

  @override
  State<OutlineTab> createState() => _OutlineTabState();
}

class _OutlineTabState extends State<OutlineTab> {
  bool _multi = false;
  final Set<String> _selected = {};

  Future<void> _editText(OutlineItem o) async {
    final state = context.read<AppState>();
    final t = await promptContentDialog(
      context,
      title: '编辑大纲项',
      initial: o.text,
      hint: '这一段写什么、怎么安排',
      minLines: 2,
      maxLines: 6,
    );
    if (t != null && t.trim().isNotEmpty) {
      state.updateOutlineItem(widget.projectId, o.id, text: t.trim());
      if (mounted) showSnack(context, '已标记为修改，可点「发送整改」只重生成这一项');
    }
  }

  Future<void> _addItem() async {
    final state = context.read<AppState>();
    final t = await promptDialog(context,
        title: '新增大纲项', hint: '如：开头：由窗台上的绿萝引出回忆');
    if (t != null && t.trim().isNotEmpty) {
      state.addOutlineItem(widget.projectId, text: t.trim());
    }
  }

  Future<void> _editNote(OutlineItem o) async {
    final state = context.read<AppState>();
    final t = await promptContentDialog(
      context,
      title: '对这一段的要求 / 整改意见',
      initial: o.note,
      hint: '如：这段太略，补一个具体细节；或者换一个更贴切的例子',
      minLines: 2,
      maxLines: 5,
    );
    if (t != null) {
      state.updateOutlineItem(widget.projectId, o.id, note: t.trim());
      if (t.trim().isNotEmpty && mounted) {
        showSnack(context, '已记录要求，发送整改时会只重生成带要求/批注的项');
      }
    }
  }

  Future<void> _addAnnotation(OutlineItem o) async {
    final state = context.read<AppState>();
    final result = await showDialog<_AnnInput>(
      context: context,
      builder: (_) => _OutlineAnnotationDialog(),
    );
    if (result == null) return;
    state.addAnnotation(
      widget.projectId,
      targetType: 'outline',
      targetId: o.id,
      content: result.content,
      type: result.type,
    );
    if (mounted) showSnack(context, '已添加批注，发送整改时只重生成带批注的项');
  }

  Future<void> _delete(OutlineItem o) async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final anns = p.annotations.where((a) => a.targetId == o.id).length;
    final ok = await confirmDialog(
      context,
      title: '删除这个大纲项？',
      message:
          '「${excerpt(o.text, 24)}」\n影响：该大纲项有 $anns 条批注、预估 ${o.estimatedWords} 字；相关批注会保留。\n删除后可在 5 秒内撤销，或从回收站恢复。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok) return;
    final id = state.deleteOutlineItem(widget.projectId, o.id);
    if (id != null && mounted) {
      _selected.remove(o.id);
      showUndoSnack(context, state, '已删除大纲项', trashIds: [id]);
    }
  }

  Future<void> _deleteSelected() async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null || _selected.isEmpty) return;
    final anns = p.annotations
        .where((a) => _selected.contains(a.targetId))
        .length;
    final ok = await confirmDialog(
      context,
      title: '批量删除 ${_selected.length} 个大纲项？',
      message: '合计 ${anns} 条批注会保留。删除后可在 5 秒内撤销，或从回收站恢复。',
      confirmText: '删除 ${_selected.length} 项',
      danger: true,
    );
    if (!ok) return;
    final ids = state.batchDeleteOutlineItems(
        widget.projectId, _selected.toList());
    if (mounted) {
      setState(() {
        _selected.clear();
        _multi = false;
      });
      showUndoSnack(context, state, '已批量删除 ${ids.length} 个大纲项', trashIds: ids);
    }
  }

  Future<void> _regen() async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    if (p.outline.isNotEmpty) {
      final ok = await confirmDialog(
        context,
        title: '重新生成整份大纲？',
        message: '会替换现有 ${p.outline.length} 个大纲项（生成前自动保存快照，可恢复或撤销）。若只想改其中几项，请用「发送整改」。',
        confirmText: '重新生成',
      );
      if (!ok) return;
    }
    state.generateOutline(widget.projectId);
  }

  Future<void> _draftBody() async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final checked = p.outline.where((o) => o.checked && o.text.trim().isNotEmpty).length;
    if (checked == 0) {
      showSnack(context, '请先勾选至少一个大纲项');
      return;
    }
    if (p.blocks.isNotEmpty) {
      final ok = await confirmDialog(
        context,
        title: '按大纲起草正文？',
        message: '会在现有正文后追加约 $checked 组新块（不会覆盖已有正文）；起草前自动保存快照。',
        confirmText: '开始起草',
      );
      if (!ok) return;
    }
    state.setOutlineConfirmed(widget.projectId, true);
    state.draftBodyAction(widget.projectId);
    widget.onGoBody();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const SizedBox.shrink();
    final items = p.sortedOutline();
    final totalEst = p.outlineWordCount;
    final targets = items
        .where((o) =>
            o.edited ||
            o.note.trim().isNotEmpty ||
            p.annotationsFor(o.id).any((a) => a.status == AnnotationStatus.open))
        .toList();
    final taskActive = state.queue.any((j) =>
        j.active &&
        j.projectId == widget.projectId &&
        (j.task == AiTask.outlineGenerate ||
            j.task == AiTask.outlineRevise ||
            j.task == AiTask.bodyDraft));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text('大纲审阅',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: pal.text)),
                              const SizedBox(width: 6),
                              Pill('${items.length} 项', color: pal.muted),
                              if (p.outlineConfirmed) ...[
                                const SizedBox(width: 4),
                                Pill('已确认', color: pal.good, icon: Icons.check_rounded),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '预估总字数 $totalEst 字 / 目标 ${p.requirement.wordCount} 字 · 改动或批注过的 ${targets.length} 项',
                            style: TextStyle(fontSize: 11.5, color: pal.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _multi ? '退出多选' : '多选',
                      onPressed: () => setState(() {
                        _multi = !_multi;
                        if (!_multi) _selected.clear();
                      }),
                      icon: Icon(
                        _multi
                            ? Icons.close_rounded
                            : Icons.checklist_rounded,
                        color: _multi ? pal.accentDeep : pal.muted,
                      ),
                    ),
                  ],
                ),
                if (totalEst > 0) ...[
                  const SizedBox(height: 9),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 8,
                      child: Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            if (items[i].estimatedWords > 0)
                              Expanded(
                                flex: items[i].estimatedWords,
                                child: Container(
                                  margin: const EdgeInsets.only(right: 1.5),
                                  color: i.isEven
                                      ? pal.accent
                                      : pal.accent.withValues(alpha: .45),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (_multi)
                  Row(
                    children: [
                      Text('已选 ${_selected.length} 项',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: pal.accentDeep,
                              fontWeight: FontWeight.w600)),
                      const Spacer(),
                      OutlinedButton.icon(
                        onPressed:
                            _selected.isEmpty ? null : _deleteSelected,
                        icon: const Icon(Icons.delete_outline_rounded, size: 16),
                        label: Text('删除所选 (${_selected.length})'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: pal.bad,
                          side: BorderSide(color: pal.bad.withValues(alpha: .4)),
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    ],
                  )
                else
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      FilledButton.icon(
                        onPressed: taskActive ? null : _regen,
                        icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                        label: Text(items.isEmpty ? 'AI 生成大纲' : '重新生成大纲'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: taskActive || targets.isEmpty
                            ? null
                            : () => state.reviseOutlineAction(widget.projectId),
                        icon: const Icon(Icons.autorenew_rounded, size: 16),
                        label: Text('发送整改 (${targets.length})'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: taskActive || items.isEmpty ? null : _draftBody,
                        icon: const Icon(Icons.edit_note_rounded, size: 17),
                        label: const Text('按大纲起草正文'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? EmptyStateOutline(
                  onGenerate: _regen,
                  onAdd: _addItem,
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                  buildDefaultDragHandles: false,
                  itemCount: items.length + 1,
                  onReorder: (oldIndex, newIndex) {
                    if (oldIndex >= items.length) return;
                    var target = newIndex;
                    if (target > oldIndex) target -= 1;
                    state.reorderOutline(widget.projectId, oldIndex, target);
                  },
                  proxyDecorator: (child, index, animation) => Material(
                    color: Colors.transparent,
                    elevation: 0,
                    child: child,
                  ),
                  itemBuilder: (ctx, index) {
                    if (index == items.length) {
                      return Padding(
                        key: const ValueKey('add-outline-item'),
                        padding: const EdgeInsets.only(top: 4, bottom: 10),
                        child: Center(
                          child: OutlinedButton.icon(
                            onPressed: _addItem,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('新增大纲项'),
                          ),
                        ),
                      );
                    }
                    final o = items[index];
                    return _itemCard(state, p, o, index, items);
                  },
                ),
        ),
      ],
    );
  }

  Widget _itemCard(AppState state, Project p, OutlineItem o, int index,
      List<OutlineItem> items) {
    final pal = context.pal;
    final anns = p.annotationsFor(o.id);
    final openAnns = anns.where((a) => a.status == AnnotationStatus.open).length;
    final isSelected = _selected.contains(o.id);
    return Container(
      key: ValueKey(o.id),
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: isSelected ? pal.accentSoft.withValues(alpha: .7) : pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: o.aiChanged
              ? pal.good.withValues(alpha: .5)
              : (isSelected ? pal.accent : pal.line),
          width: o.aiChanged || isSelected ? 1.4 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_multi)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 2, 8),
                      child: Icon(Icons.drag_indicator_rounded,
                          size: 20, color: pal.muted),
                    ),
                  ),
                Checkbox(
                  value: _multi ? isSelected : o.checked,
                  onChanged: (_) {
                    if (_multi) {
                      setState(() {
                        if (isSelected) {
                          _selected.remove(o.id);
                        } else {
                          _selected.add(o.id);
                        }
                      });
                    } else {
                      state.toggleOutlineChecked(widget.projectId, o.id);
                    }
                  },
                  visualDensity: VisualDensity.compact,
                ),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      if (_multi) {
                        setState(() {
                          if (isSelected) {
                            _selected.remove(o.id);
                          } else {
                            _selected.add(o.id);
                          }
                        });
                      } else {
                        _editText(o);
                      }
                    },
                    onLongPress: _multi ? null : () => _itemMenu(o),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${index + 1}. ${o.text}',
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.5,
                              fontWeight: o.checked
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                              color: o.checked
                                  ? pal.text
                                  : pal.muted,
                              decoration: o.checked
                                  ? null
                                  : TextDecoration.lineThrough,
                            ),
                          ),
                          if (o.note.trim().isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: pal.warn.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.edit_note_rounded,
                                      size: 14, color: pal.warn),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      '要求：${o.note.trim()}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: pal.warn,
                                          height: 1.45),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              if (o.estimatedWords > 0)
                                Pill('约 ${o.estimatedWords} 字',
                                    color: pal.muted),
                              if (o.edited)
                                Pill('已修改',
                                    color: pal.accent,
                                    icon: Icons.edit_outlined),
                              if (o.aiChanged)
                                Pill('AI 已整改',
                                    color: pal.good,
                                    icon: Icons.auto_awesome_rounded),
                              if (anns.isNotEmpty)
                                Pill('批注 ${anns.length}',
                                    color: pal.warn,
                                    icon: Icons.chat_bubble_outline),
                              if (openAnns > 0)
                                Pill('待处理 $openAnns', color: pal.accentDeep),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!_multi)
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert_rounded,
                        size: 19, color: pal.muted),
                    onSelected: (v) {
                      if (v == 'edit') _editText(o);
                      if (v == 'note') _editNote(o);
                      if (v == 'ann') _addAnnotation(o);
                      if (v == 'delete') _delete(o);
                    },
                    itemBuilder: (ctx) => const [
                      PopupMenuItem(value: 'edit', child: Text('编辑文字')),
                      PopupMenuItem(value: 'note', child: Text('加要求 / 整改意见')),
                      PopupMenuItem(value: 'ann', child: Text('加批注')),
                      PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
              ],
            ),
            if (anns.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(44, 0, 8, 2),
                child: Column(
                  children: [
                    for (final a in anns)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Pill(a.type.label,
                                color: a.status == AnnotationStatus.open
                                    ? (a.type == AnnotationType.mustFix
                                        ? pal.bad
                                        : pal.warn)
                                    : pal.good),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                a.content,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: a.status == AnnotationStatus.open
                                        ? pal.text
                                        : pal.muted,
                                    height: 1.45),
                              ),
                            ),
                            InkWell(
                              onTap: () => state.setAnnotationStatus(
                                  widget.projectId,
                                  a.id,
                                  a.status == AnnotationStatus.open
                                      ? AnnotationStatus.resolved
                                      : AnnotationStatus.open),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(
                                  a.status == AnnotationStatus.open
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.undo_rounded,
                                  size: 16,
                                  color: pal.muted,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () async {
                                final ok = await confirmDialog(
                                  context,
                                  title: '删除这条批注？',
                                  message: '删除后可在回收站恢复。',
                                  confirmText: '删除',
                                  danger: true,
                                );
                                if (ok) {
                                  final id = state.deleteAnnotation(
                                      widget.projectId, a.id);
                                  if (id != null && context.mounted) {
                                    showUndoSnack(context, state, '已删除批注',
                                        trashIds: [id]);
                                  }
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(Icons.close_rounded,
                                    size: 15, color: pal.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _itemMenu(OutlineItem o) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('编辑文字'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('加要求 / 整改意见'),
              onTap: () => Navigator.pop(ctx, 'note'),
            ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              title: const Text('加批注'),
              onTap: () => Navigator.pop(ctx, 'ann'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('删除'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || v == null) return;
    if (v == 'edit') await _editText(o);
    if (v == 'note') await _editNote(o);
    if (v == 'ann') await _addAnnotation(o);
    if (v == 'delete') await _delete(o);
  }
}

class EmptyStateOutline extends StatelessWidget {
  final VoidCallback onGenerate;
  final VoidCallback onAdd;

  const EmptyStateOutline({
    super.key,
    required this.onGenerate,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return EmptyHint(
      icon: Icons.auto_awesome_outlined,
      title: '还没有大纲',
      subtitle: 'AI 会根据题目、年级、文体与已选 Skill 生成 4-8 个大纲项（只给骨架，不写正文）；\n你也可以一项一项手写。生成后可以增删、勾选、拖拽、改字、批注，再只对改动项发送整改。',
      action: Wrap(
        spacing: 10,
        children: [
          FilledButton.icon(
            onPressed: onGenerate,
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: const Text('AI 生成大纲'),
          ),
          OutlinedButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('手写第一项'),
          ),
        ],
      ),
    );
  }
}

class _AnnInput {
  final AnnotationType type;
  final String content;

  _AnnInput(this.type, this.content);
}

class _OutlineAnnotationDialog extends StatefulWidget {
  @override
  State<_OutlineAnnotationDialog> createState() =>
      _OutlineAnnotationDialogState();
}

class _OutlineAnnotationDialogState extends State<_OutlineAnnotationDialog> {
  final _ctrl = TextEditingController();
  AnnotationType _type = AnnotationType.suggestion;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AlertDialog(
      title: const Text('给这一项加批注'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in AnnotationType.values)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: _type == t,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _ctrl,
              autofocus: true,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: '如：这段太略，补一个具体细节；或：换成我自己的经历',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('取消', style: TextStyle(color: pal.muted)),
        ),
        FilledButton(
          onPressed: () {
            final t = _ctrl.text.trim();
            if (t.isEmpty) return;
            Navigator.pop(context, _AnnInput(_type, t));
          },
          child: const Text('添加批注'),
        ),
      ],
    );
  }
}
