import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/import_export.dart';
import '../services/save_file.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'ai_chat_screen.dart';
import 'tabs/body_tab.dart';
import 'tabs/check_tab.dart';
import 'tabs/outline_tab.dart';
import 'tabs/requirement_tab.dart';

class EditorScreen extends StatefulWidget {
  final String projectId;

  const EditorScreen({super.key, required this.projectId});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  String _safeName(String s) {
    final t = s.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_').trim();
    return t.isEmpty ? '曦城学' : (t.length > 24 ? t.substring(0, 24) : t);
  }

  Future<void> _rename(Project p) async {
    final state = context.read<AppState>();
    final t = await promptDialog(context, title: '重命名文档', initial: p.title);
    if (t != null && t.trim().isNotEmpty) {
      state.renameProject(p.id, t.trim());
    }
  }

  Future<void> _export(Project p) async {
    final state = context.read<AppState>();
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final pal = ctx.pal;
        Widget item(String value, IconData icon, String title, String sub) {
          return ListTile(
            leading: Icon(icon, color: pal.accentDeep, size: 22),
            title: Text(title,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: pal.text)),
            subtitle: Text(sub, style: TextStyle(fontSize: 11.5, color: pal.muted)),
            onTap: () => Navigator.pop(ctx, value),
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                child: Row(
                  children: [
                    Text('导出与备份',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: pal.text)),
                    const Spacer(),
                    Text('当前：${p.wordCount} 字',
                        style: TextStyle(fontSize: 12, color: pal.muted)),
                  ],
                ),
              ),
              item('review', Icons.inventory_2_outlined, '导出审阅包（ZIP）',
                  'review.md 修订痕迹 + 最终正文 + 批注清单 MD/CSV'),
              item('md', Icons.article_outlined, '导出正文 Markdown',
                  '按章节整理的纯正文，方便粘贴到别处'),
              item('csv', Icons.table_chart_outlined, '导出批注清单（CSV）',
                  '序号、类型、状态、位置、选中文字、内容、回复、时间'),
              item('annmd', Icons.chat_outlined, '导出批注清单（Markdown）', '带引用与线程的批注清单'),
              item('backup', Icons.backup_outlined, '备份当前项目（ZIP）',
                  '包含全部内容与快照，可在「备份与恢复」导入'),
              item('snapshot', Icons.camera_roll_outlined, '创建快照',
                  '手动保存当前版本，可命名、对比与恢复'),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (pick == null || !mounted) return;
    if (pick == 'snapshot') {
      final title = await promptDialog(context,
          title: '快照名称', hint: '如：一稿 / 交给老师前 / AI 精修前');
      if (title != null) state.createSnapshot(p.id, title: title);
      return;
    }
    try {
      late final Uint8List bytes;
      late final String filename;
      String mime = 'application/octet-stream';
      switch (pick) {
        case 'review':
          bytes = state.exportReviewZip(p.id);
          filename = '${_safeName(p.title)}-审阅包.zip';
          mime = 'application/zip';
          break;
        case 'md':
          bytes = Uint8List.fromList(utf8.encode(projectToMarkdown(p)));
          filename = '${_safeName(p.title)}.md';
          mime = 'text/markdown';
          break;
        case 'csv':
          bytes = Uint8List.fromList(utf8.encode(annotationsToCsv(p)));
          filename = '${_safeName(p.title)}-批注清单.csv';
          mime = 'text/csv';
          break;
        case 'annmd':
          bytes = Uint8List.fromList(utf8.encode(annotationsToMarkdown(p)));
          filename = '${_safeName(p.title)}-批注清单.md';
          mime = 'text/markdown';
          break;
        default:
          bytes = state.exportProjectsZip([p.id]);
          filename = '${_safeName(p.title)}-备份.zip';
          mime = 'application/zip';
      }
      final result = await saveAndShareBytes(filename, bytes, mimeType: mime);
      if (mounted) showSnack(context, result);
    } catch (e) {
      if (mounted) showSnack(context, '导出失败：$e');
    }
  }

  Future<void> _delete(Project p) async {
    final state = context.read<AppState>();
    final ok = await confirmDialog(
      context,
      title: '删除《${p.title}》？',
      message: '文档会进入回收站，可在 5 秒内撤销或之后从回收站恢复。',
      confirmText: '移入回收站',
      danger: true,
    );
    if (!ok) return;
    final trashId = state.deleteProject(p.id);
    if (!mounted || trashId == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    messenger?.showSnackBar(SnackBar(
      content: const Text('文档已移入回收站'),
      duration: const Duration(seconds: 5),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () => state.restoreTrash(trashId),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final p = state.projectById(widget.projectId);
    final pal = context.pal;
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('文档不存在')),
        body: const EmptyHint(
          icon: Icons.folder_off_outlined,
          title: '这篇文档可能已被删除',
          subtitle: '可以回到首页，从回收站恢复。',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: InkWell(
          onTap: () => _rename(p),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: pal.text),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.edit_outlined, size: 14, color: pal.muted),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'AI 优化',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => AiStudioScreen(projectId: widget.projectId),
            )),
            icon: Icon(Icons.auto_awesome_outlined, color: pal.text),
          ),
          IconButton(
            tooltip: '导出与备份',
            onPressed: () => _export(p),
            icon: Icon(Icons.ios_share_rounded, color: pal.text),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz_rounded, color: pal.text),
            onSelected: (v) async {
              if (v == 'snapshot') {
                final title = await promptDialog(context,
                    title: '快照名称', hint: '如：一稿 / 交给老师前');
                if (title != null) state.createSnapshot(p.id, title: title);
              } else if (v == 'mem') {
                state.refreshMemories(p.id);
              } else if (v == 'undo') {
                state.undoAiRound(p.id);
              } else if (v == 'delete') {
                await _delete(p);
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'snapshot', child: Text('创建快照')),
              PopupMenuItem(value: 'mem', child: Text('刷新摘要缓存')),
              PopupMenuItem(value: 'undo', child: Text('撤销本轮 AI 修改')),
              PopupMenuItem(value: 'delete', child: Text('删除文档')),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: Column(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: TabBar(
                    controller: _tab,
                    tabs: const [
                      Tab(text: '审题'),
                      Tab(text: '大纲'),
                      Tab(text: '正文'),
                      Tab(text: '检查'),
                    ],
                  ),
                ),
              ),
              Container(height: 1, color: pal.line),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          _TaskBar(state: state),
          Expanded(
            child: TabBarView(
              controller: _tab,
              children: [
                _TabFrame(
                  maxWidth: 900,
                  child: RequirementTab(
                    projectId: widget.projectId,
                    onGoOutline: () => _tab.animateTo(1),
                  ),
                ),
                _TabFrame(
                  maxWidth: 880,
                  child: OutlineTab(
                    projectId: widget.projectId,
                    onGoBody: () => _tab.animateTo(2),
                  ),
                ),
                _TabFrame(
                  maxWidth: 920,
                  child: BodyTab(projectId: widget.projectId),
                ),
                _TabFrame(
                  maxWidth: 960,
                  child: CheckTab(projectId: widget.projectId),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskBar extends StatelessWidget {
  final AppState state;

  const _TaskBar({required this.state});

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final jobs = <TaskQueueItem>[];
    var doneShown = false;
    for (final j in state.queue) {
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
      if (jobs.length >= 3) break;
    }
    if (jobs.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: pal.card,
        border: Border(bottom: BorderSide(color: pal.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
      child: Column(
        children: [
          for (final job in jobs)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: job.status == QueueStatus.running
                        ? CircularProgressIndicator(
                            strokeWidth: 2, color: pal.accent)
                        : Icon(
                            job.waiting
                                ? Icons.help_outline_rounded
                                : (job.status == QueueStatus.failed
                                    ? Icons.error_outline_rounded
                                    : (job.status == QueueStatus.cancelled
                                        ? Icons.block_rounded
                                        : (job.status == QueueStatus.success
                                            ? Icons.check_circle_outline_rounded
                                            : Icons.schedule_rounded))),
                            size: 14,
                            color: job.waiting
                                ? pal.accentDeep
                                : (job.status == QueueStatus.failed
                                    ? pal.bad
                                    : (job.status == QueueStatus.success
                                        ? pal.good
                                        : pal.muted)),
                          ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      job.waiting
                          ? '${job.title} · 等待回答${job.error.isEmpty ? '' : '（${job.error}）'}'
                          : job.status == QueueStatus.failed
                              ? '${job.title} · 失败：${job.error}'
                              : job.status == QueueStatus.cancelled
                                  ? '${job.title} · 已取消${job.error.isNotEmpty && job.error != '已取消' ? '（${job.error}）' : ''}'
                                  : job.status == QueueStatus.success
                                      ? '${job.title} · 完成'
                                      : '${job.title} · ${job.status.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: job.status == QueueStatus.failed
                            ? pal.bad
                            : (job.waiting ? pal.accentDeep : pal.text),
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (job.waiting && job.projectId.isNotEmpty) ...[
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              AiStudioScreen(projectId: job.projectId),
                        ),
                      ),
                      child: const Text('去回答', style: TextStyle(fontSize: 12)),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => state.cancelTask(job.id),
                      child: Text('取消等待',
                          style: TextStyle(fontSize: 12, color: pal.muted)),
                    ),
                  ] else if (job.active)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '取消',
                      icon: Icon(Icons.stop_circle_outlined,
                          size: 18, color: pal.muted),
                      onPressed: () => state.cancelTask(job.id),
                    ),
                  if (!job.active &&
                      !job.waiting &&
                      job.status != QueueStatus.success)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => state.retryTask(job.id),
                      child: const Text('重试', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}


/// 编辑器页签内容在平板 / 宽屏上限制可读宽度并居中。
class _TabFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const _TabFrame({required this.child, required this.maxWidth});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
