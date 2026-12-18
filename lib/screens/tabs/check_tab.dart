import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/templates.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/radar_chart.dart';
import '../block_editor_sheet.dart';

class CheckTab extends StatefulWidget {
  final String projectId;

  const CheckTab({super.key, required this.projectId});

  @override
  State<CheckTab> createState() => _CheckTabState();
}

class _CheckTabState extends State<CheckTab> {
  String _issueFilter = 'all';
  final Set<String> _selfChecks = {};
  bool _autoRan = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _autoRan) return;
      _autoRan = true;
      final state = context.read<AppState>();
      final p = state.projectById(widget.projectId);
      if (p != null && p.blocks.isNotEmpty && p.checklist.isEmpty) {
        state.runLocalChecksNow(widget.projectId);
      }
    });
  }

  Future<void> _showIssue(AppState state, Project p, CheckIssue issue) async {
    final b = issue.blockId.isEmpty ? null : p.blockById(issue.blockId);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final pal = ctx.pal;
        final canFix = issue.source == 'local' &&
            issue.start >= 0 &&
            issue.end > issue.start &&
            issue.suggestion.isNotEmpty &&
            b != null;
        return AlertDialog(
          title: Row(
            children: [
              Pill(issue.severity.label,
                  color: issue.severity == Priority.must
                      ? pal.bad
                      : (issue.severity == Priority.should ? pal.warn : pal.muted)),
              const SizedBox(width: 6),
              Pill(issue.category, color: pal.ink),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(issue.message,
                      style: TextStyle(
                          fontSize: 14, color: pal.text, height: 1.6)),
                  if (b != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: pal.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: pal.line),
                      ),
                      child: Text(
                        b.text,
                        style: TextStyle(
                            fontSize: 13, color: pal.text, height: 1.65),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '所在块：${excerpt(b.text, 30)}${b.isLocked ? '（已锁定）' : ''}',
                      style: TextStyle(fontSize: 11.5, color: pal.muted),
                    ),
                  ],
                  if (issue.suggestion.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: pal.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '建议：${issue.suggestion}',
                        style: TextStyle(
                            fontSize: 13,
                            color: pal.accentDeep,
                            height: 1.55,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('关闭', style: TextStyle(color: pal.muted)),
            ),
            if (b != null)
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  showBlockEditorSheet(context, widget.projectId, b.id);
                },
                child: const Text('打开所在块'),
              ),
            if (canFix)
              FilledButton(
                onPressed: () {
                  final err = state.applyIssueFix(widget.projectId, issue.id);
                  Navigator.pop(ctx);
                  showSnack(context, err ?? '已按建议替换，并保存了快照可撤销');
                },
                child: const Text('一键替换'),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(widget.projectId);
    if (p == null) return const SizedBox.shrink();
    final stats = p.checkStats;
    final charCount = stats['charCount'] ?? p.wordCount;
    final paragraphCount = stats['paragraphCount'] ?? 0;
    final sentenceCount = stats['sentenceCount'] ?? 0;
    final avgLen = stats['avgSentenceLen'] ?? 0;
    final longest = stats['longestSentence'] ?? 0;
    final issues = p.issues.toList()
      ..sort((a, b) => a.severity.rank.compareTo(b.severity.rank));
    final filtered = issues.where((i) {
      if (_issueFilter == 'all') return true;
      return i.severity.name == _issueFilter;
    }).toList();
    final failed = p.checklist.where((c) => !c.passed).toList();
    final cats = <String>[];
    for (final c in p.checklist) {
      if (!cats.contains(c.category)) cats.add(c.category);
    }
    final essays = modelEssays()
        .where((e) => e.genre == p.requirement.genre)
        .toList();
    final fallbackEssays = essays.isEmpty ? modelEssays().take(2).toList() : essays;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => state.runLocalChecksNow(widget.projectId),
              icon: const Icon(Icons.fact_check_outlined, size: 16),
              label: const Text('本地检查'),
              style: FilledButton.styleFrom(
                backgroundColor: pal.accentSoft,
                foregroundColor: pal.accentDeep,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                textStyle: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            _actionChip(state, 'AI 年级检查', Icons.auto_awesome_rounded,
                () => state.runGradeCheckAction(widget.projectId)),
            _actionChip(state, '逻辑论据', Icons.account_tree_outlined,
                () => state.runLogicCheckAction(widget.projectId)),
            _actionChip(state, '重复句式', Icons.repeat_rounded,
                () => state.runRepetitionCheckAction(widget.projectId)),
            _actionChip(state, '读者视角', Icons.visibility_outlined,
                () => state.runReaderSimAction(widget.projectId)),
            _actionChip(state, '评分雷达', Icons.radar_rounded,
                () => state.runRadarAction(widget.projectId)),
            _actionChip(state, '去 AI 味', Icons.cleaning_services_outlined,
                () => state.runStylePolishAction(widget.projectId)),
            _actionChip(state, '复盘报告', Icons.assessment_outlined,
                () => state.generateReviewReportAction(widget.projectId)),
          ],
        ),
        if (state.data.providers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '提示：AI 检查需要先在「我的 → API 设置」配置模型；本地检查（错别字/标点/病句/格式/字数）离线可用。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
            ),
          ),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('检查概览',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                  const SizedBox(width: 6),
                  if (p.checklist.isNotEmpty)
                    Pill(
                      failed.isEmpty ? '全部通过' : '${failed.length} 项待完善',
                      color: failed.isEmpty ? pal.good : pal.warn,
                    ),
                  const Spacer(),
                  if (issues.isNotEmpty)
                    Text('${issues.length} 条问题',
                        style: TextStyle(fontSize: 11.5, color: pal.muted)),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  StatPill(
                      icon: Icons.text_fields_rounded,
                      label: '$charCount 字 / 要求 ${p.requirement.wordCount} 字'),
                  StatPill(
                      icon: Icons.notes_rounded,
                      label: '有效段落 $paragraphCount 段'),
                  StatPill(
                      icon: Icons.short_text_rounded, label: '句子 $sentenceCount 句'),
                  StatPill(
                      icon: Icons.straighten_rounded, label: '平均句长 $avgLen 字'),
                  StatPill(
                      icon: Icons.warning_amber_rounded,
                      label: '最长句 $longest 字'),
                ],
              ),
              if (p.checklist.isEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '还没有检查结果：点上方「本地检查」生成字数 / 文体 / 结构 / 修辞 / 古诗 / 论点 checklist 与错别字、标点、病句问题清单。',
                  style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
                ),
              ] else ...[
                const SizedBox(height: 10),
                for (final cat in cats) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 3),
                    child: Text(cat,
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: pal.muted,
                            letterSpacing: .8)),
                  ),
                  for (final c in p.checklist.where((x) => x.category == cat))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            c.passed
                                ? Icons.check_circle_rounded
                                : Icons.error_outline_rounded,
                            size: 16,
                            color: c.passed ? pal.good : pal.warn,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.label,
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: pal.text)),
                                Text(c.detail,
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: pal.muted,
                                        height: 1.45)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
        if (p.checkSummary.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.ink,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: pal.gold),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'AI 总体评价：${p.checkSummary.trim()}',
                    style: TextStyle(
                        fontSize: 12.5, color: pal.onInk, height: 1.6),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SectionTitle('问题清单'),
        if (issues.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(13),
            child: Text(
              p.checklist.isEmpty
                  ? '运行检查后，问题会显示在这里；可按「必须改 / 建议改 / 可选」筛选，点击可跳转到对应块并查看建议。'
                  : '当前没有问题，继续保持。',
              style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.55),
            ),
          )
        else ...[
          Row(
            children: [
              for (final f in const [
                ('all', '全部'),
                ('must', '必须改'),
                ('should', '建议改'),
                ('optional', '可选'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text('${f.$2} ${f.$1 == 'all' ? issues.length : issues.where((i) => i.severity.name == f.$1).length}'),
                    selected: _issueFilter == f.$1,
                    onSelected: (_) => setState(() => _issueFilter = f.$1),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            Text('这个筛选下没有问题。',
                style: TextStyle(fontSize: 12.5, color: pal.muted))
          else
            for (final issue in filtered)
              _issueCard(context, state, p, issue),
        ],
        if (p.radar.isNotEmpty || p.readerFeedback.isNotEmpty) ...[
          const SectionTitle('评分雷达与读者视角'),
          if (p.radar.isNotEmpty)
            AppCard(
              padding: const EdgeInsets.all(13),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      RadarChart(values: p.radar, size: 190),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('五维评分（学生自查参考，非教师评分）',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: pal.text,
                                    height: 1.4)),
                            const SizedBox(height: 6),
                            for (final e in p.radar.entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 34,
                                      child: Text(e.key,
                                          style: TextStyle(
                                              fontSize: 12, color: pal.text)),
                                    ),
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: LinearProgressIndicator(
                                          value: (e.value / 100).clamp(0, 1),
                                          minHeight: 5,
                                          backgroundColor: pal.line,
                                          valueColor:
                                              AlwaysStoppedAnimation(pal.accent),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    SizedBox(
                                      width: 28,
                                      child: Text('${e.value.round()}',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              color: pal.muted,
                                              fontWeight: FontWeight.w600)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (p.radarComment.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: pal.bg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(p.radarComment.trim(),
                          style: TextStyle(
                              fontSize: 12.5, color: pal.text, height: 1.55)),
                    ),
                  ],
                ],
              ),
            ),
          if (p.readerFeedback.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final f in p.readerFeedback)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: pal.card,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: pal.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Pill(f.persona, color: pal.ink),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            final blocks = p
                                .sortedBlocks()
                                .where((b) => b.type != BlockType.image)
                                .toList();
                            if (blocks.isEmpty) {
                              state.addPlanItem(widget.projectId,
                                  text: '读者反馈（${f.persona}）：${f.content}',
                                  priority: Priority.should);
                              showSnack(context, '还没有正文块，已转为待办');
                            } else {
                              state.addAnnotation(
                                widget.projectId,
                                targetId: blocks.first.id,
                                quote: '读者视角 · ${f.persona}',
                                content: f.content,
                                type: AnnotationType.suggestion,
                              );
                              showSnack(context, '已转为批注（挂在第一块）');
                            }
                          },
                          icon: const Icon(Icons.chat_bubble_outline_rounded,
                              size: 14),
                          label: const Text('转批注',
                              style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 28),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(f.content,
                        style: TextStyle(
                            fontSize: 13, color: pal.text, height: 1.55)),
                  ],
                ),
              ),
          ],
        ],
        const SectionTitle('格式与作文格'),
        AppCard(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('字数分布（按块）',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: pal.text)),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _GridPreviewDialog(projectId: widget.projectId),
                    ),
                    icon: const Icon(Icons.grid_on_rounded, size: 15),
                    label: const Text('作文格预览'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (stats['paragraphLengths'] is List &&
                  (stats['paragraphLengths'] as List).isNotEmpty)
                for (var i = 0;
                    i < (stats['paragraphLengths'] as List).length;
                    i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46,
                          child: Text('第 ${i + 1} 块',
                              style:
                                  TextStyle(fontSize: 11.5, color: pal.muted)),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: ((stats['paragraphLengths'] as List)[i] as num)
                                      .toDouble() /
                                  (charCount == 0 ? 1 : charCount),
                              minHeight: 6,
                              backgroundColor: pal.line,
                              valueColor: AlwaysStoppedAnimation(
                                  i.isEven ? pal.accent : pal.accent.withValues(alpha: .5)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 38,
                          child: Text('${(stats['paragraphLengths'] as List)[i]} 字',
                              textAlign: TextAlign.right,
                              style:
                                  TextStyle(fontSize: 11, color: pal.muted)),
                        ),
                      ],
                    ),
                  )
              else
                Text('运行本地检查后显示每块字数分布；作文格预览可检查缩进、标题格式与标点全半角。',
                    style: TextStyle(
                        fontSize: 12, color: pal.muted, height: 1.5)),
              const SizedBox(height: 6),
              Text(
                '格式规范提示：标题块会自动检测；中文句子里的半角标点与常见错别字会在「问题清单」中给出位置与一键替换；缩进与全半角可在作文格预览里逐格检查。',
                style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
              ),
            ],
          ),
        ),
        const SectionTitle('范文对比（只学结构，不抄正文）'),
        for (final e in fallbackEssays)
          Container(
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Pill(e.genre, color: pal.ink),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(e.title,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: pal.text)),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text('结构骨架', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.muted)),
                const SizedBox(height: 2),
                Text(e.skeleton,
                    style: TextStyle(
                        fontSize: 12.5, color: pal.text, height: 1.55)),
                const SizedBox(height: 7),
                Text('范文片段', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.muted)),
                const SizedBox(height: 2),
                Text(e.excerpt,
                    style: TextStyle(
                        fontSize: 12.5, color: pal.text, height: 1.6)),
                if (e.replaceable.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text('可替换素材（写成你自己的）',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: pal.muted)),
                  const SizedBox(height: 2),
                  for (final r in e.replaceable)
                    Text('· $r',
                        style: TextStyle(
                            fontSize: 12, color: pal.muted, height: 1.5)),
                ],
              ],
            ),
          ),
        AppCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('自查清单（自己勾）',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in const ['审题准确', '结构完整', '论据/细节充分', '错别字已查'])
                    FilterChip(
                      label: Text(item),
                      selected: _selfChecks.contains(item),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _selfChecks.add(item);
                        } else {
                          _selfChecks.remove(item);
                        }
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SectionTitle('修改历史复盘'),
        if (p.reviewReport.trim().isEmpty)
          AppCard(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('一次写作结束后，生成「改了什么、为什么改、哪些问题反复出现」的复盘报告。',
                    style: TextStyle(
                        fontSize: 12.5, color: pal.muted, height: 1.55)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () =>
                      state.generateReviewReportAction(widget.projectId),
                  icon: const Icon(Icons.assessment_outlined, size: 16),
                  label: const Text('生成复盘报告'),
                ),
              ],
            ),
          )
        else
          AppCard(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(p.reviewReport,
                    style: TextStyle(
                        fontSize: 12.5, color: pal.text, height: 1.7)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () =>
                      state.generateReviewReportAction(widget.projectId),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('刷新复盘报告'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _actionChip(AppState state, String label, IconData icon,
      VoidCallback onTap) {
    final pal = context.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: pal.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: pal.accentDeep),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 12.5,
                    color: pal.text,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _issueCard(
      BuildContext context, AppState state, Project p, CheckIssue issue) {
    final pal = context.pal;
    final b = issue.blockId.isEmpty ? null : p.blockById(issue.blockId);
    final sevColor = issue.severity == Priority.must
        ? pal.bad
        : (issue.severity == Priority.should ? pal.warn : pal.muted);
    final sourceLabel = switch (issue.source) {
      'local' => '本地',
      'ai-grade' => 'AI 年级检查',
      'ai-logic' => 'AI 逻辑检查',
      'ai-repeat' => 'AI 重复检查',
      _ => 'AI',
    };
    return InkWell(
      onTap: () => _showIssue(state, p, issue),
      borderRadius: BorderRadius.circular(13),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: pal.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 3,
                  height: 15,
                  decoration: BoxDecoration(
                    color: sevColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                Pill(issue.severity.label, color: sevColor),
                const SizedBox(width: 5),
                Pill(issue.category, color: pal.ink),
                const SizedBox(width: 5),
                Pill(sourceLabel, color: pal.muted),
                const Spacer(),
                Icon(Icons.chevron_right_rounded, size: 18, color: pal.muted),
              ],
            ),
            const SizedBox(height: 7),
            Text(issue.message,
                style: TextStyle(fontSize: 13, color: pal.text, height: 1.5)),
            if (issue.suggestion.trim().isNotEmpty) ...[
              const SizedBox(height: 5),
              Text('建议：${issue.suggestion.trim()}',
                  style: TextStyle(
                      fontSize: 12, color: pal.accentDeep, height: 1.5)),
            ],
            if (b != null) ...[
              const SizedBox(height: 5),
              Text('所在块：${excerpt(b.text, 28)}',
                  style: TextStyle(fontSize: 11, color: pal.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

class _GridPreviewDialog extends StatelessWidget {
  final String projectId;

  const _GridPreviewDialog({required this.projectId});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final p = state.projectById(projectId);
    if (p == null) return const SizedBox.shrink();
    final blocks = p.sortedBlocks();
    final chars = <String>[];
    for (final b in blocks) {
      if (b.type == BlockType.image) continue;
      final t = b.text.trim();
      if (t.isEmpty) continue;
      for (final r in t.runes) {
        chars.add(String.fromCharCode(r));
      }
      chars.add('§');
    }
    const perRow = 20;
    final rows = <List<String>>[];
    for (var i = 0; i < chars.length; i += perRow) {
      final end = (i + perRow).clamp(0, chars.length);
      rows.add(chars.sublist(i, end));
    }
    return AlertDialog(
      title: const Text('作文格预览'),
      content: SizedBox(
        width: 470,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '每行 20 格；§ 表示块/段落结束。可检查缩进（段首空两格）、标点占格与标题位置。只预览前 ${chars.length > 1000 ? '1000' : chars.length} 字。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                child: Wrap(
                  children: [
                    for (final row in rows.take(50))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var c = 0; c < perRow; c++)
                            Container(
                              width: 21,
                              height: 23,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                border: Border(
                                  right: BorderSide(
                                      color: pal.line.withValues(alpha: .6),
                                      width: .5),
                                  bottom: BorderSide(
                                      color: pal.line.withValues(alpha: .6),
                                      width: .5),
                                ),
                              ),
                              child: Text(
                                c < row.length ? row[c] : '',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: row.isNotEmpty && c < row.length && row[c] == '§'
                                      ? pal.accent
                                      : pal.text,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
