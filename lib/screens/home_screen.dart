import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/import_export.dart';
import '../services/templates.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'api_screens.dart';
import 'editor_screen.dart';
import 'misc_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    const pages = <Widget>[
      _DocsTab(),
      _StatsTab(),
      _MineTab(),
    ];
    const railDestinations = <NavigationRailDestination>[
      NavigationRailDestination(
        icon: Icon(Icons.library_books_outlined),
        selectedIcon: Icon(Icons.library_books_rounded),
        label: Text('文档'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.insights_outlined),
        selectedIcon: Icon(Icons.insights_rounded),
        label: Text('统计'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.person_outline_rounded),
        selectedIcon: Icon(Icons.person_rounded),
        label: Text('我的'),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        // 平板 / 横屏：左侧导航栏 + 居中内容，避免全屏宽单列显得「扁」。
        if (constraints.maxWidth >= 760) {
          return Scaffold(
            body: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: pal.card,
                    border: Border(right: BorderSide(color: pal.line)),
                  ),
                  child: SafeArea(
                    right: false,
                    child: NavigationRail(
                      selectedIndex: _index,
                      onDestinationSelected: (i) =>
                          setState(() => _index = i),
                      labelType: NavigationRailLabelType.all,
                      backgroundColor: Colors.transparent,
                      indicatorColor: pal.accentSoft,
                      selectedIconTheme:
                          IconThemeData(color: pal.accentDeep, size: 23),
                      unselectedIconTheme:
                          IconThemeData(color: pal.muted, size: 23),
                      selectedLabelTextStyle: TextStyle(
                        color: pal.accentDeep,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                      unselectedLabelTextStyle: TextStyle(
                        color: pal.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                      destinations: railDestinations,
                    ),
                  ),
                ),
                Expanded(
                  child: PageFrame(
                    maxWidth: 1000,
                    child: IndexedStack(index: _index, children: pages),
                  ),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          body: IndexedStack(index: _index, children: pages),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.library_books_outlined),
                selectedIcon: Icon(Icons.library_books_rounded),
                label: '文档',
              ),
              NavigationDestination(
                icon: Icon(Icons.insights_outlined),
                selectedIcon: Icon(Icons.insights_rounded),
                label: '统计',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: '我的',
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 文档页
// ---------------------------------------------------------------------------

class _DocsTab extends StatefulWidget {
  const _DocsTab();

  @override
  State<_DocsTab> createState() => _DocsTabState();
}

class _DocsTabState extends State<_DocsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openEditor(String id) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EditorScreen(projectId: id)),
    );
  }

  Future<void> _newProject() async {
    final id = await showAppSheet<String>(
      context,
      title: '新建文档',
      heightFactor: 0.88,
      builder: (ctx) => const _NewProjectSheet(),
    );
    if (id != null && mounted) _openEditor(id);
  }

  Future<void> _importDocument() async {
    final state = context.read<AppState>();
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'md', 'markdown', 'docx'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      final bytes = f.bytes;
      if (bytes == null) {
        if (mounted) showSnack(context, '读取文件失败，请重试');
        return;
      }
      final blocks = parseTextToBlocks(f.name, bytes);
      if (!mounted) return;
      if (blocks.isEmpty) {
        showSnack(context, '没有从文件里解析到可用内容');
        return;
      }
      final title = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      final createdId = await showAppSheet<String>(
        context,
        title: '预览导入分块',
        heightFactor: 0.92,
        builder: (ctx) => _ImportPreview(
          blocks: blocks,
          defaultTitle: title,
          state: state,
        ),
      );
      if (createdId != null && mounted) _openEditor(createdId);
    } catch (e) {
      if (mounted) showSnack(context, '导入失败：不支持的格式或文件已损坏');
    }
  }

  Future<void> _rename(Project p) async {
    final state = context.read<AppState>();
    final t = await promptDialog(context, title: '重命名文档', initial: p.title);
    if (t != null && t.trim().isNotEmpty) {
      state.renameProject(p.id, t.trim());
    }
  }

  Future<void> _delete(Project p) async {
    final state = context.read<AppState>();
    final ok = await confirmDialog(
      context,
      title: '删除《${p.title}》？',
      message:
          '文档会进入回收站，可在 5 秒内撤销，或之后从回收站恢复。\n包含 ${p.chapters.length} 个章节、${p.blocks.length} 个正文块、${p.proposals.length} 个提案、${p.snapshots.length} 个快照。',
      confirmText: '移入回收站',
      danger: true,
    );
    if (!ok) return;
    final trashId = state.deleteProject(p.id);
    if (trashId != null && mounted) {
      showUndoSnack(context, state, '《${p.title}》已移入回收站', trashIds: [trashId]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final projects = state.sortedProjects.where((p) {
      if (_query.trim().isEmpty) return true;
      final q = _query.trim().toLowerCase();
      return p.title.toLowerCase().contains(q) ||
          p.requirement.topic.toLowerCase().contains(q) ||
          p.requirement.genre.toLowerCase().contains(q);
    }).toList();
    final latest = state.sortedProjects.isEmpty ? null : state.sortedProjects.first;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 8, 4),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Image.asset(
                    'assets/icon/app_icon_1024.png',
                    width: 38,
                    height: 38,
                    errorBuilder: (_, __, ___) => Container(
                      width: 38,
                      height: 38,
                      color: pal.ink,
                      child: Icon(Icons.edit_note, color: pal.onInk),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '曦城学',
                        style: TextStyle(
                          fontSize: 21,
                          fontFamily: kSerifFont,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                          color: pal.text,
                        ),
                      ),
                      Text(
                        'AI 辅助写作 · 只为你一个人',
                        style: TextStyle(fontSize: 11.5, color: pal.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '换配色',
                  onPressed: () => showPaletteSheet(context),
                  icon: Icon(Icons.palette_outlined, color: pal.text),
                ),
                IconButton(
                  tooltip: '导入文档',
                  onPressed: _importDocument,
                  icon: Icon(Icons.file_upload_outlined, color: pal.text),
                ),
                IconButton(
                  tooltip: '回收站',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const TrashScreen()),
                  ),
                  icon: Icon(Icons.delete_outline_rounded, color: pal.text),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 26),
              children: [
                if (state.overBudget) _budgetBanner(context, state),
                if (latest != null) ...[
                  _continueCard(context, state, latest),
                  const SizedBox(height: 12),
                ],
                _summaryRow(context, state),
                SectionTitle(
                  '我的文档',
                  trailing: FilledButton.icon(
                    onPressed: _newProject,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('新建'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      minimumSize: const Size(0, 36),
                    ),
                  ),
                ),
                if (state.data.projects.length > 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: '搜索题目、文体、标题…',
                        prefixIcon: Icon(Icons.search_rounded,
                            size: 20, color: pal.muted),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                icon: Icon(Icons.close_rounded,
                                    size: 18, color: pal.muted),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                              ),
                        isDense: true,
                      ),
                    ),
                  ),
                if (projects.isEmpty)
                  EmptyHint(
                    icon: Icons.auto_stories_outlined,
                    title: state.data.projects.isEmpty
                        ? '还没有文档，开始写第一篇吧'
                        : '没有匹配的文档',
                    subtitle: state.data.projects.isEmpty
                        ? '写清年级、文体和字数要求，AI 会先反问你几个问题，再陪你一起列大纲、写正文、改稿子。\n也可以从模板开始，或导入已有的 txt / md / docx。'
                        : '试试换个关键词。',
                    action: state.data.projects.isEmpty
                        ? Wrap(
                            spacing: 10,
                            children: [
                              FilledButton.icon(
                                onPressed: _newProject,
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('新建文档'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _importDocument,
                                icon: const Icon(Icons.file_upload_outlined,
                                    size: 18),
                                label: const Text('导入文档'),
                              ),
                            ],
                          )
                        : null,
                  )
                else
                  LayoutBuilder(builder: (ctx, c) {
                    final cards = [
                      for (final p in projects) _projectCard(ctx, state, p)
                    ];
                    // 平板 / 宽屏：文档卡片两列排布，避免一行拉得太长。
                    if (c.maxWidth >= 720) {
                      final w = (c.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final card in cards)
                            SizedBox(width: w, child: card),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        for (final card in cards)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: card,
                          ),
                      ],
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _budgetBanner(BuildContext context, AppState state) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: pal.bad.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.bad.withValues(alpha: .35)),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: pal.bad),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '本月 AI 花费 ${fmtUsd(state.monthSpend)} 已超过预算 ${fmtUsd(state.data.settings.monthlyBudgetUsd)}，可在「统计」中调整预算。',
                style: TextStyle(fontSize: 12.5, color: pal.bad),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _continueCard(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final pending = p.pendingProposals.length;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => _openEditor(p.id),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [pal.ink, Color.lerp(pal.ink, pal.accent, .28)!],
            ),
            boxShadow: [
              BoxShadow(
                color: pal.ink.withValues(alpha: .22),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '继续写作',
                    style: TextStyle(
                      fontSize: 11.5,
                      letterSpacing: 1.6,
                      color: pal.gold,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${p.stage.label}阶段',
                      style: TextStyle(fontSize: 11, color: pal.onInk),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                p.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontFamily: kSerifFont,
                  fontWeight: FontWeight.w700,
                  color: pal.onInk,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${p.requirement.grade} · ${p.requirement.genre} · ${p.wordCount}/${p.requirement.wordCount} 字${pending > 0 ? ' · 待审阅 $pending 个提案' : ''}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: pal.onInk.withValues(alpha: .78),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: p.requirement.wordCount <= 0
                            ? 0
                            : (p.wordCount / p.requirement.wordCount)
                                .clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: Colors.white.withValues(alpha: .16),
                        valueColor: AlwaysStoppedAnimation(pal.gold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(Icons.arrow_forward_rounded,
                      size: 18, color: pal.onInk),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(BuildContext context, AppState state) {
    final pal = context.pal;
    final totalWords =
        state.data.projects.fold<int>(0, (sum, p) => sum + p.wordCount);
    final pending = state.data.projects
        .fold<int>(0, (sum, p) => sum + p.pendingProposals.length);
    Widget cell(String label, String value) {
      return Expanded(
        child: AppCard(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          child: Column(
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: pal.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(label, style: TextStyle(fontSize: 11, color: pal.muted)),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        cell('文档', '${state.data.projects.length}'),
        const SizedBox(width: 8),
        cell('总字数', '$totalWords'),
        const SizedBox(width: 8),
        cell('待审阅', '$pending'),
        const SizedBox(width: 8),
        cell('本月花费', fmtUsd(state.monthSpend)),
      ],
    );
  }

  Widget _projectCard(BuildContext context, AppState state, Project p) {
    final pal = context.pal;
    final pending = p.pendingProposals.length;
    final openAnns = p.openAnnotations.length;
    return AppCard(
      onTap: () => _openEditor(p.id),
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: pal.cardAlt,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_genreIcon(p.requirement.genre),
                size: 21, color: pal.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: pal.text,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    Pill('${p.requirement.grade} · ${p.requirement.genre}',
                        color: pal.muted),
                    Pill('${p.wordCount} 字', color: pal.muted),
                    if (pending > 0)
                      Pill('待审阅 $pending',
                          color: pal.accent, icon: Icons.rate_review_outlined),
                    if (openAnns > 0)
                      Pill('批注 $openAnns',
                          color: pal.warn, icon: Icons.chat_bubble_outline),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${p.stage.label}阶段 · ${fmtRelative(p.updatedAt)}更新',
                  style: TextStyle(fontSize: 11.5, color: pal.muted),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, size: 20, color: pal.muted),
            onSelected: (v) async {
              switch (v) {
                case 'rename':
                  await _rename(p);
                  break;
                case 'trash':
                  await _delete(p);
                  break;
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(
                value: 'rename',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.drive_file_rename_outline),
                  title: Text('重命名'),
                ),
              ),
              PopupMenuItem(
                value: 'trash',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline_rounded),
                  title: Text('删除'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _genreIcon(String genre) {
    if (genre.contains('议论')) return Icons.balance_rounded;
    if (genre.contains('读后')) return Icons.menu_book_rounded;
    if (genre.contains('演讲')) return Icons.campaign_rounded;
    if (genre.contains('说明')) return Icons.account_tree_outlined;
    if (genre.contains('散文')) return Icons.local_florist_outlined;
    return Icons.edit_note_rounded;
  }
}

// ---------------------------------------------------------------------------
// 新建文档面板
// ---------------------------------------------------------------------------

class _NewProjectSheet extends StatefulWidget {
  const _NewProjectSheet();

  @override
  State<_NewProjectSheet> createState() => _NewProjectSheetState();
}

class _NewProjectSheetState extends State<_NewProjectSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _words = TextEditingController(text: '600');
  String _grade = '初一';
  String _genre = '记叙文';
  String? _templateId;
  bool _showTemplates = true;

  @override
  void dispose() {
    _title.dispose();
    _words.dispose();
    super.dispose();
  }

  void _applyTemplate(RequirementTemplate t) {
    setState(() {
      _templateId = t.id;
      _grade = t.requirement.grade;
      _genre = t.requirement.genre;
      _words.text = '${t.requirement.wordCount}';
      if (_title.text.trim().isEmpty && t.requirement.topic.trim().isNotEmpty) {
        _title.text = t.requirement.topic.trim();
      }
    });
  }

  void _create() {
    final state = context.read<AppState>();
    var reqText = '';
    for (final t in state.data.requirementTemplates) {
      if (t.id == _templateId) reqText = t.requirement.requirements;
    }
    final req = WritingRequirement(
      grade: _grade,
      genre: _genre,
      wordCount: int.tryParse(_words.text.trim()) ?? 600,
      requirements: reqText,
    );
    final p = state.createProject(
      title: _title.text.trim().isEmpty ? '未命名文档' : _title.text.trim(),
      requirement: req,
    );
    Navigator.of(context).pop(p.id);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final state = context.watch<AppState>();
    final templates = state.data.requirementTemplates;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        TextField(
          controller: _title,
          autofocus: false,
          decoration: const InputDecoration(
            labelText: '文档标题 / 题目',
            hintText: '如：那盏灯、我依然记得、论坚持',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _grade,
                decoration: const InputDecoration(labelText: '年级'),
                items: gradeOptions()
                    .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                    .toList(),
                onChanged: (v) => setState(() => _grade = v ?? _grade),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _genre,
                decoration: const InputDecoration(labelText: '文体'),
                items: genreOptions()
                    .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                    .toList(),
                onChanged: (v) => setState(() => _genre = v ?? _genre),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _words,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '目标字数',
            hintText: '600',
            suffixText: '字',
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text('从模板开始',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: pal.text)),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() => _showTemplates = !_showTemplates),
              child: Text(_showTemplates ? '收起' : '展开'),
            ),
          ],
        ),
        if (_showTemplates)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in templates)
                ChoiceChip(
                  label: Text(t.name),
                  selected: _templateId == t.id,
                  onSelected: (_) => _applyTemplate(t),
                ),
            ],
          ),
        if (_templateId != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: pal.cardAlt.withValues(alpha: .6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Builder(builder: (ctx) {
              var reqText = '';
              for (final t in templates) {
                if (t.id == _templateId) reqText = t.requirement.requirements;
              }
              return Text(
                reqText,
                style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
              );
            }),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _create,
          icon: const Icon(Icons.edit_note_rounded),
          label: const Text('创建并开始写作'),
        ),
        const SizedBox(height: 8),
        Text(
          '创建后会先进入「审题」：填写要求、让 AI 反问、勾选本轮 Skill，再生成大纲。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.5, color: pal.muted),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 导入预览
// ---------------------------------------------------------------------------

class _ImportPreview extends StatefulWidget {
  final List<ImportedBlock> blocks;
  final String defaultTitle;
  final AppState state;

  const _ImportPreview({
    required this.blocks,
    required this.defaultTitle,
    required this.state,
  });

  @override
  State<_ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<_ImportPreview> {
  late List<ImportedBlock> _blocks;
  late final TextEditingController _title;

  @override
  void initState() {
    super.initState();
    _blocks = List<ImportedBlock>.of(widget.blocks);
    _title = TextEditingController(text: widget.defaultTitle);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _edit(int i) async {
    final t = await promptContentDialog(
      context,
      title: '编辑分块',
      initial: _blocks[i].text,
      minLines: 3,
      maxLines: 12,
    );
    if (t != null && t.trim().isNotEmpty && mounted) {
      setState(() {
        _blocks[i] = ImportedBlock(type: _blocks[i].type, text: t.trim());
      });
    }
  }

  Future<void> _split(int i) async {
    final text = _blocks[i].text;
    if (text.length < 2) return;
    final mid = text.length ~/ 2;
    final input = await promptDialog(
      context,
      title: '拆分分块',
      initial: '$mid',
      hint: '在第几个字后拆成两块（共 ${text.length} 字）',
    );
    if (input == null) return;
    var idx = int.tryParse(input.trim()) ?? mid;
    idx = idx.clamp(1, text.length - 1);
    final a = text.substring(0, idx).trim();
    final b = text.substring(idx).trim();
    if (a.isEmpty || b.isEmpty) {
      showSnack(context, '拆分位置无效');
      return;
    }
    setState(() {
      _blocks.replaceRange(i, i + 1, [
        ImportedBlock(type: _blocks[i].type, text: a),
        ImportedBlock(type: BlockType.paragraph, text: b),
      ]);
    });
  }

  void _merge(int i) {
    if (i + 1 >= _blocks.length) {
      showSnack(context, '后面没有可合并的分块');
      return;
    }
    final a = _blocks[i].text.trimRight();
    final b = _blocks[i + 1].text.trim();
    setState(() {
      _blocks.replaceRange(i, i + 2, [
        ImportedBlock(
          type: _blocks[i].type == BlockType.paragraph
              ? _blocks[i + 1].type
              : _blocks[i].type,
          text: '$a\n$b',
        ),
      ]);
    });
  }

  void _remove(int i) {
    setState(() => _blocks.removeAt(i));
  }

  void _import() {
    final title = _title.text.trim().isEmpty ? '导入的文档' : _title.text.trim();
    if (_blocks.isEmpty) {
      showSnack(context, '至少保留一个分块');
      return;
    }
    final p = widget.state.createProjectFromBlocks(title, _blocks);
    Navigator.of(context).pop(p.id);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Column(
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: '文档标题'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 14, color: pal.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '已解析 ${_blocks.length} 个分块：可改字、拆分、合并下一块、删除。确认后导入为新文档。',
                      style: TextStyle(fontSize: 11.5, color: pal.muted),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            itemCount: _blocks.length,
            itemBuilder: (ctx, i) {
              final b = _blocks[i];
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                decoration: BoxDecoration(
                  color: pal.bg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: pal.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Pill(b.type.label, color: pal.ink),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () => _edit(i),
                        child: Text(
                          b.text,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13.5, height: 1.55, color: pal.text),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_horiz_rounded,
                          size: 20, color: pal.muted),
                      onSelected: (v) {
                        if (v == 'edit') _edit(i);
                        if (v == 'split') _split(i);
                        if (v == 'merge') _merge(i);
                        if (v == 'remove') _remove(i);
                      },
                      itemBuilder: (ctx) => const [
                        PopupMenuItem(value: 'edit', child: Text('编辑文字')),
                        PopupMenuItem(value: 'split', child: Text('拆分为两块')),
                        PopupMenuItem(value: 'merge', child: Text('与下一块合并')),
                        PopupMenuItem(value: 'remove', child: Text('删除此块')),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _import,
                icon: const Icon(Icons.check_rounded),
                label: Text('导入并新建文档（${_blocks.length} 块）'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 统计页
// ---------------------------------------------------------------------------

class _StatsTab extends StatelessWidget {
  const _StatsTab();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final budget = state.data.settings.monthlyBudgetUsd;
    final spend = state.monthSpend;
    final ratio = budget <= 0 ? 0.0 : (spend / budget).clamp(0.0, 1.0);
    final byTask = state.spendByTask.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final byProject = state.spendByProject.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final usage = state.data.usage.reversed.take(20).toList();

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
        children: [
          Text(
            '用量与花费',
            style: TextStyle(
                fontSize: 21, fontWeight: FontWeight.w800, color: pal.text),
          ),
          const SizedBox(height: 4),
          Text(
            '按请求统计 token 与估算费用；只保留模型、耗时、token 与错误码，不记录提示词与密钥。',
            style: TextStyle(fontSize: 12, color: pal.muted, height: 1.5),
          ),
          const SizedBox(height: 14),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('本月花费',
                        style: TextStyle(fontSize: 12.5, color: pal.muted)),
                    const Spacer(),
                    Text(
                      fmtUsd(spend),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: state.overBudget ? pal.bad : pal.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio.toDouble(),
                    minHeight: 6,
                    backgroundColor: pal.line,
                    valueColor: AlwaysStoppedAnimation(
                        state.overBudget ? pal.bad : pal.accent),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('预算 ${fmtUsd(budget)}',
                        style: TextStyle(fontSize: 11.5, color: pal.muted)),
                    const Spacer(),
                    Text('本月 ${state.monthTokens} tokens',
                        style: TextStyle(fontSize: 11.5, color: pal.muted)),
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const CostStatsScreen()),
                      ),
                      child: Text(
                        '明细与预算 →',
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
          if (byTask.isNotEmpty) ...[
            const SectionTitle('按任务'),
            AppCard(
              child: Column(
                children: [
                  for (final e in byTask.take(8))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 92,
                            child: Text(e.key,
                                style: TextStyle(
                                    fontSize: 12.5, color: pal.text)),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: spend <= 0 ? 0 : (e.value / spend),
                                minHeight: 6,
                                backgroundColor: pal.line,
                                valueColor:
                                    AlwaysStoppedAnimation(pal.accent),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 70,
                            child: Text(
                              fmtUsd(e.value),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontSize: 11.5, color: pal.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (byProject.isNotEmpty) ...[
            const SectionTitle('按文档'),
            AppCard(
              child: Column(
                children: [
                  for (final e in byProject.take(8))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              e.key == '未关联项目'
                                  ? e.key
                                  : (state.projectById(e.key)?.title ?? '已删除文档'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12.5, color: pal.text),
                            ),
                          ),
                          Text(fmtUsd(e.value),
                              style: TextStyle(
                                  fontSize: 12, color: pal.muted)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SectionTitle('最近请求'),
          if (usage.isEmpty)
            AppCard(
              child: Text('还没有 AI 请求记录。配置 API 后，在写作中使用 AI 功能，这里会显示每次调用的模型、耗时与 token。',
                  style: TextStyle(
                      fontSize: 12.5, color: pal.muted, height: 1.6)),
            )
          else
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: [
                  for (final u in usage.take(12))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          Icon(
                            u.success
                                ? Icons.check_circle_outline_rounded
                                : Icons.error_outline_rounded,
                            size: 15,
                            color: u.success ? pal.good : pal.bad,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '${u.task.label} · ${u.modelId}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12.5, color: pal.text),
                            ),
                          ),
                          Text(
                            '${u.totalTokens} tok · ${u.durationMs}ms',
                            style: TextStyle(
                                fontSize: 11, color: pal.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CostStatsScreen()),
              ),
              child: const Text('查看全部用量与请求日志'),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 我的
// ---------------------------------------------------------------------------

class _MineTab extends StatelessWidget {
  const _MineTab();

  Future<void> _copy(BuildContext context, String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) showSnack(context, '已复制$label：$text');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final configured =
        state.data.providers.where((p) => state.hasApiKey(p.id)).length;

    Widget entry(IconData icon, String title, String subtitle, VoidCallback onTap) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: pal.cardAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: pal.ink),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: pal.text)),
                    const SizedBox(height: 1),
                    Text(subtitle,
                        style: TextStyle(fontSize: 11.5, color: pal.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: pal.muted),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset('assets/icon/app_icon_1024.png',
                    width: 54, height: 54,
                    errorBuilder: (_, __, ___) => Container(
                          width: 54,
                          height: 54,
                          color: pal.ink,
                          child: Icon(Icons.edit_note, color: pal.onInk),
                        )),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('曦城学',
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: pal.text,
                            letterSpacing: 1)),
                    const SizedBox(height: 2),
                    Text('版本 1.0.0 · 个人自用 · 数据只存本机',
                        style: TextStyle(fontSize: 12, color: pal.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            child: Row(
              children: [
                Icon(
                  configured > 0
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  color: configured > 0 ? pal.good : pal.warn,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    configured > 0
                        ? '已配置 $configured 个厂商 · ${state.data.models.where((m) => m.enabled && !m.hidden).length} 个模型可用'
                        : '还没有配置 API：离线编辑、检查器、快照、导出都可用；AI 功能需要先填 Key。',
                    style: TextStyle(fontSize: 12.5, color: pal.text, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('模型与费用'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                entry(Icons.key_rounded, 'API 设置', '多厂商配置、测试连接、拉取模型、密钥安全存储',
                    () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const ApiSettingsScreen()));
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.tune_rounded, '模型管理', '拉取模型 / 手动添加 / 启用停用 / 能力标签',
                    () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const ModelManagementScreen()));
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.alt_route_rounded, '任务路由', '按任务选模型、主备降级、温度与流式开关',
                    () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const TaskRoutesScreen()));
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.savings_outlined, '成本与预算', '按文档 / 任务统计 token 与费用、月度预算提醒',
                    () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const CostStatsScreen()));
                }),
              ],
            ),
          ),
          const SectionTitle('数据与内容'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                entry(Icons.settings_backup_restore_rounded, '备份与恢复',
                    '导出项目包 / 导入恢复 / 脱敏配置导入导出', () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const BackupScreen()));
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.delete_outline_rounded, '回收站',
                    '文档、章节、块、批注、素材、快照等统一回收与恢复', () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const TrashScreen()));
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.style_outlined, '个人风格库',
                    '从旧作文提取常用句式与语气，精修时可贴近我的风格', () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const StyleLibraryScreen()));
                }),
              ],
            ),
          ),
          const SectionTitle('应用'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                entry(Icons.settings_outlined, '设置',
                    '主题 / 字号 / 高对比 / 预算 / 回收站自动清理 / 快照保留', () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SettingsScreen()));
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.phone_android_rounded, '下载 Android 安装包',
                    '在浏览器打开下载页（也可直接使用网页版）', () {
                  _copy(context, '下载页链接',
                      'https://qiuchen520.github.io/xichengxue/download.html');
                }),
                Divider(height: 1, color: pal.line, indent: 58),
                entry(Icons.public_rounded, '网页版链接', '同一套代码编译的 Flutter Web 版', () {
                  _copy(context, '网页版链接',
                      'https://qiuchen520.github.io/xichengxue/');
                }),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              '曦城学 · 云端构建自动发布\n源码与安装包：github.com/qiuchen520/xichengxue',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: pal.muted, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}
