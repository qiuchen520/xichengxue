import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/diff.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/diff_view.dart';

/// 修订提案逐条审阅：差异高亮、块/句/词粒度、接受/拒绝/部分接受/编辑/删除。
class ProposalReviewScreen extends StatefulWidget {
  final String projectId;
  final String proposalId;

  const ProposalReviewScreen({
    super.key,
    required this.projectId,
    required this.proposalId,
  });

  @override
  State<ProposalReviewScreen> createState() => _ProposalReviewScreenState();
}

class _ProposalReviewScreenState extends State<ProposalReviewScreen> {
  late String _currentId;
  bool _showLegend = true;
  DiffGranularity _granularity = DiffGranularity.word;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _currentId = widget.proposalId;
    final prop = context.read<AppState>().proposalById(widget.projectId, _currentId);
    _selectAll(prop);
  }

  void _selectAll(RevisionProposal? prop) {
    _selected
      ..clear()
      ..addAll(prop?.hunks.map((h) => h.id) ?? const <String>[]);
  }

  void _afterProcessed(int previousIndex) {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    final pending = p?.pendingProposals ?? <RevisionProposal>[];
    if (!mounted) return;
    if (pending.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final nextIdx = previousIndex.clamp(0, pending.length - 1);
    final next = pending[nextIdx];
    setState(() {
      _currentId = next.id;
      _selectAll(next);
    });
  }

  void _goStep(int delta) {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final pending = p.pendingProposals;
    if (pending.isEmpty) return;
    var idx = pending.indexWhere((x) => x.id == _currentId);
    if (idx < 0) idx = 0;
    final target = (idx + delta).clamp(0, pending.length - 1);
    if (target == idx && pending[idx].id == _currentId) return;
    final next = pending[target];
    setState(() {
      _currentId = next.id;
      _selectAll(next);
    });
  }

  Future<void> _accept(RevisionProposal prop) async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    final pending = p?.pendingProposals ?? <RevisionProposal>[];
    final idx = pending.indexWhere((x) => x.id == prop.id);
    Set<String>? ids;
    if (prop.kind != ProposalKind.deleteBlock &&
        _granularity != DiffGranularity.block) {
      ids = _selected;
      if (ids.isEmpty) {
        showSnack(context, '还没有勾选任何修改：请至少选一处，或直接点「拒绝」');
        return;
      }
      final all = prop.hunks.map((h) => h.id).toSet();
      if (ids.containsAll(all)) ids = null; // 全选等价于接受全部
    }
    final err = state.applyProposal(widget.projectId, prop.id,
        acceptedHunkIds: ids);
    if (!mounted) return;
    if (err != null) {
      showSnack(context, err);
      return;
    }
    showSnack(context, '已应用修改并保存快照');
    _afterProcessed(idx < 0 ? 0 : idx);
  }

  void _reject(RevisionProposal prop, {String instruction = ''}) {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    final pending = p?.pendingProposals ?? <RevisionProposal>[];
    final idx = pending.indexWhere((x) => x.id == prop.id);
    if (instruction.trim().isEmpty) {
      state.rejectProposal(widget.projectId, prop.id);
      showSnack(context, '已拒绝该提案');
      _afterProcessed(idx < 0 ? 0 : idx);
    } else {
      state.rejectAndRevise(widget.projectId, prop.id, instruction.trim());
      showSnack(context, '已拒绝，并按你的说明重新生成提案…');
      _afterProcessed(idx < 0 ? 0 : idx);
    }
  }

  Future<void> _edit(RevisionProposal prop) async {
    final state = context.read<AppState>();
    final t = await promptContentDialog(
      context,
      title: '编辑提案内容',
      initial: prop.revisedText,
      hint: '直接改 AI 的提案，改完再决定接受/拒绝',
      minLines: 6,
      maxLines: 14,
    );
    if (t == null || t.trim().isEmpty) return;
    state.editProposalText(widget.projectId, prop.id, t);
    final np = state.proposalById(widget.projectId, prop.id);
    if (mounted) {
      setState(() {
        _selectAll(np);
        _granularity = DiffGranularity.word;
      });
      showSnack(context, '提案已更新，差异已重新计算');
    }
  }

  Future<void> _deleteProposal(RevisionProposal prop) async {
    final ok = await confirmDialog(
      context,
      title: '删除这个提案？',
      message: '提案会移入回收站，可在 5 秒内撤销。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok) return;
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    final pending = p?.pendingProposals ?? <RevisionProposal>[];
    final idx = pending.indexWhere((x) => x.id == prop.id);
    state.deleteProposal(widget.projectId, prop.id);
    _afterProcessed(idx < 0 ? 0 : idx);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    final prop = state.proposalById(widget.projectId, _currentId);
    if (p == null || prop == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('审阅提案')),
        body: const EmptyHint(
          icon: Icons.rate_review_outlined,
          title: '提案不存在',
          subtitle: '可能已被处理或删除。',
        ),
      );
    }
    final pending = p.pendingProposals;
    final idx = pending.indexWhere((x) => x.id == prop.id);
    final block = p.blockById(prop.targetBlockId);
    final isDelete = prop.kind == ProposalKind.deleteBlock;
    final isPending = prop.status == ProposalStatus.pending;
    final conflicted = isPending &&
        !isDelete &&
        (block == null || block.text != prop.originalText);
    final locked = isPending && block != null && block.isLocked;
    final anns = prop.annotationId.isEmpty
        ? const <Annotation>[]
        : p.annotations.where((a) => a.id == prop.annotationId).toList();
    final groups = groupHunks(prop.hunks, prop.originalText, _granularity);
    final hunkIds = prop.hunks.map((h) => h.id).toSet();
    final selectedNow = _selected.intersection(hunkIds);

    return Scaffold(
      appBar: AppBar(
        title: Text('审阅提案${pending.isEmpty ? '' : ' ${idx + 1}/${pending.length}'}'),
        actions: [
          IconButton(
            tooltip: '上一处',
            onPressed: pending.length <= 1 ? null : () => _goStep(-1),
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
          ),
          IconButton(
            tooltip: '下一处',
            onPressed: pending.length <= 1 ? null : () => _goStep(1),
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          IconButton(
            tooltip: '删除提案',
            onPressed: () => _deleteProposal(prop),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: PageFrame(maxWidth: 900, child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
              children: [
                Container(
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
                          Pill(prop.kind.label, color: pal.accentDeep, filled: true),
                          const SizedBox(width: 5),
                          Pill(
                            prop.status.label,
                            color: prop.status == ProposalStatus.pending
                                ? pal.ink
                                : (prop.status == ProposalStatus.rejected ||
                                        prop.status == ProposalStatus.expired
                                    ? pal.bad
                                    : pal.good),
                          ),
                          if (prop.aiFlavor) ...[
                            const SizedBox(width: 5),
                            Pill('AI 味较重', color: pal.warn),
                          ],
                          const Spacer(),
                          Text(
                            '置信度 ${(prop.confidence * 100).round()}%',
                            style: TextStyle(fontSize: 11.5, color: pal.muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        prop.title.isEmpty ? prop.kind.label : prop.title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: pal.text,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '目标块：${block == null ? '（已不存在）' : excerpt(block.text, 38)}',
                        style: TextStyle(fontSize: 12, color: pal.muted, height: 1.45),
                      ),
                      if (prop.reason.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('为什么这样改',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: pal.muted)),
                              const SizedBox(height: 3),
                              Text(
                                prop.reason.trim(),
                                style: TextStyle(
                                    fontSize: 13,
                                    color: pal.text,
                                    height: 1.6),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (anns.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: pal.warn.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            '关联批注 [${anns.first.type.label}] ${anns.first.content}',
                            style: TextStyle(
                                fontSize: 12.5, color: pal.warn, height: 1.5),
                          ),
                        ),
                      ],
                      const SizedBox(height: 9),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          StatPill(
                              icon: Icons.bolt_rounded,
                              label: '${prop.tokens} tokens'),
                          StatPill(
                              icon: Icons.savings_outlined,
                              label: fmtUsd(prop.costUsd)),
                          StatPill(
                              icon: Icons.schedule_rounded,
                              label: fmtTime(prop.createdAt)),
                        ],
                      ),
                    ],
                  ),
                ),
                if (conflicted) ...[
                  const SizedBox(height: 10),
                  _banner(
                    context,
                    Icons.warning_amber_rounded,
                    '此块在提案生成后已被修改，提案已不匹配（应用时会标记为过期）。可以点下方「重新生成」基于最新正文再改一次。',
                    pal.warn,
                  ),
                ],
                if (locked) ...[
                  const SizedBox(height: 10),
                  _banner(
                    context,
                    Icons.lock_rounded,
                    '目标块已锁定：解锁后才能应用修改；也可以拒绝或重新生成。',
                    pal.warn,
                  ),
                ],
                if (!isPending) ...[
                  const SizedBox(height: 10),
                  _banner(
                    context,
                    Icons.info_outline_rounded,
                    '这个提案已处理（${prop.status.label}），以下为留档对照；快照面板可恢复或对比历史版本。',
                    pal.muted,
                  ),
                ],
                const SizedBox(height: 12),
                if (isDelete)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: pal.bad.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: pal.bad.withValues(alpha: .35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                size: 16, color: pal.bad),
                            const SizedBox(width: 5),
                            Text('删除提案',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: pal.bad)),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Text(
                          prop.originalText,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.75,
                            color: pal.text,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: pal.bad.withValues(alpha: .7),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '接受后：该块移入回收站（5 秒内可撤销），并自动保存快照；删除前不会改动正文。',
                          style: TextStyle(
                              fontSize: 11.5, color: pal.muted, height: 1.45),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Row(
                    children: [
                      Text('差异对照',
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: pal.text)),
                      const Spacer(),
                      Text('图例',
                          style: TextStyle(fontSize: 11.5, color: pal.muted)),
                      Switch(
                        value: _showLegend,
                        onChanged: (v) => setState(() => _showLegend = v),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  InlineDiffView(
                    original: prop.originalText,
                    revised: prop.revisedText,
                    showLegend: _showLegend,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text('审阅粒度',
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: pal.text)),
                      const Spacer(),
                      Pill(
                        _granularity == DiffGranularity.block
                            ? '整块接受/拒绝'
                            : (_granularity == DiffGranularity.sentence
                                ? '按句勾选'
                                : '按词/字勾选'),
                        color: pal.muted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  SegmentedButton<DiffGranularity>(
                    segments: const [
                      ButtonSegment(
                          value: DiffGranularity.block,
                          label: Text('块级'),
                          icon: Icon(Icons.crop_portrait_rounded, size: 15)),
                      ButtonSegment(
                          value: DiffGranularity.sentence,
                          label: Text('句级'),
                          icon: Icon(Icons.short_text_rounded, size: 15)),
                      ButtonSegment(
                          value: DiffGranularity.word,
                          label: Text('词级'),
                          icon: Icon(Icons.text_fields_rounded, size: 15)),
                    ],
                    selected: {_granularity},
                    onSelectionChanged: (v) =>
                        setState(() => _granularity = v.first),
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      textStyle: WidgetStateProperty.all(
                          const TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_granularity == DiffGranularity.block)
                    Text(
                      '块级：接受会应用整块修改，拒绝则整块保持原样。想只接受其中几处，切到「句级」或「词级」逐项勾选。',
                      style: TextStyle(
                          fontSize: 11.5, color: pal.muted, height: 1.5),
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '共 ${prop.hunks.length} 处修改，已选 ${selectedNow.length} 处。点卡片可勾选/取消；取消的当作拒绝，点「应用所选项」只应用勾选的修改。',
                            style: TextStyle(
                                fontSize: 11.5, color: pal.muted, height: 1.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => setState(() {
                            _selected
                              ..clear()
                              ..addAll(hunkIds);
                          }),
                          child: const Text('全选', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _selected.clear()),
                          child: const Text('全不选',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (final g in groups)
                      _groupCard(context, g, hunkIds, selectedNow),
                  ],
                ],
              ],
            ),
          ),
          if (isPending)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              decoration: BoxDecoration(
                color: pal.card,
                border: Border(top: BorderSide(color: pal.line)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _accept(prop),
                            icon: Icon(
                              isDelete
                                  ? Icons.delete_outline_rounded
                                  : (_granularity == DiffGranularity.block
                                      ? Icons.check_rounded
                                      : Icons.done_all_rounded),
                              size: 18,
                            ),
                            label: Text(
                              isDelete
                                  ? '接受删除'
                                  : (_granularity == DiffGranularity.block
                                      ? '接受全部'
                                      : '应用所选项 (${selectedNow.length})'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _reject(prop),
                            icon: const Icon(Icons.close_rounded, size: 18),
                            label: const Text('拒绝'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 2,
                      children: [
                        TextButton(
                          onPressed: () async {
                            final ins = await promptContentDialog(
                              context,
                              title: '拒绝并说明怎么改',
                              hint: '如：不要加古诗，改成写外婆的动作细节；保持我的原句节奏',
                              minLines: 2,
                              maxLines: 5,
                            );
                            if (ins != null && mounted) {
                              _reject(prop, instruction: ins);
                            }
                          },
                          child: const Text('拒绝并说明',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                        if (!isDelete)
                          TextButton(
                            onPressed: () => _edit(prop),
                            child: const Text('编辑提案',
                                style: TextStyle(fontSize: 12.5)),
                          ),
                        if (!isDelete)
                          TextButton(
                            onPressed: () {
                              final state = context.read<AppState>();
                              final p = state.projectById(widget.projectId);
                              final pending =
                                  p?.pendingProposals ?? <RevisionProposal>[];
                              final idx =
                                  pending.indexWhere((x) => x.id == prop.id);
                              state.regenerateProposal(widget.projectId, prop.id);
                              showSnack(context, '已拒绝旧提案，正在重新生成…');
                              _afterProcessed(idx < 0 ? 0 : idx);
                            },
                            child: const Text('重新生成',
                                style: TextStyle(fontSize: 12.5)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      )),
    );
  }

  Widget _banner(BuildContext context, IconData icon, String text, Color color) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: .35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 12, color: color, height: 1.5)),
          ),
        ],
      ),
    );
  }

  Widget _groupCard(BuildContext context, HunkGroup group, Set<String> hunkIds,
      Set<String> selectedNow) {
    final pal = context.pal;
    final selectedInGroup =
        group.hunks.where((h) => selectedNow.contains(h.id)).toList();
    final allOn = selectedInGroup.length == group.hunks.length;
    final original = group.hunks.map((h) => h.originalText).join();
    final revised = group.hunks.map((h) => h.revisedText).join();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              allOn
                  ? '已选（点击取消）'
                  : (selectedInGroup.isEmpty
                      ? '未选（点击勾选）'
                      : '部分已选 ${selectedInGroup.length}/${group.hunks.length}'),
              style: TextStyle(
                fontSize: 11,
                color: allOn ? pal.accentDeep : pal.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => setState(() {
                if (allOn) {
                  for (final h in group.hunks) {
                    _selected.remove(h.id);
                  }
                } else {
                  for (final h in group.hunks) {
                    _selected.add(h.id);
                  }
                }
              }),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text(allOn ? '取消这组' : '全选这组',
                    style: TextStyle(
                        fontSize: 11,
                        color: pal.accentDeep,
                        fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
        HunkPreview(
          original: original,
          revised: revised,
          selected: selectedInGroup.isNotEmpty,
          onTap: () => setState(() {
            if (allOn) {
              for (final h in group.hunks) {
                _selected.remove(h.id);
              }
            } else {
              for (final h in group.hunks) {
                _selected.add(h.id);
              }
            }
          }),
        ),
      ],
    );
  }
}
