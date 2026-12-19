import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/collab.dart';
import '../services/save_file.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/diff_view.dart';
import 'proposal_review_screen.dart';

// ===========================================================================
// AI 文档操作台：左（上）作文 + 右（下）对话面板
// 对话是文档操作台：模式切换 / 双向绑定 / 提案卡 / 批阅请求 / 问题卡 / 工具可见
// ===========================================================================

/// 批阅类型对应的颜色。
Color reviewColor(AppPalette pal, String type) => switch (type) {
      'typo' => pal.bad,
      'logic' => pal.accentDeep,
      'citation' => pal.warn,
      'tone' => pal.gold,
      _ => pal.muted,
    };

class _QuickCmd {
  final String cmd;
  final String mode;
  final String body;
  final IconData icon;
  const _QuickCmd(this.cmd, this.mode, this.body, this.icon);
}

const _commands = <_QuickCmd>[
  _QuickCmd('/改这段', 'edit', '把这段改写得更具体、更有画面感，保持原意和我的口吻。',
      Icons.edit_note_rounded),
  _QuickCmd('/加古诗', 'suggest',
      '在合适的位置加入一句贴合主题的古诗，并写明作者与篇名；不要编造，如果不适合加入就说明原因。',
      Icons.menu_book_rounded),
  _QuickCmd('/评价', 'chat', '评价一下这篇作文的优点和最需要改的地方，暂时不要改正文。',
      Icons.rate_review_outlined),
  _QuickCmd('/精修', 'edit', '精修当前范围：删冗余、改病句、让表达更准确生动，保持原意。',
      Icons.auto_fix_high_rounded),
  _QuickCmd('/批阅', 'review', '批阅当前范围：找出错别字、逻辑、引用、口吻问题，并给出修改建议。',
      Icons.fact_check_outlined),
];

class AiStudioScreen extends StatefulWidget {
  final String projectId;
  final List<String> initialSelectedBlockIds;
  final String? initialText;
  final String? initialMode;
  final String? initialScope;
  final bool autoReview;

  const AiStudioScreen({
    super.key,
    required this.projectId,
    this.initialSelectedBlockIds = const [],
    this.initialText,
    this.initialMode,
    this.initialScope,
    this.autoReview = false,
  });

  @override
  State<AiStudioScreen> createState() => _AiStudioScreenState();
}

