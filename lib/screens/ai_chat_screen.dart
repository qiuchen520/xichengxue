import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'proposal_review_screen.dart';

// ===========================================================================
// AI 优化工作台：左边（或上方）作文勾选，右边（或下方）和 AI 聊 + 让它改
// ===========================================================================

class AiStudioScreen extends StatefulWidget {
  final String projectId;
  final List<String> initialSelectedBlockIds;

  const AiStudioScreen({
    super.key,
    required this.projectId,
    this.initialSelectedBlockIds = const [],
  });

  @override
  State<AiStudioScreen> createState() => _AiStudioScreenState();
}

class _AiStudioScreenState extends State<AiStudioScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final Set<String> _selected = {};
  late String _scope;
  bool _essayCollapsed = false;
  int _lastCount = -1;
  bool _lastBusy = false;

  static const _quick = [
    '这篇作文最需要改哪里？',
    '帮我把勾选的段落写得更具体、更有画面感',
    '这几段语气太像大人写的，改回我的年级口吻',
    '结尾怎么收才不空、不喊口号？',
  ];

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p != null) {
      for (final id in widget.initialSelectedBlockIds) {
        final b = p.blockById(id);
        if (b != null && _editable(b)) _selected.add(id);
      }
    }
    _scope = _selected.isNotEmpty ? 'selected' : 'chapter';
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _editable(Block b) =>
      !b.isLocked &&
      b.text.trim().isNotEmpty &&
      b.type != BlockType.image &&
      b.type != BlockType.table;

  String _chapterId(Project p) => p.contextScope.chapterId.isNotEmpty
      ? p.contextScope.chapterId
      : (p.chapters.isNotEmpty ? p.chapters.first.id : '');

  List<Block> _targets(AppState state, Project p) => state.suggestTargets(
        widget.projectId,
        scope: _scope,
        chapterId: _chapterId(p),
        blockIds: _selected.toList(),
      );

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _toggle(String blockId) {
    setState(() {
      if (_selected.contains(blockId)) {
        _selected.remove(blockId);
      } else {
        _selected.add(blockId);
      }
    });
  }

  void _selectAll(AppState state, Project p) {
    setState(() {
      _selected
        ..clear()
        ..addAll(p.sortedBlocks().where(_editable).map((b) => b.id));
      _scope = 'selected';
    });
  }

  void _clearSelection() {
    setState(() {
      _selected.clear();
      if (_scope == 'selected') _scope = 'chapter';
    });
  }

  TaskQueueItem? _activeJob(AppState state) {
    for (final j in state.queue) {
      if (j.active &&
          j.projectId == widget.projectId &&
          (j.task == AiTask.chat || j.task == AiTask.suggestRevise)) {
        return j;
      }
    }
    return null;
  }

  TaskQueueItem? _failedJob(AppState state) {
    for (final j in state.queue) {
      if (j.projectId == widget.projectId &&
          (j.task == AiTask.chat || j.task == AiTask.suggestRevise) &&
          j.status == QueueStatus.failed) {
        return j;
      }
    }
    return null;
  }

  void _send(AppState state, String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    if (_activeJob(state) != null) {
      showSnack(context, 'AI 还在处理，稍等一下或点停止');
      return;
    }
    _ctrl.clear();
    state.sendChatMessage(
      widget.projectId,
      text,
      selectedBlockIds: _scope == 'selected' ? _selected.toList() : const [],
    );
    _scrollToBottom();
  }

  Future<void> _applySuggestion(AppState state, String suggestion) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final s = suggestion.trim();
    if (s.isEmpty) return;
    final targets = _targets(state, p);
    if (targets.isEmpty) {
      showSnack(
        context,
        _scope == 'selected'
            ? '先勾选至少一个可修改的块（锁定块、空块会跳过）'
            : '这个范围里没有可修改的块',
      );
      return;
    }
    showSnack(
      context,
      '已提交：按这条建议修改 ${targets.length} 个块，完成后在「待审阅修订提案」里逐条查看',
    );
    await state.suggestReviseAction(
      widget.projectId,
      s,
      scope: _scope,
      chapterId: _chapterId(p),
      blockIds: _selected.toList(),
    );
  }

  Future<void> _pickModel(BuildContext context, AppState state, Project p) async {
    final models = state.data.models
        .where((m) => m.enabled && !m.hidden)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    await showAppSheet<void>(
      context,
      title: '切换模型',
      heightFactor: 0.75,
      builder: (ctx) {
        final pal = ctx.pal;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
          children: [
            Text(
              '这里只影响 AI 对话与「按建议修改」；其它任务仍按「任务路由」里的设置执行。带「推理」标签的模型更适合深度思考。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            _modelTile(
              ctx,
              title: '自动选择（按任务路由）',
              subtitle: '质量优先 / 成本优先 / 自动由「任务路由」决定，失败自动切备用',
              selected: p.chatModelKey.isEmpty,
              onTap: () {
                state.setChatOptions(widget.projectId, modelKey: '');
                Navigator.pop(ctx);
              },
            ),
            if (models.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text('还没有启用的模型：请先到「模型管理」启用或拉取模型。',
                    style: TextStyle(fontSize: 12.5, color: pal.muted)),
              )
            else
              for (final m in models)
                _modelTile(
                  ctx,
                  title: '${state.providerById(m.providerId)?.name ?? m.providerId} / ${m.displayName.isEmpty ? m.id : m.displayName}',
                  subtitle: '${m.id}${m.capabilities.contains('reasoning') ? ' · 推理' : ''}${m.capabilities.contains('longContext') ? ' · 长上下文' : ''}${m.source == 'manual' ? ' · 手动添加' : ''}',
                  selected: p.chatModelKey == m.key,
                  onTap: () {
                    state.setChatOptions(widget.projectId, modelKey: m.key);
                    Navigator.pop(ctx);
                  },
                ),
          ],
        );
      },
    );
  }

  Widget _modelTile(
    BuildContext ctx, {
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final pal = ctx.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        margin: const EdgeInsets.only(bottom: 7),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected ? pal.accentSoft : pal.bg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
              color: selected ? pal.accent.withValues(alpha: .55) : pal.line),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 19,
              color: selected ? pal.accentDeep : pal.muted,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: pal.text)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11, color: pal.muted, height: 1.35)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('AI 优化')),
        body: const EmptyHint(
          icon: Icons.auto_awesome_outlined,
          title: '文档不存在',
          subtitle: '可以回到首页重新打开。',
        ),
      );
    }
    // 清理已不存在的块选择
    _selected.removeWhere((id) => p.blockById(id) == null);

    final msgs = p.chatHistory;
    final active = _activeJob(state);
    final failed = _failedJob(state);
    final busy = active != null;
    if (msgs.length != _lastCount || busy != _lastBusy) {
      _lastCount = msgs.length;
      _lastBusy = busy;
      _scrollToBottom();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 优化'),
        actions: [
          IconButton(
            tooltip: '清空对话',
            onPressed: msgs.isEmpty
                ? null
                : () async {
                    final ok = await confirmDialog(
                      context,
                      title: '清空对话记录？',
                      message: '只清空聊天记录，不会影响正文、批注与提案。',
                      confirmText: '清空',
                      danger: true,
                    );
                    if (ok) state.clearChat(widget.projectId);
                  },
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;
        if (wide) {
          return Row(
            children: [
              Expanded(flex: 5, child: _essayPane(context, state, p)),
              VerticalDivider(width: 1, thickness: 1, color: pal.line),
              Expanded(flex: 6, child: _aiPane(context, state, p, failed)),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(
              height: _essayCollapsed
                  ? 46
                  : (c.maxHeight * 0.36).clamp(180.0, 330.0),
              child: _essayPane(context, state, p, collapsible: true),
            ),
            Divider(height: 1, thickness: 1, color: pal.line),
            Expanded(child: _aiPane(context, state, p, failed)),
          ],
        );
      }),
    );
  }

  // ------------------------------ 左侧：作文勾选 ------------------------------

  Widget _essayPane(BuildContext context, AppState state, Project p,
      {bool collapsible = false}) {
    final pal = context.pal;
    final chapters = p.chapters.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final editableCount = p.sortedBlocks().where(_editable).length;
    final selectedCount = p
        .sortedBlocks()
        .where((b) => _selected.contains(b.id) && _editable(b))
        .length;
    final pending = p.pendingProposals.length;

    final children = <Widget>[];
    if (chapters.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.all(16),
        child: Text('还没有正文。可以回到正文页手写，或先按大纲起草。',
            style: TextStyle(fontSize: 12.5, color: pal.muted)),
      ));
    }
    for (final ch in chapters) {
      final blocks = p
          .blocksOfChapter(ch.id)
          .where((b) => b.type != BlockType.image)
          .toList();
      if (blocks.isEmpty) continue;
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
        child: Row(
          children: [
            Text(ch.title,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .6,
                    color: pal.muted)),
            const SizedBox(width: 6),
            Expanded(child: Divider(color: pal.line, height: 1)),
          ],
        ),
      ));
      for (final b in blocks) {
        children.add(_blockTile(context, state, p, b));
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 14,
                decoration: BoxDecoration(
                  color: pal.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text('作文',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const SizedBox(width: 6),
              Pill('已勾选 $selectedCount / $editableCount',
                  color: selectedCount > 0 ? pal.accentDeep : pal.muted,
                  filled: selectedCount > 0),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: editableCount == 0 ? null : () => _selectAll(state, p),
                child: const Text('全选', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: _selected.isEmpty ? null : _clearSelection,
                child: const Text('清空', style: TextStyle(fontSize: 12)),
              ),
              if (collapsible)
                IconButton(
                  tooltip: _essayCollapsed ? '展开作文' : '收起作文',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      setState(() => _essayCollapsed = !_essayCollapsed),
                  icon: Icon(
                    _essayCollapsed
                        ? Icons.expand_more_rounded
                        : Icons.expand_less_rounded,
                    size: 20,
                    color: pal.muted,
                  ),
                ),
            ],
          ),
        ),
        if (!_essayCollapsed)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
            child: Row(
              children: [
                Icon(Icons.touch_app_outlined, size: 12, color: pal.muted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '点段落勾选（划重点），AI 只改勾选的块；锁定 / 空块 / 表格会跳过。',
                    style: TextStyle(fontSize: 10.5, color: pal.muted),
                  ),
                ),
              ],
            ),
          ),
        if (pending > 0 && !_essayCollapsed)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ProposalReviewScreen(
                  projectId: widget.projectId,
                  proposalId: p.pendingProposals.first.id,
                ),
              )),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: pal.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.rate_review_outlined,
                        size: 14, color: pal.accentDeep),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text('待审阅修订提案 $pending 个',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: pal.accentDeep)),
                    ),
                    Text('逐个审阅 →',
                        style: TextStyle(
                            fontSize: 11.5,
                            color: pal.accentDeep,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
            children: children,
          ),
        ),
      ],
    );
  }

  Widget _blockTile(BuildContext context, AppState state, Project p, Block b) {
    final pal = context.pal;
    final editable = _editable(b);
    final selected = _selected.contains(b.id) && editable;
    final all = p.sortedBlocks();
    final idx = all.indexOf(b) + 1;
    final pending = p
        .proposals
        .where((x) => x.targetBlockId == b.id && x.status == ProposalStatus.pending)
        .length;
    String? disabledHint;
    if (b.isLocked) {
      disabledHint = '该块已锁定，解锁后才能让 AI 修改';
    } else if (b.text.trim().isEmpty) {
      disabledHint = '空块不能在这里修改';
    } else if (b.type == BlockType.table || b.type == BlockType.image) {
      disabledHint = '表格 / 图片块不支持在这里按建议修改';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: editable
              ? () => _toggle(b.id)
              : () => showSnack(context, disabledHint ?? '这个块不能在这里修改'),
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 8, 10, 9),
            decoration: BoxDecoration(
              color: selected
                  ? pal.accentSoft.withValues(alpha: .8)
                  : pal.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? pal.accent.withValues(alpha: .65)
                    : pal.line,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : (editable
                            ? Icons.radio_button_unchecked_rounded
                            : (b.isLocked
                                ? Icons.lock_outline_rounded
                                : Icons.block_rounded)),
                    size: 17,
                    color: selected
                        ? pal.accentDeep
                        : (editable ? pal.muted : pal.warn),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('$idx',
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.muted)),
                          const SizedBox(width: 5),
                          if (b.tag.trim().isNotEmpty) ...[
                            Pill(b.tag, color: pal.ink),
                            const SizedBox(width: 4),
                          ],
                          if (b.isLocked) Pill('已锁定', color: pal.warn),
                          const Spacer(),
                          if (pending > 0)
                            Pill('待审阅 $pending',
                                color: pal.accentDeep,
                                icon: Icons.rate_review_outlined),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        b.text.trim().isEmpty ? '（空块）' : b.text.trim(),
                        maxLines: selected ? 8 : 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: b.type == BlockType.heading ? 15 : 13,
                          height: 1.65,
                          fontWeight: b.type == BlockType.heading
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: editable ? pal.text : pal.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------ 右侧：AI 对话与修改 ------------------------------

  Widget _aiPane(
      BuildContext context, AppState state, Project p, TaskQueueItem? failed) {
    final pal = context.pal;
    final msgs = p.chatHistory;
    final active = _activeJob(state);
    final busy = active != null;
    final draft = state.chatDraft(widget.projectId);
    final showTyping = busy && draft == null;
    final targets = _targets(state, p);
    final pending = p.pendingProposals.length;
    final scopeLabel = _scope == 'selected'
        ? '勾选块'
        : (_scope == 'chapter' ? '当前章节' : '全文');
    final modelLabel = p.chatModelKey.isEmpty
        ? '自动选模型'
        : (state.modelByKey(p.chatModelKey)?.id ?? p.chatModelKey);

    return Column(
      children: [
        // 选项条：模型 / 深度思考 / 待审阅
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _pickModel(context, state, p),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: pal.bg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: pal.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.memory_rounded, size: 14, color: pal.ink),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Text(
                          modelLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              color: pal.text,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.expand_more_rounded,
                          size: 15, color: pal.muted),
                    ],
                  ),
                ),
              ),
              FilterChip(
                label: const Text('深度思考'),
                avatar: Icon(
                  Icons.psychology_alt_outlined,
                  size: 15,
                  color: p.chatDeepThink ? pal.accentDeep : pal.muted,
                ),
                selected: p.chatDeepThink,
                visualDensity: VisualDensity.compact,
                onSelected: (v) {
                  state.setChatOptions(widget.projectId, deepThink: v);
                  showSnack(
                    context,
                    v
                        ? '已开启深度思考：优先用推理模型，并会显示思考过程（若服务商返回）'
                        : '已关闭深度思考',
                  );
                },
              ),
              if (pending > 0)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ProposalReviewScreen(
                      projectId: widget.projectId,
                      proposalId: p.pendingProposals.first.id,
                    ),
                  )),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: pal.accentSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.rate_review_outlined,
                            size: 13, color: pal.accentDeep),
                        const SizedBox(width: 4),
                        Text('待审阅 $pending',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: pal.accentDeep)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: msgs.isEmpty && !busy
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                  children: [
                    EmptyHint(
                      icon: Icons.auto_awesome_outlined,
                      title: '边勾选、边聊、边让它改',
                      subtitle: '在${'作文'}里点段落划重点，再跟 AI 说想怎么改：\n「发送」只是聊写法；点魔法棒或消息下的按钮，它才会按建议生成修订提案（不直接改原文）。',
                      action: null,
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final q in _quick)
                          ActionChip(
                            label: Text(q, style: const TextStyle(fontSize: 12)),
                            onPressed: () => _send(state, q),
                          ),
                      ],
                    ),
                  ],
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  itemCount:
                      msgs.length + (draft != null ? 1 : 0) + (showTyping ? 1 : 0),
                  itemBuilder: (ctx, i) {
                    if (i < msgs.length) {
                      return _bubble(context, state, p, msgs[i]);
                    }
                    if (draft != null) {
                      return _bubble(context, state, p, draft,
                          streamingDraft: true);
                    }
                    return _typing(context, active);
                  },
                ),
        ),
        if (failed != null && !busy)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            decoration: BoxDecoration(
              color: pal.bad.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.bad.withValues(alpha: .3)),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 15, color: pal.bad),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'AI 请求失败：${failed.error}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 11.5, color: pal.bad, height: 1.4),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => state.retryTask(failed.id),
                  child: const Text('重试', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        // 输入区
        Container(
          decoration: BoxDecoration(
            color: pal.card,
            border: Border(top: BorderSide(color: pal.line)),
          ),
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: [
                          ButtonSegment(
                            value: 'selected',
                            label: Text('勾选块 ${_selected.length}'),
                          ),
                          const ButtonSegment(value: 'chapter', label: Text('当前章节')),
                          const ButtonSegment(value: 'full', label: Text('全文')),
                        ],
                        selected: {_scope},
                        onSelectionChanged: (v) =>
                            setState(() => _scope = v.first),
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          textStyle: WidgetStateProperty.all(
                              const TextStyle(fontSize: 11.5)),
                          padding: WidgetStateProperty.all(
                              const EdgeInsets.symmetric(horizontal: 6)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      targets.isEmpty
                          ? Icons.warning_amber_rounded
                          : Icons.center_focus_strong_rounded,
                      size: 13,
                      color: targets.isEmpty ? pal.warn : pal.muted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        targets.isEmpty
                            ? (_scope == 'selected'
                                ? '先在上方点段落勾选要改的块'
                                : '这个范围里没有可修改的块（锁定 / 空块会跳过）')
                            : '将处理 $scopeLabel 的 ${targets.length} 个块；锁定块跳过，接受前自动快照',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 10.5,
                            color: targets.isEmpty ? pal.warn : pal.muted,
                            height: 1.35),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (v) => _send(state, v),
                        decoration: InputDecoration(
                          hintText: _scope == 'selected' && _selected.isNotEmpty
                              ? '和 AI 聊勾选的块，或写一条修改建议…'
                              : '和 AI 聊写法，或写一条修改建议…',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    if (busy)
                      IconButton.filled(
                        tooltip: '停止',
                        onPressed: () => state.cancelTask(active.id),
                        icon: const Icon(Icons.stop_rounded, size: 20),
                        style: IconButton.styleFrom(
                          backgroundColor: pal.ink,
                          foregroundColor: pal.onInk,
                        ),
                      )
                    else ...[
                      IconButton(
                        tooltip: '发送（只聊天，不改正文）',
                        onPressed: () => _send(state, _ctrl.text),
                        icon: Icon(Icons.send_rounded,
                            size: 19, color: pal.accentDeep),
                        style: IconButton.styleFrom(
                          backgroundColor: pal.accentSoft,
                          foregroundColor: pal.accentDeep,
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        tooltip: '让 AI 按输入的建议修改所选块（生成提案）',
                        onPressed: () {
                          final text = _ctrl.text.trim();
                          if (text.isEmpty) {
                            showSnack(context, '先输入一条修改建议，再点魔法棒');
                            return;
                          }
                          _ctrl.clear();
                          _applySuggestion(state, text);
                        },
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 19),
                        style: IconButton.styleFrom(
                          backgroundColor: pal.accent,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '纸飞机 = 聊天 / 讨论；魔法棒 = 按输入内容直接改所选块；也可以点自己消息下的「按这条建议修改」。',
                    style: TextStyle(fontSize: 10, color: pal.muted, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _typing(BuildContext context, TaskQueueItem? active) {
    final pal = context.pal;
    final isSuggest = active?.task == AiTask.suggestRevise;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      child: Row(
        children: [
          SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2, color: pal.accent),
          ),
          const SizedBox(width: 8),
          Text(
            isSuggest ? 'AI 正在按建议修改正文块，生成修订提案…' : 'AI 正在思考…',
            style: TextStyle(fontSize: 12, color: pal.muted),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSnack(context, '已复制回复内容');
  }

  Widget _bubble(
      BuildContext context, AppState state, Project p, ChatMessage m,
      {bool streamingDraft = false}) {
    final pal = context.pal;
    final isUser = m.role == 'user';
    if (isUser) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              constraints: const BoxConstraints(maxWidth: 560),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: pal.ink,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(14),
                  topRight: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                  bottomRight: Radius.circular(4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.selectedBlockIds.isNotEmpty || m.deepThink)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 3,
                        children: [
                          if (m.selectedBlockIds.isNotEmpty)
                            Pill('勾选 ${m.selectedBlockIds.length} 块',
                                color: pal.gold, icon: Icons.checklist_rounded),
                          if (m.deepThink)
                            Pill('深度思考',
                                color: pal.gold,
                                icon: Icons.psychology_alt_outlined),
                        ],
                      ),
                    ),
                  SelectableText(
                    m.content,
                    style: TextStyle(
                        fontSize: 13.5, height: 1.65, color: pal.onInk),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton.icon(
                    onPressed: () => _applySuggestion(state, m.content),
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                    label: Text(
                      '按这条建议修改（${_scope == 'selected' ? '勾选块' : (_scope == 'chapter' ? '当前章节' : '全文')}）',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    // AI 回复
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 640),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(14),
                topRight: Radius.circular(14),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(14),
              ),
              border: Border.all(color: pal.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        size: 12, color: pal.accentDeep),
                    const SizedBox(width: 4),
                    Text('AI',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: pal.accentDeep)),
                    if (m.deepThink) ...[
                      const SizedBox(width: 5),
                      Pill('深度思考', color: pal.warn),
                    ],
                    const Spacer(),
                    InkWell(
                      onTap: () => _copy(m.content),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(Icons.copy_rounded,
                            size: 13, color: pal.muted),
                      ),
                    ),
                  ],
                ),
                if (m.reasoning.trim().isNotEmpty) ...[
                  const SizedBox(height: 5),
                  _ReasoningBlock(text: m.reasoning.trim()),
                ],
                const SizedBox(height: 4),
                if (streamingDraft && m.content.isEmpty && m.reasoning.isEmpty)
                  Row(
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: pal.accent),
                      ),
                      const SizedBox(width: 7),
                      Text('AI 正在思考…',
                          style: TextStyle(fontSize: 12, color: pal.muted)),
                    ],
                  )
                else
                  SelectableText(
                    streamingDraft ? '${m.content}▍' : m.content,
                    style: TextStyle(
                        fontSize: 13.5, height: 1.65, color: pal.text),
                  ),
                if (m.modelId.isNotEmpty || m.tokens > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (m.modelId.isNotEmpty) m.modelId,
                      if (m.tokens > 0) '${m.tokens} tokens',
                      if (m.costUsd > 0) fmtUsd(m.costUsd),
                    ].join(' · '),
                    style: TextStyle(fontSize: 10, color: pal.muted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// AI 回复里的「深度思考过程」折叠块。
class _ReasoningBlock extends StatefulWidget {
  final String text;

  const _ReasoningBlock({required this.text});

  @override
  State<_ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<_ReasoningBlock> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                children: [
                  Icon(Icons.psychology_alt_outlined,
                      size: 13, color: pal.warn),
                  const SizedBox(width: 4),
                  Text('思考过程',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: pal.warn)),
                  const Spacer(),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                    color: pal.muted,
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: SelectableText(
                widget.text,
                style: TextStyle(
                    fontSize: 11.5, height: 1.55, color: pal.muted),
              ),
            ),
        ],
      ),
    );
  }
}


