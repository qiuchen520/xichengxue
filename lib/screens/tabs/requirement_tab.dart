import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/templates.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../skills_sheet.dart';

class RequirementTab extends StatefulWidget {
  final String projectId;
  final VoidCallback onGoOutline;

  const RequirementTab({
    super.key,
    required this.projectId,
    required this.onGoOutline,
  });

  @override
  State<RequirementTab> createState() => _RequirementTabState();
}

class _RequirementTabState extends State<RequirementTab> {
  late final TextEditingController _topic;
  late final TextEditingController _requirements;
  late final TextEditingController _words;

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().projectById(widget.projectId);
    _topic = TextEditingController(text: p?.requirement.topic ?? '');
    _requirements =
        TextEditingController(text: p?.requirement.requirements ?? '');
    _words = TextEditingController(text: '${p?.requirement.wordCount ?? 600}');
  }

  @override
  void dispose() {
    _topic.dispose();
    _requirements.dispose();
    _words.dispose();
    super.dispose();
  }

  void _syncControllers(Project p) {
    if (_topic.text != p.requirement.topic) {
      _topic.text = p.requirement.topic;
    }
    if (_requirements.text != p.requirement.requirements) {
      _requirements.text = p.requirement.requirements;
    }
    final w = '${p.requirement.wordCount}';
    if (_words.text != w) _words.text = w;
  }

  WritingRequirement _fromControllers(Project p) {
    return WritingRequirement(
      grade: p.requirement.grade,
      genre: p.requirement.genre,
      wordCount:
          int.tryParse(_words.text.trim()) ?? p.requirement.wordCount,
      topic: _topic.text.trim(),
      requirements: _requirements.text.trim(),
    );
  }

  void _saveFromControllers() {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    state.updateRequirement(widget.projectId, _fromControllers(p));
  }

  void _patch({String? grade, String? genre}) {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final cur = _fromControllers(p);
    state.updateRequirement(
      widget.projectId,
      WritingRequirement(
        grade: grade ?? cur.grade,
        genre: genre ?? cur.genre,
        wordCount: cur.wordCount,
        topic: cur.topic,
        requirements: cur.requirements,
      ),
    );
  }

  Future<void> _saveTemplate() async {
    final state = context.read<AppState>();
    final p = state.projectById(widget.projectId);
    if (p == null) return;
    final name = await promptDialog(context,
        title: '保存为要求模板', hint: '如：我的考场记叙文模板');
    if (name != null && name.trim().isNotEmpty) {
      state.addRequirementTemplate(name.trim(), _fromControllers(p));
      if (mounted) showSnack(context, '已保存模板：${name.trim()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const SizedBox.shrink();
    final skills = state.data.skills
        .where((s) => p.selectedSkillIds.contains(s.id))
        .toList();
    final sp = p.skillParams;
    final styleName = state.data.styleProfiles
        .where((s) => s.id == p.styleProfileId)
        .map((s) => s.name)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
      children: [
        Row(
          children: [
            Pill('当前阶段：${p.stage.label}', color: pal.ink),
            const Spacer(),
            Text('修改会自动保存',
                style: TextStyle(fontSize: 11.5, color: pal.muted)),
          ],
        ),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.assignment_outlined, size: 17, color: pal.accentDeep),
                  const SizedBox(width: 6),
                  Text('写作要求',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: gradeOptions().contains(p.requirement.grade)
                          ? p.requirement.grade
                          : gradeOptions().first,
                      decoration: const InputDecoration(
                        labelText: '年级',
                        isDense: true,
                      ),
                      items: gradeOptions()
                          .map((g) =>
                              DropdownMenuItem(value: g, child: Text(g)))
                          .toList(),
                      onChanged: (v) => _patch(grade: v ?? p.requirement.grade),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: genreOptions().contains(p.requirement.genre)
                          ? p.requirement.genre
                          : genreOptions().first,
                      decoration: const InputDecoration(
                        labelText: '文体',
                        isDense: true,
                      ),
                      items: genreOptions()
                          .map((g) =>
                              DropdownMenuItem(value: g, child: Text(g)))
                          .toList(),
                      onChanged: (v) => _patch(genre: v ?? p.requirement.genre),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _topic,
                onChanged: (_) => _saveFromControllers(),
                decoration: const InputDecoration(
                  labelText: '题目 / 主题',
                  hintText: '如：那盏灯、我依然记得、论坚持',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _requirements,
                onChanged: (_) => _saveFromControllers(),
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: '写作要求',
                  hintText: '老师/考试给出的要求，或你给自己定的目标（选材、结构、修辞、字数…）',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: TextField(
                      controller: _words,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => _saveFromControllers(),
                      decoration: const InputDecoration(
                        labelText: '目标字数',
                        suffixText: '字',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '当前正文 ${p.wordCount} 字',
                      style: TextStyle(fontSize: 12, color: pal.muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('要求模板',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: pal.muted)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _saveTemplate,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                    label: const Text('存为模板'),
                  ),
                ],
              ),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final t in state.data.requirementTemplates)
                    InputChip(
                      label: Text(t.name),
                      onPressed: () {
                        state.applyRequirementTemplate(widget.projectId, t.id);
                        final np = state.projectById(widget.projectId);
                        if (np != null) _syncControllers(np);
                        if (mounted) {
                          showSnack(context, '已套用模板：${t.name}');
                        }
                      },
                      onDeleted: t.builtIn
                          ? null
                          : () async {
                              final ok = await confirmDialog(
                                context,
                                title: '删除模板「${t.name}」？',
                                message: '模板会移入回收站，可在 5 秒内撤销。',
                                confirmText: '删除',
                                danger: true,
                              );
                              if (ok) {
                                final id =
                                    state.deleteRequirementTemplate(t.id);
                                if (id != null && context.mounted) {
                                  showUndoSnack(context, state, '已删除模板',
                                      trashIds: [id]);
                                }
                              }
                            },
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.help_outline_rounded,
                      size: 17, color: pal.accentDeep),
                  const SizedBox(width: 6),
                  Text('审题澄清',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                  const Spacer(),
                  Pill('先问清楚再动笔', color: pal.muted),
                ],
              ),
              const SizedBox(height: 8),
              if (p.clarifyQuestions.isEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '让 AI 先针对这道题反问你 2-3 个关键问题（写谁、写哪件事、想表达什么），帮你把题目想清楚；也可以跳过直接写大纲。',
                      style:
                          TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => state.generateClarify(widget.projectId),
                          icon: const Icon(Icons.forum_outlined, size: 17),
                          label: const Text('AI 反问我 2-3 个问题'),
                          style: FilledButton.styleFrom(
                            backgroundColor: pal.accentSoft,
                            foregroundColor: pal.accentDeep,
                          ),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: () {
                            state.skipClarify(widget.projectId);
                            widget.onGoOutline();
                          },
                          child: const Text('跳过，直接写大纲'),
                        ),
                      ],
                    ),
                  ],
                )
              else ...[
                for (var i = 0; i < p.clarifyQuestions.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Q${i + 1} · ${p.clarifyQuestions[i]}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: pal.text,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 5),
                        TextField(
                          key: ValueKey(p.clarifyQuestions[i]),
                          minLines: 1,
                          maxLines: 3,
                          onChanged: (v) => state.setClarifyAnswer(
                              widget.projectId, p.clarifyQuestions[i], v),
                          decoration: InputDecoration(
                            hintText: '写下你的想法（可不填，会作为 AI 上下文）',
                            isDense: true,
                            fillColor: pal.bg,
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => state.generateClarify(widget.projectId),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('重新提问'),
                      style: FilledButton.styleFrom(
                        backgroundColor: pal.accentSoft,
                        foregroundColor: pal.accentDeep,
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () {
                        state.skipClarify(widget.projectId);
                        widget.onGoOutline();
                      },
                      child: const Text('进入大纲 →'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_outlined,
                      size: 17, color: pal.accentDeep),
                  const SizedBox(width: 6),
                  Text('本轮 Skill',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                  const SizedBox(width: 6),
                  Pill('已选 ${skills.length}', color: pal.ink),
                  const Spacer(),
                  TextButton(
                    onPressed: () =>
                        showSkillsSheet(context, widget.projectId),
                    child: const Text('选择 / 管理'),
                  ),
                ],
              ),
              if (skills.isEmpty)
                Text(
                  '还没有勾选 Skill。可以点「选择 / 管理」按阶段勾选，或一键套用组合（考场作文快速整改、记叙文升格、议论文强化…）。',
                  style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in skills)
                      InputChip(
                        label: Text(s.name),
                        deleteButtonTooltipMessage: '取消勾选',
                        onDeleted: () =>
                            state.toggleSkillFor(widget.projectId, s.id),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in state.data.skillPresets)
                    ActionChip(
                      avatar: Icon(Icons.bolt_rounded,
                          size: 15, color: pal.accentDeep),
                      label: Text(preset.name),
                      onPressed: () =>
                          state.applySkillPreset(widget.projectId, preset.id),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                decoration: BoxDecoration(
                  color: pal.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '参数：${sp.scope} · ${sp.tone} · ${sp.length > 0 ? '约 ${sp.length} 字' : '长度适中'} · ${sp.propose ? '产生提案' : '只给建议'}${sp.lockBlocks ? ' · 接受后锁定' : ''}',
                        style: TextStyle(fontSize: 11.5, color: pal.muted),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          showSkillParamsSheet(context, widget.projectId),
                      child: const Text('调整'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.visibility_outlined,
                      size: 17, color: pal.accentDeep),
                  const SizedBox(width: 6),
                  Text('上下文范围',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '控制「这次 AI 能看到哪些内容」：只送相关块、选中素材与摘要，避免整篇反复送模型。',
                style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                      value: 'full', label: Text('全文'), icon: Icon(Icons.article_outlined, size: 16)),
                  ButtonSegment(
                      value: 'chapter', label: Text('当前章节'), icon: Icon(Icons.folder_open_outlined, size: 16)),
                  ButtonSegment(
                      value: 'selected', label: Text('选中块'), icon: Icon(Icons.checklist_rounded, size: 16)),
                ],
                selected: {
                  ['full', 'chapter', 'selected'].contains(p.contextScope.mode)
                      ? p.contextScope.mode
                      : 'full'
                },
                onSelectionChanged: (v) =>
                    state.setScopeMode(widget.projectId, v.first),
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStateProperty.all(
                      const TextStyle(fontSize: 12.5)),
                ),
              ),
              if (p.contextScope.mode == 'chapter') ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ch in p.chapters)
                      ChoiceChip(
                        label: Text(ch.title),
                        selected: p.contextScope.chapterId == ch.id,
                        onSelected: (_) =>
                            state.setScopeChapter(widget.projectId, ch.id),
                      ),
                  ],
                ),
              ],
              if (p.contextScope.mode == 'selected') ...[
                const SizedBox(height: 8),
                if (p.blocks.isEmpty)
                  Text('还没有正文块，可先进入正文或按大纲起草。',
                      style: TextStyle(fontSize: 12, color: pal.muted))
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final b in p.sortedBlocks().where(
                              (b) => b.type != BlockType.image))
                            InkWell(
                              onTap: () =>
                                  state.toggleScopeBlock(widget.projectId, b.id),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: p.contextScope.blockIds
                                        .contains(b.id),
                                    onChanged: (_) => state.toggleScopeBlock(
                                        widget.projectId, b.id),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  Expanded(
                                    child: Text(
                                      excerpt(b.text, 26),
                                      style: TextStyle(
                                          fontSize: 12.5, color: pal.text),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
              if (p.materials.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('素材库（勾选后才会送给 AI）',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: pal.muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in p.materials)
                      FilterChip(
                        label: Text('${materialCategoryLabel(m.category)}·${m.title}'),
                        selected:
                            p.contextScope.materialIds.contains(m.id),
                        onSelected: (_) =>
                            state.toggleScopeMaterial(widget.projectId, m.id),
                      ),
                  ],
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('带上记忆摘要',
                    style: TextStyle(fontSize: 13.5, color: pal.text)),
                subtitle: Text('章节 / 人物 / 立意摘要（长文记忆缓存）',
                    style: TextStyle(fontSize: 11.5, color: pal.muted)),
                value: p.contextScope.includeMemory,
                onChanged: (v) => state.setScopeMemory(widget.projectId, v),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: pal.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.center_focus_strong_rounded,
                        size: 16, color: pal.accentDeep),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        state.scopeSummary(p),
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: pal.accentDeep),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        state.refreshMemories(widget.projectId);
                      },
                      child: const Text('刷新摘要'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              Icon(Icons.style_outlined, size: 18, color: pal.accentDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('个人风格参考',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: pal.text)),
                    const SizedBox(height: 2),
                    Text(
                      styleName.isEmpty
                          ? '未启用（可从旧作文提取常用句式与语气）'
                          : '已启用：${styleName.first}',
                      style: TextStyle(fontSize: 11.5, color: pal.muted),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => showStylePicker(context, widget.projectId),
                child: const Text('选择'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  state.generateOutline(widget.projectId);
                  widget.onGoOutline();
                },
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('AI 生成大纲'),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: widget.onGoOutline,
              child: const Text('手写大纲 →'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            '下一步：大纲审阅。AI 只生成大纲项，不会直接写正文；每一处修改都要你确认。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
          ),
        ),
      ],
    );
  }
}