class _AiStudioScreenState extends State<AiStudioScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final Set<String> _selected = {};
  final Map<String, GlobalKey> _essayKeys = {};
  late String _scope;
  String _focusBlockId = '';
  String _previewProposalId = '';
  String _filter = 'all';
  String _reviewType = 'all';
  String _locateBlockId = '';
  bool _essayCollapsed = false;
  bool _autoReviewFired = false;
  int _lastCount = -1;
  int _lastDraftLen = -1;
  bool _lastBusy = false;
  DateTime _lastScrollAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    for (final id in widget.initialSelectedBlockIds) {
      final b = p?.blockById(id);
      if (b != null && _editable(b)) _selected.add(id);
    }
    if (widget.initialSelectedBlockIds.isNotEmpty) {
      _focusBlockId = widget.initialSelectedBlockIds.first;
    }
    _scope =
        widget.initialScope ?? (_selected.isNotEmpty ? 'selected' : 'chapter');
    if (widget.initialText != null && widget.initialText!.isNotEmpty) {
      _ctrl.text = widget.initialText!;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final st = context.read<AppState>();
      if (widget.initialMode != null) {
        st.setChatMode(widget.projectId, chatModeParse(widget.initialMode!));
      }
      if (widget.autoReview && !_autoReviewFired) {
        _autoReviewFired = true;
        final pr = st.projectById(widget.projectId);
        st.reviewScopeAction(
          widget.projectId,
          blockIds: _selected.toList(),
          scope: _selected.isNotEmpty ? 'selected' : 'chapter',
          chapterId: _chapterId(pr),
          focusBlockId: _focusBlockId,
        );
      }
    });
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

  String _chapterId(Project? p) {
    if (p == null) return '';
    if (_focusBlockId.isNotEmpty) {
      final b = p.blockById(_focusBlockId);
      if (b != null) return b.chapterId;
    }
    if (p.contextScope.chapterId.isNotEmpty) return p.contextScope.chapterId;
    return p.chapters.isNotEmpty ? p.chapters.first.id : '';
  }

  List<Block> _targets(AppState state, Project p) {
    switch (_scope) {
      case 'current':
        if (_focusBlockId.isEmpty) return const [];
        return state.suggestTargets(widget.projectId,
            scope: 'block', blockId: _focusBlockId);
      case 'selected':
        return state.suggestTargets(widget.projectId,
            scope: 'selected', blockIds: _selected.toList());
      case 'chapter':
        return state.suggestTargets(widget.projectId,
            scope: 'chapter', chapterId: _chapterId(p));
      default:
        return state.suggestTargets(widget.projectId, scope: 'full');
    }
  }

  void _scrollToBottom({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastScrollAt) < const Duration(milliseconds: 220)) {
      return;
    }
    _lastScrollAt = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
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

  Future<void> _send(AppState state, String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    var mode = chatModeParse(p.chatMode);
    var content = text;
    for (final c in _commands) {
      if (text == c.cmd || text.startsWith('${c.cmd} ')) {
        final rest = text.substring(c.cmd.length).trim();
        mode = chatModeParse(c.mode);
        content = rest.isEmpty ? c.body : rest;
        if (p.chatMode != mode.name) {
          state.setChatMode(widget.projectId, mode);
        }
        break;
      }
    }
    _ctrl.clear();
    setState(() {
      _locateBlockId = '';
      _previewProposalId = '';
    });
    await state.sendChatMessage(
      widget.projectId,
      content,
      selectedBlockIds: _selected.toList(),
      scope: _scope,
      chapterId: _chapterId(p),
      focusBlockId: _focusBlockId,
      mode: mode.name,
    );
    if (mounted) _scrollToBottom(force: true);
  }

  List<String> _refsOf(ChatMessage m, List<Block> sorted) {
    final ids = <String>{...m.refBlockIds, ...parseBlockRefs(m.content, sorted)};
    return ids.toList();
  }

  Set<String> _proposalTargetsOf(ChatMessage m, Project p) {
    final out = <String>{};
    for (final id in m.proposalIds) {
      for (final x in p.proposals) {
        if (x.id == id) out.add(x.targetBlockId);
      }
    }
    return out;
  }

  void _locateBlock(AppState state, Project p, Block b) {
    final sorted = p.sortedBlocks();
    final idx = blockIndexOf(sorted, b.id);
    final related = p.chatHistory.where((m) {
      if (_refsOf(m, sorted).contains(b.id)) return true;
      if (_proposalTargetsOf(m, p).contains(b.id)) return true;
      return p.reviews.any((r) => r.turnId == m.replyTo && r.blockId == b.id);
    }).length;
    setState(() {
      _focusBlockId = b.id;
      _locateBlockId = related > 0 ? b.id : '';
      if (related > 0) _filter = 'all';
    });
    if (related > 0) {
      _scrollToBottom(force: true);
      showSnack(context, '已定位到提到第 $idx 块的 $related 条对话');
    } else {
      showSnack(context, '第 $idx 块已设为当前块（还没有对话提到它）');
    }
  }

  Future<void> _pickModel(BuildContext context, AppState state, Project p) async {
    final picked = await showModelPicker(
      context,
      currentKey: p.chatModelKey,
      title: '切换模型',
    );
    if (picked == null) return;
    state.setChatOptions(widget.projectId, modelKey: picked);
    if (p.chatDeepThink && picked.isNotEmpty) {
      final m = state.modelByKey(picked);
      if (!modelSupportsDeepThink(m)) {
        if (mounted) {
          showSnack(context,
              '这个模型不支持深度思考：只会追加思考要求，不会返回/显示思考过程');
        }
      }
    }
  }

  Future<void> _pickScope(AppState state) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final matCount = p.materials
        .where((m) => p.contextScope.materialIds.contains(m.id))
        .length;
    final options = <List<String>>[
      [
        'current',
        '当前块',
        '只带当前块与基本信息；长文推荐（先点左侧段落设为当前块）'
      ],
      ['chapter', '当前章节', '带当前章节全部正文'],
      [
        'full',
        '全文',
        '全文 ≤24 块时带全文；更长的文章只带每块首句摘要 + 当前块/勾选块全文'
      ],
      [
        'selected',
        '选中块+素材',
        '只带勾选的块和已选素材（当前选了 $matCount 条素材；在「审题 → 上下文」勾选素材）'
      ],
    ];
    final picked = await showAppSheet<String>(
      context,
      title: 'AI 正在看什么',
      heightFactor: 0.66,
      builder: (ctx) {
        final pal = ctx.pal;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
          children: [
            Text(
              '对话与修改只使用所选范围的正文；文档一改，下一轮上下文立即同步。长文不会整篇塞给 AI。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            for (final o in options)
              InkWell(
                onTap: () => Navigator.pop(ctx, o[0]),
                borderRadius: BorderRadius.circular(13),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: _scope == o[0] ? pal.accentSoft : pal.bg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                        color: _scope == o[0]
                            ? pal.accent.withValues(alpha: .55)
                            : pal.line),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _scope == o[0]
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        size: 19,
                        color: _scope == o[0] ? pal.accentDeep : pal.muted,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o[1],
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.text)),
                            const SizedBox(height: 2),
                            Text(o[2],
                                style: TextStyle(
                                    fontSize: 11,
                                    color: pal.muted,
                                    height: 1.35)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
    if (picked != null) {
      setState(() {
        _scope = picked;
        _locateBlockId = '';
      });
    }
  }

  void _previewProposal(AppState state, RevisionProposal prop) {
    setState(() {
      _previewProposalId = prop.id;
      _focusBlockId = prop.targetBlockId;
      _essayCollapsed = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _essayKeys[prop.targetBlockId]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 250), alignment: 0.25);
      }
    });
  }

  Future<void> _acceptProposal(AppState state, RevisionProposal prop) async {
    final err = state.applyProposal(widget.projectId, prop.id);
    if (!mounted) return;
    if (err != null) {
      showSnack(context, err);
    } else {
      setState(() => _previewProposalId = '');
      showSnack(context, '已接受并更新正文；接受前已自动存快照');
    }
  }

  void _rejectProposal(AppState state, RevisionProposal prop) {
    state.rejectProposal(widget.projectId, prop.id);
    setState(() => _previewProposalId = '');
    showSnack(context, '已拒绝这条提案，正文不变');
  }

  Future<void> _reviseProposal(AppState state, RevisionProposal prop) async {
    final hint = await promptDialog(
      context,
      title: '改一改：希望怎么改？',
      hint: '例如：更口语一点 / 保留最后一句 / 少用形容词',
      maxLines: 2,
    );
    if (hint == null) return;
    setState(() => _previewProposalId = '');
    await state.rejectAndRevise(widget.projectId, prop.id, hint);
    if (mounted) showSnack(context, '已按你的意见重新生成提案，请到「只看提案」里查看');
  }

  Future<void> _partialProposal(AppState state, RevisionProposal prop) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProposalReviewScreen(
        projectId: widget.projectId,
        proposalId: prop.id,
      ),
    ));
    if (mounted) setState(() => _previewProposalId = '');
  }

  Future<void> _rollback(AppState state, ChatMessage m) async {
    final ok = await confirmDialog(
      context,
      title: '回滚文档？',
      message:
          '会把正文、大纲、批注恢复到这条消息发送时的状态（当前状态会先自动存为快照，可以再恢复）。对话记录、批阅队列不受影响。',
      confirmText: '回滚',
      danger: true,
    );
    if (ok != true) return;
    state.rollbackToMessage(widget.projectId, m.id);
    if (mounted) showSnack(context, '已回滚到这条消息发送时的文档');
  }

  String _safeName(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_').trim();

  Future<void> _export(AppState state, Project p, String kind) async {
    try {
      late final Uint8List bytes;
      late final String filename;
      late final String mime;
      switch (kind) {
        case 'chat':
          bytes = Uint8List.fromList(utf8.encode(chatToMarkdown(p)));
          filename = '${_safeName(p.title)}-AI对话.md';
          mime = 'text/markdown';
          break;
        case 'reviews':
          bytes = Uint8List.fromList(utf8.encode(reviewsToMarkdown(p)));
          filename = '${_safeName(p.title)}-批阅与问答清单.md';
          mime = 'text/markdown';
          break;
        default:
          bytes = state.exportReviewZip(p.id);
          filename = '${_safeName(p.title)}-审阅包.zip';
          mime = 'application/zip';
      }
      final result = await saveAndShareBytes(filename, bytes, mimeType: mime);
      if (mounted) showSnack(context, result);
    } catch (e) {
      if (mounted) showSnack(context, '导出失败：$e');
    }
  }

  /// 对话提到 / 最近对话关联的块（用于文档高亮）。
  Set<String> _recentReferenced(Project p) {
    final sorted = p.sortedBlocks();
    final start = p.chatHistory.length > 8 ? p.chatHistory.length - 8 : 0;
    final out = <String>{};
    for (var i = start; i < p.chatHistory.length; i++) {
      final m = p.chatHistory[i];
      out.addAll(m.refBlockIds);
      out.addAll(parseBlockRefs(m.content, sorted));
      out.addAll(_proposalTargetsOf(m, p));
    }
    if (_previewProposalId.isNotEmpty) {
      for (final x in p.proposals) {
        if (x.id == _previewProposalId) out.add(x.targetBlockId);
      }
    }
    if (_focusBlockId.isNotEmpty) out.add(_focusBlockId);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('AI 文档操作台')),
        body: const EmptyHint(
          icon: Icons.auto_awesome_outlined,
          title: '文档不存在',
          subtitle: '可以回到首页重新打开。',
        ),
      );
    }
    _selected.removeWhere((id) => p.blockById(id) == null);
    if (_focusBlockId.isNotEmpty && p.blockById(_focusBlockId) == null) {
      _focusBlockId = '';
    }
    if (_previewProposalId.isNotEmpty &&
        !p.proposals.any((x) => x.id == _previewProposalId)) {
      _previewProposalId = '';
    }

    final msgs = p.chatHistory;
    final draft = state.chatDraft(widget.projectId);
    final busy =
        state.queue.any((j) => j.projectId == widget.projectId && j.active);
    final draftLen = draft?.content.length ?? -1;
    if (msgs.length != _lastCount ||
        busy != _lastBusy ||
        draftLen != _lastDraftLen) {
      _lastCount = msgs.length;
      _lastBusy = busy;
      _lastDraftLen = draftLen;
      if (_filter == 'all' || _filter == 'messages') _scrollToBottom();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 文档操作台'),
        actions: [
          PopupMenuButton<String>(
            tooltip: '导出',
            icon: Icon(Icons.ios_share_rounded, color: pal.text),
            onSelected: (v) => _export(state, p, v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'chat', child: Text('导出对话（Markdown）')),
              PopupMenuItem(
                  value: 'reviews', child: Text('导出批阅与问答清单（Markdown）')),
              PopupMenuItem(value: 'zip', child: Text('导出审阅包（ZIP）')),
            ],
          ),
          IconButton(
            tooltip: '清空对话',
            onPressed: msgs.isEmpty && p.questions.isEmpty
                ? null
                : () async {
                    final ok = await confirmDialog(
                      context,
                      title: '清空对话记录？',
                      message:
                          '只清空聊天记录与问题卡（等待回答的任务会取消）；正文、批注、提案与待批阅队列不受影响。',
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
        final wide = c.maxWidth >= 940;
        if (wide) {
          return Row(
            children: [
              Expanded(flex: 5, child: _essayPane(context, state, p)),
              VerticalDivider(width: 1, thickness: 1, color: pal.line),
              Expanded(flex: 6, child: _aiPane(context, state, p)),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(
              height: _essayCollapsed
                  ? 46
                  : (c.maxHeight * 0.34).clamp(170.0, 300.0),
              child: _essayPane(context, state, p, collapsible: true),
            ),
            Divider(height: 1, thickness: 1, color: pal.line),
            Expanded(child: _aiPane(context, state, p)),
          ],
        );
      }),
    );
  }

  // ------------------------------ 左侧：作文 ------------------------------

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
    final pendingProps = p.pendingProposals.length;
    final pendingReviews = p.reviews.where((r) => r.pending).length;
    final refs = _recentReferenced(p);

    final children = <Widget>[];
    if (chapters.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.all(16),
        child: Text('还没有正文。可以回到正文页手写，或先按大纲起草。',
            style: TextStyle(fontSize: 12.5, color: pal.muted)),
      ));
    }
    for (final ch in chapters) {
      final blocks =
          p.blocksOfChapter(ch.id).where((b) => b.type != BlockType.image).toList();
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
        children.add(_blockTile(context, state, p, b, refs));
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 2),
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
                    '点段落 = 设为当前块并定位对话；点左边圆圈 = 勾选划重点；带色边框 = 对话提到的块。',
                    style: TextStyle(fontSize: 10.5, color: pal.muted),
                  ),
                ),
              ],
            ),
          ),
        if (!_essayCollapsed && (pendingProps > 0 || pendingReviews > 0))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (pendingProps > 0)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() {
                      _filter = 'proposals';
                      _locateBlockId = '';
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: pal.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.rate_review_outlined,
                              size: 13, color: pal.accentDeep),
                          const SizedBox(width: 4),
                          Text('待审阅提案 $pendingProps 个 →',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.accentDeep)),
                        ],
                      ),
                    ),
                  ),
                if (pendingReviews > 0)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() {
                      _filter = 'reviews';
                      _locateBlockId = '';
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: pal.warn.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.fact_check_outlined,
                              size: 13, color: pal.warn),
                          const SizedBox(width: 4),
                          Text('待批阅 $pendingReviews 条 →',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.warn)),
                        ],
                      ),
                    ),
                  ),
              ],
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

  Widget _blockTile(BuildContext context, AppState state, Project p, Block b,
      Set<String> refs) {
    final pal = context.pal;
    final editable = _editable(b);
    final selected = _selected.contains(b.id) && editable;
    final focused = _focusBlockId == b.id;
    final referenced = refs.contains(b.id);
    final sorted = p.sortedBlocks();
    final idx = blockIndexOf(sorted, b.id);
    final pendingProps = p
        .proposals
        .where((x) =>
            x.targetBlockId == b.id && x.status == ProposalStatus.pending)
        .toList();
    final blockReviews =
        p.reviews.where((r) => r.blockId == b.id && r.pending).toList();
    final previewList = p.proposals
        .where((x) => x.id == _previewProposalId && x.targetBlockId == b.id)
        .toList();
    final preview = previewList.isEmpty ? null : previewList.first;
    String? disabledHint;
    if (b.isLocked) {
      disabledHint = '该块已锁定，解锁后才能让 AI 修改';
    } else if (b.text.trim().isEmpty) {
      disabledHint = '空块不能在这里修改';
    } else if (b.type == BlockType.table || b.type == BlockType.image) {
      disabledHint = '表格 / 图片块不支持在这里修改';
    }
    final Color borderColor = preview != null
        ? pal.accent
        : (focused
            ? pal.accent
            : (referenced
                ? pal.gold
                : (selected
                    ? pal.accent.withValues(alpha: .65)
                    : pal.line)));
    final double borderWidth =
        preview != null || focused ? 2 : (referenced || selected ? 1.5 : 1);

    return Padding(
      key: _essayKeys.putIfAbsent(b.id, () => GlobalKey()),
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: selected
                ? pal.accentSoft.withValues(alpha: .8)
                : pal.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _locateBlock(state, p, b),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 7, 8, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: editable
                            ? () => _toggle(b.id)
                            : () => showSnack(
                                context, disabledHint ?? '这个块不能在这里修改'),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : (editable
                                    ? Icons.radio_button_unchecked_rounded
                                    : (b.isLocked
                                        ? Icons.lock_outline_rounded
                                        : Icons.block_rounded)),
                            size: 18,
                            color: selected
                                ? pal.accentDeep
                                : (editable ? pal.muted : pal.warn),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 4,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('$idx',
                                    style: TextStyle(
                                        fontSize: 10.5, color: pal.muted)),
                                if (b.tag.trim().isNotEmpty)
                                  Pill(b.tag, color: pal.ink),
                                if (b.isLocked) Pill('已锁定', color: pal.warn),
                                if (focused)
                                  Pill('当前块', color: pal.accentDeep),
                                if (referenced && !focused)
                                  Pill('对话提到',
                                      color: pal.gold,
                                      icon: Icons.chat_bubble_outline_rounded),
                                if (pendingProps.isNotEmpty)
                                  Pill('待审阅 ${pendingProps.length}',
                                      color: pal.accentDeep,
                                      icon: Icons.rate_review_outlined),
                                if (blockReviews.isNotEmpty)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () => showReviewQueueSheet(context,
                                        widget.projectId,
                                        blockId: b.id),
                                    child: Pill('批阅 ${blockReviews.length}',
                                        color: reviewColor(
                                            pal, blockReviews.first.type),
                                        icon: Icons.fact_check_outlined),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              b.text.trim().isEmpty ? '（空块）' : b.text.trim(),
                              maxLines: preview != null || selected ? 8 : 4,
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
              if (preview != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.compare_arrows_rounded,
                              size: 14, color: pal.accentDeep),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              '实时预览：${preview.title.isEmpty ? preview.kind.label : preview.title}',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.accentDeep),
                            ),
                          ),
                          Pill(preview.status.label,
                              color: preview.status == ProposalStatus.pending
                                  ? pal.accentDeep
                                  : (preview.status == ProposalStatus.accepted
                                      ? pal.good
                                      : pal.muted)),
                        ],
                      ),
                      const SizedBox(height: 5),
                      InlineDiffView(
                        original: preview.originalText,
                        revised: preview.revisedText,
                        fontSize: 13,
                        showLegend: false,
                      ),
                      if (preview.status == ProposalStatus.pending) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            FilledButton.icon(
                              onPressed: () => _acceptProposal(state, preview),
                              icon: const Icon(Icons.check_rounded, size: 15),
                              label: const Text('接受'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                textStyle: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => _rejectProposal(state, preview),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                textStyle: const TextStyle(fontSize: 11.5),
                              ),
                              child: const Text('拒绝'),
                            ),
                            OutlinedButton(
                              onPressed: () => _reviseProposal(state, preview),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                textStyle: const TextStyle(fontSize: 11.5),
                              ),
                              child: const Text('改一改'),
                            ),
                            OutlinedButton(
                              onPressed: () => _partialProposal(state, preview),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                textStyle: const TextStyle(fontSize: 11.5),
                              ),
                              child: const Text('部分接受'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              if (focused && blockReviews.isNotEmpty && preview == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(40, 0, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final r in blockReviews.take(2))
                        _InlineReviewRow(projectId: widget.projectId, review: r),
                      if (blockReviews.length > 2)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 28),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          onPressed: () => showReviewQueueSheet(context,
                              widget.projectId,
                              blockId: b.id),
                          child: Text('还有 ${blockReviews.length - 2} 条批阅 →',
                              style: const TextStyle(fontSize: 11.5)),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------ 右侧：对话操作台 ------------------------------

  Widget _aiPane(BuildContext context, AppState state, Project p) {
    return Column(
      children: [
        _header(context, state, p),
        _statusStrip(context, state, p),
        Expanded(child: _content(context, state, p)),
        _composer(context, state, p),
      ],
    );
  }

  Widget _header(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final mode = chatModeParse(p.chatMode);
    final proactivity = proactivityParse(state.data.settings.proactivity);
    final pendingQs = p.questions.where((q) => q.status == 'pending').length;
    final pendingReviews = p.reviews.where((r) => r.pending).length;
    final pendingProps = p.pendingProposals.length;
    final scopeLabel = chatScopeLabel(_scope);
    final modelLabel = p.chatModelKey.isEmpty
        ? '自动选模型'
        : (state.modelByKey(p.chatModelKey)?.id ?? p.chatModelKey);
    final selModel =
        p.chatModelKey.isEmpty ? null : state.modelByKey(p.chatModelKey);
    final modelMissing = p.chatModelKey.isNotEmpty && selModel == null;
    final thinkUnsupported = p.chatDeepThink &&
        p.chatModelKey.isNotEmpty &&
        !modelSupportsDeepThink(selModel);

    return Container(
      decoration: BoxDecoration(
        color: pal.card,
        border: Border(bottom: BorderSide(color: pal.line)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _pickScope(state),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: pal.bg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: pal.line),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.visibility_outlined,
                            size: 14, color: pal.accentDeep),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(
                                  text: 'AI 正在看：',
                                  style: TextStyle(
                                      fontSize: 12, color: pal.muted)),
                              TextSpan(
                                  text: scopeLabel,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: pal.text)),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.expand_more_rounded,
                            size: 16, color: pal.muted),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<Proactivity>(
                tooltip: '主动程度',
                onSelected: state.setProactivity,
                itemBuilder: (_) => [
                  for (final v in Proactivity.values)
                    PopupMenuItem<Proactivity>(
                      value: v,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${v.label}主动',
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.text)),
                          const SizedBox(height: 2),
                          Text(v.hint,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: pal.muted,
                                  height: 1.35)),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: proactivity == Proactivity.quiet
                        ? pal.bg
                        : pal.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: pal.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        proactivity == Proactivity.quiet
                            ? Icons.notifications_off_outlined
                            : (proactivity == Proactivity.active
                                ? Icons.bolt_rounded
                                : Icons.notifications_active_outlined),
                        size: 13,
                        color: pal.accentDeep,
                      ),
                      const SizedBox(width: 4),
                      Text('主动：${proactivity.label}',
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
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final m in ChatMode.values)
                _modePill(context, state, m, selected: m == mode),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Icon(
                  mode == ChatMode.chat
                      ? Icons.lock_outline_rounded
                      : Icons.info_outline_rounded,
                  size: 12,
                  color: mode == ChatMode.chat ? pal.warn : pal.muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  mode.hint,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: mode == ChatMode.chat ? pal.warn : pal.muted,
                      height: 1.3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('all', '全部', null),
                _filterChip('proposals', '只看提案',
                    pendingProps > 0 ? '$pendingProps' : null),
                _filterChip('reviews', '只看批阅',
                    pendingReviews > 0 ? '$pendingReviews' : null),
                _filterChip('questions', '只看问题',
                    pendingQs > 0 ? '$pendingQs' : null),
                _filterChip('messages', '只看消息', null),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _pickModel(context, state, p),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: pal.bg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: pal.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.memory_rounded, size: 13, color: pal.ink),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: Text(
                          modelLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5,
                              color: pal.text,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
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
                  if (v &&
                      p.chatModelKey.isNotEmpty &&
                      !modelSupportsDeepThink(selModel)) {
                    showSnack(context,
                        '当前模型不支持深度思考：只会追加思考要求，不会显示思考过程；可换带「推理」标签的模型');
                  } else {
                    showSnack(
                        context,
                        v
                            ? '已开启深度思考：优先用推理模型，思考过程默认折叠显示、不写入正文'
                            : '已关闭深度思考');
                  }
                },
              ),
              if (pendingProps > 0)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() {
                    _filter = 'proposals';
                    _locateBlockId = '';
                  }),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: pal.accentSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('待审阅 $pendingProps',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: pal.accentDeep)),
                  ),
                ),
              if (pendingReviews > 0)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() {
                    _filter = 'reviews';
                    _locateBlockId = '';
                  }),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: pal.warn.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('待批阅 $pendingReviews',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: pal.warn)),
                  ),
                ),
            ],
          ),
          if (modelMissing || thinkUnsupported)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                modelMissing
                    ? '所选模型已不可用：请点上方模型按钮重选，或改为「自动选模型」。'
                    : '当前模型不支持深度思考：不会返回思考过程，只会追加思考要求。',
                style: TextStyle(fontSize: 10.5, color: pal.warn, height: 1.35),
              ),
            ),
          if (pendingQs > 0 && _filter != 'questions')
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() {
                  _filter = 'questions';
                  _locateBlockId = '';
                }),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: pal.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.help_outline_rounded,
                          size: 14, color: pal.accentDeep),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text('AI 正在等你回答 $pendingQs 个问题',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: pal.accentDeep)),
                      ),
                      Text('去回答 →',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: pal.accentDeep)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _modePill(BuildContext context, AppState state, ChatMode m,
      {required bool selected}) {
    final pal = context.pal;
    final bg = selected ? (m == ChatMode.chat ? pal.ink : pal.accent) : pal.bg;
    final fg =
        selected ? (m == ChatMode.chat ? pal.onInk : Colors.white) : pal.text;
    final icon = switch (m) {
      ChatMode.chat => Icons.chat_bubble_outline_rounded,
      ChatMode.suggest => Icons.lightbulb_outline_rounded,
      ChatMode.edit => Icons.edit_rounded,
      ChatMode.review => Icons.fact_check_outlined,
    };
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: selected
          ? null
          : () {
              state.setChatMode(widget.projectId, m);
              setState(() {
                _previewProposalId = '';
                _locateBlockId = '';
              });
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? Colors.transparent : pal.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
            Text(m.label,
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String key, String label, String? count) {
    final pal = context.pal;
    final on = _filter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() {
          _filter = key;
          if (key != 'messages' && key != 'all') _locateBlockId = '';
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: on ? pal.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: on ? pal.accent.withValues(alpha: .5) : pal.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? pal.accentDeep : pal.muted)),
              if (count != null) ...[
                const SizedBox(width: 3),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: on ? pal.accent : pal.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(count,
                      style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: on ? Colors.white : pal.accentDeep)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusStrip(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final pendingReviews = p.reviews.where((r) => r.pending).length;
    // 进行中 / 等待回答 / 失败 / 取消都显示；完成只显示最近一条（避免历史刷屏）。
    final jobs = <TaskQueueItem>[];
    var doneShown = false;
    for (final j in state.queue) {
      if (j.projectId != widget.projectId) continue;
      if (!(j.active ||
          j.waiting ||
          j.status == QueueStatus.failed ||
          j.status == QueueStatus.cancelled ||
          j.status == QueueStatus.success)) {
        continue;
      }
      if (j.status == QueueStatus.success) {
        if (doneShown) continue;
        doneShown = true;
      }
      jobs.add(j);
      if (jobs.length >= 4) break;
    }
    if (pendingReviews == 0 && jobs.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: pal.bg,
        border: Border(bottom: BorderSide(color: pal.line)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 3, 6, 3),
      child: Column(
        children: [
          if (pendingReviews > 0)
            _jobRow(
              context,
              leading:
                  Icon(Icons.fact_check_outlined, size: 14, color: pal.warn),
              text: '等待批阅 · $pendingReviews 条批阅请求（不阻塞写作）',
              actions: [
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => setState(() {
                    _filter = 'reviews';
                    _locateBlockId = '';
                  }),
                  child: const Text('处理', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          for (final j in jobs) _jobRowFor(context, state, j),
        ],
      ),
    );
  }

  Widget _jobRow(BuildContext context,
      {required Widget leading,
      required String text,
      List<Widget> actions = const []}) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          SizedBox(width: 16, height: 16, child: Center(child: leading)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(fontSize: 11.5, color: pal.text, height: 1.35)),
          ),
          ...actions,
        ],
      ),
    );
  }

  Widget _jobRowFor(BuildContext context, AppState state, TaskQueueItem j) {
    final pal = context.pal;
    final Widget leading;
    final String text;
    final List<Widget> actions = [];
    if (j.waiting) {
      leading =
          Icon(Icons.help_outline_rounded, size: 14, color: pal.accentDeep);
      text = '等待回答 · ${j.title}${j.error.isEmpty ? '' : '（${j.error}）'}';
      actions.addAll([
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: () => setState(() {
            _filter = 'questions';
            _locateBlockId = '';
          }),
          child: const Text('去回答', style: TextStyle(fontSize: 12)),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: () => state.cancelTask(j.id),
          child: const Text('取消等待', style: TextStyle(fontSize: 12)),
        ),
      ]);
    } else if (j.active) {
      leading = j.status == QueueStatus.running
          ? SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: pal.accent),
            )
          : Icon(Icons.schedule_rounded, size: 14, color: pal.muted);
      text = '${j.status.label} · ${j.title}';
      if (j.status == QueueStatus.running) {
        actions.add(IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '取消',
          icon: Icon(Icons.stop_circle_outlined, size: 18, color: pal.muted),
          onPressed: () => state.cancelTask(j.id),
        ));
      }
    } else if (j.status == QueueStatus.success) {
      leading =
          Icon(Icons.check_circle_outline_rounded, size: 14, color: pal.good);
      text = '完成 · ${j.title}';
    } else if (j.status == QueueStatus.failed) {
      leading = Icon(Icons.error_outline_rounded, size: 14, color: pal.bad);
      text = '失败 · ${j.title}：${j.error}';
      actions.add(TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 28),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: () => state.retryTask(j.id),
        child: const Text('重试', style: TextStyle(fontSize: 12)),
      ));
    } else {
      leading = Icon(Icons.block_rounded, size: 14, color: pal.muted);
      text =
          '已取消 · ${j.title}${j.error.isNotEmpty && j.error != '已取消' ? '（${j.error}）' : ''}';
      actions.add(TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 28),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: () => state.retryTask(j.id),
        child: const Text('重试', style: TextStyle(fontSize: 12)),
      ));
    }
    return _jobRow(context, leading: leading, text: text, actions: actions);
  }

  Widget _content(BuildContext context, AppState state, Project p) {
    switch (_filter) {
      case 'proposals':
        return _proposalsView(context, state, p);
      case 'reviews':
        return _reviewsView(context, state, p);
      case 'questions':
        return _questionsView(context, state, p);
      default:
        return _messagesView(context, state, p, full: _filter == 'all');
    }
  }

  Widget _messagesView(BuildContext context, AppState state, Project p,
      {required bool full}) {
    final pal = context.pal;
    final sorted = p.sortedBlocks();
    final draft = state.chatDraft(widget.projectId);
    final locate = _locateBlockId;
    final msgs = locate.isEmpty
        ? p.chatHistory
        : p.chatHistory
            .where((m) =>
                _refsOf(m, sorted).contains(locate) ||
                _proposalTargetsOf(m, p).contains(locate) ||
                p.reviews
                    .any((r) => r.turnId == m.replyTo && r.blockId == locate))
            .toList();
    final linkedPropIds = <String>{
      for (final m in p.chatHistory) ...m.proposalIds,
    };
    final linkedReviewTurns = <String>{
      for (final m in p.chatHistory)
        if (m.role == 'ai' && m.replyTo.isNotEmpty) m.replyTo,
    };
    final orphanReviews = full
        ? p.reviews
            .where((r) =>
                r.pending &&
                (r.turnId.isEmpty || !linkedReviewTurns.contains(r.turnId)))
            .toList()
        : const <ReviewRequest>[];
    final unlinkedProps = full
        ? p.proposals
            .where((x) =>
                x.status == ProposalStatus.pending &&
                !linkedPropIds.contains(x.id))
            .toList()
        : const <RevisionProposal>[];

    final children = <Widget>[];
    if (locate.isNotEmpty) {
      final idx = blockIndexOf(sorted, locate);
      children.add(Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(9, 4, 4, 4),
        decoration: BoxDecoration(
          color: pal.accentSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.location_searching_rounded,
                size: 14, color: pal.accentDeep),
            const SizedBox(width: 5),
            Expanded(
              child: Text('已定位到提到第 $idx 块的对话（${msgs.length} 条）',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: pal.accentDeep)),
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => setState(() => _locateBlockId = ''),
              child: const Text('显示全部', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      ));
    }

    if (msgs.isEmpty &&
        draft == null &&
        orphanReviews.isEmpty &&
        unlinkedProps.isEmpty) {
      final mode = chatModeParse(p.chatMode);
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        children: [
          EmptyHint(
            icon: Icons.auto_awesome_outlined,
            title: '边看文档、边聊、边让它改',
            subtitle:
                '当前是「${mode.label}」模式：${mode.hint}。\n在左侧点段落设为当前块 / 勾选划重点；AI 提到的块写【块N】并在文档高亮。\n编辑 / 建议 / 批阅模式下发消息才会产生提案或批阅请求；聊天模式绝不改正文。',
            action: null,
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final c in _commands)
                ActionChip(
                  avatar: Icon(c.icon, size: 14, color: pal.accentDeep),
                  label: Text(c.cmd, style: const TextStyle(fontSize: 12)),
                  onPressed: () => _send(state, c.cmd),
                ),
            ],
          ),
        ],
      );
    }

    for (final m in msgs) {
      children.add(_messageRow(context, state, p, m, showExtras: full));
    }
    if (draft != null && locate.isEmpty) {
      children.add(_messageRow(context, state, p, draft,
          showExtras: false, streaming: true));
    }
    if (unlinkedProps.isNotEmpty && full) {
      children.add(_sectionTitle(
          context, '待审阅修订提案（${unlinkedProps.length}）— 点提案卡在文档里预览'));
      for (final prop in unlinkedProps) {
        children.add(_proposalCardFor(context, state, prop));
      }
    }
    if (orphanReviews.isNotEmpty && full) {
      children.add(_sectionTitle(context, '待批阅请求（${orphanReviews.length}）'));
      for (final r in orphanReviews.take(5)) {
        children.add(_reviewCardFor(context, state, r, sorted));
      }
      if (orphanReviews.length > 5) {
        children.add(Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() {
              _filter = 'reviews';
              _locateBlockId = '';
            }),
            child: Text('查看全部 ${orphanReviews.length} 条 →'),
          ),
        ));
      }
    }
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      children: children,
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 5),
      child: Text(text,
          style: TextStyle(
              fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.muted)),
    );
  }

  Widget _refPill(AppState state, Project p, String blockId) {
    final idx = blockIndexOf(p.sortedBlocks(), blockId);
    if (idx <= 0) return const SizedBox.shrink();
    final pal = context.pal;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        final sorted = p.sortedBlocks();
        final related = p.chatHistory.where((m) {
          if (_refsOf(m, sorted).contains(blockId)) return true;
          if (_proposalTargetsOf(m, p).contains(blockId)) return true;
          return p.reviews
              .any((r) => r.turnId == m.replyTo && r.blockId == blockId);
        }).length;
        setState(() {
          _focusBlockId = blockId;
          _locateBlockId = related > 0 ? blockId : '';
          _filter = 'all';
          _essayCollapsed = false;
        });
        _scrollToBottom(force: true);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Text('【块$idx】',
            style: TextStyle(
                fontSize: 10.5,
                color: pal.accentDeep,
                fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _messageRow(BuildContext context, AppState state, Project p,
      ChatMessage m,
      {required bool showExtras, bool streaming = false}) {
    if (m.role == 'user') return _userBubble(context, state, p, m);
    final pal = context.pal;
    final props = showExtras
        ? [
            for (final id in m.proposalIds)
              ...p.proposals.where((x) => x.id == id),
          ]
        : <RevisionProposal>[];
    final qs = (showExtras && m.questionIds.isNotEmpty)
        ? p.questions.where((q) => m.questionIds.contains(q.id)).toList()
        : <AiQuestion>[];
    final turnId = m.replyTo.isNotEmpty ? m.replyTo : m.id;
    // 提问规划消息（带 questionIds）不重复展示本轮批阅汇总，统一挂在最终回复下。
    final turnReviews = (showExtras && m.questionIds.isEmpty)
        ? p.reviews.where((r) => r.turnId == turnId).toList()
        : <ReviewRequest>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _aiBubble(context, state, p, m, streaming: streaming),
        if (props.isNotEmpty)
          for (final prop in props)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _proposalCardFor(context, state, prop),
            ),
        if (qs.isNotEmpty)
          _QuestionGroupCard(
            key: ValueKey('q_$turnId'),
            projectId: widget.projectId,
            turnId: turnId,
          ),
        if (turnReviews.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                _filter = 'reviews';
                _locateBlockId = '';
              }),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: pal.warn.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.warn.withValues(alpha: .3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.fact_check_outlined, size: 14, color: pal.warn),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                          '本轮新增 ${turnReviews.length} 条批阅请求（待批阅队列，不阻塞写作）',
                          style: TextStyle(
                              fontSize: 11.5,
                              color: pal.text,
                              fontWeight: FontWeight.w600)),
                    ),
                    Text('查看 →',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: pal.accentDeep)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _userBubble(
      BuildContext context, AppState state, Project p, ChatMessage m) {
    final pal = context.pal;
    final mode = chatModeParse(m.mode);
    final sorted = p.sortedBlocks();
    final refs = _refsOf(m, sorted);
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
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 3,
                    children: [
                      if (m.replyTo.isNotEmpty && m.skipPlan)
                        Pill('补充回答',
                            color: pal.gold, icon: Icons.reply_rounded)
                      else
                        Pill(mode.label,
                            color: pal.gold,
                            icon: mode == ChatMode.chat
                                ? Icons.chat_bubble_outline_rounded
                                : (mode == ChatMode.review
                                    ? Icons.fact_check_outlined
                                    : Icons.edit_rounded)),
                      if (m.scope.isNotEmpty)
                        Pill('看：${chatScopeLabel(m.scope)}',
                            color: pal.gold, icon: Icons.visibility_outlined),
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
          if (refs.isNotEmpty || m.snapshotId.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Wrap(
                spacing: 2,
                runSpacing: 0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final id in refs.take(6)) _refPill(state, p, id),
                  if (m.snapshotId.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => _rollback(state, m),
                      icon: const Icon(Icons.history_rounded, size: 13),
                      label: Text('回滚到这条消息时的文档',
                          style: const TextStyle(fontSize: 11)),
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

  Widget _aiBubble(BuildContext context, AppState state, Project p, ChatMessage m,
      {bool streaming = false}) {
    final pal = context.pal;
    final mode = chatModeParse(m.mode);
    final isErr = m.status == 'error';
    final isCancel = m.status == 'cancelled';
    final isStream = streaming || m.status == 'streaming';
    final showRetry = (isErr || isCancel) && !streaming;
    final sorted = p.sortedBlocks();
    final refs = _refsOf(m, sorted);
    final msg = isStream
        ? (m.content.isEmpty && m.reasoning.isNotEmpty
            ? '（思考中…）'
            : '${m.content}▍')
        : (m.content.isEmpty
            ? (isErr || isCancel ? '（没有生成内容）' : '')
            : m.content);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 680),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(14),
                topRight: Radius.circular(14),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(14),
              ),
              border: Border.all(
                  color: isErr
                      ? pal.bad.withValues(alpha: .45)
                      : (isCancel
                          ? pal.warn.withValues(alpha: .45)
                          : pal.line)),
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
                    const SizedBox(width: 5),
                    Pill(mode.label, color: pal.muted),
                    if (m.deepThink) ...[
                      const SizedBox(width: 4),
                      Pill('深度思考', color: pal.warn),
                    ],
                    if (isStream) ...[
                      const SizedBox(width: 4),
                      Pill('生成中', color: pal.accentDeep),
                    ],
                    if (isCancel) ...[
                      const SizedBox(width: 4),
                      Pill('已取消', color: pal.warn),
                    ],
                    if (isErr) ...[
                      const SizedBox(width: 4),
                      Pill('失败', color: pal.bad),
                    ],
                    if (!isStream && !isErr && !isCancel) ...[
                      const SizedBox(width: 4),
                      Pill('完成', color: pal.good),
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
                if (isStream && m.content.isEmpty && m.reasoning.isEmpty)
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
                    msg,
                    style: TextStyle(
                        fontSize: 13.5, height: 1.65, color: pal.text),
                  ),
                if (isErr || isCancel) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                          isErr
                              ? Icons.error_outline_rounded
                              : Icons.block_rounded,
                          size: 14,
                          color: isErr ? pal.bad : pal.warn),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          isErr
                              ? '失败原因：${m.error.isEmpty ? '未知错误' : m.error}'
                              : (m.error.isEmpty ? '已取消' : m.error),
                          style: TextStyle(
                              fontSize: 11.5,
                              color: isErr ? pal.bad : pal.muted,
                              height: 1.4),
                        ),
                      ),
                      if (showRetry)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () =>
                              state.retryChatMessage(widget.projectId, m.id),
                          child: const Text('重试',
                              style: TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ],
                if (refs.isNotEmpty && !isStream) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 0,
                    runSpacing: 0,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final id in refs.take(8)) _refPill(state, p, id),
                    ],
                  ),
                ],
                if (m.tools.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  _ToolCallsView(tools: m.tools),
                ],
                if (m.modelId.isNotEmpty || m.tokens > 0) ...[
                  const SizedBox(height: 5),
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
          if (!streaming && m.replyTo.isNotEmpty) _aiRollbackRow(state, p, m),
        ],
      ),
    );
  }

  Widget _aiRollbackRow(AppState state, Project p, ChatMessage m) {
    final turn = p.chatHistory
        .where((x) => x.id == m.replyTo && x.role == 'user')
        .toList();
    if (turn.isEmpty || turn.first.snapshotId.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 1, left: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _rollback(state, turn.first),
          icon: const Icon(Icons.history_rounded, size: 13),
          label:
              Text('回滚到这条回复前的文档', style: const TextStyle(fontSize: 11)),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            visualDensity: VisualDensity.compact,
          ),
        ),
      ),
    );
  }

  Widget _proposalCardFor(
      BuildContext context, AppState state, RevisionProposal prop) {
    final sorted =
        state.projectById(widget.projectId)?.sortedBlocks() ?? const <Block>[];
    return _ProposalCard(
      prop: prop,
      blockIndex: blockIndexOf(sorted, prop.targetBlockId),
      active: _previewProposalId == prop.id,
      onPreview: () => _previewProposal(state, prop),
      onAccept: () => _acceptProposal(state, prop),
      onReject: () => _rejectProposal(state, prop),
      onRevise: () => _reviseProposal(state, prop),
      onPartial: () => _partialProposal(state, prop),
    );
  }

  Widget _reviewCardFor(BuildContext context, AppState state, ReviewRequest r,
      List<Block> sorted) {
    return _ReviewCard(
      projectId: widget.projectId,
      review: r,
      blockIndex: blockIndexOf(sorted, r.blockId),
    );
  }

  // ------------------------------ 各筛选视图 ------------------------------

  Widget _proposalsView(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final list = [...p.proposals]..sort((a, b) {
        final ap = a.status == ProposalStatus.pending;
        final bp = b.status == ProposalStatus.pending;
        if (ap != bp) return ap ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    if (list.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          EmptyHint(
            icon: Icons.rate_review_outlined,
            title: '还没有修订提案',
            subtitle:
                '在「编辑 / 建议」模式下发消息，AI 会把修改做成提案卡放在这里；每条都要你接受、拒绝、改一改或部分接受后才写入正文。',
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6, left: 2),
          child: Text(
              '待审阅 ${p.pendingProposals.length} 个 · 共 ${list.length} 个；点提案卡可在左侧文档实时预览',
              style: TextStyle(fontSize: 11.5, color: pal.muted)),
        ),
        for (final prop in list) _proposalCardFor(context, state, prop),
      ],
    );
  }

  Widget _typeChip(String key, String label, int count) {
    final pal = context.pal;
    final on = _reviewType == key;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _reviewType = key),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: on ? pal.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: on ? pal.accent.withValues(alpha: .5) : pal.line),
          ),
          child: Text('$label $count',
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? pal.accentDeep : pal.muted)),
        ),
      ),
    );
  }

  Widget _reviewsView(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final sorted = p.sortedBlocks();
    final types = ['typo', 'logic', 'citation', 'tone', 'other'];
    final all = p.reviews;
    final pendingAll = all.where((r) => r.pending).toList();
    final list = all
        .where((r) => _reviewType == 'all' || r.type == _reviewType)
        .toList()
      ..sort((a, b) {
        if (a.pending != b.pending) return a.pending ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _typeChip('all', '全部', all.length),
                for (final t in types)
                  if (all.any((r) => r.type == t))
                    _typeChip(t, reviewTypeLabel(t),
                        all.where((r) => r.type == t).length),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Text('待批阅 ${pendingAll.length} 条 · 共 ${all.length} 条（按类型筛选）',
                    style: TextStyle(fontSize: 11.5, color: pal.muted)),
              ),
              if (pendingAll.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  onPressed: () => _batchAccept(
                      state, pendingAll.map((r) => r.id).toList()),
                  child: const Text('接受全部待批阅',
                      style: TextStyle(fontSize: 11.5)),
                ),
              if (pendingAll.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  onPressed: () => _batchReject(
                      state, pendingAll.map((r) => r.id).toList()),
                  child: Text('拒绝全部',
                      style: TextStyle(fontSize: 11.5, color: pal.muted)),
                ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: const [
                    EmptyHint(
                      icon: Icons.fact_check_outlined,
                      title: '还没有批阅请求',
                      subtitle:
                          '在「批阅」模式下发消息、点「立即批阅」，或把主动程度调到「正常 / 积极」，AI 会把发现的错别字、逻辑、引用、口吻问题放进这里；未处理前不阻塞写作，也不会改正文。',
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  children: [
                    for (final r in list)
                      _reviewCardFor(context, state, r, sorted),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _batchAccept(AppState state, List<String> ids) async {
    if (ids.isEmpty) return;
    final ok = await confirmDialog(
      context,
      title: '接受全部待批阅（${ids.length} 条）？',
      message:
          '能自动替换的会直接修改正文并自动存快照；引用类标记为已核实；其余仅标记为已处理。锁定块上的替换会跳过。',
      confirmText: '全部接受',
    );
    if (ok != true) return;
    final n = state.acceptReviews(widget.projectId, ids);
    if (mounted) showSnack(context, '已接受 $n 条批阅请求');
  }

  Future<void> _batchReject(AppState state, List<String> ids) async {
    if (ids.isEmpty) return;
    final ok = await confirmDialog(
      context,
      title: '拒绝全部待批阅（${ids.length} 条）？',
      message: '拒绝后正文不变；之后仍可在批阅列表里查看，但不能恢复为待批阅。',
      confirmText: '全部拒绝',
      danger: true,
    );
    if (ok != true) return;
    final n = state.rejectReviews(widget.projectId, ids);
    if (mounted) showSnack(context, '已拒绝 $n 条批阅请求');
  }

  Widget _questionsView(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final turns = <String>[];
    for (final q in p.questions) {
      if (!turns.contains(q.turnId)) turns.add(q.turnId);
    }
    int pendingOf(String t) =>
        p.questions.where((q) => q.turnId == t && q.status == 'pending').length;
    turns.sort((a, b) => pendingOf(b).compareTo(pendingOf(a)));
    final pending = p.questions.where((q) => q.status == 'pending').length;
    if (turns.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          EmptyHint(
            icon: Icons.help_outline_rounded,
            title: '还没有问题卡',
            subtitle:
                '在「编辑 / 建议」模式里，AI 动手前如果缺少关键信息，会一次抛出 1–5 个问题卡（单选、多选、填空、确认、素材选择）。\n你回答后点「提交并继续」，AI 就接着改；没回答的可以跳过，问题也可以稍后再答。',
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: pal.accentSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(Icons.help_outline_rounded, size: 15, color: pal.accentDeep),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  pending > 0
                      ? 'AI 正在等你回答 $pending 个问题（可部分回答，未答的按跳过处理）'
                      : '问题都答完了：可以修改答案后重新提交，AI 会接着处理',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: pal.accentDeep),
                ),
              ),
            ],
          ),
        ),
        for (final t in turns)
          _QuestionGroupCard(
            key: ValueKey('qtab_$t'),
            projectId: widget.projectId,
            turnId: t,
            forceExpanded: true,
          ),
      ],
    );
  }

  // ------------------------------ 输入区 ------------------------------

  Widget _composer(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final mode = chatModeParse(p.chatMode);
    final targets = _targets(state, p);
    final scopeLabel = chatScopeLabel(_scope);
    final running = state.queue
        .where((j) => j.projectId == widget.projectId && j.active)
        .toList();
    final active = running.isEmpty ? null : running.first;
    final hint = switch (mode) {
      ChatMode.chat => '聊天模式：只聊写法，不会修改正文…',
      ChatMode.suggest => '建议模式：说说你的想法，AI 先给意见，必要时生成提案…',
      ChatMode.edit => '编辑模式：告诉 AI 怎么改（$scopeLabel），生成提案后由你接受…',
      ChatMode.review => '批阅模式：说说想重点批阅什么，AI 会生成批阅请求卡…',
    };
    final String tHint;
    if (targets.isEmpty) {
      if (_scope == 'current' && _focusBlockId.isEmpty) {
        tHint = '先在左侧点一个段落设为当前块';
      } else if (_scope == 'selected') {
        tHint = '先勾选至少一个块（点段落左边的圆圈）';
      } else if (mode == ChatMode.chat) {
        tHint = '聊天不需要可改块；想让它改正文请切到「编辑 / 建议」';
      } else {
        tHint = '这个范围里没有可处理的块（锁定 / 空块 / 表格跳过）';
      }
    } else {
      tHint =
          '将处理 $scopeLabel 的 ${targets.length} 个块${mode == ChatMode.chat ? '（仅作参考，不会改正文）' : '；锁定块跳过，接受前自动快照'}';
    }
    return Container(
      decoration: BoxDecoration(
        color: pal.card,
        border: Border(top: BorderSide(color: pal.line)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  targets.isEmpty
                      ? Icons.warning_amber_rounded
                      : (mode == ChatMode.chat
                          ? Icons.lock_outline_rounded
                          : Icons.center_focus_strong_rounded),
                  size: 13,
                  color: targets.isEmpty ? pal.warn : pal.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    tHint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 10.5,
                        color: targets.isEmpty ? pal.warn : pal.muted,
                        height: 1.3),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final c in _commands)
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _send(state, c.cmd),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: pal.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(c.icon, size: 12, color: pal.accentDeep),
                              const SizedBox(width: 3),
                              Text(c.cmd,
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: pal.text)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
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
                      hintText: hint,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                if (active != null) ...[
                  IconButton.filled(
                    tooltip: '停止当前生成',
                    onPressed: () => state.cancelTask(active.id),
                    icon: const Icon(Icons.stop_rounded, size: 20),
                    style: IconButton.styleFrom(
                      backgroundColor: pal.ink,
                      foregroundColor: pal.onInk,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                IconButton.filled(
                  tooltip: mode == ChatMode.chat
                      ? '发送（聊天，不会改正文）'
                      : '发送（${mode.label}）',
                  onPressed: () => _send(state, _ctrl.text),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  style: IconButton.styleFrom(
                    backgroundColor: pal.accent,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '快捷指令：/改这段 /加古诗 /评价 /精修 /批阅（也可点上方胶囊）；对话里的提案与批阅都要你点接受才会改正文。',
              style: TextStyle(fontSize: 10, color: pal.muted, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSnack(context, '已复制回复内容');
  }
}

// ===========================================================================
// 小组件：思考过程 / 工具调用 / 提案卡 / 批阅卡 / 问题组
// ===========================================================================

/// AI 回复里的「深度思考过程」折叠块：默认折叠、可关闭、不写入正文。
class _ReasoningBlock extends StatefulWidget {
  final String text;

  const _ReasoningBlock({required this.text});

  @override
  State<_ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<_ReasoningBlock> {
  bool _open = false;
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    if (_hidden) {
      return Row(
        children: [
          Icon(Icons.psychology_alt_outlined, size: 13, color: pal.muted),
          const SizedBox(width: 4),
          Text('思考过程已隐藏',
              style: TextStyle(fontSize: 11, color: pal.muted)),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => setState(() => _hidden = false),
            child: Text('显示',
                style: TextStyle(
                    fontSize: 11,
                    color: pal.accentDeep,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      );
    }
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
                  Expanded(
                    child: Text('思考过程（默认折叠，不写入正文）',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: pal.warn)),
                  ),
                  InkWell(
                    onTap: () => setState(() {
                      _hidden = true;
                      _open = false;
                    }),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.close_rounded,
                          size: 14, color: pal.muted),
                    ),
                  ),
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

/// 工具调用记录：调用中 / 成功 / 失败 / 结果摘要，可展开；失败必须写明原因。
class _ToolCallsView extends StatefulWidget {
  final List<ToolCall> tools;

  const _ToolCallsView({required this.tools});

  @override
  State<_ToolCallsView> createState() => _ToolCallsViewState();
}

class _ToolCallsViewState extends State<_ToolCallsView> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final failed = widget.tools.where((t) => t.status == 'failed').length;
    final running = widget.tools.where((t) => t.status == 'running').length;
    final summary = running > 0
        ? '${widget.tools.length} 次调用 · 进行中'
        : (failed > 0
            ? '${widget.tools.length} 次调用 · $failed 次失败'
            : '${widget.tools.length} 次调用 · 全部成功');
    return Container(
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
            color: failed > 0 ? pal.bad.withValues(alpha: .35) : pal.line),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                children: [
                  Icon(Icons.build_circle_outlined,
                      size: 13, color: failed > 0 ? pal.bad : pal.muted),
                  const SizedBox(width: 4),
                  Text('工具调用',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: pal.text)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 10.5,
                            color: failed > 0 ? pal.bad : pal.muted)),
                  ),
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
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 7),
              child: Column(
                children: [
                  for (final t in widget.tools)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: t.status == 'running'
                                ? CircularProgressIndicator(
                                    strokeWidth: 2, color: pal.accent)
                                : Icon(
                                    t.status == 'failed'
                                        ? Icons.error_outline_rounded
                                        : (t.status == 'skipped'
                                            ? Icons.remove_circle_outline_rounded
                                            : Icons.check_circle_outline_rounded),
                                    size: 14,
                                    color: t.status == 'failed'
                                        ? pal.bad
                                        : (t.status == 'skipped'
                                            ? pal.muted
                                            : pal.good),
                                  ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(t.name,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: pal.text)),
                                    if (t.summary.isNotEmpty) ...[
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(t.summary,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                color: pal.muted)),
                                      ),
                                    ],
                                  ],
                                ),
                                if (t.status == 'failed' && t.error.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 1),
                                    child: Text('失败原因：${t.error}',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            color: pal.bad,
                                            height: 1.35)),
                                  ),
                                if (t.detail.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 1),
                                    child: Text(t.detail,
                                        style: TextStyle(
                                            fontSize: 10,
                                            color: pal.muted,
                                            height: 1.35)),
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
        ],
      ),
    );
  }
}

