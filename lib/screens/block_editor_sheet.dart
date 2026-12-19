import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/templates.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'ai_chat_screen.dart';

/// 新增批注弹窗（返回是否已添加）。
Future<bool> showAddAnnotationDialog(
  BuildContext context,
  String projectId, {
  required String targetId,
  String quote = '',
  AnnotationType initialType = AnnotationType.suggestion,
  String initialContent = '',
  String targetType = 'block',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _AddAnnotationDialog(
      projectId: projectId,
      targetId: targetId,
      quote: quote,
      initialType: initialType,
      initialContent: initialContent,
      targetType: targetType,
    ),
  );
  return ok ?? false;
}

class _AddAnnotationDialog extends StatefulWidget {
  final String projectId;
  final String targetId;
  final String quote;
  final AnnotationType initialType;
  final String initialContent;
  final String targetType;

  const _AddAnnotationDialog({
    required this.projectId,
    required this.targetId,
    required this.quote,
    required this.initialType,
    required this.initialContent,
    required this.targetType,
  });

  @override
  State<_AddAnnotationDialog> createState() => _AddAnnotationDialogState();
}

class _AddAnnotationDialogState extends State<_AddAnnotationDialog> {
  late final TextEditingController _ctrl;
  late AnnotationType _type;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialContent);
    _type = widget.initialType;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AlertDialog(
      title: const Text('新增批注'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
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
              if (widget.quote.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: pal.bg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border(left: BorderSide(color: pal.accent, width: 3)),
                  ),
                  child: Text(
                    '选中：${widget.quote.trim()}',
                    style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.5),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: '写下你的想法、疑问或修改要求…',
                ),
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
            final t = _ctrl.text.trim();
            if (t.isEmpty) {
              showSnack(context, '请先写下批注内容');
              return;
            }
            context.read<AppState>().addAnnotation(
                  widget.projectId,
                  targetType: widget.targetType,
                  targetId: widget.targetId,
                  quote: widget.quote,
                  content: t,
                  type: _type,
                );
            Navigator.pop(context, true);
          },
          child: const Text('添加批注'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 正文块编辑 + 选区工具条
// ---------------------------------------------------------------------------

Future<void> showBlockEditorSheet(
    BuildContext context, String projectId, String blockId) {
  return showAppSheet<void>(
    context,
    title: '编辑正文块',
    heightFactor: 0.94,
    builder: (ctx) => _BlockEditorSheet(projectId: projectId, blockId: blockId),
  );
}

class _BlockEditorSheet extends StatefulWidget {
  final String projectId;
  final String blockId;

  const _BlockEditorSheet({required this.projectId, required this.blockId});

  @override
  State<_BlockEditorSheet> createState() => _BlockEditorSheetState();
}

class _BlockEditorSheetState extends State<_BlockEditorSheet> {
  late final TextEditingController _ctrl;
  String _tone = '保持原风格';
  double _length = 0;
  bool _deepThink = false;
  String _modelKey = '';

  static const _tones = [
    '保持原风格',
    '生动具体',
    '细腻生动',
    '严谨有力',
    '自然流畅',
    '书面得体',
    '典雅自然',
  ];
  static const _tags = ['', '论点', '例子', '过渡', '古诗', '结论'];

  @override
  void initState() {
    super.initState();
    final b = context.read<AppState>().projectById(widget.projectId)?.blockById(widget.blockId);
    _ctrl = TextEditingController(text: b?.text ?? '');
    final sp = context.read<AppState>().projectById(widget.projectId)?.skillParams;
    _tone = sp?.tone ?? '保持原风格';
    if (!_tones.contains(_tone)) _tone = '保持原风格';
    _deepThink = sp?.deepThink ?? false;
    _modelKey = sp?.modelKey ?? '';
  }

  void _saveAiOptions(AppState state, {bool? deepThink, String? modelKey}) {
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final sp = p.skillParams.copy();
    if (deepThink != null) sp.deepThink = deepThink;
    if (modelKey != null) sp.modelKey = modelKey;
    state.updateSkillParams(widget.projectId, sp);
  }

  String _modelLabel(AppState state) {
    for (final m in state.data.models) {
      if (m.key == _modelKey) return m.id;
    }
    return _modelKey;
  }

  Future<void> _pickModel(AppState state) async {
    final picked = await showModelPicker(
      context,
      currentKey: _modelKey,
      title: '选择模型（本块修改）',
    );
    if (picked == null || !mounted) return;
    setState(() => _modelKey = picked);
    _saveAiOptions(state, modelKey: picked);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _selectedText() {
    final sel = _ctrl.selection;
    if (!sel.isValid || sel.isCollapsed) return '';
    final start = sel.start < 0 ? 0 : sel.start;
    final end = sel.end > _ctrl.text.length ? _ctrl.text.length : sel.end;
    if (end <= start) return '';
    return _ctrl.text.substring(start, end);
  }

  String _scopePhrase(String sel, String whole) =>
      sel.isEmpty ? whole : '只处理选中的文字「$sel」，块内其余文字保持原样。';

  Future<void> _runAi(ProposalKind kind) async {
    final state = context.read<AppState>();
    final block = state.projectById(widget.projectId)?.blockById(widget.blockId);
    if (block == null) return;
    if (block.isLocked) {
      showSnack(context, '该块已锁定，请先在上方解锁');
      return;
    }
    if (block.text.trim().isEmpty) {
      showSnack(context, '这个块还没有内容');
      return;
    }
    final sel = _selectedText();
    String instruction = '';
    if (kind == ProposalKind.rewrite) {
      final ins = await promptDialog(
        context,
        title: sel.isEmpty ? '改写这一块' : '改写选中的文字',
        hint: '想怎么改？如：更口语一点 / 突出心理活动 / 删掉重复的句子',
        allowEmpty: true,
      );
      if (ins == null) return;
      instruction = '${_scopePhrase(sel, '改写这个块。')}${ins.trim().isEmpty ? '' : '具体要求：${ins.trim()}'}';
    } else if (kind == ProposalKind.expand) {
      instruction =
          '${_scopePhrase(sel, '扩写这个块。')}语气：$_tone；目标约 ${_length > 0 ? _length.round() : '比原文多 30%-60%'} 字；补充细节、动作、神态、心理或论证，不跑题。';
    } else if (kind == ProposalKind.shorten) {
      instruction =
          '${_scopePhrase(sel, '压缩这个块。')}语气：$_tone；目标约 ${_length > 0 ? _length.round() : '原文的 60%'} 字；保留关键信息。';
    } else if (kind == ProposalKind.addExample) {
      instruction = '${_scopePhrase(sel, '为这个块的观点补充一个贴切、真实的具体例子并作一两句分析；不要编造名人名言或数据。')}语气：$_tone。';
    } else if (kind == ProposalKind.addPoem) {
      instruction = '${_scopePhrase(sel, '在恰当位置引用一句贴切的古诗并注明作者/篇名；若没有十分贴切的，保持原文。')}语气：$_tone。';
    } else if (kind == ProposalKind.changeTone) {
      instruction = '${_scopePhrase(sel, '把这个块的语气调整为「$_tone」，内容不变。')}';
    } else if (kind == ProposalKind.addTransition) {
      instruction =
          '${_scopePhrase(sel, '为这个块补充自然、不生硬的过渡句，衔接上下文。')}语气：$_tone。';
    }
    final params = SkillParams(
      scope: '选中块',
      tone: _tone,
      length: _length.round(),
      propose: true,
      lockBlocks: state.projectById(widget.projectId)?.skillParams.lockBlocks ?? false,
      deepThink: _deepThink,
      modelKey: _modelKey,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    await state.reviseBlockAction(
      widget.projectId,
      widget.blockId,
      kind: kind,
      instruction: instruction,
      params: params,
    );
  }

  Future<void> _annotate() async {
    final sel = _selectedText();
    final ok = await showAddAnnotationDialog(
      context,
      widget.projectId,
      targetId: widget.blockId,
      quote: sel,
    );
    if (ok && mounted) {
      Navigator.of(context).pop();
      showSnack(context, '已添加批注，可在「批注」面板查看或让 AI 整改');
    }
  }

  Future<void> _delete() async {
    final state = context.read<AppState>();
    final block = state.projectById(widget.projectId)?.blockById(widget.blockId);
    if (block == null) return;
    if (block.isLocked) {
      showSnack(context, '该块已锁定，解锁后才能删除');
      return;
    }
    final sel = _selectedText();
    if (sel.trim().isEmpty) {
      final ok = await confirmDialog(
        context,
        title: '删除这个块？',
        message: '块删除会先生成删除提案，接受后才会移入回收站；锁定块不会被 AI 删除。',
        confirmText: '生成删除提案',
      );
      if (!ok) return;
      Navigator.of(context).pop();
      state.proposeDeleteBlock(widget.projectId, widget.blockId);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '删除选中的文字？',
      message: '将针对选中的「${excerpt(sel, 30)}」生成一个修订提案（不是直接删除），接受后才会生效。',
      confirmText: '生成提案',
    );
    if (!ok) return;
    Navigator.of(context).pop();
    await state.reviseBlockAction(
      widget.projectId,
      widget.blockId,
      kind: ProposalKind.rewrite,
      instruction: '${_scopePhrase(sel, '')}删除选中的文字「$sel」，其余文字保持原样，并保证句意连贯。',
    );
  }

  Future<void> _openPhraseBank() async {
    final sel = _selectedText();
    final newText = await showPhraseBankSheet(
      context,
      text: _ctrl.text,
      selection: sel,
    );
    if (newText != null && mounted) {
      _ctrl.text = newText;
      _ctrl.selection = TextSelection.collapsed(offset: newText.length);
      final state = context.read<AppState>();
      state.updateBlockText(widget.projectId, widget.blockId, newText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final block = state.projectById(widget.projectId)?.blockById(widget.blockId);
    if (block == null) {
      return const EmptyHint(title: '这个块已不存在');
    }
    final locked = block.isLocked;
    final pending = state
            .projectById(widget.projectId)
            ?.proposals
            .where((x) =>
                x.targetBlockId == widget.blockId &&
                x.status == ProposalStatus.pending)
            .length ??
        0;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
            children: [
              if (locked)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.warn.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_rounded, size: 15, color: pal.warn),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '该块已锁定：AI 精修与改写会跳过它，需先解锁再修改或让 AI 处理。',
                          style: TextStyle(fontSize: 12, color: pal.warn, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              if (pending > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '这个块有 $pending 个待审阅提案；继续手改会让旧提案过期。',
                    style: TextStyle(fontSize: 11.5, color: pal.warn),
                  ),
                ),
              Row(
                children: [
                  Text('块类型',
                      style: TextStyle(fontSize: 12, color: pal.muted)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final t in BlockType.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(t.label),
                                selected: block.type == t,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => state.setBlockType(
                                    widget.projectId, widget.blockId, t),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('功能标签',
                      style: TextStyle(fontSize: 12, color: pal.muted)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final tag in _tags)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(tag.isEmpty ? '无' : tag),
                                selected: block.tag == tag,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => state.setBlockTag(
                                    widget.projectId, widget.blockId, tag),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ctrl,
                readOnly: locked,
                minLines: 5,
                maxLines: 14,
                keyboardType: TextInputType.multiline,
                onChanged: (v) {
                  if (!locked) {
                    state.updateBlockText(widget.projectId, widget.blockId, v);
                  }
                },
                decoration: const InputDecoration(
                  hintText: '正文内容…',
                ),
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.75,
                  color: locked ? pal.muted : pal.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '小提示：先在输入框里选中一段文字，再用下方工具条，AI 只改选中部分；不选则对整块生效。',
                style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.auto_fix_high_rounded,
                      size: 15, color: pal.accentDeep),
                  const SizedBox(width: 5),
                  Text('选区工具条',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _openPhraseBank,
                    icon: const Icon(Icons.library_books_outlined, size: 15),
                    label: const Text('句式库 / 词汇替换'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _tool(Icons.edit_rounded, '改写', () => _runAi(ProposalKind.rewrite)),
                  _tool(Icons.unfold_more_rounded, '扩写', () => _runAi(ProposalKind.expand)),
                  _tool(Icons.unfold_less_rounded, '缩写', () => _runAi(ProposalKind.shorten)),
                  _tool(Icons.lightbulb_outline_rounded, '加例子', () => _runAi(ProposalKind.addExample)),
                  _tool(Icons.menu_book_outlined, '加古诗', () => _runAi(ProposalKind.addPoem)),
                  _tool(Icons.tune_rounded, '换语气', () => _runAi(ProposalKind.changeTone)),
                  _tool(Icons.swap_horiz_rounded, '加过渡', () => _runAi(ProposalKind.addTransition)),
                  _tool(Icons.chat_bubble_outline_rounded, '批注', _annotate),
                  _tool(Icons.delete_outline_rounded, '删除', _delete, danger: true),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                decoration: BoxDecoration(
                  color: pal.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('语气',
                            style: TextStyle(fontSize: 12, color: pal.muted)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final t in _tones)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(t),
                                      selected: _tone == t,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) =>
                                          setState(() => _tone = t),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text('AI',
                            style: TextStyle(fontSize: 12, color: pal.muted)),
                        const SizedBox(width: 8),
                        FilterChip(
                          label: const Text('深度思考'),
                          avatar: Icon(Icons.psychology_alt_outlined,
                              size: 14,
                              color: _deepThink ? pal.accentDeep : pal.muted),
                          selected: _deepThink,
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) {
                            setState(() => _deepThink = v);
                            _saveAiOptions(state, deepThink: v);
                          },
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => _pickModel(state),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 6),
                              decoration: BoxDecoration(
                                color: pal.card,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: pal.line),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.memory_rounded,
                                      size: 13, color: pal.ink),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _modelKey.isEmpty
                                          ? '自动选模型'
                                          : _modelLabel(state),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: pal.text),
                                    ),
                                  ),
                                  Icon(Icons.expand_more_rounded,
                                      size: 14, color: pal.muted),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text('长度',
                            style: TextStyle(fontSize: 12, color: pal.muted)),
                        Expanded(
                          child: Slider(
                            value: _length.clamp(0, 500),
                            min: 0,
                            max: 500,
                            divisions: 10,
                            label: _length <= 0
                                ? '适中'
                                : '约 ${_length.round()} 字',
                            onChanged: (v) => setState(() => _length = v),
                          ),
                        ),
                        SizedBox(
                          width: 64,
                          child: Text(
                            _length <= 0 ? '适中' : '${_length.round()} 字',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 11.5,
                                color: pal.accentDeep,
                                fontWeight: FontWeight.w600),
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
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          decoration: BoxDecoration(
            color: pal.card,
            border: Border(top: BorderSide(color: pal.line)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        locked
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                        size: 16,
                        color: locked ? pal.warn : pal.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(locked ? '已锁定' : '未锁定',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: locked ? pal.warn : pal.muted)),
                      Switch(
                        value: locked,
                        onChanged: (_) => state.toggleBlockLock(
                            widget.projectId, widget.blockId),
                      ),
                      Expanded(
                        child: Text(
                          '${block.text.length} 字',
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 11.5, color: pal.muted),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    if (!locked) {
                      state.updateBlockText(widget.projectId, widget.blockId, _ctrl.text);
                    }
                    Navigator.of(context).pop();
                  },
                  child: const Text('完成'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tool(IconData icon, String label, VoidCallback onTap,
      {bool danger = false}) {
    final pal = context.pal;
    final c = danger ? pal.bad : pal.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: danger ? pal.bad.withValues(alpha: .08) : pal.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: danger
                  ? pal.bad.withValues(alpha: .35)
                  : pal.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: c),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 12.5, color: c, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 句式库 / 词汇替换
// ---------------------------------------------------------------------------

Future<String?> showPhraseBankSheet(
  BuildContext context, {
  required String text,
  required String selection,
}) {
  return showAppSheet<String>(
    context,
    title: '句式库 / 词汇替换',
    heightFactor: 0.82,
    builder: (ctx) => _PhraseBankSheet(text: text, selection: selection),
  );
}

class _PhraseBankSheet extends StatefulWidget {
  final String text;
  final String selection;

  const _PhraseBankSheet({required this.text, required this.selection});

  @override
  State<_PhraseBankSheet> createState() => _PhraseBankSheetState();
}

class _PhraseBankSheetState extends State<_PhraseBankSheet> {
  int _group = 0;

  Future<void> _apply(PhrasePair pair, String alt) async {
    final text = widget.text;
    var start = -1;
    var end = -1;
    final sel = widget.selection.trim();
    if (sel.isNotEmpty && text.contains(sel) && sel == pair.from) {
      start = text.indexOf(sel);
      end = start + sel.length;
    } else if (text.contains(pair.from)) {
      start = text.indexOf(pair.from);
      end = start + pair.from.length;
    } else {
      // 找不到原表达：提示用户
      final ok = await confirmDialog(
        context,
        title: '文中没有找到「${pair.from}」',
        message: '要把「$alt」插入到哪里？',
        confirmText: '插入到末尾',
      );
      if (!ok) return;
      final newText = '$text$alt';
      if (mounted) Navigator.of(context).pop(newText);
      return;
    }
    final newText = text.replaceRange(start, end, alt);
    if (!mounted) return;
    final preview = newText.length > 240
        ? '…${newText.substring(newText.length - 240)}'
        : newText;
    final ok = await confirmDialog(
      context,
      title: '预览替换：${pair.from} → $alt',
      message: preview,
      confirmText: '替换',
    );
    if (ok && mounted) Navigator.of(context).pop(newText);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final groups = phraseBank();
    if (groups.isEmpty) {
      return const EmptyHint(title: '句式库为空');
    }
    final g = groups[_group.clamp(0, groups.length - 1)];
    return Column(
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (var i = 0; i < groups.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(groups[i].title),
                    selected: _group == i,
                    onSelected: (_) => setState(() => _group = i),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              g.description,
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
            children: [
              for (final pair in g.pairs)
                Container(
                  margin: const EdgeInsets.only(bottom: 9),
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
                          Text(pair.from,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: pal.text)),
                          const SizedBox(width: 5),
                          Icon(Icons.arrow_forward_rounded,
                              size: 13, color: pal.muted),
                          const SizedBox(width: 5),
                          Text('选一个替换',
                              style:
                                  TextStyle(fontSize: 11.5, color: pal.muted)),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final alt in pair.alternatives)
                            InkWell(
                              onTap: () => _apply(pair, alt),
                              borderRadius: BorderRadius.circular(9),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: pal.card,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(color: pal.line),
                                ),
                                child: Text(
                                  alt,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: pal.accentDeep,
                                      height: 1.4),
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
      ],
    );
  }
}
