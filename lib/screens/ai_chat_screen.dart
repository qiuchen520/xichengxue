import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

// ===========================================================================
// AI 写作对话（独立聊天窗口）
// ===========================================================================

class AiChatScreen extends StatefulWidget {
  final String projectId;

  const AiChatScreen({super.key, required this.projectId});

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  String _scope = 'chapter';
  int _lastCount = -1;

  static const _quick = [
    '帮我看看这篇作文最需要改哪里？',
    '开头怎么改更吸引人？',
    '哪里写得不够具体？怎么补细节？',
    '结尾怎么升华才不空？',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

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

  String _chapterId(Project p) =>
      p.contextScope.chapterId.isNotEmpty
          ? p.contextScope.chapterId
          : (p.chapters.isNotEmpty ? p.chapters.first.id : '');

  void _send(AppState state, String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    final busy = state.queue.any((j) =>
        j.active && j.projectId == widget.projectId && j.task == AiTask.chat);
    if (busy) {
      showSnack(context, 'AI 还在回复，稍等一下…');
      return;
    }
    _ctrl.clear();
    state.sendChatMessage(widget.projectId, text);
    _scrollToBottom();
  }

  Future<void> _suggestUpdate(AppState state, String suggestion) async {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final cid = _chapterId(p);
    showSnack(
      context,
      '已提交：按这条建议修改（${_scope == 'chapter' ? '当前章节' : '全文'}），完成后到正文「待审阅修订提案」逐条查看',
    );
    await state.suggestReviseAction(
      widget.projectId,
      suggestion,
      scope: _scope,
      chapterId: cid,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('AI 写作对话')),
        body: const EmptyHint(
          icon: Icons.forum_outlined,
          title: '文档不存在',
          subtitle: '可以回到首页重新打开。',
        ),
      );
    }
    final msgs = p.chatHistory;
    final busy = state.queue.any((j) =>
        j.active && j.projectId == widget.projectId && j.task == AiTask.chat);
    final failed = state.queue
        .where((j) =>
            j.projectId == widget.projectId &&
            j.task == AiTask.chat &&
            j.status == QueueStatus.failed)
        .toList();
    if (msgs.length != _lastCount) {
      _lastCount = msgs.length;
      _scrollToBottom();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 写作对话'),
        actions: [
          if (msgs.isNotEmpty)
            IconButton(
              tooltip: '清空对话',
              onPressed: () async {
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lightbulb_outline_rounded,
                            size: 14, color: pal.accentDeep),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '像聊天一样问 AI；点自己消息下面的「按这条建议修改正文」，它就会按这句话生成修订提案（不会直接覆盖原文，需你接受）。',
                            style: TextStyle(
                                fontSize: 11, color: pal.muted, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Text('修改范围',
                            style: TextStyle(fontSize: 12, color: pal.muted)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                  value: 'chapter', label: Text('当前章节')),
                              ButtonSegment(value: 'full', label: Text('全文')),
                            ],
                            selected: {_scope},
                            onSelectionChanged: (v) =>
                                setState(() => _scope = v.first),
                            style: ButtonStyle(
                              visualDensity: VisualDensity.compact,
                              textStyle: WidgetStateProperty.all(
                                  const TextStyle(fontSize: 12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: pal.line),
              Expanded(
                child: msgs.isEmpty && !busy
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                        children: [
                          const EmptyHint(
                            icon: Icons.forum_outlined,
                            title: '和 AI 聊聊这篇作文',
                            subtitle: '可以问它哪里最需要改、某一段怎么写更好，也可以直接写一条修改建议；\n聊完点消息下的按钮，它就会把建议变成可审阅的修订提案。',
                          ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final q in _quick)
                                ActionChip(
                                  label: Text(q,
                                      style: const TextStyle(fontSize: 12)),
                                  onPressed: () => _send(state, q),
                                ),
                            ],
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                        itemCount: msgs.length + (busy ? 1 : 0),
                        itemBuilder: (ctx, i) {
                          if (i >= msgs.length) return _typing(context);
                          return _bubble(context, state, msgs[i]);
                        },
                      ),
              ),
              if (failed.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                  decoration: BoxDecoration(
                    color: pal.bad.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: pal.bad.withValues(alpha: .3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded,
                          size: 15, color: pal.bad),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'AI 回复失败：${failed.first.error}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, color: pal.bad, height: 1.4),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => state.retryTask(failed.first.id),
                        child: const Text('重试',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (v) => _send(state, v),
                          decoration: const InputDecoration(
                            hintText: '问写法、让它点评、提修改建议…（回车发送）',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        tooltip: '发送',
                        onPressed: () => _send(state, _ctrl.text),
                        icon: const Icon(Icons.send_rounded, size: 19),
                        style: IconButton.styleFrom(
                          backgroundColor: pal.accent,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typing(BuildContext context) {
    final pal = context.pal;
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
          Text('AI 正在思考…',
              style: TextStyle(fontSize: 12, color: pal.muted)),
        ],
      ),
    );
  }

  Widget _bubble(BuildContext context, AppState state, ChatMessage m) {
    final pal = context.pal;
    final isUser = m.role == 'user';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 620),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            decoration: BoxDecoration(
              color: isUser ? pal.ink : pal.card,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(isUser ? 14 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 14),
              ),
              border: isUser ? null : Border.all(color: pal.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isUser
                          ? Icons.person_outline_rounded
                          : Icons.auto_awesome_rounded,
                      size: 12,
                      color: isUser ? pal.gold : pal.accentDeep,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isUser ? '我' : 'AI',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: isUser ? pal.gold : pal.accentDeep,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(
                  m.content,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.65,
                    color: isUser ? pal.onInk : pal.text,
                  ),
                ),
              ],
            ),
          ),
          if (isUser)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: TextButton.icon(
                onPressed: () => _suggestUpdate(state, m.content),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                label: Text(
                  '按这条建议修改正文（${_scope == 'chapter' ? '当前章节' : '全文'}）',
                  style: const TextStyle(fontSize: 11.5),
                ),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ===========================================================================
// 向 AI 提修改建议（范围级一句话指令）
// ===========================================================================

Future<void> showAiSuggestSheet(
  BuildContext context,
  String projectId, {
  String? chapterId,
  String? initialBlockId,
}) {
  return showAppSheet<void>(
    context,
    title: '向 AI 提修改建议',
    heightFactor: 0.9,
    builder: (ctx) => _AiSuggestSheet(
      projectId: projectId,
      chapterId: chapterId,
      initialBlockId: initialBlockId,
    ),
  );
}

class _AiSuggestSheet extends StatefulWidget {
  final String projectId;
  final String? chapterId;
  final String? initialBlockId;

  const _AiSuggestSheet({
    required this.projectId,
    this.chapterId,
    this.initialBlockId,
  });

  @override
  State<_AiSuggestSheet> createState() => _AiSuggestSheetState();
}

class _AiSuggestSheetState extends State<_AiSuggestSheet> {
  late String _scope;
  String? _blockId;
  final TextEditingController _ctrl = TextEditingController();

  static const _quick = [
    '全文再生动具体一点，多写动作、神态和细节',
    '语言更精炼，删掉重复和啰嗦的句子',
    '去掉“首先、其次、最后”这类模板化表达',
    '语气更符合我的年级，别像大人写的',
    '结尾再点一下题，但别喊口号',
  ];

  @override
  void initState() {
    super.initState();
    _scope = widget.initialBlockId != null ? 'block' : 'chapter';
    _blockId = widget.initialBlockId;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _appendQuick(String s) {
    final cur = _ctrl.text.trim();
    setState(() {
      _ctrl.text = cur.isEmpty ? s : '$cur；$s';
      _ctrl.selection =
          TextSelection.collapsed(offset: _ctrl.text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const EmptyHint(title: '文档不存在');
    final chapterId = widget.chapterId ??
        (p.contextScope.chapterId.isNotEmpty
            ? p.contextScope.chapterId
            : (p.chapters.isNotEmpty ? p.chapters.first.id : ''));
    final blocks = p
        .sortedBlocks()
        .where((b) =>
            b.type != BlockType.image &&
            b.type != BlockType.table &&
            b.text.trim().isNotEmpty)
        .toList();
    if (_blockId != null && !blocks.any((b) => b.id == _blockId)) {
      _blockId = null;
    }
    if (_scope == 'block' && _blockId == null && blocks.isNotEmpty) {
      _blockId = blocks.first.id;
    }
    final targets = state.suggestTargets(
      widget.projectId,
      scope: _scope,
      blockId: _blockId,
      chapterId: chapterId,
    );
    final scopeLabel = _scope == 'block'
        ? '当前块'
        : (_scope == 'chapter' ? '当前章节' : '全文');

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              Text(
                '用一句话告诉 AI 你想怎么改，它会只对需要改动的块生成修订提案；锁定块、空块与表格/图片块自动跳过。不直接改原文，接受前自动快照。',
                style: TextStyle(
                    fontSize: 12.5, color: pal.muted, height: 1.55),
              ),
              const SizedBox(height: 12),
              Text('修改范围',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                      value: 'block',
                      label: Text('当前块'),
                      icon: Icon(Icons.crop_portrait_rounded, size: 15)),
                  ButtonSegment(
                      value: 'chapter',
                      label: Text('当前章节'),
                      icon: Icon(Icons.folder_open_outlined, size: 15)),
                  ButtonSegment(
                      value: 'full',
                      label: Text('全文'),
                      icon: Icon(Icons.article_outlined, size: 15)),
                ],
                selected: {_scope},
                onSelectionChanged: (v) => setState(() => _scope = v.first),
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle:
                      WidgetStateProperty.all(const TextStyle(fontSize: 12)),
                ),
              ),
              if (_scope == 'block') ...[
                const SizedBox(height: 8),
                if (blocks.isEmpty)
                  Text('当前没有可修改的正文块。',
                      style: TextStyle(fontSize: 12, color: pal.muted))
                else
                  DropdownButtonFormField<String>(
                    value: _blockId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '选择要修改的块',
                      isDense: true,
                    ),
                    items: [
                      for (final b in blocks)
                        DropdownMenuItem(
                          value: b.id,
                          child: Text(
                            '${excerpt(b.text, 26)}${b.isLocked ? '（已锁定）' : ''}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: b.isLocked ? pal.muted : pal.text,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _blockId = v),
                  ),
              ],
              const SizedBox(height: 12),
              Text('你的修改建议',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const SizedBox(height: 6),
              TextField(
                controller: _ctrl,
                autofocus: false,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: '如：全文更生动一点，多写动作和神态；第二段补一个具体细节；去掉“首先其次最后”…',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final q in _quick)
                    ActionChip(
                      label: Text(q, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _appendQuick(q),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: targets.isEmpty
                      ? pal.bad.withValues(alpha: .08)
                      : pal.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      targets.isEmpty
                          ? Icons.warning_amber_rounded
                          : Icons.center_focus_strong_rounded,
                      size: 16,
                      color: targets.isEmpty ? pal.bad : pal.accentDeep,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        targets.isEmpty
                            ? '这个范围里没有可修改的块（锁定 / 空块会被跳过，请先解锁或选择其它范围）。'
                            : '将处理 $scopeLabel 的 ${targets.length} 个块，其余块不动；锁定块会自动跳过。',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: targets.isEmpty ? pal.bad : pal.accentDeep,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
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
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: () {
                      final text = _ctrl.text.trim();
                      if (text.isEmpty) {
                        showSnack(context, '先写下你的修改建议');
                        return;
                      }
                      if (targets.isEmpty) {
                        showSnack(context, '这个范围里没有可修改的块');
                        return;
                      }
                      final scope = _scope;
                      final blockId = _blockId;
                      final chapter =
                          _scope == 'chapter' ? chapterId : widget.chapterId;
                      Navigator.of(context).pop();
                      state.suggestReviseAction(
                        widget.projectId,
                        text,
                        scope: scope,
                        blockId: blockId,
                        chapterId: chapter,
                      );
                    },
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                    label: const Text('让 AI 按建议修改（生成提案）'),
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