/// 修订提案卡：diff 预览 + 理由 + 接受 / 拒绝 / 改一改 / 部分接受。
class _ProposalCard extends StatelessWidget {
  final RevisionProposal prop;
  final int blockIndex;
  final bool active;
  final VoidCallback onPreview;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onRevise;
  final VoidCallback onPartial;

  const _ProposalCard({
    required this.prop,
    required this.blockIndex,
    required this.active,
    required this.onPreview,
    required this.onAccept,
    required this.onReject,
    required this.onRevise,
    required this.onPartial,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final pending = prop.status == ProposalStatus.pending;
    final statusColor = switch (prop.status) {
      ProposalStatus.pending => pal.accentDeep,
      ProposalStatus.accepted => pal.good,
      ProposalStatus.partial => pal.warn,
      ProposalStatus.rejected => pal.muted,
      ProposalStatus.expired => pal.muted,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onPreview,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: active
                    ? pal.accent
                    : (pending
                        ? pal.accent.withValues(alpha: .35)
                        : pal.line),
                width: active ? 1.8 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.rate_review_outlined,
                        size: 14, color: statusColor),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        prop.title.isEmpty ? prop.kind.label : prop.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: pal.text),
                      ),
                    ),
                    if (blockIndex > 0) ...[
                      Pill('块 $blockIndex', color: pal.muted),
                      const SizedBox(width: 4),
                    ],
                    Pill(prop.status.label, color: statusColor),
                    if (active) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.visibility_rounded,
                          size: 14, color: pal.accentDeep),
                    ],
                  ],
                ),
                if (prop.reason.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('理由：${prop.reason}',
                        style: TextStyle(
                            fontSize: 11.5, color: pal.muted, height: 1.45)),
                  ),
                const SizedBox(height: 6),
                if (pending || active)
                  InlineDiffView(
                    original: prop.originalText,
                    revised: prop.revisedText,
                    fontSize: 12.5,
                    showLegend: pending,
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: pal.bg,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: pal.line),
                    ),
                    child: Text(
                      prop.status == ProposalStatus.rejected ||
                              prop.status == ProposalStatus.expired
                          ? '原文：${prop.originalText}'
                          : '现在的正文：${prop.revisedText}',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5, height: 1.5, color: pal.muted),
                    ),
                  ),
                if (pending) ...[
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: onAccept,
                        icon: const Icon(Icons.check_rounded, size: 15),
                        label: const Text('接受'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: onReject,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(fontSize: 11.5),
                        ),
                        child: const Text('拒绝'),
                      ),
                      OutlinedButton(
                        onPressed: onRevise,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(fontSize: 11.5),
                        ),
                        child: const Text('改一改'),
                      ),
                      OutlinedButton(
                        onPressed: onPartial,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(fontSize: 11.5),
                        ),
                        child: const Text('部分接受'),
                      ),
                      Text('点卡片在文档里预览',
                          style: TextStyle(fontSize: 10, color: pal.muted)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 批阅请求卡：接受（能自动替换就改正文）/ 拒绝。
class _ReviewCard extends StatelessWidget {
  final String projectId;
  final ReviewRequest review;
  final int blockIndex;

  const _ReviewCard({
    required this.projectId,
    required this.review,
    required this.blockIndex,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final r = review;
    final color = reviewColor(pal, r.type);
    final canAuto = r.quote.isNotEmpty && r.replacement.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: r.pending ? pal.card : pal.cardAlt.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: r.pending ? color.withValues(alpha: .4) : pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(r.typeLabel,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: color)),
              ),
              const SizedBox(width: 5),
              if (blockIndex > 0) ...[
                Pill('块 $blockIndex', color: pal.muted),
                const SizedBox(width: 4),
              ],
              Pill(r.source == 'ai' ? 'AI 批阅' : '规则批阅', color: pal.muted),
              const Spacer(),
              if (!r.pending)
                Pill(r.statusLabel,
                    color: r.status == 'accepted' ? pal.good : pal.muted),
            ],
          ),
          const SizedBox(height: 5),
          Text(r.issue,
              style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: r.pending ? pal.text : pal.muted)),
          if (r.quote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                decoration: BoxDecoration(
                  color: pal.bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: pal.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('原文：',
                            style:
                                TextStyle(fontSize: 10.5, color: pal.muted)),
                        Expanded(
                          child: Text(r.quote,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.45,
                                  color: pal.text)),
                        ),
                      ],
                    ),
                    if (r.replacement.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('改为：',
                                style: TextStyle(
                                    fontSize: 10.5, color: pal.good)),
                            Expanded(
                              child: Text(r.replacement,
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.45,
                                      fontWeight: FontWeight.w600,
                                      color: pal.good)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (r.reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(r.reason,
                  style:
                      TextStyle(fontSize: 11, color: pal.muted, height: 1.45)),
            ),
          if (r.pending)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  FilledButton.icon(
                    onPressed: () {
                      final err = state.acceptReview(projectId, r.id);
                      if (err != null) {
                        showSnack(context, err);
                      } else {
                        showSnack(
                            context,
                            r.citationId.isNotEmpty
                                ? '已标记为已核实'
                                : (canAuto
                                    ? '已按批阅修改正文（已自动存快照）'
                                    : '已标记为已处理'));
                      }
                    },
                    icon: const Icon(Icons.check_rounded, size: 15),
                    label: Text(
                      r.citationId.isNotEmpty
                          ? '标记已核实'
                          : (canAuto ? '接受并修改' : '标记已处理'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () {
                      state.rejectReview(projectId, r.id);
                      showSnack(context, '已拒绝这条批阅请求，正文不变');
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(fontSize: 11.5),
                    ),
                    child: const Text('拒绝'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 作文块内联显示的批阅气泡：问题 + 接受 / 拒绝。
class _InlineReviewRow extends StatelessWidget {
  final String projectId;
  final ReviewRequest review;

  const _InlineReviewRow({required this.projectId, required this.review});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final r = review;
    final color = reviewColor(pal, r.type);
    final canAuto = r.quote.isNotEmpty && r.replacement.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(7, 5, 4, 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: .3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.fact_check_outlined, size: 13, color: color),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r.typeLabel}：${r.issue}',
                    style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: pal.text)),
                if (canAuto)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('「${r.quote}」→「${r.replacement}」',
                        style: TextStyle(
                            fontSize: 10.5, color: pal.muted, height: 1.4)),
                  ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () {
              final err = state.acceptReview(projectId, r.id);
              if (err != null) showSnack(context, err);
            },
            child: Text(
                r.citationId.isNotEmpty ? '核实' : (canAuto ? '接受' : '已处理'),
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => state.rejectReview(projectId, r.id),
            child:
                Text('拒绝', style: TextStyle(fontSize: 11, color: pal.muted)),
          ),
        ],
      ),
    );
  }
}

