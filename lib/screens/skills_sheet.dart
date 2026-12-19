import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> showSkillsSheet(BuildContext context, String projectId) {
  return showAppSheet<void>(
    context,
    title: '本轮 Skill',
    heightFactor: 0.92,
    builder: (ctx) => _SkillsSheet(projectId: projectId),
  );
}

class _SkillsSheet extends StatefulWidget {
  final String projectId;

  const _SkillsSheet({required this.projectId});

  @override
  State<_SkillsSheet> createState() => _SkillsSheetState();
}

class _SkillsSheetState extends State<_SkillsSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _stage = 'all';

  static const _stages = ['all', 'clarify', 'outline', 'body', 'review', 'any'];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _addCustom() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _CustomSkillDialog(),
    );
    if (ok == true && mounted) {
      showSnack(context, '已新增自定义 Skill');
    }
  }

  Future<void> _savePreset() async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    if (p.selectedSkillIds.isEmpty) {
      showSnack(context, '先勾选至少一个 Skill 再保存为组合');
      return;
    }
    final name = await promptDialog(context,
        title: '保存为 Skill 组合', hint: '如：期末冲刺');
    if (name != null && name.trim().isNotEmpty) {
      state.addSkillPreset(name.trim(), p.selectedSkillIds);
      if (mounted) showSnack(context, '已保存组合：${name.trim()}');
    }
  }

  Future<void> _exportSkills() async {
    final state = context.read<AppState>();
    await Clipboard.setData(
        ClipboardData(text: state.exportCustomSkillsJson()));
    if (mounted) showSnack(context, '已复制自定义 Skill / 组合 JSON 到剪贴板');
  }

  Future<void> _importSkills() async {
    final state = context.read<AppState>();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      if (mounted) showSnack(context, '剪贴板为空：请先复制 Skill JSON');
      return;
    }
    state.importSkillsJson(text);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final project = state.projectById(widget.projectId);
    final selected = project?.selectedSkillIds.toSet() ?? <String>{};
    final q = _query.trim().toLowerCase();

    List<Skill> filtered() {
      return state.data.skills.where((s) {
        if (_stage != 'all' && s.stage != _stage) return false;
        if (q.isEmpty) return true;
        return s.name.toLowerCase().contains(q) ||
            s.description.toLowerCase().contains(q);
      }).toList();
    }

    final skills = filtered();
    final recent = state.data.recentSkillIds
        .where((id) => state.data.skills.any((s) => s.id == id))
        .map((id) => state.data.skills.firstWhere((s) => s.id == id))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: '搜索 Skill…',
              prefixIcon: Icon(Icons.search_rounded, size: 20, color: pal.muted),
              isDense: true,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.close_rounded, size: 18, color: pal.muted),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
        ),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final p in state.data.skillPresets)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(p.name),
                    onPressed: () =>
                        state.applySkillPreset(widget.projectId, p.id),
                  ),
                ),
              ActionChip(
                avatar: Icon(Icons.bookmark_add_outlined,
                    size: 16, color: pal.accentDeep),
                label: const Text('存为组合'),
                onPressed: _savePreset,
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 16, color: pal.accentDeep),
                label: const Text('新建自定义'),
                onPressed: _addCustom,
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: Icon(Icons.ios_share_rounded,
                    size: 15, color: pal.accentDeep),
                label: const Text('导出'),
                onPressed: _exportSkills,
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: Icon(Icons.file_download_outlined,
                    size: 15, color: pal.accentDeep),
                label: const Text('导入'),
                onPressed: _importSkills,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final st in _stages)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(st == 'all' ? '全部阶段' : skillStageLabel(st)),
                    selected: _stage == st,
                    onSelected: (_) => setState(() => _stage = st),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
        ),
        if (recent.isNotEmpty && _stage == 'all' && q.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('最近：',
                      style: TextStyle(fontSize: 11.5, color: pal.muted)),
                  for (final s in recent.take(6))
                    GestureDetector(
                      onTap: () =>
                          state.toggleSkillFor(widget.projectId, s.id),
                      child: Pill(
                        s.name,
                        color: selected.contains(s.id)
                            ? pal.accentDeep
                            : pal.muted,
                        filled: selected.contains(s.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: skills.isEmpty
              ? EmptyHint(
                  icon: Icons.search_off_rounded,
                  title: '没有匹配的 Skill',
                  subtitle: '换个关键词，或新建一个自定义 Skill。',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  children: [
                    for (final st in const [
                      'clarify',
                      'outline',
                      'body',
                      'review',
                      'any'
                    ])
                      if (skills.any((s) => s.stage == st)) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
                          child: Text(
                            skillStageLabel(st),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: pal.muted,
                              letterSpacing: .6,
                            ),
                          ),
                        ),
                        for (final s in skills.where((x) => x.stage == st))
                          _skillTile(context, state, s, selected),
                      ],
                  ],
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: pal.card,
            border: Border(top: BorderSide(color: pal.line)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '已选 ${selected.length} 个 · 勾选立即生效，后续 AI 请求会带上说明',
                    style: TextStyle(fontSize: 12, color: pal.muted),
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('完成'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _skillTile(BuildContext context, AppState state, Skill s, Set<String> selected) {
    final pal = context.pal;
    final on = selected.contains(s.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: on ? pal.accentSoft.withValues(alpha: .55) : pal.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: on ? pal.accent.withValues(alpha: .5) : pal.line,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => state.toggleSkillFor(widget.projectId, s.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: on,
                onChanged: (_) => state.toggleSkillFor(widget.projectId, s.id),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            s.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: pal.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Pill(skillPermissionLabel(s.permission),
                            color: s.permission == 'suggest'
                                ? pal.warn
                                : pal.accentDeep),
                        if (!s.builtIn) ...[
                          const SizedBox(width: 4),
                          Pill('自定义', color: pal.ink),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.description,
                      style: TextStyle(
                          fontSize: 12, color: pal.muted, height: 1.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '输入：${s.inputScope} · 输出：${s.outputFormat}${s.producesProposal ? ' · 产生提案' : ' · 只给建议'}',
                      style: TextStyle(fontSize: 10.5, color: pal.muted),
                    ),
                  ],
                ),
              ),
              if (!s.builtIn)
                IconButton(
                  tooltip: '删除自定义 Skill',
                  icon: Icon(Icons.delete_outline_rounded,
                      size: 18, color: pal.muted),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: '删除 Skill「${s.name}」？',
                      message: '会从当前选择与组合中移除，可在回收站恢复。',
                      confirmText: '删除',
                      danger: true,
                    );
                    if (ok) {
                      final id = state.deleteCustomSkill(s.id);
                      if (id != null && context.mounted) {
                        showUndoSnack(context, state, '已删除 Skill', trashIds: [id]);
                      }
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 新建自定义 Skill
// ---------------------------------------------------------------------------

class _CustomSkillDialog extends StatefulWidget {
  const _CustomSkillDialog();

  @override
  State<_CustomSkillDialog> createState() => _CustomSkillDialogState();
}

class _CustomSkillDialogState extends State<_CustomSkillDialog> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  String _stage = 'body';
  String _permission = 'proposal';
  bool _producesProposal = true;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AlertDialog(
      title: const Text('新建自定义 Skill'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '名称',
                  hintText: '如：多用短句',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _desc,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '说明',
                  hintText: '这个 Skill 做什么、要注意什么（会发给 AI）',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _stage,
                      decoration: const InputDecoration(labelText: '适用阶段'),
                      items: const [
                        DropdownMenuItem(value: 'clarify', child: Text('审题')),
                        DropdownMenuItem(value: 'outline', child: Text('大纲')),
                        DropdownMenuItem(value: 'body', child: Text('正文')),
                        DropdownMenuItem(value: 'review', child: Text('审阅精修')),
                        DropdownMenuItem(value: 'any', child: Text('通用')),
                      ],
                      onChanged: (v) => setState(() => _stage = v ?? _stage),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _permission,
                      decoration: const InputDecoration(labelText: '权限'),
                      items: const [
                        DropdownMenuItem(value: 'suggest', child: Text('只给建议')),
                        DropdownMenuItem(value: 'proposal', child: Text('产生提案')),
                        DropdownMenuItem(
                            value: 'writeMaterial', child: Text('可写素材')),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _permission = v ?? _permission;
                          _producesProposal = _permission != 'suggest';
                        });
                      },
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('产出修订提案', style: TextStyle(fontSize: 13.5, color: pal.text)),
                subtitle: Text('关闭后只给建议，不改正文',
                    style: TextStyle(fontSize: 11.5, color: pal.muted)),
                value: _producesProposal,
                onChanged: (v) => setState(() => _producesProposal = v),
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
            final name = _name.text.trim();
            if (name.isEmpty) {
              showSnack(context, '请填写 Skill 名称');
              return;
            }
            final state = context.read<AppState>();
            state.addCustomSkill(
              name: name,
              stage: _stage,
              description: _desc.text.trim(),
              permission: _permission,
              producesProposal: _producesProposal,
              inputScope: _stage == 'body' ? '选中块' : '全文',
              outputFormat: _producesProposal ? '修订提案' : '建议清单',
            );
            Navigator.pop(context, true);
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Skill 参数面板
// ---------------------------------------------------------------------------

Future<void> showSkillParamsSheet(BuildContext context, String projectId) {
  return showAppSheet<void>(
    context,
    title: '本轮 Skill 参数',
    heightFactor: 0.72,
    builder: (ctx) => _SkillParamsSheet(projectId: projectId),
  );
}

class _SkillParamsSheet extends StatefulWidget {
  final String projectId;

  const _SkillParamsSheet({required this.projectId});

  @override
  State<_SkillParamsSheet> createState() => _SkillParamsSheetState();
}

class _SkillParamsSheetState extends State<_SkillParamsSheet> {
  late SkillParams _params;

  static const _tones = [
    '保持原风格',
    '生动具体',
    '细腻生动',
    '严谨有力',
    '自然流畅',
    '书面得体',
    '典雅自然',
    '含蓄有余味',
    '符合年级',
  ];

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().projectById(widget.projectId);
    _params = p?.skillParams.copy() ?? SkillParams();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        Text(
          '这些参数会随每个 AI 请求一起发送，作为本轮改写的范围、语气与产出方式。',
          style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          value: _params.scope,
          decoration: const InputDecoration(labelText: '修改范围'),
          items: const [
            DropdownMenuItem(value: '选中块', child: Text('选中块')),
            DropdownMenuItem(value: '当前章节', child: Text('当前章节')),
            DropdownMenuItem(value: '全文', child: Text('全文')),
          ],
          onChanged: (v) => setState(() => _params.scope = v ?? _params.scope),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _tones.contains(_params.tone) ? _params.tone : '保持原风格',
          decoration: const InputDecoration(labelText: '语气'),
          items: _tones
              .map((t) => DropdownMenuItem(value: t, child: Text(t)))
              .toList(),
          onChanged: (v) => setState(() => _params.tone = v ?? _params.tone),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text('目标长度', style: TextStyle(fontSize: 13.5, color: pal.text)),
            const Spacer(),
            Text(
              _params.length <= 0 ? '保持适中' : '约 ${_params.length} 字',
              style: TextStyle(
                  fontSize: 13, color: pal.accentDeep, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Slider(
          value: _params.length.toDouble().clamp(0, 600),
          min: 0,
          max: 600,
          divisions: 12,
          label: _params.length <= 0 ? '适中' : '${_params.length} 字',
          onChanged: (v) => setState(() => _params.length = v.round()),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('产出修订提案', style: TextStyle(fontSize: 14, color: pal.text)),
          subtitle: Text('关闭后只给建议；默认开启，AI 不会直接覆盖原文',
              style: TextStyle(fontSize: 12, color: pal.muted)),
          value: _params.propose,
          onChanged: (v) => setState(() => _params.propose = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('接受提案后锁定该块', style: TextStyle(fontSize: 14, color: pal.text)),
          subtitle: Text('锁定后 AI 精修与改写会跳过此块，需手动解锁',
              style: TextStyle(fontSize: 12, color: pal.muted)),
          value: _params.lockBlocks,
          onChanged: (v) => setState(() => _params.lockBlocks = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('深度思考', style: TextStyle(fontSize: 14, color: pal.text)),
          subtitle: Text('优先用推理模型 + 更深入分析（适用于改写、精修、去 AI 味等）',
              style: TextStyle(fontSize: 12, color: pal.muted)),
          value: _params.deepThink,
          onChanged: (v) => setState(() => _params.deepThink = v),
        ),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          value: _params.modelKey,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: '本次请求使用的模型（自动 = 按任务路由）',
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('自动（按任务路由）')),
            for (final m in context
                .watch<AppState>()
                .data
                .models
                .where((m) => m.enabled && !m.hidden))
              DropdownMenuItem(
                value: m.key,
                child: Text(
                  '${context.read<AppState>().providerById(m.providerId)?.name ?? m.providerId} / ${m.id}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _params.modelKey = v ?? ''),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () {
            context
                .read<AppState>()
                .updateSkillParams(widget.projectId, _params);
            Navigator.of(context).pop();
          },
          child: const Text('保存参数'),
        ),
      ],
    );
  }
}

/// 风格选择（供审题页使用）。
Future<void> showStylePicker(BuildContext context, String projectId) {
  return showAppSheet<void>(
    context,
    title: '个人风格参考',
    heightFactor: 0.6,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final p = state.projectById(projectId);
      final current = p?.styleProfileId ?? '';
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        children: [
          Text(
            '精修 / 改写时可参考你的语气与节奏；默认不启用。风格样本只保存在本机。',
            style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: Icon(
              current.isEmpty
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: pal.accentDeep,
              size: 20,
            ),
            title: Text('不使用风格参考',
                style: TextStyle(fontSize: 14, color: pal.text)),
            onTap: () {
              state.setProjectStyle(projectId, '');
              Navigator.pop(ctx);
            },
          ),
          for (final s in state.data.styleProfiles)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: Icon(
                current == s.id
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: pal.accentDeep,
                size: 20,
              ),
              title: Text(s.name, style: TextStyle(fontSize: 14, color: pal.text)),
              subtitle: Text(
                s.features.join(' · '),
                style: TextStyle(fontSize: 11.5, color: pal.muted),
              ),
              onTap: () {
                state.setProjectStyle(projectId, s.id);
                Navigator.pop(ctx);
              },
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              showStyleManagerHint(context);
            },
            icon: const Icon(Icons.style_outlined, size: 18),
            label: const Text('管理风格库（我的 → 个人风格库）'),
          ),
        ],
      );
    },
  );
}

void showStyleManagerHint(BuildContext context) {
  showSnack(context, '可在「我的 → 个人风格库」添加或删除风格');
}
