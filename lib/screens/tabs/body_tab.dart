import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/collab.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../ai_chat_screen.dart';
import '../block_editor_sheet.dart';
import '../panels.dart';
import '../proposal_review_screen.dart';

class BodyTab extends StatefulWidget {
  final String projectId;

  const BodyTab({super.key, required this.projectId});

  @override
  State<BodyTab> createState() => _BodyTabState();
}

class _BodyTabState extends State<BodyTab> {
  String? _chapterId;
  bool _multi = false;
  final Set<String> _selected = {};
  final Map<String, GlobalKey> _keys = {};
  final ScrollController _scroll = ScrollController();
  String? _highlight;
  Timer? _highlightTimer;

  /// 正文选区文字（SelectionArea 回调）与选区重建计数（清空选区用）。
  String _selText = '';
  int _selEpoch = 0;
  String _proposalFilter = 'all';

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _jumpTo(String blockId) {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    final b = p?.blockById(blockId);
    setState(() {
      _highlight = blockId;
      if (b != null) _chapterId = b.chapterId;
    });
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 2000), () {
      if (mounted) setState(() => _highlight = null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[blockId]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: 0.18,
        );
      } else if (_scroll.hasClients) {
        _scroll.animateTo(0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut);
      }
    });
  }

  Future<void> _showChapterSheet(Project p) async {
    await showAppSheet<void>(
      context,
      title: '章节管理',
      heightFactor: 0.72,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final st = ctx.read<AppState>();
        final proj = st.projectById(widget.projectId);
        if (proj == null) return const SizedBox.shrink();
        final list = proj.chapters.toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '可重命名、上下移动、删除章节；删除章节会连同其正文块移入回收站（可恢复），至少保留一个章节。',
                      style: TextStyle(fontSize: 11.5, color: ctx.pal.muted, height: 1.45),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final t = await promptDialog(ctx,
                          title: '新增章节', hint: '如：开头 / 正文 / 结尾');
                      if (t != null && t.trim().isNotEmpty) {
                        st.addChapter(widget.projectId, title: t.trim());
                        setSheet(() {});
                      }
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('章节'),
                    style: FilledButton.styleFrom(
                      backgroundColor: ctx.pal.accentSoft,
                      foregroundColor: ctx.pal.accentDeep,
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                children: [
                  for (var i = 0; i < list.length; i++)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                      decoration: BoxDecoration(
                        color: ctx.pal.bg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: ctx.pal.line),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(list[i].title,
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: ctx.pal.text)),
                                Text(
                                  '${proj.blocksOfChapter(list[i].id).length} 个正文块',
                                  style: TextStyle(
                                      fontSize: 11, color: ctx.pal.muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '上移',
                            onPressed: i == 0
                                ? null
                                : () {
                                    st.reorderChapters(
                                        widget.projectId, i, i - 1);
                                    setSheet(() {});
                                  },
                            icon: Icon(Icons.arrow_upward_rounded,
                                size: 17,
                                color: i == 0 ? ctx.pal.line : ctx.pal.muted),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '下移',
                            onPressed: i == list.length - 1
                                ? null
                                : () {
                                    st.reorderChapters(
                                        widget.projectId, i, i + 1);
                                    setSheet(() {});
                                  },
                            icon: Icon(Icons.arrow_downward_rounded,
                                size: 17,
                                color: i == list.length - 1
                                    ? ctx.pal.line
                                    : ctx.pal.muted),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '重命名',
                            onPressed: () async {
                              final t = await promptDialog(ctx,
                                  title: '重命名章节', initial: list[i].title);
                              if (t != null && t.trim().isNotEmpty) {
                                st.renameChapter(
                                    widget.projectId, list[i].id, t.trim());
                                setSheet(() {});
                              }
                            },
                            icon: Icon(Icons.edit_outlined,
                                size: 17, color: ctx.pal.muted),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '删除章节',
                            onPressed: () async {
                              final count =
                                  proj.blocksOfChapter(list[i].id).length;
                              final ok = await confirmDialog(
                                ctx,
                                title: '删除章节「${list[i].title}」？',
                                message:
                                    '该章节含 $count 个正文块，会一起移入回收站，可在 5 秒内撤销或之后恢复。',
                                confirmText: '删除',
                                danger: true,
                              );
                              if (!ok) return;
                              st.deleteChapter(widget.projectId, list[i].id);
                              setSheet(() {});
                            },
                            icon: Icon(Icons.delete_outline_rounded,
                                size: 18, color: ctx.pal.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  void _openPanel(AppState state, String name) {
    switch (name) {
      case 'ann':
        showAnnotationsPanel(context, widget.projectId, onJump: _jumpTo);
        break;
      case 'plan':
        showPlanPanel(context, widget.projectId, onJump: _jumpTo);
        break;
      case 'snap':
        showSnapshotsPanel(context, widget.projectId);
        break;
      case 'mem':
        showMemoriesPanel(context, widget.projectId);
        break;
      case 'mat':
        showMaterialsPanel(context, widget.projectId, onJump: _jumpTo);
        break;
      case 'ins':
        showInspirationsPanel(context, widget.projectId);
        break;
      case 'char':
        showCharactersPanel(context, widget.projectId);
        break;
      case 'time':
        showTimelinePanel(context, widget.projectId);
        break;
      case 'map':
        showChangeMapPanel(context, widget.projectId, onJump: _jumpTo);
        break;
    }
  }

  Future<void> _addBlock(AppState state, Project p, String chapterId,
      {String? afterBlockId}) async {
    final b = state.addBlock(
      widget.projectId,
      chapterId,
      afterBlockId: afterBlockId,
      text: '',
    );
    await showBlockEditorSheet(context, widget.projectId, b.id);
  }

  Future<void> _split(Block b) async {
    final state = context.read<AppState>();
    final mid = b.text.length ~/ 2;
    final input = await promptDialog(
      context,
      title: '拆分这个块',
      initial: '$mid',
      hint: '在第几个字后拆成两块（共 ${b.text.length} 字）',
    );
    if (input == null) return;
    final idx = int.tryParse(input.trim());
    if (idx == null) {
      showSnack(context, '请输入数字');
      return;
    }
    final nb = state.splitBlock(widget.projectId, b.id, idx);
    if (nb != null) showSnack(context, '已拆分为两块');
  }

  Future<void> _proposeDeleteSelected(AppState state) async {
    if (_selected.isEmpty) return;
    final ok = await confirmDialog(
      context,
      title: '为选中的 ${_selected.length} 个块生成删除提案？',
      message: '锁定块会被跳过；接受删除提案后块才会移入回收站。',
      confirmText: '生成删除提案',
    );
    if (!ok) return;
    state.proposeDeleteBlocks(widget.projectId, _selected.toList());
    setState(() {
      _multi = false;
      _selected.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const SizedBox.shrink();
    final chapters = p.chapters.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    if (chapters.isEmpty) {
      return Center(
        child: FilledButton.icon(
          onPressed: () => state.addChapter(widget.projectId, title: '正文'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('创建第一个章节'),
        ),
      );
    }
    String chapterId = _chapterId ?? chapters.first.id;
    if (!chapters.any((c) => c.id == chapterId)) chapterId = chapters.first.id;
    final blocks = p.blocksOfChapter(chapterId);
    final pending = p.pendingProposals;
    final filteredPending = pending.where((x) {
      if (_proposalFilter == 'all') return true;
      return x.kind.name == _proposalFilter;
    }).toList();
    final annOpen = p.openAnnotations.length;
    final taskActive = state.queue.any((j) => j.active && j.projectId == widget.projectId);

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 2),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final ch in chapters)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(ch.title),
                            selected: ch.id == chapterId,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() {
                              _chapterId = ch.id;
                              _selected.clear();
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '新增章节',
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  final t = await promptDialog(context,
                      title: '新增章节', hint: '如：开头 / 正文 / 结尾');
                  if (t != null && t.trim().isNotEmpty) {
                    final ch = state.addChapter(widget.projectId, title: t.trim());
                    setState(() => _chapterId = ch.id);
                  }
                },
                icon: Icon(Icons.add_rounded, size: 20, color: pal.text),
              ),
              IconButton(
                tooltip: '章节管理',
                visualDensity: VisualDensity.compact,
                onPressed: () => _showChapterSheet(p),
                icon: Icon(Icons.tune_rounded, size: 18, color: pal.text),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _pillBtn(
                        context,
                        icon: Icons.auto_fix_high_rounded,
                        label: 'AI 精修',
                        filled: true,
                        onTap: taskActive
                            ? null
                            : () => state.refineProject(widget.projectId),
                      ),
                      const SizedBox(width: 6),
                      _pillBtn(
                        context,
                        icon: Icons.auto_awesome_outlined,
                        label: 'AI 优化',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                AiStudioScreen(projectId: widget.projectId),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _pillBtn(
                        context,
                        icon: Icons.fact_check_outlined,
                        label: '批阅',
                        badge: p.reviews.where((r) => r.pending).isEmpty
                            ? null
                            : '${p.reviews.where((r) => r.pending).length}',
                        onTap: () => showReviewQueueSheet(context, widget.projectId),
                      ),
                      const SizedBox(width: 6),
                      _pillBtn(
                        context,
                        icon: Icons.widgets_outlined,
                        label: '工具',
                        badge: (pending.length +
                                    annOpen +
                                    p.planItems.where((i) => !i.done).length) ==
                                0
                            ? null
                            : '${pending.length + annOpen + p.planItems.where((i) => !i.done).length}',
                        onTap: () => showToolsSheet(
                          context,
                          widget.projectId,
                          onOpen: (key) => _openPanel(state, key),
                          onJump: _jumpTo,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _pillBtn(
                        context,
                        icon: _multi
                            ? Icons.close_rounded
                            : Icons.checklist_rounded,
                        label: _multi ? '退出多选' : '多选',
                        onTap: () => setState(() {
                          _multi = !_multi;
                          if (!_multi) _selected.clear();
                        }),
                      ),
                      if (_multi) ...[
                        const SizedBox(width: 6),
                        _pillBtn(
                          context,
                          icon: Icons.delete_outline_rounded,
                          label: '删除所选 (${_selected.length})',
                          danger: true,
                          onTap: _selected.isEmpty
                              ? null
                              : () => _proposeDeleteSelected(state),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              if (blocks.isEmpty && pending.isEmpty)
                EmptyHint(
                  icon: Icons.edit_note_rounded,
                  title: '「${chapters.firstWhere((c) => c.id == chapterId).title}」还没有正文',
                  subtitle: '可以点下方「新增正文块」手写，也可以先去大纲页「按大纲起草正文」。\nAI 生成或改写的每一处都会先变成修订提案，由你决定接受还是拒绝。',
                  action: Wrap(
                    spacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _addBlock(state, p, chapterId),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('新增正文块'),
                      ),
                      if (p.outline.any((o) => o.checked))
                        OutlinedButton.icon(
                          onPressed: taskActive
                              ? null
                              : () => state.draftBodyAction(widget.projectId),
                          icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                          label: const Text('按大纲起草正文'),
                        ),
                    ],
                  ),
                )
              else
                SelectionArea(
                  key: ValueKey('sel_$_selEpoch'),
                  onSelectionChanged: (content) {
                    final t = content?.plainText ?? '';
                    if (t != _selText) setState(() => _selText = t);
                  },
                  contextMenuBuilder: (ctx, selState) =>
                      _selectionMenu(ctx, selState),
                  child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 4, 34, 26),
                  children: [
                    if (pending.isNotEmpty) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.fromLTRB(11, 9, 11, 4),
                        decoration: BoxDecoration(
                          color: pal.accentSoft.withValues(alpha: .65),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: pal.accent.withValues(alpha: .35)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.rate_review_outlined,
                                    size: 15, color: pal.accentDeep),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    '待审阅修订提案 ${pending.length} 个',
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: pal.accentDeep),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 26),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    textStyle: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  onPressed: () =>
                                      Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ProposalReviewScreen(
                                        projectId: widget.projectId,
                                        proposalId: pending.first.id,
                                      ),
                                    ),
                                  ),
                                  child: const Text('逐个审阅 →'),
                                ),
                              ],
                            ),
                            if (pending.map((x) => x.kind).toSet().length > 1) ...[
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 30,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: [
                                    _filterChip('all', '全部', pending.length),
                                    for (final k in pending.map((x) => x.kind).toSet())
                                      _filterChip(
                                        k.name,
                                        k.label,
                                        pending.where((x) => x.kind == k).length,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 4),
                            for (final prop in filteredPending)
                              _pendingCard(state, p, prop),
                          ],
                        ),
                      ),
                    ],
                    _insertPoint(state, p, chapterId, null),
                    for (var i = 0; i < blocks.length; i++) ...[
                      _blockCard(state, p, blocks[i], i, chapterId),
                      _insertPoint(state, p, chapterId, blocks[i].id),
                    ],
                    if (blocks.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Center(
                          child: TextButton.icon(
                            onPressed: () => _addBlock(state, p, chapterId),
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('新增正文块'),
                          ),
                        ),
                      ),
                  ],
                  ),
                ),
              Positioned(
                right: 3,
                top: 8,
                bottom: 8,
                child: _changeStrip(state, p, blocks),
              ),
              if (_selText.trim().isNotEmpty && !_multi)
                Positioned(
                  left: 8,
                  right: 36,
                  bottom: 8,
                  child: _selectionBar(context, state),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------ 选区浮动条（问 AI / 让 AI 批阅 / 加批注） ------------------------------

  List<Block> _blocksInSelection(Project p) {
    final blocks = blocksForSelection(p.sortedBlocks(), _selText);
    if (blocks.isNotEmpty) return blocks;
    // 选区可能只是零碎片段：退回到当前章节里包含选区片段（或首句）的块。
    final chapters = p.chapters.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final cid = _chapterId ?? (chapters.isNotEmpty ? chapters.first.id : '');
    return blocksForSelection(p.blocksOfChapter(cid), _selText);
  }

  void _clearSelectionState() {
    setState(() {
      _selText = '';
      _selEpoch++;
    });
  }

  Future<void> _askAiFromSelection(BuildContext context, AppState state) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final sel = _selText.trim();
    if (sel.isEmpty) return;
    final ids = _blocksInSelection(p).map((b) => b.id).toList();
    _clearSelectionState();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AiStudioScreen(
        projectId: widget.projectId,
        initialSelectedBlockIds: ids,
        initialText: '请帮我看看这段：「${sel.length > 400 ? '${sel.substring(0, 400)}…' : sel}」\n',
        initialMode: 'suggest',
        initialScope: ids.isNotEmpty ? 'selected' : 'chapter',
      ),
    ));
  }

  Future<void> _reviewFromSelection(BuildContext context, AppState state) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final ids = _blocksInSelection(p).map((b) => b.id).toList();
    _clearSelectionState();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AiStudioScreen(
        projectId: widget.projectId,
        initialSelectedBlockIds: ids,
        initialMode: 'review',
        initialScope: ids.isNotEmpty ? 'selected' : 'chapter',
        autoReview: true,
      ),
    ));
  }

  Future<void> _annotateFromSelection(
      BuildContext context, AppState state) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final sel = _selText.trim();
    if (sel.isEmpty) return;
    final blocks = _blocksInSelection(p);
    final chapters = p.chapters.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final cid = _chapterId ?? (chapters.isNotEmpty ? chapters.first.id : '');
    final fallback = p.blocksOfChapter(cid).where((b) => b.text.trim().isNotEmpty);
    final targetId = blocks.isNotEmpty
        ? blocks.first.id
        : (fallback.isNotEmpty ? fallback.first.id : '');
    if (targetId.isEmpty) {
      showSnack(context, '正文里还没有可批注的块');
      return;
    }
    _clearSelectionState();
    await showAddAnnotationDialog(
      context,
      widget.projectId,
      targetId: targetId,
      quote: sel.length > 300 ? '${sel.substring(0, 300)}…' : sel,
      targetType: 'block',
    );
  }

  /// 选区系统菜单：复制 / 全选 + 问 AI / 让 AI 批阅 / 加批注。
  Widget _selectionMenu(BuildContext context, SelectableRegionState selState) {
    final state = context.read<AppState>();
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: selState.contextMenuAnchors,
      buttonItems: [
        ...selState.contextMenuButtonItems,
        ContextMenuButtonItem(
          label: '问 AI',
          onPressed: () {
            FocusManager.instance.primaryFocus?.unfocus();
            _askAiFromSelection(context, state);
          },
        ),
        ContextMenuButtonItem(
          label: '让 AI 批阅',
          onPressed: () {
            FocusManager.instance.primaryFocus?.unfocus();
            _reviewFromSelection(context, state);
          },
        ),
        ContextMenuButtonItem(
          label: '加批注',
          onPressed: () {
            FocusManager.instance.primaryFocus?.unfocus();
            _annotateFromSelection(context, state);
          },
        ),
      ],
    );
  }

  Widget _selAction(BuildContext context, IconData icon, String label,
      VoidCallback onTap) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 7),
        foregroundColor: Colors.white,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  /// 选区浮动条：问 AI / 让 AI 批阅 / 加批注 / 关闭。
  Widget _selectionBar(BuildContext context, AppState state) {
    final pal = context.pal;
    final len = _selText.trim().length;
    return Material(
      elevation: 6,
      color: pal.ink,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 2, 2),
        child: Wrap(
          spacing: 0,
          runSpacing: 0,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('已选 $len 字',
                style: TextStyle(
                    fontSize: 11, color: pal.onInk.withValues(alpha: .78))),
            const SizedBox(width: 2),
            _selAction(context, Icons.chat_bubble_outline_rounded, '问 AI',
                () => _askAiFromSelection(context, state)),
            _selAction(context, Icons.fact_check_outlined, '让 AI 批阅',
                () => _reviewFromSelection(context, state)),
            _selAction(context, Icons.edit_note_rounded, '加批注',
                () => _annotateFromSelection(context, state)),
            IconButton(
              tooltip: '取消选区',
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              color: pal.onInk,
              onPressed: _clearSelectionState,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pillBtn(
    BuildContext context, {
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool filled = false,
    bool danger = false,
    String? badge,
  }) {
    final pal = context.pal;
    final bg = filled
        ? pal.accent
        : (danger ? pal.bad.withValues(alpha: .08) : pal.card);
    final fg = filled ? Colors.white : (danger ? pal.bad : pal.text);
    final border = filled
        ? pal.accent
        : (danger ? pal.bad.withValues(alpha: .35) : pal.line);
    final disabled = onTap == null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: disabled ? bg.withValues(alpha: .45) : bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w600, color: fg)),
            if (badge != null) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: filled
                      ? Colors.white.withValues(alpha: .25)
                      : pal.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: filled ? Colors.white : pal.accentDeep),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String value, String label, int count) {
    final pal = context.pal;
    final on = _proposalFilter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () => setState(() => _proposalFilter = value),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: on ? pal.accent : pal.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? pal.accent : pal.line),
          ),
          child: Text('$label $count',
              style: TextStyle(
                  fontSize: 11,
                  color: on ? Colors.white : pal.text,
                  fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }

  Widget _pendingCard(AppState state, Project p, RevisionProposal prop) {
    final pal = context.pal;
    final b = p.blockById(prop.targetBlockId);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ProposalReviewScreen(
          projectId: widget.projectId,
          proposalId: prop.id,
        ),
      )),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(9, 7, 4, 7),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: pal.line),
        ),
        child: Row(
          children: [
            Pill(prop.kind.label,
                color: prop.kind == ProposalKind.deleteBlock
                    ? pal.bad
                    : pal.accentDeep),
            if (prop.aiFlavor) ...[
              const SizedBox(width: 4),
              Pill('AI 味较重', color: pal.warn),
            ],
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                prop.title.isEmpty
                    ? (b == null ? '目标块已不存在' : excerpt(b.text, 18))
                    : prop.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.text),
              ),
            ),
            Text('查看 →',
                style: TextStyle(
                    fontSize: 11.5,
                    color: pal.accentDeep,
                    fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  Widget _insertPoint(
      AppState state, Project p, String chapterId, String? afterBlockId) {
    final pal = context.pal;
    return SizedBox(
      height: 22,
      child: Row(
        children: [
          const SizedBox(width: 2),
          Expanded(
              child: Divider(
                  color: pal.line.withValues(alpha: .65), height: 1)),
          Tooltip(
            message: '在此插入块',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () =>
                  _addBlock(state, p, chapterId, afterBlockId: afterBlockId),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Icon(Icons.add_rounded, size: 15, color: pal.muted),
              ),
            ),
          ),
          Expanded(
              child: Divider(
                  color: pal.line.withValues(alpha: .65), height: 1)),
          const SizedBox(width: 2),
        ],
      ),
    );
  }

  Widget _changeStrip(AppState state, Project p, List<Block> blocks) {
    final pal = context.pal;
    final visible = blocks.where((b) => b.type != BlockType.image).toList();
    if (visible.isEmpty) return const SizedBox(width: 10);
    return Container(
      width: 10,
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        color: pal.line.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          for (final b in visible)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _jumpTo(b.id),
                  child: Container(
                    decoration: BoxDecoration(
                      color: _stripColor(p, b),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Color _stripColor(Project p, Block b) {
    final pal = context.pal;
    final props = p.proposals
        .where((x) =>
            x.targetBlockId == b.id && x.status == ProposalStatus.pending)
        .toList();
    final anns = p.annotationsFor(b.id)
        .where((a) => a.status == AnnotationStatus.open)
        .toList();
    if (props.any((x) => x.kind == ProposalKind.deleteBlock)) return pal.bad;
    if (props.isNotEmpty) return pal.accent;
    if (p.reviews.any((r) => r.blockId == b.id && r.pending)) return pal.warn;
    if (anns.isNotEmpty) return pal.warn;
    if (b.isLocked) return pal.ink.withValues(alpha: .55);
    return pal.line;
  }

  Widget _blockCard(
      AppState state, Project p, Block b, int index, String chapterId) {
    final pal = context.pal;
    final anns = p.annotationsFor(b.id);
    final openAnns = anns.where((a) => a.status == AnnotationStatus.open).length;
    final props = p.proposals
        .where((x) =>
            x.targetBlockId == b.id && x.status == ProposalStatus.pending)
        .toList();
    final cites = p.citations.where((c) => c.blockId == b.id).toList();
    final blockReviews = p.reviews
        .where((r) => r.blockId == b.id && r.pending)
        .toList();
    final key = _keys.putIfAbsent(b.id, () => GlobalKey());
    final selected = _selected.contains(b.id);
    final highlight = _highlight == b.id;

    Widget textWidget() {
      final style = TextStyle(
        fontSize: b.type == BlockType.heading ? 19 : 15.5,
        fontFamily: b.type == BlockType.heading || b.type == BlockType.poem
            ? kSerifFont
            : null,
        height: 1.8,
        fontWeight: b.type == BlockType.heading ? FontWeight.w700 : FontWeight.w400,
        color: b.type == BlockType.poem
            ? pal.ink
            : (b.isLocked ? pal.text.withValues(alpha: .82) : pal.text),
      );
      final txt = b.text.trim().isEmpty
          ? '（空块，点按编辑）'
          : (b.type == BlockType.table ? b.text : b.text);
      return Text(
        txt,
        style: b.text.trim().isEmpty
            ? style.copyWith(color: pal.muted, fontSize: 13.5)
            : style,
      );
    }

    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        color: selected
            ? pal.accentSoft.withValues(alpha: .8)
            : (b.isLocked ? pal.cardAlt.withValues(alpha: .65) : pal.card),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: highlight
              ? pal.accent
              : (selected
                  ? pal.accent
                  : (b.isLocked ? pal.warn.withValues(alpha: .45) : pal.line)),
          width: highlight ? 2 : (selected ? 1.6 : 1),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (_multi)
                  Checkbox(
                    value: selected,
                    onChanged: (_) => setState(() {
                      if (selected) {
                        _selected.remove(b.id);
                      } else {
                        _selected.add(b.id);
                      }
                    }),
                    visualDensity: VisualDensity.compact,
                  )
                else
                  _typeIcon(b.type, pal),
                const SizedBox(width: 3),
                Text('${index + 1}',
                    style: TextStyle(fontSize: 10.5, color: pal.muted)),
                const SizedBox(width: 5),
                if (b.tag.trim().isNotEmpty) ...[
                  Pill(b.tag, color: pal.ink),
                  const SizedBox(width: 4),
                ],
                if (b.source == 'ai' || b.source == 'import' || b.source == 'material')
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Pill(
                      b.source == 'ai'
                          ? 'AI 起草'
                          : (b.source == 'import' ? '导入' : '素材'),
                      color: pal.muted,
                    ),
                  ),
                const Spacer(),
                if (blockReviews.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => showReviewQueueSheet(context,
                          widget.projectId,
                          blockId: b.id),
                      child: Pill('批阅 ${blockReviews.length}',
                          color: reviewColor(pal, blockReviews.first.type),
                          icon: Icons.fact_check_outlined),
                    ),
                  ),
                if (openAnns > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: Pill('批注 $openAnns',
                        color: pal.warn,
                        icon: Icons.chat_bubble_outline_rounded),
                  ),
                if (props.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: Pill(
                      props.any((x) => x.kind == ProposalKind.deleteBlock)
                          ? '删除提案'
                          : '待审阅 ${props.length}',
                      color: props.any((x) => x.kind == ProposalKind.deleteBlock)
                          ? pal.bad
                          : pal.accent,
                    ),
                  ),
                if (_multi)
                  const SizedBox.shrink()
                else ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: b.isLocked ? '已锁定（点击解锁）' : '未锁定（点击锁定）',
                    icon: Icon(
                      b.isLocked
                          ? Icons.lock_rounded
                          : Icons.lock_open_rounded,
                      size: 17,
                      color: b.isLocked ? pal.warn : pal.muted,
                    ),
                    onPressed: () =>
                        state.toggleBlockLock(widget.projectId, b.id),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_horiz_rounded,
                        size: 19, color: pal.muted),
                    onSelected: (v) async {
                      switch (v) {
                        case 'edit':
                          await showBlockEditorSheet(
                              context, widget.projectId, b.id);
                          break;
                        case 'ann':
                          await showAddAnnotationDialog(
                            context,
                            widget.projectId,
                            targetId: b.id,
                          );
                          break;
                        case 'suggest':
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AiStudioScreen(
                                projectId: widget.projectId,
                                initialSelectedBlockIds: [b.id],
                              ),
                            ),
                          );
                          break;
                        case 'split':
                          await _split(b);
                          break;
                        case 'merge':
                          final merged = state.mergeBlockWithNext(
                              widget.projectId, b.id);
                          if (merged != null) {
                            showSnack(context, '已与下一块合并');
                          }
                          break;
                        case 'lock':
                          state.toggleBlockLock(widget.projectId, b.id);
                          break;
                        case 'move':
                          if (p.chapters.length > 1) {
                            final target = await showDialog<String>(
                              context: context,
                              builder: (ctx) => SimpleDialog(
                                title: const Text('移动到章节'),
                                children: [
                                  for (final ch in p.chapters)
                                    if (ch.id != b.chapterId)
                                      SimpleDialogOption(
                                        onPressed: () =>
                                            Navigator.pop(ctx, ch.id),
                                        child: Text(ch.title),
                                      ),
                                ],
                              ),
                            );
                            if (target != null) {
                              state.moveBlockToChapter(
                                  widget.projectId, b.id, target);
                              showSnack(context, '已移动章节');
                            }
                          }
                          break;
                        case 'delete':
                          state.proposeDeleteBlock(widget.projectId, b.id);
                          break;
                      }
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(value: 'edit', child: Text('编辑')),
                      const PopupMenuItem(value: 'suggest', child: Text('AI 优化此块')),
                      const PopupMenuItem(value: 'ann', child: Text('加批注')),
                      const PopupMenuItem(value: 'split', child: Text('拆分')),
                      const PopupMenuItem(value: 'merge', child: Text('与下一块合并')),
                      if (p.chapters.length > 1)
                        const PopupMenuItem(value: 'move', child: Text('移动到章节')),
                      PopupMenuItem(
                        value: 'lock',
                        child: Text(b.isLocked ? '解锁' : '锁定'),
                      ),
                      const PopupMenuItem(value: 'delete', child: Text('删除（生成提案）')),
                    ],
                  ),
                ],
              ],
            ),
            InkWell(
              onTap: () {
                if (_multi) {
                  setState(() {
                    if (selected) {
                      _selected.remove(b.id);
                    } else {
                      _selected.add(b.id);
                    }
                  });
                } else {
                  showBlockEditorSheet(context, widget.projectId, b.id);
                }
              },
              onLongPress: _multi
                  ? null
                  : () async {
                      if (b.isLocked) {
                        state.toggleBlockLock(widget.projectId, b.id);
                        return;
                      }
                      await showBlockEditorSheet(context, widget.projectId, b.id);
                    },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
                child: b.type == BlockType.quote
                    ? Container(
                        padding: const EdgeInsets.only(left: 10),
                        decoration: BoxDecoration(
                          border: Border(
                              left: BorderSide(color: pal.accent, width: 3)),
                        ),
                        child: textWidget(),
                      )
                    : b.type == BlockType.image
                        ? Row(
                            children: [
                              Icon(Icons.image_outlined, color: pal.muted),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  b.imagePath.isEmpty
                                      ? (b.text.isEmpty ? '图片块' : b.text)
                                      : '图片块：${b.imagePath}',
                                  style: TextStyle(
                                      fontSize: 13, color: pal.muted),
                                ),
                              ),
                            ],
                          )
                        : textWidget(),
              ),
            ),
            if (blockReviews.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
                child: Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final r in blockReviews.take(2))
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => showReviewQueueSheet(context,
                            widget.projectId,
                            blockId: b.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: reviewColor(pal, r.type)
                                .withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                                color: reviewColor(pal, r.type)
                                    .withValues(alpha: .35)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.fact_check_outlined,
                                  size: 12, color: reviewColor(pal, r.type)),
                              const SizedBox(width: 3),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 210),
                                child: Text(
                                  '${r.typeLabel}：${r.issue.length > 18 ? '${r.issue.substring(0, 18)}…' : r.issue}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: reviewColor(pal, r.type)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (blockReviews.length > 2)
                      InkWell(
                        onTap: () => showReviewQueueSheet(context,
                            widget.projectId,
                            blockId: b.id),
                        child: Text('还有 ${blockReviews.length - 2} 条批阅 →',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: pal.accentDeep)),
                      ),
                  ],
                ),
              ),
            if (cites.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final c in cites)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Pill(
                            c.status == 'verified'
                                ? '引用已核实：${c.source.isEmpty ? c.title : c.source}'
                                : '引用待核实：${c.source.isEmpty ? c.title : c.source}',
                            color: c.status == 'verified' ? pal.good : pal.warn,
                            icon: c.status == 'verified'
                                ? Icons.verified_outlined
                                : Icons.help_outline_rounded,
                          ),
                          InkWell(
                            onTap: () => state.setCitationVerified(
                                widget.projectId, c.id, c.status != 'verified'),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Text(
                                c.status == 'verified' ? '取消核实' : '核实',
                                style: TextStyle(
                                    fontSize: 10.5,
                                    color: pal.accentDeep,
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _typeIcon(BlockType t, AppPalette pal) {
    final icon = switch (t) {
      BlockType.paragraph => Icons.notes_rounded,
      BlockType.heading => Icons.title_rounded,
      BlockType.quote => Icons.format_quote_rounded,
      BlockType.poem => Icons.menu_book_rounded,
      BlockType.list => Icons.format_list_bulleted_rounded,
      BlockType.table => Icons.table_chart_outlined,
      BlockType.image => Icons.image_outlined,
    };
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 1),
      child: Icon(icon, size: 14, color: pal.muted),
    );
  }
}