/// 问题组卡：一次收集 AI 抛出的多个问题，填完「提交并继续」；可跳过 / 稍后 / 修改重提。
class _QuestionGroupCard extends StatefulWidget {
  final String projectId;
  final String turnId;
  final bool forceExpanded;

  const _QuestionGroupCard({
    super.key,
    required this.projectId,
    required this.turnId,
    this.forceExpanded = false,
  });

  @override
  State<_QuestionGroupCard> createState() => _QuestionGroupCardState();
}

class _QuestionGroupCardState extends State<_QuestionGroupCard> {
  final Map<String, TextEditingController> _ctrls = {};
  bool _later = false;

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(AiQuestion q) =>
      _ctrls.putIfAbsent(q.id, () => TextEditingController(text: q.answerText));

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const SizedBox.shrink();
    final qs = p.questions.where((q) => q.turnId == widget.turnId).toList();
    if (qs.isEmpty) return const SizedBox.shrink();
    final pending = qs.where((q) => q.status == 'pending').length;
    final busy = state.queue.any((j) => j.turnId == widget.turnId && j.active);
    final waiting = state.queue.any((j) => j.turnId == widget.turnId && j.waiting);
    final expanded = widget.forceExpanded || !_later;

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _later = false),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: pal.accentSoft.withValues(alpha: .65),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.accent.withValues(alpha: .35)),
            ),
            child: Row(
              children: [
                Icon(Icons.help_outline_rounded,
                    size: 15, color: pal.accentDeep),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    pending > 0
                        ? 'AI 正在等你回答 $pending 个问题（稍后处理）'
                        : 'AI 的问题（${qs.length} 个）· 已回答',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: pal.accentDeep),
                  ),
                ),
                Text('展开',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: pal.accentDeep)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
            color:
                pending > 0 ? pal.accent.withValues(alpha: .45) : pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline_rounded, size: 15, color: pal.accentDeep),
              const SizedBox(width: 5),
              Text('AI 的问题（${qs.length} 个）',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const SizedBox(width: 6),
              if (pending > 0)
                Pill('待回答 $pending', color: pal.accentDeep)
              else
                Pill(busy ? 'AI 正在继续…' : '已回答',
                    color: busy ? pal.warn : pal.good),
              const Spacer(),
              if (pending > 0 && !widget.forceExpanded)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => setState(() => _later = true),
                  child: Text('稍后',
                      style: TextStyle(fontSize: 11.5, color: pal.muted)),
                ),
            ],
          ),
          for (var i = 0; i < qs.length; i++)
            _questionCard(context, state, p, qs[i], i + 1),
          const SizedBox(height: 5),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy
                  ? null
                  : () => state.submitAnswers(widget.projectId, widget.turnId),
              icon: Icon(
                  pending > 0 ? Icons.send_rounded : Icons.refresh_rounded,
                  size: 16),
              label: Text(
                busy
                    ? 'AI 正在继续…'
                    : (pending > 0
                        ? '提交并继续（$pending 个未回答按跳过）'
                        : (waiting ? '提交并继续' : '修改回答并重新提交')),
                style: const TextStyle(fontSize: 12.5),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 36),
              ),
            ),
          ),
          if (pending > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '可以只回答一部分：没回答的按「跳过」处理；也可以点「稍后」先继续写，问题会留在「只看问题」里。',
                style: TextStyle(fontSize: 10, color: pal.muted, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }

  Widget _questionCard(
      BuildContext context, AppState state, Project p, AiQuestion q, int index) {
    final pal = context.pal;
    final options =
        q.kind == 'material' ? [for (final m in p.materials) m.title] : q.options;
    return Container(
      margin: const EdgeInsets.only(top: 5),
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('$index.',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: pal.muted)),
              const SizedBox(width: 4),
              Pill(questionKindLabel(q.kind), color: pal.ink),
              const SizedBox(width: 4),
              if (q.status == 'skipped')
                Pill('已跳过', color: pal.muted)
              else if (q.status == 'answered')
                Pill('已回答', color: pal.good),
              const Spacer(),
              if (q.status == 'pending')
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    _ctrls[q.id]?.clear();
                    state.skipQuestion(widget.projectId, q.id);
                  },
                  child:
                      Text('跳过', style: TextStyle(fontSize: 11, color: pal.muted)),
                )
              else
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    _ctrls[q.id]?.clear();
                    state.setQuestionAnswer(widget.projectId, q.id, []);
                  },
                  child: Text(q.status == 'skipped' ? '重新回答' : '重答',
                      style: TextStyle(fontSize: 11, color: pal.accentDeep)),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 1, bottom: 4),
            child: Text(q.prompt,
                style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    color: pal.text)),
          ),
          if (q.kind == 'fill')
            TextField(
              controller: _ctrlFor(q),
              minLines: 1,
              maxLines: 3,
              style: const TextStyle(fontSize: 12.5),
              decoration: const InputDecoration(
                hintText: '写下你的回答…',
                isDense: true,
              ),
              onChanged: (v) =>
                  state.setQuestionAnswer(widget.projectId, q.id, [v]),
            )
          else ...[
            if (options.isEmpty && q.kind == 'material')
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('素材库为空：可点「其他…」手动填写',
                    style: TextStyle(fontSize: 11, color: pal.muted)),
              ),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final opt in options)
                  if (q.kind == 'multi')
                    FilterChip(
                      label: Text(opt, style: const TextStyle(fontSize: 11.5)),
                      selected: q.answer.contains(opt),
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) {
                        final next = [...q.answer];
                        if (v) {
                          if (!next.contains(opt)) next.add(opt);
                        } else {
                          next.remove(opt);
                        }
                        state.setQuestionAnswer(widget.projectId, q.id, next);
                      },
                    )
                  else
                    ChoiceChip(
                      label: Text(opt, style: const TextStyle(fontSize: 11.5)),
                      selected: q.answer.contains(opt),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        final same =
                            q.answer.length == 1 && q.answer.first == opt;
                        state.setQuestionAnswer(
                            widget.projectId, q.id, same ? [] : [opt]);
                      },
                    ),
                if (q.allowCustom ||
                    q.kind == 'material' ||
                    (options.isEmpty && q.kind != 'confirm'))
                  ActionChip(
                    label:
                        const Text('其他…', style: TextStyle(fontSize: 11.5)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      final t = await promptDialog(
                        context,
                        title: '其他答案',
                        hint: '写下你的回答',
                      );
                      if (t == null || t.trim().isEmpty) return;
                      if (q.kind == 'multi') {
                        state.setQuestionAnswer(
                            widget.projectId, q.id, [...q.answer, t.trim()]);
                      } else {
                        state.setQuestionAnswer(
                            widget.projectId, q.id, [t.trim()]);
                      }
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 批阅队列面板（底部弹窗）：按类型筛选、批量接受 / 拒绝；文档内联气泡也用它。
class _ReviewQueueBody extends StatefulWidget {
  final String projectId;
  final String? blockId;
  final String? turnId;

  const _ReviewQueueBody({
    required this.projectId,
    this.blockId,
    this.turnId,
  });

  @override
  State<_ReviewQueueBody> createState() => _ReviewQueueBodyState();
}

class _ReviewQueueBodyState extends State<_ReviewQueueBody> {
  String _type = 'all';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const SizedBox.shrink();
    final sorted = p.sortedBlocks();
    final all = p.reviews
        .where((r) =>
            (widget.blockId == null || r.blockId == widget.blockId) &&
            (widget.turnId == null || r.turnId == widget.turnId))
        .toList();
    final types = ['typo', 'logic', 'citation', 'tone', 'other'];
    final pendingAll = all.where((r) => r.pending).toList();
    final list = all
        .where((r) => _type == 'all' || r.type == _type)
        .toList()
      ..sort((a, b) {
        if (a.pending != b.pending) return a.pending ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    Widget tab(String key, String label, int count) {
      final on = _type == key;
      return Padding(
        padding: const EdgeInsets.only(right: 5),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => setState(() => _type = key),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: on ? pal.accentSoft : pal.bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                  color: on ? pal.accent.withValues(alpha: .5) : pal.line),
            ),
            child: Text('$label $count',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? pal.accentDeep : pal.muted)),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                tab('all', '全部', all.length),
                for (final t in types)
                  if (all.any((r) => r.type == t))
                    tab(t, reviewTypeLabel(t),
                        all.where((r) => r.type == t).length),
              ],
            ),
          ),
        ),
        if (pendingAll.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text('待批阅 ${pendingAll.length} 条（接受后能自动替换的会改正文并存快照）',
                      style: TextStyle(fontSize: 11.5, color: pal.muted)),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: '接受全部待批阅（${pendingAll.length} 条）？',
                      message:
                          '能自动替换的会直接修改正文并自动存快照；引用类标记为已核实；其余仅标记为已处理。锁定块上的替换会跳过。',
                      confirmText: '全部接受',
                    );
                    if (ok != true) return;
                    final n = state.acceptReviews(
                        widget.projectId, pendingAll.map((r) => r.id).toList());
                    if (context.mounted) showSnack(context, '已接受 $n 条批阅请求');
                  },
                  child: const Text('接受全部', style: TextStyle(fontSize: 12)),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: '拒绝全部待批阅（${pendingAll.length} 条）？',
                      message: '拒绝后正文不变。',
                      confirmText: '全部拒绝',
                      danger: true,
                    );
                    if (ok != true) return;
                    final n = state.rejectReviews(
                        widget.projectId, pendingAll.map((r) => r.id).toList());
                    if (context.mounted) showSnack(context, '已拒绝 $n 条批阅请求');
                  },
                  child: Text('拒绝全部',
                      style: TextStyle(fontSize: 12, color: pal.muted)),
                ),
              ],
            ),
          ),
        Expanded(
          child: list.isEmpty
              ? const EmptyHint(
                  icon: Icons.fact_check_outlined,
                  title: '这里没有批阅请求',
                  subtitle:
                      '在「批阅」模式发消息 / 点「立即批阅」，或把主动程度调到「正常 / 积极」后，AI 发现的问题会出现在这里。',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                  children: [
                    for (final r in list)
                      _ReviewCard(
                        projectId: widget.projectId,
                        review: r,
                        blockIndex: blockIndexOf(sorted, r.blockId),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// 打开批阅队列面板；可限定某个块或某一轮对话。
Future<void> showReviewQueueSheet(
  BuildContext context,
  String projectId, {
  String? blockId,
  String? turnId,
}) {
  return showAppSheet<void>(
    context,
    title: blockId == null ? '批阅请求与待批阅队列' : '这一块的批阅请求',
    heightFactor: 0.86,
    builder: (ctx) => _ReviewQueueBody(
      projectId: projectId,
      blockId: blockId,
      turnId: turnId,
    ),
  );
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
          Text(
              '只影响本轮对话 / 文档操作台与技能参数 / 块编辑发出的 AI 请求；其它任务仍按「任务路由」执行。带「推理」标签的模型更适合深度思考。',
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
                '${m.id}${m.capabilities.contains('reasoning') ? ' · 推理' : ''}${m.capabilities.contains('longContext') ? ' · 长上下文' : ''}${m.capabilities.contains('vision') ? ' · 视觉' : ''}',
                currentKey == m.key,
                m.key,
              ),
        ],
      );
    },
  );
}