/// 通用模型选择器：返回选中的 modelKey（'' 表示自动）；取消返回 null。
Future<String?> showModelPicker(
  BuildContext context, {
  required String currentKey,
  String title = '选择模型',
}) async {
  final state = context.read<AppState>();
  final models = state.data.models
      .where((m) => m.enabled && !m.hidden)
      .toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return showAppSheet<String>(
    context,
    title: title,
    heightFactor: 0.75,
    builder: (ctx) {
      final pal = ctx.pal;
      Widget tile(String t, String sub, bool selected, String value) {
        return InkWell(
          onTap: () => Navigator.pop(ctx, value),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: selected ? pal.accentSoft : pal.bg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                  color:
                      selected ? pal.accent.withValues(alpha: .55) : pal.line),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 19,
                  color: selected ? pal.accentDeep : pal.muted,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.text)),
                      const SizedBox(height: 2),
                      Text(sub,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: pal.muted, height: 1.35)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
        children: [
          Text('只影响本次技能参数 / 块编辑发出的 AI 请求；其它任务仍按「任务路由」执行。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45)),
          const SizedBox(height: 8),
          tile('自动选择（按任务路由）', '由任务路由与成本/质量优先模式决定', currentKey.isEmpty, ''),
          if (models.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text('还没有启用的模型：请先到「模型管理」启用或拉取模型。',
                  style: TextStyle(fontSize: 12.5, color: pal.muted)),
            )
          else
            for (final m in models)
              tile(
                '${state.providerById(m.providerId)?.name ?? m.providerId} / ${m.displayName.isEmpty ? m.id : m.displayName}',
                '${m.id}${m.capabilities.contains('reasoning') ? ' · 推理' : ''}${m.capabilities.contains('longContext') ? ' · 长上下文' : ''}',
                currentKey == m.key,
                m.key,
              ),
        ],
      );
    },
  );
}
