import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/ai_client.dart';
import '../services/ai_tasks.dart';
import '../services/checkers.dart';
import '../services/collab.dart';
import '../services/diff.dart';
import '../services/import_export.dart';
import '../services/key_store.dart';
import '../services/templates.dart';

/// 队列任务状态。
enum QueueStatus { queued, running, success, failed, cancelled, waitingInput }

extension QueueStatusX on QueueStatus {
  String get label => switch (this) {
        QueueStatus.queued => '排队中',
        QueueStatus.running => '进行中',
        QueueStatus.success => '已完成',
        QueueStatus.failed => '失败',
        QueueStatus.cancelled => '已取消',
        QueueStatus.waitingInput => '等待回答',
      };
}

/// 任务队列项（运行时状态，不持久化）。
class TaskQueueItem {
  final String id;
  final AiTask task;
  final String title;
  final String projectId;
  QueueStatus status;
  String error;
  AiErrorKind errorKind;
  DateTime createdAt;
  DateTime? finishedAt;

  /// 对话回合 id（用户消息 id）：挂起 / 恢复按它找回问题与用户消息。
  String turnId;

  TaskQueueItem({
    required this.id,
    required this.task,
    required this.title,
    this.projectId = '',
    this.status = QueueStatus.queued,
    this.error = '',
    this.errorKind = AiErrorKind.none,
    DateTime? createdAt,
    this.turnId = '',
  }) : createdAt = createdAt ?? DateTime.now();

  bool get active =>
      status == QueueStatus.queued || status == QueueStatus.running;

  bool get waiting => status == QueueStatus.waitingInput;
}

/// 任务挂起标记：工作函数返回它时，任务进入「等待回答」，不阻塞后续任务。
class TaskSuspended {
  final String reason;
  const TaskSuspended(this.reason);
}

/// 拉取模型的结果摘要（供模型管理页显示失败原因与缓存状态）。
class FetchOutcome {
  final bool ok;
  final String providerId;
  final int fetchedCount;
  final int newCount;
  final int cachedCount;
  final int manualCount;
  final AiErrorKind errorKind;
  final int httpStatus;
  final String message;
  final bool usedCache;

  const FetchOutcome({
    required this.ok,
    required this.providerId,
    this.fetchedCount = 0,
    this.newCount = 0,
    this.cachedCount = 0,
    this.manualCount = 0,
    this.errorKind = AiErrorKind.none,
    this.httpStatus = 0,
    this.message = '',
    this.usedCache = false,
  });
}

class AppState extends ChangeNotifier {
  static const String _dataKey = 'xcx_data_v1';

  AppData data = AppData();
  final KeyStore _keyStore;
  final bool _persist;
  final Map<String, String> _apiKeys = {};
  late final AiClient ai;
  late final AiTasks tasks;

  SharedPreferences? _prefs;
  Timer? _saveTimer;
  bool _dirty = false;
  bool _initialized = false;

  final List<TaskQueueItem> queue = [];
  final Map<String, CancelToken> _tokens = {};
  final Map<String, void Function()> _retryFns = {};
  Future<void> _chain = Future<void>.value();

  final StreamController<String> _toastController =
      StreamController<String>.broadcast();
  Stream<String> get toasts => _toastController.stream;

  final Map<String, ConnResult> connResults = {};

  /// 正在流式接收的 AI 对话草稿（按项目），完成后写入 chatHistory。
  final Map<String, ChatMessage> _chatDrafts = {};
  ChatMessage? chatDraft(String projectId) => _chatDrafts[projectId];

  /// 最近一次拉取新增的模型（供模型管理页「只看新模型」筛选）。
  final Map<String, Set<String>> newModelKeysByProvider = {};

  AppState({KeyStore? keyStore, bool persist = true})
      : _keyStore = keyStore ?? SecureKeyStore(),
        _persist = persist {
    ai = AiClient(
      getData: () => data,
      getApiKey: (id) => _apiKeys[id],
      onUsage: _onUsage,
      onLog: _onLog,
    );
    tasks = AiTasks(ai);
  }

  bool get initialized => _initialized;

  // -------------------------------------------------------------------------
  // 初始化 / 持久化
  // -------------------------------------------------------------------------

  AppData _seed() {
    return AppData(
      settings: AppSettings(),
      skills: builtinSkills(),
      skillPresets: builtinSkillPresets(),
      requirementTemplates: builtinRequirementTemplates(),
      styleProfiles: builtinStyleProfiles(),
      routes: defaultTaskRoutes(),
    );
  }

  void _ensureDefaults() {
    if (data.skills.isEmpty) data.skills = builtinSkills();
    if (data.skillPresets.isEmpty) data.skillPresets = builtinSkillPresets();
    if (data.requirementTemplates.isEmpty) {
      data.requirementTemplates = builtinRequirementTemplates();
    }
    if (data.styleProfiles.isEmpty) {
      data.styleProfiles = builtinStyleProfiles();
    }
    final defaults = defaultTaskRoutes();
    for (final d in defaults) {
      if (!data.routes.any((r) => r.task == d.task)) data.routes.add(d);
    }
    // v1.2：全体任务默认开启流式输出（一次性迁移，之后可在任务路由里逐项关闭）。
    if (!data.settings.streamingMigrated) {
      for (final r in data.routes) {
        r.stream = true;
      }
      data.settings.streamingMigrated = true;
      _dirty = true;
    }
  }

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs?.getString(_dataKey);
      if (raw != null && raw.isNotEmpty) {
        data = AppData.fromJson(jMap(jsonDecode(raw)));
      } else {
        data = _seed();
      }
    } catch (_) {
      data = _seed();
    }
    _ensureDefaults();
    for (final p in data.providers) {
      try {
        final k = await _keyStore.read(p.id);
        if (k != null && k.isNotEmpty) _apiKeys[p.id] = k;
      } catch (_) {}
    }
    _autoCleanTrash();
    _initialized = true;
    notifyListeners();
  }

  void _save() {
    _dirty = true;
    if (!_persist) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), () {
      _flush();
    });
  }

  Future<void> _flush() async {
    if (!_dirty || _prefs == null) return;
    _dirty = false;
    try {
      await _prefs!.setString(_dataKey, jsonEncode(data.toJson()));
    } catch (_) {}
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    await _flush();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _flush();
    _toastController.close();
    super.dispose();
  }

  void _changed() {
    _save();
    notifyListeners();
  }

  void toast(String msg) {
    if (!_toastController.isClosed) _toastController.add(msg);
  }

  void _onUsage(UsageRecord record) {
    data.usage.add(record);
    if (data.usage.length > 1500) {
      data.usage.removeRange(0, data.usage.length - 1500);
    }
    _save();
    notifyListeners();
  }

  void _onLog(RequestLog log) {
    data.logs.insert(0, log);
    if (data.logs.length > 100) data.logs.removeRange(100, data.logs.length);
    _save();
  }

  String _ex(String text, [int n = 16]) {
    final t = text.replaceAll('\n', ' ').trim();
    return t.length <= n ? t : '${t.substring(0, n)}…';
  }

  // -------------------------------------------------------------------------
  // 查询辅助
  // -------------------------------------------------------------------------

  Project? projectById(String id) {
    for (final p in data.projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  List<Project> get sortedProjects {
    final list = List<Project>.of(data.projects);
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  ProviderConfig? providerById(String id) {
    for (final p in data.providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  ModelInfo? modelByKey(String key) {
    for (final m in data.models) {
      if (m.key == key) return m;
    }
    return null;
  }

  List<ModelInfo> modelsForProvider(String providerId) =>
      data.models.where((m) => m.providerId == providerId).toList();

  DateTime? lastFetchedAt(String providerId) {
    DateTime? latest;
    for (final m in data.models) {
      if (m.providerId != providerId) continue;
      final t = m.lastFetchedAt;
      if (t != null && (latest == null || t.isAfter(latest))) latest = t;
    }
    return latest;
  }

  String? apiKeyOf(String providerId) => _apiKeys[providerId];

  bool hasApiKey(String providerId) =>
      (_apiKeys[providerId] ?? '').trim().isNotEmpty;

  TaskRoute routeFor(AiTask task) {
    for (final r in data.routes) {
      if (r.task == task) return r;
    }
    return defaultTaskRoutes().firstWhere((r) => r.task == task);
  }

  double get monthSpend {
    final now = DateTime.now();
    var sum = 0.0;
    for (final u in data.usage) {
      if (u.createdAt.year == now.year && u.createdAt.month == now.month) {
        sum += u.costUsd;
      }
    }
    return sum;
  }

  int get monthTokens {
    final now = DateTime.now();
    var sum = 0;
    for (final u in data.usage) {
      if (u.createdAt.year == now.year && u.createdAt.month == now.month) {
        sum += u.totalTokens;
      }
    }
    return sum;
  }

  bool get overBudget =>
      data.settings.monthlyBudgetUsd > 0 &&
      monthSpend > data.settings.monthlyBudgetUsd;

  Map<String, double> get spendByProject {
    final map = <String, double>{};
    for (final u in data.usage) {
      final key = u.projectId.isEmpty ? '未关联项目' : u.projectId;
      map[key] = (map[key] ?? 0) + u.costUsd;
    }
    return map;
  }

  Map<String, double> get spendByTask {
    final map = <String, double>{};
    for (final u in data.usage) {
      map[u.task.label] = (map[u.task.label] ?? 0) + u.costUsd;
    }
    return map;
  }

  // -------------------------------------------------------------------------
  // 文档（项目）
  // -------------------------------------------------------------------------

  Project createProject({
    String title = '',
    WritingRequirement? requirement,
    bool createDefaultChapter = true,
  }) {
    final req = requirement ?? WritingRequirement();
    final name = title.trim().isNotEmpty
        ? title.trim()
        : (req.topic.trim().isNotEmpty ? req.topic.trim() : '未命名文档');
    final p = Project(id: newId('proj'), title: name, requirement: req);
    if (createDefaultChapter) {
      p.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
    }
    data.projects.insert(0, p);
    _changed();
    return p;
  }

  Project createProjectFromBlocks(
      String title, List<ImportedBlock> blocks) {
    final p = createProject(title: title, createDefaultChapter: false);
    final ch = Chapter(id: newId('ch'), title: '正文', order: 0);
    p.chapters.add(ch);
    var order = 0;
    for (final b in blocks) {
      if (b.text.trim().isEmpty) continue;
      p.blocks.add(Block(
        id: newId('blk'),
        chapterId: ch.id,
        type: b.type,
        text: b.text.trim(),
        order: order++,
        source: 'import',
        tag: b.type == BlockType.heading ? '标题' : '',
      ));
    }
    p.stage = Stage.body;
    p.updatedAt = DateTime.now();
    _changed();
    return p;
  }

  void renameProject(String id, String title) {
    final p = projectById(id);
    if (p == null) return;
    final t = title.trim();
    if (t.isEmpty) return;
    p.title = t;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void updateRequirement(String projectId, WritingRequirement req) {
    final p = projectById(projectId);
    if (p == null) return;
    p.requirement = req;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void setStage(String projectId, Stage stage) {
    final p = projectById(projectId);
    if (p == null) return;
    p.stage = stage;
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteProject(String id) {
    final idx = data.projects.indexWhere((p) => p.id == id);
    if (idx < 0) return null;
    final p = data.projects.removeAt(idx);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.document,
      title: p.title,
      projectId: p.id,
      projectTitle: p.title,
      payload: p.toJson(),
      note: '文档「${p.title}」共 ${p.blocks.length} 个正文块',
    );
    data.trash.insert(0, rec);
    _changed();
    return rec.id;
  }

  // -------------------------------------------------------------------------
  // 写作要求 / 审题
  // -------------------------------------------------------------------------

  RequirementTemplate addRequirementTemplate(
      String name, WritingRequirement req) {
    final tpl = RequirementTemplate(
      id: newId('tpl'),
      name: name.trim().isEmpty ? '我的模板' : name.trim(),
      requirement: req.copy(),
    );
    data.requirementTemplates.add(tpl);
    _changed();
    return tpl;
  }

  String? deleteRequirementTemplate(String id) {
    final tpl = data.requirementTemplates.where((t) => t.id == id).toList();
    if (tpl.isEmpty || tpl.first.builtIn) return null;
    final idx = data.requirementTemplates.indexOf(tpl.first);
    data.requirementTemplates.removeAt(idx);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.requirementTemplate,
      title: tpl.first.name,
      payload: {'template': tpl.first.toJson()},
    );
    data.trash.insert(0, rec);
    _changed();
    return rec.id;
  }

  void applyRequirementTemplate(String projectId, String templateId) {
    final p = projectById(projectId);
    if (p == null) return;
    final tpls = data.requirementTemplates.where((t) => t.id == templateId);
    if (tpls.isEmpty) return;
    p.requirement = tpls.first.requirement.copy();
    p.updatedAt = DateTime.now();
    _changed();
    toast('已套用模板：${tpls.first.name}');
  }

  void setClarifyAnswer(String projectId, String question, String answer) {
    final p = projectById(projectId);
    if (p == null) return;
    p.clarifyAnswers[question] = answer;
    _changed();
  }

  Future<void> generateClarify(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    await runTask<void>(
      task: AiTask.clarify,
      title: '审题澄清',
      projectId: projectId,
      work: (cancel) async {
        final p = projectById(projectId);
        if (p == null) return;
        final result = await tasks.clarify(p, cancel: cancel);
        p.clarifyQuestions = result.questions;
        p.clarifyAnswers = {};
        p.updatedAt = DateTime.now();
        _changed();
        toast(result.questions.isEmpty ? 'AI 没有返回问题，可直接进入大纲' : 'AI 反问了 ${result.questions.length} 个问题，可直接回答或跳过');
      },
    );
  }

  void skipClarify(String projectId) {
    final p = projectById(projectId);
    if (p == null) return;
    p.stage = Stage.outline;
    p.updatedAt = DateTime.now();
    _changed();
  }

  // -------------------------------------------------------------------------
  // 章节
  // -------------------------------------------------------------------------

  Chapter addChapter(String projectId, {String title = '新章节'}) {
    final p = projectById(projectId);
    final order = p == null
        ? 0
        : p.chapters.fold<int>(-1, (m, c) => c.order > m ? c.order : m) + 1;
    final ch = Chapter(id: newId('ch'), title: title, order: order);
    p?.chapters.add(ch);
    p?.updatedAt = DateTime.now();
    _changed();
    return ch;
  }

  void renameChapter(String projectId, String chapterId, String title) {
    final p = projectById(projectId);
    final ch = p?.chapterById(chapterId);
    if (p == null || ch == null) return;
    final t = title.trim();
    if (t.isNotEmpty) ch.title = t;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void reorderChapters(String projectId, int oldIndex, int newIndex) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.chapters.toList()..sort((a, b) => a.order.compareTo(b.order));
    if (oldIndex < 0 || oldIndex >= list.length) return;
    var target = newIndex;
    if (target < 0) target = 0;
    if (target >= list.length) target = list.length - 1;
    final item = list.removeAt(oldIndex);
    list.insert(target, item);
    for (var i = 0; i < list.length; i++) {
      list[i].order = i;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteChapter(String projectId, String chapterId) {
    final p = projectById(projectId);
    if (p == null) return null;
    if (p.chapters.length <= 1) {
      toast('至少保留一个章节');
      return null;
    }
    final idx = p.chapters.indexWhere((c) => c.id == chapterId);
    if (idx < 0) return null;
    final ch = p.chapters.removeAt(idx);
    final blocks =
        p.blocks.where((b) => b.chapterId == chapterId).toList();
    p.blocks.removeWhere((b) => b.chapterId == chapterId);
    _expireOrphans(p);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.chapter,
      title: ch.title,
      projectId: p.id,
      projectTitle: p.title,
      payload: {
        'chapter': ch.toJson(),
        'blocks': blocks.map((b) => b.toJson()).toList(),
      },
      note: '章节含 ${blocks.length} 个正文块${p.annotations.where((a) => blocks.any((b) => b.id == a.targetId)).isNotEmpty ? '，相关批注会保留' : ''}',
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  // -------------------------------------------------------------------------
  // 正文块
  // -------------------------------------------------------------------------

  Block addBlock(
    String projectId,
    String chapterId, {
    BlockType type = BlockType.paragraph,
    String text = '',
    String? afterBlockId,
    String tag = '',
    bool locked = false,
    String source = 'manual',
  }) {
    final p = projectById(projectId);
    final chId = (p != null && p.chapterById(chapterId) != null)
        ? chapterId
        : (p != null && p.chapters.isNotEmpty ? p.chapters.first.id : chapterId);
    final block = Block(
      id: newId('blk'),
      chapterId: chId,
      type: type,
      text: text,
      order: 0,
      tag: tag,
      isLocked: locked,
      source: source,
    );
    if (p != null) {
      final after = afterBlockId;
      final siblings = p.blocksOfChapter(chId);
      if (after != null) {
        final target = p.blockById(after);
        if (target != null && target.chapterId == chId) {
          block.order = target.order + 1;
          for (final b in siblings) {
            if (b.order >= block.order) b.order += 1;
          }
        } else {
          block.order =
              siblings.fold<int>(-1, (m, b) => b.order > m ? b.order : m) + 1;
        }
      } else {
        block.order =
            siblings.fold<int>(-1, (m, b) => b.order > m ? b.order : m) + 1;
      }
      p.blocks.add(block);
      p.updatedAt = DateTime.now();
      _changed();
    }
    return block;
  }

  void updateBlockText(String projectId, String blockId, String text) {
    final p = projectById(projectId);
    final b = p?.blockById(blockId);
    if (p == null || b == null) return;
    if (b.isLocked) {
      toast('该块已锁定，请先解锁再修改');
      return;
    }
    if (b.text == text) return;
    b.text = text;
    b.updatedAt = DateTime.now();
    if (b.source != 'material') b.source = 'manual';
    _expireConflicting(p, blockId);
    p.updatedAt = DateTime.now();
    _changed();
  }

  /// 不检查锁定、不弹提示的内部写法（用于素材插入、引用删除等）。
  void forceBlockText(Project p, Block b, String text) {
    b.text = text;
    b.updatedAt = DateTime.now();
    _expireConflicting(p, b.id);
  }

  void toggleBlockLock(String projectId, String blockId) {
    final p = projectById(projectId);
    final b = p?.blockById(blockId);
    if (p == null || b == null) return;
    b.isLocked = !b.isLocked;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void setAllBlocksLocked(String projectId, bool locked) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final b in p.blocks) {
      if (b.text.trim().isNotEmpty && b.type != BlockType.image) {
        b.isLocked = locked;
      }
    }
    p.updatedAt = DateTime.now();
    _changed();
    toast(locked ? '已锁定全部正文块' : '已解锁全部正文块');
  }

  void setBlockTag(String projectId, String blockId, String tag) {
    final p = projectById(projectId);
    final b = p?.blockById(blockId);
    if (p == null || b == null) return;
    b.tag = tag.trim();
    b.updatedAt = DateTime.now();
    p.updatedAt = DateTime.now();
    _changed();
  }

  void setBlockType(String projectId, String blockId, BlockType type) {
    final p = projectById(projectId);
    final b = p?.blockById(blockId);
    if (p == null || b == null) return;
    b.type = type;
    b.updatedAt = DateTime.now();
    p.updatedAt = DateTime.now();
    _changed();
  }

  void reorderBlocks(
      String projectId, String chapterId, int oldIndex, int newIndex) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.blocksOfChapter(chapterId);
    if (oldIndex < 0 || oldIndex >= list.length) return;
    var target = newIndex;
    if (target < 0) target = 0;
    if (target >= list.length) target = list.length - 1;
    final item = list.removeAt(oldIndex);
    list.insert(target, item);
    for (var i = 0; i < list.length; i++) {
      list[i].order = i;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  void moveBlockToChapter(String projectId, String blockId, String chapterId) {
    final p = projectById(projectId);
    final b = p?.blockById(blockId);
    if (p == null || b == null || p.chapterById(chapterId) == null) return;
    if (b.chapterId == chapterId) return;
    final target = p.blocksOfChapter(chapterId);
    b.chapterId = chapterId;
    b.order = target.fold<int>(-1, (m, x) => x.order > m ? x.order : m) + 1;
    p.updatedAt = DateTime.now();
    _changed();
  }

  Block? mergeBlockWithNext(String projectId, String blockId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final b = p.blockById(blockId);
    if (b == null) return null;
    if (b.isLocked) {
      toast('该块已锁定，请先解锁');
      return null;
    }
    final siblings = p.blocksOfChapter(b.chapterId);
    final idx = siblings.indexWhere((x) => x.id == blockId);
    if (idx < 0 || idx + 1 >= siblings.length) {
      toast('后面没有可合并的块');
      return null;
    }
    final next = siblings[idx + 1];
    if (next.isLocked) {
      toast('下一块已锁定，无法合并');
      return null;
    }
    final left = b.text.trimRight();
    final right = next.text.trim();
    b.text = left.isEmpty ? right : (right.isEmpty ? left : '$left\n$right');
    b.updatedAt = DateTime.now();
    deleteBlockDirect(projectId, next.id, silent: true);
    _expireConflicting(p, blockId);
    p.updatedAt = DateTime.now();
    _changed();
    return b;
  }

  Block? splitBlock(String projectId, String blockId, int offset) {
    final p = projectById(projectId);
    final b = p?.blockById(blockId);
    if (p == null || b == null) return null;
    if (b.isLocked) {
      toast('该块已锁定，请先解锁');
      return null;
    }
    final text = b.text;
    if (text.trim().length < 2) {
      toast('内容太短，无法拆分');
      return null;
    }
    var off = offset;
    if (off <= 0 || off >= text.length) {
      off = text.length ~/ 2;
    }
    var before = text.substring(0, off).trimRight();
    var after = text.substring(off).trimLeft();
    if (before.isEmpty || after.isEmpty) {
      before = text.substring(0, off);
      after = text.substring(off);
    }
    if (before.isEmpty || after.isEmpty) {
      toast('拆分位置无效');
      return null;
    }
    final order = b.order + 1;
    for (final other in p.blocks) {
      if (other.chapterId == b.chapterId &&
          other.id != b.id &&
          other.order >= order) {
        other.order += 1;
      }
    }
    final nb = Block(
      id: newId('blk'),
      chapterId: b.chapterId,
      type: BlockType.paragraph,
      text: after,
      order: order,
      tag: b.tag,
      source: b.source,
    );
    b.text = before;
    b.updatedAt = DateTime.now();
    p.blocks.add(nb);
    _expireConflicting(p, blockId);
    p.updatedAt = DateTime.now();
    _changed();
    return nb;
  }

  String? deleteBlockDirect(String projectId, String blockId,
      {bool silent = false}) {
    final p = projectById(projectId);
    if (p == null) return null;
    final b = p.blockById(blockId);
    if (b == null) return null;
    p.blocks.removeWhere((x) => x.id == blockId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.block,
      title: _ex(b.text, 20),
      projectId: p.id,
      projectTitle: p.title,
      payload: {'block': b.toJson()},
      note: '删除正文块',
    );
    data.trash.insert(0, rec);
    _expireOrphans(p);
    p.updatedAt = DateTime.now();
    _changed();
    if (!silent) toast('已删除正文块，可在回收站恢复');
    return rec.id;
  }

  /// 用户删除块：生成删除提案（不直接删）。
  String? proposeDeleteBlock(String projectId, String blockId,
      {String reason = ''}) {
    final p = projectById(projectId);
    if (p == null) return null;
    final b = p.blockById(blockId);
    if (b == null) return null;
    if (b.isLocked) {
      toast('该块已锁定，解锁后才能删除');
      return null;
    }
    if (p.proposals.any((x) =>
        x.targetBlockId == blockId &&
        x.kind == ProposalKind.deleteBlock &&
        x.status == ProposalStatus.pending)) {
      toast('这个块已有待审阅的删除提案');
      return null;
    }
    final prop = RevisionProposal(
      id: newId('prop'),
      kind: ProposalKind.deleteBlock,
      targetBlockId: blockId,
      title: '删除这个块',
      reason: reason.trim().isEmpty ? '用户请求删除该块' : reason.trim(),
      confidence: 1.0,
      originalText: b.text,
      revisedText: '',
      hunks: const [],
    );
    p.proposals.insert(0, prop);
    p.updatedAt = DateTime.now();
    _changed();
    toast('已生成删除提案，接受后才会删除');
    return prop.id;
  }

  int proposeDeleteBlocks(String projectId, List<String> blockIds) {
    final p = projectById(projectId);
    if (p == null) return 0;
    var count = 0;
    var skippedLocked = 0;
    for (final id in blockIds) {
      final b = p.blockById(id);
      if (b == null) continue;
      if (b.isLocked) {
        skippedLocked++;
        continue;
      }
      if (p.proposals.any((x) =>
          x.targetBlockId == id &&
          x.kind == ProposalKind.deleteBlock &&
          x.status == ProposalStatus.pending)) {
        continue;
      }
      p.proposals.insert(
        0,
        RevisionProposal(
          id: newId('prop'),
          kind: ProposalKind.deleteBlock,
          targetBlockId: id,
          title: '删除这个块',
          reason: '批量删除',
          confidence: 1.0,
          originalText: b.text,
          revisedText: '',
          hunks: const [],
        ),
      );
      count++;
    }
    p.updatedAt = DateTime.now();
    _changed();
    toast(count == 0
        ? (skippedLocked > 0 ? '选中的块都已锁定，无法生成删除提案' : '没有可删除的块')
        : '已生成 $count 个删除提案${skippedLocked > 0 ? '（跳过 $skippedLocked 个锁定块）' : ''}');
    return count;
  }

  // -------------------------------------------------------------------------
  // 大纲
  // -------------------------------------------------------------------------

  OutlineItem addOutlineItem(String projectId,
      {String text = '', String? afterId}) {
    final p = projectById(projectId);
    final item = OutlineItem(
      id: newId('ol'),
      text: text,
      order: p == null ? 0 : p.outline.length,
      edited: true,
    );
    if (p != null) {
      var list = p.sortedOutline();
      if (afterId != null) {
        final idx = list.indexWhere((o) => o.id == afterId);
        if (idx >= 0) list.insert(idx + 1, item);
      } else {
        list.add(item);
      }
      for (var i = 0; i < list.length; i++) {
        list[i].order = i;
      }
      if (!p.outline.any((o) => o.id == item.id)) p.outline.add(item);
      p.updatedAt = DateTime.now();
      _changed();
    }
    return item;
  }

  void updateOutlineItem(
    String projectId,
    String itemId, {
    String? text,
    String? note,
    int? estimatedWords,
    bool? checked,
    bool markEdited = true,
  }) {
    final p = projectById(projectId);
    if (p == null) return;
    final o = p.outline.where((x) => x.id == itemId);
    if (o.isEmpty) return;
    final item = o.first;
    if (text != null) {
      final t = text.trim();
      if (t.isNotEmpty && t != item.text) {
        item.text = t;
        if (markEdited) item.edited = true;
      }
    }
    if (note != null) {
      if (note != item.note && markEdited) item.edited = true;
      item.note = note;
    }
    if (estimatedWords != null) item.estimatedWords = estimatedWords;
    if (checked != null) item.checked = checked;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void toggleOutlineChecked(String projectId, String itemId) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final o in p.outline) {
      if (o.id == itemId) o.checked = !o.checked;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteOutlineItem(String projectId, String itemId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final o = p.outline.where((x) => x.id == itemId).toList();
    if (o.isEmpty) return null;
    final item = o.first;
    p.outline.removeWhere((x) => x.id == itemId);
    final anns = p.annotations.where((a) => a.targetId == itemId).toList();
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.outlineItem,
      title: _ex(item.text, 20),
      projectId: p.id,
      projectTitle: p.title,
      payload: {'item': item.toJson()},
      note: '该项有 ${anns.length} 条批注、预估 ${item.estimatedWords} 字；删除大纲项不会删除批注与正文',
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  List<String> batchDeleteOutlineItems(String projectId, List<String> ids) {
    final p = projectById(projectId);
    if (p == null) return const [];
    final removed = <String>[];
    for (final id in ids) {
      final item = p.outline.where((x) => x.id == id).toList();
      if (item.isEmpty) continue;
      final o = item.first;
      p.outline.removeWhere((x) => x.id == id);
      final rec = TrashRecord(
        id: newId('trash'),
        kind: TrashKind.outlineItem,
        title: _ex(o.text, 20),
        projectId: p.id,
        projectTitle: p.title,
        payload: {'item': o.toJson()},
        note: '批量删除大纲项',
      );
      data.trash.insert(0, rec);
      removed.add(rec.id);
    }
    if (removed.isNotEmpty) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return removed;
  }

  void reorderOutline(String projectId, int oldIndex, int newIndex) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.sortedOutline();
    if (oldIndex < 0 || oldIndex >= list.length) return;
    var target = newIndex;
    if (target < 0) target = 0;
    if (target >= list.length) target = list.length - 1;
    final item = list.removeAt(oldIndex);
    list.insert(target, item);
    for (var i = 0; i < list.length; i++) {
      list[i].order = i;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  void setOutlineConfirmed(String projectId, bool confirmed) {
    final p = projectById(projectId);
    if (p == null) return;
    p.outlineConfirmed = confirmed;
    if (confirmed) p.stage = Stage.body;
    p.updatedAt = DateTime.now();
    _changed();
  }

  // -------------------------------------------------------------------------
  // 批注
  // -------------------------------------------------------------------------

  Annotation? addAnnotation(
    String projectId, {
    String targetType = 'block',
    required String targetId,
    String quote = '',
    required String content,
    AnnotationType type = AnnotationType.suggestion,
  }) {
    final p = projectById(projectId);
    if (p == null || content.trim().isEmpty) return null;
    final a = Annotation(
      id: newId('ann'),
      targetType: targetType,
      targetId: targetId,
      quote: quote,
      content: content.trim(),
      type: type,
    );
    p.annotations.insert(0, a);
    p.updatedAt = DateTime.now();
    _changed();
    return a;
  }

  String? deleteAnnotation(String projectId, String annotationId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.annotations.where((a) => a.id == annotationId).toList();
    if (list.isEmpty) return null;
    final a = list.first;
    p.annotations.removeWhere((x) => x.id == annotationId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.annotation,
      title: _ex(a.content, 20),
      projectId: p.id,
      projectTitle: p.title,
      payload: {'annotation': a.toJson()},
      note: '删除批注',
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  void setAnnotationStatus(
      String projectId, String annotationId, AnnotationStatus status) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final a in p.annotations) {
      if (a.id == annotationId) a.status = status;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  void addAnnotationReply(String projectId, String annotationId, String text,
      {String author = 'user'}) {
    final p = projectById(projectId);
    if (p == null || text.trim().isEmpty) return;
    for (final a in p.annotations) {
      if (a.id == annotationId) {
        a.replies.add(AnnotationReply(
            id: newId('rep'), author: author, text: text.trim()));
      }
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  void convertAnnotationToPlan(String projectId, String annotationId) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.annotations.where((a) => a.id == annotationId).toList();
    if (list.isEmpty) return;
    final a = list.first;
    if (p.planItems.any((x) => x.annotationId == annotationId)) {
      toast('这条批注已经转成待办了');
      return;
    }
    p.planItems.insert(
      0,
      PlanItem(
        id: newId('plan'),
        priority: a.type == AnnotationType.mustFix
            ? Priority.must
            : Priority.should,
        text: a.content,
        blockId: a.targetType == 'block' ? a.targetId : '',
        source: 'annotation',
        annotationId: annotationId,
      ),
    );
    p.updatedAt = DateTime.now();
    _changed();
    toast('已转为待办');
  }

  Future<void> askAnnotationAi(String projectId, String annotationId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final anns = p0.annotations.where((a) => a.id == annotationId).toList();
    if (anns.isEmpty) return;
    await runTask<void>(
      task: AiTask.annotationReply,
      title: '批注整改：${_ex(anns.first.content, 12)}',
      projectId: projectId,
      work: (cancel) async {
        final p = projectById(projectId);
        if (p == null) return;
        final list = p.annotations.where((a) => a.id == annotationId).toList();
        if (list.isEmpty) return;
        final a = list.first;
        Block? block;
        if (a.targetType == 'block') block = p.blockById(a.targetId);
        final draft = await tasks.annotationReply(
          project: p,
          annotation: a,
          block: block,
          context: buildContext(p, forBlockId: a.targetId),
          cancel: cancel,
        );
        if (draft.reply.trim().isNotEmpty) {
          a.replies.add(AnnotationReply(
              id: newId('rep'), author: 'ai', text: draft.reply.trim()));
        }
        final revised = draft.revisedText.trim();
        if (revised.isNotEmpty &&
            block != null &&
            revised != block.text.trim()) {
          if (block.isLocked) {
            toast('该块已锁定，仅保留 AI 回复，未生成提案');
          } else {
            p.proposals.insert(
              0,
              RevisionProposal(
                id: newId('prop'),
                kind: ProposalKind.annotationFix,
                targetBlockId: block.id,
                title: draft.title,
                reason: draft.reason,
                confidence: draft.confidence,
                originalText: block.text,
                revisedText: revised,
                hunks: buildHunks(block.text, revised, idPrefix: 'h'),
                annotationId: a.id,
                tokens: draft.meta.totalTokens,
                costUsd: draft.meta.costUsd,
                lockOnAccept: p.skillParams.lockBlocks,
              ),
            );
            toast('AI 已回复并生成修订提案');
          }
        } else {
          toast('AI 已回复批注（未生成提案）');
        }
        p.updatedAt = DateTime.now();
        _changed();
      },
    );
  }

  // -------------------------------------------------------------------------
  // 修订提案
  // -------------------------------------------------------------------------

  void _expireConflicting(Project p, String blockId) {
    for (final prop in p.proposals) {
      if (prop.status != ProposalStatus.pending) continue;
      // 删除提案不依赖原文内容，只在目标块消失时过期（见 _expireOrphans）
      if (prop.kind == ProposalKind.deleteBlock) continue;
      if (blockId.isNotEmpty && prop.targetBlockId != blockId) continue;
      final b = p.blockById(prop.targetBlockId);
      if (b == null || b.text != prop.originalText) {
        prop.status = ProposalStatus.expired;
      }
    }
  }

  /// 目标块消失或变化后，把失效的待审阅提案标记为过期。
  void _expireOrphans(Project p) {
    for (final prop in p.proposals) {
      if (prop.status != ProposalStatus.pending) continue;
      final b = p.blockById(prop.targetBlockId);
      if (b == null) {
        prop.status = ProposalStatus.expired;
        continue;
      }
      if (prop.kind != ProposalKind.deleteBlock && b.text != prop.originalText) {
        prop.status = ProposalStatus.expired;
      }
    }
  }

  RevisionProposal? proposalById(String projectId, String proposalId) {
    final p = projectById(projectId);
    if (p == null) return null;
    for (final x in p.proposals) {
      if (x.id == proposalId) return x;
    }
    return null;
  }

  /// 应用提案。acceptedHunkIds 为 null 表示全部接受。
  /// 返回 null 表示成功，否则返回错误提示。
  String? applyProposal(String projectId, String proposalId,
      {Set<String>? acceptedHunkIds}) {
    final p = projectById(projectId);
    if (p == null) return '项目不存在';
    final prop = proposalById(projectId, proposalId);
    if (prop == null) return '提案不存在';
    if (prop.status != ProposalStatus.pending) return '这个提案已经处理过了';

    final block = p.blockById(prop.targetBlockId);

    // 删除块提案
    if (prop.kind == ProposalKind.deleteBlock) {
      if (block == null) {
        prop.status = ProposalStatus.expired;
        _changed();
        return '目标块已不存在，提案已过期';
      }
      if (block.isLocked) return '目标块已锁定，解锁后才能删除';
      _snapshot(p, '删除块前：${_ex(block.text, 12)}', 'beforeAccept');
      deleteBlockDirect(projectId, block.id, silent: true);
      prop.status = ProposalStatus.accepted;
      prop.hunks = [];
      p.updatedAt = DateTime.now();
      _changed();
      return null;
    }

    if (block == null) {
      prop.status = ProposalStatus.expired;
      _changed();
      return '目标块已不存在，提案已过期，请重新生成';
    }
    if (block.isLocked) return '目标块已锁定，解锁后才能应用修改';
    if (block.text != prop.originalText) {
      prop.status = ProposalStatus.expired;
      _changed();
      return '此块已变化，提案已过期，请重新生成';
    }
    if (prop.hunks.isEmpty) {
      prop.status = ProposalStatus.rejected;
      _changed();
      return '提案没有可应用的修改';
    }

    final accepted = <String>{};
    for (final h in prop.hunks) {
      final take = acceptedHunkIds == null || acceptedHunkIds.contains(h.id);
      if (take) accepted.add(h.id);
      h.state = take ? HunkState.accepted : HunkState.rejected;
    }
    if (accepted.isEmpty) {
      prop.status = ProposalStatus.rejected;
      p.updatedAt = DateTime.now();
      _changed();
      return '未选择任何修改，提案已拒绝';
    }

    final newText = applyHunks(prop.originalText, prop.hunks, accepted);
    _snapshot(p, '接受提案前：${prop.title.isEmpty ? prop.kind.label : prop.title}',
        'beforeAccept');
    block.text = newText;
    block.updatedAt = DateTime.now();
    block.source = 'ai';
    block.verified = true;
    if (prop.lockOnAccept) block.isLocked = true;
    if (prop.annotationId.isNotEmpty) {
      for (final a in p.annotations) {
        if (a.id == prop.annotationId) a.status = AnnotationStatus.resolved;
      }
    }
    if (accepted.length == prop.hunks.length) {
      prop.status = ProposalStatus.accepted;
    } else {
      prop.status = ProposalStatus.partial;
    }
    _expireConflicting(p, block.id);
    p.updatedAt = DateTime.now();
    _changed();
    return null;
  }

  void rejectProposal(String projectId, String proposalId) {
    final p = projectById(projectId);
    if (p == null) return;
    final prop = proposalById(projectId, proposalId);
    if (prop == null || prop.status != ProposalStatus.pending) return;
    prop.status = ProposalStatus.rejected;
    for (final h in prop.hunks) {
      h.state = HunkState.rejected;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  void editProposalText(String projectId, String proposalId, String newText) {
    final p = projectById(projectId);
    if (p == null) return;
    final prop = proposalById(projectId, proposalId);
    if (prop == null) return;
    final t = newText.trim();
    if (t.isEmpty) {
      toast('提案内容不能为空');
      return;
    }
    if (t == prop.originalText.trim()) {
      toast('修改后与原文相同');
      return;
    }
    prop.revisedText = t;
    prop.hunks = buildHunks(prop.originalText, t, idPrefix: 'h');
    prop.status = ProposalStatus.pending;
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteProposal(String projectId, String proposalId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.proposals.where((x) => x.id == proposalId).toList();
    if (list.isEmpty) return null;
    final prop = list.first;
    p.proposals.removeWhere((x) => x.id == proposalId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.proposal,
      title: _ex(prop.title.isEmpty ? prop.kind.label : prop.title, 20),
      projectId: p.id,
      projectTitle: p.title,
      payload: {'proposal': prop.toJson()},
      note: '删除提案',
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  /// 拒绝并说明怎么改：拒绝旧提案，并用补充说明重新生成。
  Future<void> rejectAndRevise(
      String projectId, String proposalId, String instruction) async {
    final prop = proposalById(projectId, proposalId);
    if (prop == null) return;
    final blockId = prop.targetBlockId;
    final kind = prop.kind;
    final reason = prop.reason;
    rejectProposal(projectId, proposalId);
    if (kind == ProposalKind.deleteBlock || blockId.isEmpty) return;
    final ins = instruction.trim().isEmpty
        ? '上一次方案被拒绝，请换一个更合适的改法。'
        : '上一次方案被拒绝，原因/补充要求：${instruction.trim()}。请按这个要求重新修改。';
    await reviseBlockAction(projectId, blockId,
        kind: kind, instruction: '$ins（上次思路：$reason）');
  }

  Future<void> regenerateProposal(String projectId, String proposalId) async {
    final prop = proposalById(projectId, proposalId);
    if (prop == null) return;
    if (prop.kind == ProposalKind.deleteBlock) {
      rejectProposal(projectId, proposalId);
      proposeDeleteBlock(projectId, prop.targetBlockId);
      return;
    }
    final blockId = prop.targetBlockId;
    final kind = prop.kind;
    final oldReason = prop.reason;
    rejectProposal(projectId, proposalId);
    await reviseBlockAction(projectId, blockId,
        kind: kind,
        instruction: '请重新生成一个新的修改方案（不要与上一次相同；上一次思路：$oldReason）');
  }

  // -------------------------------------------------------------------------
  // 快照（版本）
  // -------------------------------------------------------------------------

  RevisionSnapshot? _snapshot(Project p, String title, String trigger,
      {String note = ''}) {
    final snap = RevisionSnapshot(
      id: newId('snap'),
      title: title,
      note: note,
      trigger: trigger,
      doc: p.captureDoc(),
    );
    p.snapshots.insert(0, snap);
    // 只裁剪自动快照，保留用户手动命名的快照
    final keep = data.settings.keepRecentSnapshots;
    if (keep > 0) {
      var autoCount = 0;
      final toRemove = <RevisionSnapshot>[];
      for (final s in p.snapshots) {
        if (s.trigger == 'manual') continue;
        // 被对话消息关联的快照保留：消息的「回滚到当时文档」始终可用。
        if (p.chatHistory.any((m) => m.snapshotId == s.id)) continue;
        autoCount++;
        if (autoCount > keep) toRemove.add(s);
      }
      p.snapshots.removeWhere(toRemove.contains);
    }
    return snap;
  }

  void createSnapshot(String projectId, {String title = ''}) {
    final p = projectById(projectId);
    if (p == null) return;
    _snapshot(
      p,
      title.trim().isEmpty
          ? '手动快照 · ${_fmtTime(DateTime.now())}'
          : title.trim(),
      'manual',
    );
    p.updatedAt = DateTime.now();
    _changed();
    toast('已保存快照');
  }

  String _fmtTime(DateTime t) =>
      '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void renameSnapshot(String projectId, String snapshotId, String title) {
    final p = projectById(projectId);
    if (p == null) return;
    final s = p.snapshotById(snapshotId);
    if (s == null) return;
    final t = title.trim();
    if (t.isNotEmpty) s.title = t;
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteSnapshot(String projectId, String snapshotId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.snapshots.where((s) => s.id == snapshotId).toList();
    if (list.isEmpty) return null;
    final s = list.first;
    p.snapshots.removeWhere((x) => x.id == snapshotId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.snapshot,
      title: s.title,
      projectId: p.id,
      projectTitle: p.title,
      payload: {'snapshot': s.toJson()},
      note: '快照删除后可在回收站恢复；彻底删除后不可恢复',
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  void restoreSnapshot(String projectId, String snapshotId) {
    final p = projectById(projectId);
    if (p == null) return;
    final s = p.snapshotById(snapshotId);
    if (s == null) return;
    _snapshot(p, '恢复快照「${s.title}」前', 'beforeAccept');
    _applyDocSnapshot(p, s.doc);
    p.updatedAt = DateTime.now();
    _changed();
    toast('已恢复到快照「${s.title}」');
  }

  void _applyDocSnapshot(Project p, DocSnapshot doc) {
    p.chapters = doc.chapters.map((e) => e.copy()).toList();
    p.blocks = doc.blocks.map((e) => e.copy()).toList();
    p.outline = doc.outline.map((e) => e.copy()).toList();
    p.annotations = doc.annotations.map((e) => e.copy()).toList();
    _expireOrphans(p);
    // 删除提案的目标可能已变化
    for (final prop in p.proposals) {
      if (prop.status == ProposalStatus.pending) {
        final b = p.blockById(prop.targetBlockId);
        if (b == null || b.text != prop.originalText) {
          prop.status = ProposalStatus.expired;
        }
      }
    }
  }

  void undoAiRound(String projectId) {
    final p = projectById(projectId);
    if (p == null) return;
    RevisionSnapshot? snap;
    if (p.aiRoundSnapshotId.isNotEmpty) {
      snap = p.snapshotById(p.aiRoundSnapshotId);
    }
    if (snap == null) {
      for (final s in p.snapshots) {
        if (s.trigger == 'beforeAi' || s.trigger == 'beforeRefine') {
          snap = s;
          break;
        }
      }
    }
    if (snap == null) {
      toast('还没有可撤销的 AI 修改');
      return;
    }
    _snapshot(p, '撤销 AI 修改前', 'beforeAccept');
    _applyDocSnapshot(p, snap.doc);
    p.aiRoundSnapshotId = '';
    p.updatedAt = DateTime.now();
    _changed();
    toast('已撤销本轮 AI 修改');
  }

  // -------------------------------------------------------------------------
  // Skill
  // -------------------------------------------------------------------------

  void toggleSkillFor(String projectId, String skillId) {
    final p = projectById(projectId);
    if (p == null) return;
    if (p.selectedSkillIds.contains(skillId)) {
      p.selectedSkillIds.remove(skillId);
    } else {
      p.selectedSkillIds.add(skillId);
      data.recentSkillIds.remove(skillId);
      data.recentSkillIds.insert(0, skillId);
      if (data.recentSkillIds.length > 8) {
        data.recentSkillIds.removeRange(8, data.recentSkillIds.length);
      }
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  void applySkillPreset(String projectId, String presetId) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = data.skillPresets.where((x) => x.id == presetId).toList();
    if (list.isEmpty) return;
    p.selectedSkillIds
      ..clear()
      ..addAll(list.first.skillIds.where((id) =>
          data.skills.any((s) => s.id == id)));
    p.updatedAt = DateTime.now();
    _changed();
    toast('已套用组合：${list.first.name}');
  }

  void updateSkillParams(String projectId, SkillParams params) {
    final p = projectById(projectId);
    if (p == null) return;
    p.skillParams = params;
    p.updatedAt = DateTime.now();
    _changed();
  }

  Skill addCustomSkill({
    required String name,
    String stage = 'body',
    String description = '',
    String inputScope = '选中块',
    String outputFormat = '修订提案',
    bool producesProposal = true,
    String permission = 'proposal',
    SkillParams? defaultParams,
  }) {
    final s = Skill(
      id: newId('skc'),
      name: name.trim().isEmpty ? '自定义 Skill' : name.trim(),
      stage: stage,
      description: description.trim(),
      inputScope: inputScope,
      outputFormat: outputFormat,
      producesProposal: producesProposal,
      permission: permission,
      defaultParams: defaultParams ?? SkillParams(),
      builtIn: false,
    );
    data.skills.add(s);
    _changed();
    return s;
  }

  void updateCustomSkill(Skill skill) {
    final idx = data.skills.indexWhere((s) => s.id == skill.id);
    if (idx < 0 || data.skills[idx].builtIn) return;
    data.skills[idx] = skill;
    _changed();
  }

  String? deleteCustomSkill(String id) {
    final idx = data.skills.indexWhere((s) => s.id == id);
    if (idx < 0) return null;
    final s = data.skills[idx];
    if (s.builtIn) {
      toast('内置 Skill 不能删除');
      return null;
    }
    data.skills.removeAt(idx);
    for (final p in data.projects) {
      p.selectedSkillIds.remove(id);
    }
    for (final preset in data.skillPresets) {
      preset.skillIds.remove(id);
    }
    data.recentSkillIds.remove(id);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.skill,
      title: s.name,
      payload: {'skill': s.toJson()},
    );
    data.trash.insert(0, rec);
    _changed();
    return rec.id;
  }

  SkillPreset addSkillPreset(String name, List<String> skillIds) {
    final preset = SkillPreset(
      id: newId('pre'),
      name: name.trim().isEmpty ? '我的组合' : name.trim(),
      skillIds: List<String>.of(skillIds),
    );
    data.skillPresets.add(preset);
    _changed();
    return preset;
  }

  void renameSkillPreset(String id, String name) {
    final list = data.skillPresets.where((x) => x.id == id).toList();
    if (list.isEmpty || list.first.builtIn) return;
    if (name.trim().isNotEmpty) list.first.name = name.trim();
    _changed();
  }

  String? deleteSkillPreset(String id) {
    final list = data.skillPresets.where((x) => x.id == id).toList();
    if (list.isEmpty || list.first.builtIn) return null;
    data.skillPresets.remove(list.first);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.skillPreset,
      title: list.first.name,
      payload: {'preset': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    _changed();
    return rec.id;
  }

  void importSkillsJson(String text) {
    try {
      final decoded = jsonDecode(text);
      var added = 0;
      if (decoded is List) {
        for (final raw in decoded) {
          final s = Skill.fromJson(jMap(raw));
          s.builtIn = false;
          if (s.id.isEmpty) s.id = newId('skc');
          if (!data.skills.any((x) => x.id == s.id)) {
            data.skills.add(s);
            added++;
          }
        }
      } else if (decoded is Map) {
        for (final raw in jList(decoded['skills'])) {
          final s = Skill.fromJson(raw);
          s.builtIn = false;
          if (s.id.isEmpty) s.id = newId('skc');
          if (!data.skills.any((x) => x.id == s.id)) {
            data.skills.add(s);
            added++;
          }
        }
        for (final raw in jList(decoded['presets'])) {
          final p = SkillPreset.fromJson(raw);
          p.builtIn = false;
          if (p.id.isEmpty) p.id = newId('pre');
          if (!data.skillPresets.any((x) => x.id == p.id)) {
            data.skillPresets.add(p);
            added++;
          }
        }
      }
      _changed();
      toast(added == 0 ? '没有可导入的新 Skill' : '已导入 $added 个 Skill / 组合');
    } catch (_) {
      toast('导入失败：JSON 格式不正确');
    }
  }

  String exportCustomSkillsJson() {
    final payload = {
      'skills': data.skills
          .where((s) => !s.builtIn)
          .map((s) => s.toJson())
          .toList(),
      'presets': data.skillPresets
          .where((p) => !p.builtIn)
          .map((p) => p.toJson())
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  // -------------------------------------------------------------------------
  // 素材 / 引用
  // -------------------------------------------------------------------------

  MaterialItem addMaterial(
    String projectId, {
    String category = 'case',
    required String title,
    String content = '',
    String source = '',
    String note = '',
    bool verified = true,
  }) {
    final p = projectById(projectId);
    final m = MaterialItem(
      id: newId('mat'),
      category: category,
      title: title.trim().isEmpty ? '未命名素材' : title.trim(),
      content: content.trim(),
      source: source.trim(),
      note: note.trim(),
      verified: verified,
    );
    p?.materials.insert(0, m);
    if (p != null) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return m;
  }

  void updateMaterial(String projectId, MaterialItem material) {
    final p = projectById(projectId);
    if (p == null) return;
    final idx = p.materials.indexWhere((m) => m.id == material.id);
    if (idx < 0) return;
    p.materials[idx] = material;
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteMaterial(String projectId, String materialId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.materials.where((m) => m.id == materialId).toList();
    if (list.isEmpty) return null;
    final m = list.first;
    p.materials.removeWhere((x) => x.id == materialId);
    p.contextScope.materialIds.remove(materialId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.material,
      title: m.title,
      projectId: p.id,
      projectTitle: p.title,
      payload: {'material': m.toJson()},
      note: '已插入正文的引用不会自动删除',
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  /// 把素材插入正文：新建一个块并登记引用（待核实或已核实）。
  Block? insertMaterial(String projectId, String materialId,
      {String? afterBlockId}) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.materials.where((m) => m.id == materialId).toList();
    if (list.isEmpty) return null;
    final m = list.first;
    if (p.chapters.isEmpty) {
      p.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
    }
    final ch = p.chapters.first;
    final text = m.content.trim().isEmpty
        ? m.title
        : (m.source.trim().isEmpty
            ? m.content.trim()
            : '${m.content.trim()}\n——${m.source.trim()}');
    final block = addBlock(
      projectId,
      ch.id,
      type: m.category == 'poem' ? BlockType.poem : BlockType.paragraph,
      text: text,
      afterBlockId: afterBlockId,
      tag: m.category == 'poem' ? '古诗' : (m.category == 'case' ? '例子' : ''),
      source: 'material',
    );
    block.source = '素材：${m.title}';
    block.verified = m.verified;
    final citation = Citation(
      id: newId('cite'),
      blockId: block.id,
      materialId: m.id,
      title: m.title,
      source: m.source,
      status: (m.verified && m.source.trim().isNotEmpty)
          ? 'verified'
          : 'pending',
    );
    p.citations.insert(0, citation);
    if (m.category == 'poem' && m.source.trim().isNotEmpty) {
      block.verified = true;
    }
    p.updatedAt = DateTime.now();
    _changed();
    toast('已插入素材「${m.title}」，引用状态：${citation.status == 'verified' ? '已核实' : '待核实'}');
    return block;
  }

  void setCitationVerified(String projectId, String citationId, bool verified) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final c in p.citations) {
      if (c.id == citationId) {
        c.status = verified ? 'verified' : 'pending';
      }
    }
    for (final b in p.blocks) {
      if (p.citations.any((c) => c.blockId == b.id && c.id == citationId)) {
        b.verified = verified;
      }
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  /// 删除已插入的引用（块 + 引用记录），返回块文本以便撤销。
  String? removeCitationBlock(String projectId, String citationId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.citations.where((c) => c.id == citationId).toList();
    if (list.isEmpty) return null;
    final c = list.first;
    final blockText = p.blockById(c.blockId)?.text;
    p.citations.removeWhere((x) => x.id == citationId);
    if (p.blockById(c.blockId) != null) {
      deleteBlockDirect(projectId, c.blockId, silent: true);
    }
    p.updatedAt = DateTime.now();
    _changed();
    return blockText;
  }

  // -------------------------------------------------------------------------
  // 记忆摘要 / 修改计划 / 卡片
  // -------------------------------------------------------------------------

  void refreshMemories(String projectId) {
    final p = projectById(projectId);
    if (p == null) return;
    p.memories.removeWhere((m) => m.auto);
    final chapters = p.chapters.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    for (final ch in chapters) {
      final blocks = p
          .blocksOfChapter(ch.id)
          .where((b) => b.text.trim().isNotEmpty && b.type != BlockType.image)
          .toList();
      if (blocks.isEmpty) continue;
      final full = blocks.map((b) => b.text.trim()).join(' ');
      final spans = sentenceSpans(full);
      String summary;
      if (spans.isEmpty) {
        summary = full.length > 140 ? '${full.substring(0, 140)}…' : full;
      } else {
        final first = full.substring(spans.first.start, spans.first.end).trim();
        final last = full.substring(spans.last.start, spans.last.end).trim();
        summary = first == last ? first : '$first …… $last';
        if (summary.length > 160) summary = '${summary.substring(0, 160)}…';
      }
      p.memories.add(MemorySummary(
        id: newId('mem'),
        kind: 'chapter',
        title: ch.title,
        content: summary,
        targetId: ch.id,
        auto: true,
      ));
    }
    for (final c in p.characters) {
      final parts = <String>[
        if (c.role.trim().isNotEmpty) c.role.trim(),
        if (c.traits.trim().isNotEmpty) c.traits.trim(),
        if (c.description.trim().isNotEmpty) c.description.trim(),
      ];
      p.memories.add(MemorySummary(
        id: newId('mem'),
        kind: 'character',
        title: c.name,
        content: parts.join('；'),
        targetId: c.id,
        auto: true,
      ));
    }
    if (p.requirement.topic.trim().isNotEmpty || p.outline.isNotEmpty) {
      final firstOutline = p.outline.isNotEmpty ? p.sortedOutline().first.text : '';
      p.memories.add(MemorySummary(
        id: newId('mem'),
        kind: 'argument',
        title: '全文立意',
        content: '题目：${p.requirement.topic.isEmpty ? p.title : p.requirement.topic}；文体：${p.requirement.genre}；首段要点：$firstOutline',
        auto: true,
      ));
    }
    p.updatedAt = DateTime.now();
    _changed();
    toast('已刷新摘要缓存（共 ${p.memories.length} 条）');
  }

  MemorySummary addMemory(String projectId,
      {String kind = 'chapter', required String title, required String content}) {
    final p = projectById(projectId);
    final m = MemorySummary(
      id: newId('mem'),
      kind: kind,
      title: title.trim().isEmpty ? '摘要' : title.trim(),
      content: content.trim(),
      auto: false,
    );
    p?.memories.add(m);
    if (p != null) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return m;
  }

  void updateMemory(String projectId, String memoryId,
      {String? title, String? content}) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final m in p.memories) {
      if (m.id == memoryId) {
        if (title != null && title.trim().isNotEmpty) m.title = title.trim();
        if (content != null) m.content = content.trim();
        m.auto = false;
        m.updatedAt = DateTime.now();
      }
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deleteMemory(String projectId, String memoryId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.memories.where((m) => m.id == memoryId).toList();
    if (list.isEmpty) return null;
    p.memories.removeWhere((m) => m.id == memoryId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.memory,
      title: list.first.title,
      projectId: p.id,
      projectTitle: p.title,
      payload: {'memory': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  PlanItem addPlanItem(String projectId,
      {Priority priority = Priority.should,
      required String text,
      String blockId = ''}) {
    final p = projectById(projectId);
    final item = PlanItem(
      id: newId('plan'),
      priority: priority,
      text: text.trim(),
      blockId: blockId,
      source: 'user',
    );
    p?.planItems.insert(0, item);
    if (p != null) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return item;
  }

  void togglePlanDone(String projectId, String itemId) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final i in p.planItems) {
      if (i.id == itemId) i.done = !i.done;
    }
    p.updatedAt = DateTime.now();
    _changed();
  }

  String? deletePlanItem(String projectId, String itemId) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.planItems.where((i) => i.id == itemId).toList();
    if (list.isEmpty) return null;
    p.planItems.removeWhere((i) => i.id == itemId);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.planItem,
      title: _ex(list.first.text, 20),
      projectId: p.id,
      projectTitle: p.title,
      payload: {'item': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  InspirationCard addInspiration(String projectId, String text) {
    final p = projectById(projectId);
    final card = InspirationCard(id: newId('ins'), text: text.trim());
    p?.inspirations.insert(0, card);
    if (p != null) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return card;
  }

  String? deleteInspiration(String projectId, String id) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.inspirations.where((x) => x.id == id).toList();
    if (list.isEmpty) return null;
    p.inspirations.removeWhere((x) => x.id == id);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.inspiration,
      title: _ex(list.first.text, 20),
      projectId: p.id,
      projectTitle: p.title,
      payload: {'item': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  Block? insertInspirationAsBlock(String projectId, String id) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.inspirations.where((x) => x.id == id).toList();
    if (list.isEmpty) return null;
    if (p.chapters.isEmpty) {
      p.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
    }
    final b = addBlock(projectId, p.chapters.first.id,
        text: list.first.text, source: 'manual');
    list.first.used = true;
    _changed();
    return b;
  }

  CharacterCard addCharacter(String projectId,
      {required String name,
      String role = '',
      String traits = '',
      String description = ''}) {
    final p = projectById(projectId);
    final card = CharacterCard(
      id: newId('char'),
      name: name.trim().isEmpty ? '未命名人物' : name.trim(),
      role: role.trim(),
      traits: traits.trim(),
      description: description.trim(),
    );
    p?.characters.add(card);
    if (p != null) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return card;
  }

  String? deleteCharacter(String projectId, String id) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.characters.where((x) => x.id == id).toList();
    if (list.isEmpty) return null;
    p.characters.removeWhere((x) => x.id == id);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.character,
      title: list.first.name,
      projectId: p.id,
      projectTitle: p.title,
      payload: {'item': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  Block? insertCharacterAsBlock(String projectId, String id) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.characters.where((x) => x.id == id).toList();
    if (list.isEmpty) return null;
    final c = list.first;
    if (p.chapters.isEmpty) {
      p.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
    }
    return addBlock(projectId, p.chapters.first.id, text: c.description, source: 'manual');
  }

  TimelineEvent addTimelineEvent(String projectId,
      {String time = '', required String title, String description = ''}) {
    final p = projectById(projectId);
    final ev = TimelineEvent(
      id: newId('tl'),
      time: time.trim(),
      title: title.trim().isEmpty ? '未命名事件' : title.trim(),
      description: description.trim(),
    );
    p?.timeline.add(ev);
    if (p != null) {
      p.updatedAt = DateTime.now();
      _changed();
    }
    return ev;
  }

  String? deleteTimelineEvent(String projectId, String id) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.timeline.where((x) => x.id == id).toList();
    if (list.isEmpty) return null;
    p.timeline.removeWhere((x) => x.id == id);
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.timelineEvent,
      title: list.first.title,
      projectId: p.id,
      projectTitle: p.title,
      payload: {'item': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    p.updatedAt = DateTime.now();
    _changed();
    return rec.id;
  }

  Block? insertTimelineAsBlock(String projectId, String id) {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.timeline.where((x) => x.id == id).toList();
    if (list.isEmpty) return null;
    final ev = list.first;
    if (p.chapters.isEmpty) {
      p.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
    }
    final text = '${ev.time.isEmpty ? '' : '${ev.time}，'}${ev.title}。${ev.description}'.trim();
    return addBlock(projectId, p.chapters.first.id, text: text, source: 'manual');
  }

  // -------------------------------------------------------------------------
  // 上下文范围 / 记忆注入
  // -------------------------------------------------------------------------

  void updateContextScope(String projectId, ContextScope scope) {
    final p = projectById(projectId);
    if (p == null) return;
    p.contextScope = scope;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void setScopeMode(String projectId, String mode) {
    final p = projectById(projectId);
    if (p == null) return;
    p.contextScope.mode = mode;
    if (mode == 'chapter' &&
        p.contextScope.chapterId.isEmpty &&
        p.chapters.isNotEmpty) {
      p.contextScope.chapterId = p.chapters.first.id;
    }
    _changed();
  }

  void toggleScopeBlock(String projectId, String blockId) {
    final p = projectById(projectId);
    if (p == null) return;
    if (p.contextScope.blockIds.contains(blockId)) {
      p.contextScope.blockIds.remove(blockId);
    } else {
      p.contextScope.blockIds.add(blockId);
    }
    _changed();
  }

  void toggleScopeMaterial(String projectId, String materialId) {
    final p = projectById(projectId);
    if (p == null) return;
    if (p.contextScope.materialIds.contains(materialId)) {
      p.contextScope.materialIds.remove(materialId);
    } else {
      p.contextScope.materialIds.add(materialId);
    }
    _changed();
  }

  void setScopeMemory(String projectId, bool include) {
    final p = projectById(projectId);
    if (p == null) return;
    p.contextScope.includeMemory = include;
    _changed();
  }

  void setScopeChapter(String projectId, String chapterId) {
    final p = projectById(projectId);
    if (p == null) return;
    p.contextScope.chapterId = chapterId;
    _changed();
  }

  List<Block> scopedBlocks(Project p, {String? forBlockId}) {
    final all = p
        .sortedBlocks()
        .where((b) => b.type != BlockType.image)
        .toList();
    switch (p.contextScope.mode) {
      case 'selected':
        final ids = p.contextScope.blockIds.toSet();
        return all.where((b) => ids.contains(b.id)).toList();
      case 'chapter':
        var cid = p.contextScope.chapterId;
        if (cid.isEmpty && forBlockId != null) {
          cid = p.blockById(forBlockId)?.chapterId ?? '';
        }
        if (cid.isEmpty) return all;
        return all.where((b) => b.chapterId == cid).toList();
      default:
        return all;
    }
  }

  String scopeSummary(Project p) {
    final blocks = scopedBlocks(p).length;
    final mats = p.materials
        .where((m) => p.contextScope.materialIds.contains(m.id))
        .length;
    final mem = p.contextScope.includeMemory ? p.memories.length : 0;
    return 'AI 将看到：$blocks 个块 + $mats 条素材${p.contextScope.includeMemory ? ' + $mem 条摘要' : ''}';
  }

  String _styleHint(Project p) {
    final list = data.styleProfiles.where((s) => s.id == p.styleProfileId);
    if (list.isEmpty) return '';
    final s = list.first;
    return '${s.name}：${s.features.join('、')}。示例：${_ex(s.sample, 120)}';
  }

  List<Block> _scopeBlocks(Project p, String mode,
      {String? forBlockId, List<String>? blockIds, String? chapterId}) {
    final all = p
        .sortedBlocks()
        .where((b) => b.type != BlockType.image)
        .toList();
    switch (mode) {
      case 'current':
        final b = forBlockId == null ? null : p.blockById(forBlockId);
        return (b == null || b.type == BlockType.image) ? const [] : [b];
      case 'selected':
        final ids = (blockIds ?? const <String>[]).toSet();
        return all.where((b) => ids.contains(b.id)).toList();
      case 'chapter':
        var cid = chapterId ?? '';
        if (cid.isEmpty && forBlockId != null) {
          cid = p.blockById(forBlockId)?.chapterId ?? '';
        }
        if (cid.isEmpty) return all;
        return all.where((b) => b.chapterId == cid).toList();
      default:
        return all;
    }
  }

  String buildContext(Project p,
      {String? forBlockId,
      String? scopeMode,
      List<String>? blockIds,
      String? chapterId}) {
    final buf = StringBuffer();
    final r = p.requirement;
    buf.writeln('项目：${p.title}；年级：${r.grade}；文体：${r.genre}；目标字数：${r.wordCount}；题目：${r.topic.isEmpty ? '未填写' : r.topic}');
    if (r.requirements.trim().isNotEmpty) {
      buf.writeln('写作要求：${r.requirements.trim()}');
    }
    final skills =
        data.skills.where((s) => p.selectedSkillIds.contains(s.id)).toList();
    if (skills.isNotEmpty) {
      buf.writeln('本轮启用的 Skill：');
      for (final s in skills) {
        buf.writeln('- ${s.name}（${skillStageLabel(s.stage)}；${skillPermissionLabel(s.permission)}）：${s.description}');
      }
    }
    if (p.clarifyQuestions.isNotEmpty) {
      buf.writeln('审题问答：');
      for (final q in p.clarifyQuestions) {
        final a = (p.clarifyAnswers[q] ?? '').trim();
        buf.writeln('- 问：$q\n  答：${a.isEmpty ? '（学生未回答，可按合理默认处理）' : a}');
      }
    }
    final sp = p.skillParams;
    buf.writeln('Skill 参数：范围=${sp.scope}；语气=${sp.tone}；长度=${sp.length > 0 ? '约 ${sp.length} 字' : '适中'}；是否产生提案=${sp.propose ? '是' : '否'}${sp.lockBlocks ? '；接受后锁定块' : ''}');
    final allSorted = p.sortedBlocks();
    final modeForContext = scopeMode ?? p.contextScope.mode;
    final blocks = scopeMode == null
        ? scopedBlocks(p, forBlockId: forBlockId)
        : _scopeBlocks(p, scopeMode,
            forBlockId: forBlockId, blockIds: blockIds, chapterId: chapterId);
    final total = p.blocks.where((b) => b.type != BlockType.image).length;
    final modeLabel = scopeMode == null
        ? (p.contextScope.mode == 'selected'
            ? '选中块'
            : (p.contextScope.mode == 'chapter' ? '当前章节' : '全文'))
        : chatScopeLabel(scopeMode);
    buf.writeln('上下文可见范围：$modeLabel（本次提供 ${blocks.length} 个块，全文 $total 个块）');
    // 长文（全文 > 24 块）：只带大纲式摘要 + 当前块/勾选块全文，避免把整篇塞进上下文。
    final longDoc = modeForContext == 'full' && blocks.length > 24;
    if (blocks.isNotEmpty && longDoc) {
      buf.writeln('【长文摘要（全文 $total 块、约 ${p.wordCount} 字；只提供每块首句，完整正文只给当前块与勾选块）】');
      for (var i = 0; i < allSorted.length; i++) {
        final b = allSorted[i];
        if (b.type == BlockType.image) continue;
        final one = b.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        final short = one.length > 46 ? '${one.substring(0, 46)}…' : one;
        buf.writeln('[B${i + 1}｜${b.type.label}] $short');
      }
      final focusIds = <String>{
        ...?blockIds,
        if (forBlockId != null) forBlockId,
      };
      final keep =
          allSorted.where((b) => focusIds.contains(b.id) && b.type != BlockType.image).toList();
      if (keep.isNotEmpty) {
        buf.writeln('【当前块与勾选块（完整正文）】');
        for (final b in keep) {
          final idx = allSorted.indexOf(b) + 1;
          buf.writeln('[B$idx｜id=${b.id}｜${b.type.label}${b.tag.isEmpty ? '' : '｜标签:${b.tag}'}${b.isLocked ? '｜已锁定' : ''}] ${b.text}');
        }
      }
    } else if (blocks.isNotEmpty) {
      buf.writeln('【正文块】');
      for (final b in blocks) {
        final idx = allSorted.indexOf(b) + 1;
        buf.writeln('[B$idx｜id=${b.id}｜${b.type.label}${b.tag.isEmpty ? '' : '｜标签:${b.tag}'}${b.isLocked ? '｜已锁定' : ''}] ${b.text}');
      }
    }
    if (p.outline.isNotEmpty) {
      buf.writeln('【大纲】');
      for (final o in p.sortedOutline()) {
        final anns = p.annotationsFor(o.id)
            .where((a) => a.status == AnnotationStatus.open)
            .map((a) => '[${a.type.label}]${a.content}')
            .join('；');
        buf.writeln('- ${o.checked ? '' : '（未勾选）'}${o.text}${o.estimatedWords > 0 ? '（约 ${o.estimatedWords} 字）' : ''}${o.note.isEmpty ? '' : '｜要求：${o.note}'}${anns.isEmpty ? '' : '｜批注：$anns'}');
      }
    }
    final mats = p.materials
        .where((m) => p.contextScope.materialIds.contains(m.id))
        .toList();
    if (mats.isNotEmpty) {
      buf.writeln('【素材库选中素材】');
      for (final m in mats) {
        buf.writeln('- [${materialCategoryLabel(m.category)}] ${m.title}：${m.content}（来源：${m.source.isEmpty ? '未标注' : m.source}）');
      }
    }
    if (p.contextScope.includeMemory && p.memories.isNotEmpty) {
      buf.writeln('【记忆摘要】');
      for (final m in p.memories.take(14)) {
        buf.writeln('- ${m.title}：${m.content}');
      }
    }
    final style = data.styleProfiles.where((s) => s.id == p.styleProfileId).toList();
    if (style.isNotEmpty) {
      final s = style.first;
      buf.writeln('【个人风格参考】${s.name}：${s.features.join('、')}。示例：${s.sample}');
    }
    if (p.characters.isNotEmpty) {
      buf.writeln('【人物卡】');
      for (final c in p.characters.take(8)) {
        buf.writeln('- ${c.name}${c.role.isEmpty ? '' : '（${c.role}）'}：${c.traits}${c.description}');
      }
    }
    if (p.timeline.isNotEmpty) {
      buf.writeln('【时间线】');
      for (final ev in p.timeline.take(10)) {
        buf.writeln('- ${ev.time}${ev.time.isEmpty ? '' : ' '}${ev.title}：${ev.description}');
      }
    }
    if (p.inspirations.where((i) => !i.used).isNotEmpty) {
      buf.writeln('【灵感箱】');
      for (final i in p.inspirations.where((x) => !x.used).take(8)) {
        buf.writeln('- ${i.text}');
      }
    }
    return buf.toString();
  }

  // -------------------------------------------------------------------------
  // 检查与精修（AI 动作）
  // -------------------------------------------------------------------------

  LocalCheckResult runLocalChecksNow(String projectId) {
    final p = projectById(projectId);
    if (p == null) {
      return const LocalCheckResult(issues: [], checklist: [], stats: {});
    }
    final res = runLocalChecks(p);
    p.issues.removeWhere((i) => i.source == 'local');
    p.issues.addAll(res.issues);
    p.checklist = res.checklist;
    p.checkStats = res.stats;
    p.updatedAt = DateTime.now();
    _changed();
    return res;
  }

  /// 一键应用本地检查建议（错别字 / 半角标点等行内替换）。返回 null 表示成功。
  String? applyIssueFix(String projectId, String issueId) {
    final p = projectById(projectId);
    if (p == null) return '项目不存在';
    final list = p.issues.where((i) => i.id == issueId).toList();
    if (list.isEmpty) return '问题不存在';
    final issue = list.first;
    final b = issue.blockId.isEmpty ? null : p.blockById(issue.blockId);
    if (b == null) return '对应块已不存在，请重新运行检查';
    if (b.isLocked) return '该块已锁定，请先解锁';
    if (issue.start < 0 ||
        issue.end < issue.start ||
        issue.end > b.text.length ||
        issue.suggestion.isEmpty) {
      return '这个问题不支持一键替换，请打开块手动修改';
    }
    final newText = b.text.replaceRange(issue.start, issue.end, issue.suggestion);
    forceBlockText(p, b, newText);
    p.issues.removeWhere((i) => i.id == issueId);
    p.updatedAt = DateTime.now();
    _changed();
    return null;
  }

  /// 「按建议修改」的目标块：跳过锁定块、空块、图片块与表格块。
  List<Block> suggestTargets(
    String projectId, {
    required String scope,
    String? blockId,
    String? chapterId,
    List<String>? blockIds,
  }) {
    final p = projectById(projectId);
    if (p == null) return const [];
    bool editable(Block b) =>
        !b.isLocked &&
        b.text.trim().isNotEmpty &&
        b.type != BlockType.image &&
        b.type != BlockType.table;
    switch (scope) {
      case 'block':
        final b = blockId == null ? null : p.blockById(blockId);
        return (b != null && editable(b)) ? [b] : const [];
      case 'selected':
        final ids = (blockIds ?? p.contextScope.blockIds).toSet();
        return p.sortedBlocks().where((b) => ids.contains(b.id) && editable(b)).toList();
      case 'chapter':
        var cid = chapterId ?? p.contextScope.chapterId;
        if (cid.isEmpty && p.chapters.isNotEmpty) cid = p.chapters.first.id;
        return p.sortedBlocks().where((b) => b.chapterId == cid && editable(b)).toList();
      default:
        return p.sortedBlocks().where(editable).toList();
    }
  }

  /// 范围级「向 AI 提建议」：输入一条修改建议（当前块 / 当前章节 / 全文），
  /// AI 只对需要修改的块生成修订提案；不直接覆盖原文，接受前自动快照。
  Future<void> suggestReviseAction(
    String projectId,
    String suggestion, {
    required String scope,
    String? blockId,
    String? chapterId,
    List<String>? blockIds,
    String? modelKeyOverride,
    bool? deepThink,
  }) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final text = suggestion.trim();
    if (text.isEmpty) {
      toast('先写下你的修改建议');
      return;
    }
    final targets = suggestTargets(projectId,
        scope: scope,
        blockId: blockId,
        chapterId: chapterId,
        blockIds: blockIds);
    if (targets.isEmpty) {
      toast(scope == 'block'
          ? '这个块已锁定或为空，无法修改'
          : (scope == 'selected'
              ? '先勾选至少一个可修改的块（锁定块、空块会跳过）'
              : '这个范围里没有可修改的块（锁定块、空块与表格/图片块会跳过）'));
      return;
    }
    final scopeLabel = scope == 'block'
        ? '当前块'
        : (scope == 'selected'
            ? '勾选块'
            : (scope == 'chapter' ? '当前章节' : '全文'));
    final useModelKey = modelKeyOverride ?? p0.chatModelKey;
    final useDeepThink = deepThink ?? p0.chatDeepThink;
    await runTask<void>(
      task: AiTask.suggestRevise,
      title: '按建议修改（$scopeLabel · ${targets.length} 块）',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final ids = targets.map((t) => t.id).toSet();
        final current = cur.sortedBlocks().where((b) =>
            ids.contains(b.id) &&
            !b.isLocked &&
            b.text.trim().isNotEmpty &&
            b.type != BlockType.image &&
            b.type != BlockType.table).toList();
        if (current.isEmpty) {
          toast('目标块已变化，请重试');
          return;
        }
        final res = await tasks.suggestRevisions(
          project: cur,
          targets: current,
          suggestion: text,
          context: buildContext(cur),
          deepThink: useDeepThink,
          modelKeyOverride: useModelKey.isEmpty ? null : useModelKey,
          cancel: cancel,
        );
        if (res.items.isEmpty) {
          toast('AI 认为按这条建议没有需要修改的块');
          return;
        }
        final snap = _snapshot(cur, '按建议修改前', 'beforeRefine');
        cur.aiRoundSnapshotId = snap?.id ?? '';
        var created = 0;
        for (var i = 0; i < res.items.length; i++) {
          final it = res.items[i];
          final block = cur.blockById(it.blockId);
          if (block == null || block.isLocked) continue;
          final revised = it.revisedText.trim();
          if (revised.isEmpty || revised == block.text.trim()) continue;
          cur.proposals.insert(
            0,
            RevisionProposal(
              id: newId('prop'),
              kind: ProposalKind.suggest,
              targetBlockId: block.id,
              title: it.title.trim().isEmpty ? '按建议修改' : it.title.trim(),
              reason: it.reason.trim().isEmpty
                  ? '按你的建议：${_ex(text, 40)}'
                  : it.reason.trim(),
              confidence: it.confidence,
              originalText: block.text,
              revisedText: revised,
              hunks: buildHunks(block.text, revised, idPrefix: 'h'),
              tokens: i == 0 ? res.meta.totalTokens : 0,
              costUsd: i == 0 ? res.meta.costUsd : 0,
              aiFlavor: false,
              lockOnAccept: cur.skillParams.lockBlocks,
            ),
          );
          created++;
        }
        cur.updatedAt = DateTime.now();
        _changed();
        toast(created == 0
            ? 'AI 没有生成可用的修改，可调整建议后重试'
            : '已生成 $created 个修订提案，去正文「待审阅修订提案」里逐条查看');
      },
    );
  }

  // ------------------------------ AI 对话（文档操作台） ------------------------------

  /// 切换对话模式（聊天 / 建议 / 编辑 / 批阅）。
  void setChatMode(String projectId, ChatMode mode) {
    final p = projectById(projectId);
    if (p == null) return;
    p.chatMode = mode.name;
    p.updatedAt = DateTime.now();
    _changed();
  }

  /// 设置 AI 主动程度（安静 / 正常 / 积极）。
  void setProactivity(Proactivity value) {
    data.settings.proactivity = value.name;
    _changed();
    toast('AI 主动程度：${value.label} · ${value.hint}');
  }

  /// 发送一条对话消息；用户消息立即入历史，AI 回复流式写入流式草稿。
  /// [mode] 为空时用项目当前对话模式；[scope] 为上下文范围 current | selected | chapter | full。
  Future<void> sendChatMessage(
    String projectId,
    String text, {
    List<String> selectedBlockIds = const [],
    String scope = 'chapter',
    String chapterId = '',
    String focusBlockId = '',
    String? mode,
    String? modelKeyOverride,
    bool? deepThink,
    bool skipPlan = false,
  }) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final t = text.trim();
    if (t.isEmpty) return;
    final useMode = chatModeParse(mode ?? p0.chatMode);
    if (modelKeyOverride != null) p0.chatModelKey = modelKeyOverride;
    final focus = focusBlockId.isNotEmpty
        ? focusBlockId
        : (scope == 'current' && selectedBlockIds.isNotEmpty
            ? selectedBlockIds.first
            : '');
    final useDeepThink = deepThink ?? p0.chatDeepThink;
    final sorted = p0.sortedBlocks();
    final refs = <String>{
      ...parseBlockRefs(t, sorted),
      ...selectedBlockIds,
      if (focus.isNotEmpty) focus,
    };
    final snapId = _snapshotForChat(p0, '对话前：${_ex(t, 12)}');
    final um = ChatMessage(
      id: newId('msg'),
      role: 'user',
      content: t,
      mode: useMode.name,
      status: 'done',
      selectedBlockIds: List<String>.of(selectedBlockIds),
      refBlockIds: refs.toList(),
      scope: scope,
      chapterId: chapterId,
      focusBlockId: focus,
      snapshotId: snapId,
      deepThink: useDeepThink,
      skipPlan: skipPlan,
    );
    p0.chatHistory.add(um);
    p0.updatedAt = DateTime.now();
    _changed();
    await _enqueueChatTurn(projectId, um.id, 'AI 对话 · ${useMode.label}');
  }

  Future<void> _enqueueChatTurn(
      String projectId, String turnId, String title) async {
    await runTask<Object?>(
      task: AiTask.chat,
      title: title,
      projectId: projectId,
      turnId: turnId,
      work: (cancel) => _runChatTurn(projectId, turnId, cancel),
    );
  }

  /// 发送消息时的文档快照（同一状态复用，避免重复）；返回快照 id。
  String _snapshotForChat(Project p, String title) {
    final docJson = jsonEncode(p.captureDoc().toJson());
    for (final s in p.snapshots) {
      if (s.trigger == 'beforeChat') {
        if (jsonEncode(s.doc.toJson()) == docJson) return s.id;
        break;
      }
    }
    return _snapshot(p, title, 'beforeChat')?.id ?? '';
  }

  String _answersTextOf(List<AiQuestion> qs) {
    final buf = StringBuffer();
    var i = 0;
    for (final q in qs) {
      if (q.status == 'pending') continue;
      i++;
      buf.writeln('$i. 问：${q.prompt}');
      buf.writeln('   答：${q.status == 'skipped' ? '（跳过/未回答）' : q.answerText}');
    }
    return buf.toString().trim();
  }

  /// 某轮对话的问答文本（供 UI / 导出使用）。
  String answersTextForTurn(String projectId, String turnId) {
    final p = projectById(projectId);
    if (p == null) return '';
    return _answersTextOf(p.questions.where((q) => q.turnId == turnId).toList());
  }

  /// 某轮对话的问题列表。
  List<AiQuestion> questionsForTurn(String projectId, String turnId) {
    final p = projectById(projectId);
    if (p == null) return const [];
    return p.questions.where((q) => q.turnId == turnId).toList();
  }

  /// 对话范围对应的可处理块（跳过锁定 / 空块 / 图片 / 表格）。
  List<Block> _chatTargets(Project p,
      {required String scope,
      required List<String> selected,
      String? chapterId,
      String focusId = ''}) {
    var cid = (chapterId ?? '').trim();
    if (cid.isEmpty) cid = p.contextScope.chapterId;
    if (cid.isEmpty && focusId.isNotEmpty) {
      cid = p.blockById(focusId)?.chapterId ?? '';
    }
    if (cid.isEmpty && p.chapters.isNotEmpty) cid = p.chapters.first.id;
    return suggestTargets(
      p.id,
      scope: switch (scope) {
        'current' => 'block',
        'selected' => 'selected',
        'chapter' => 'chapter',
        _ => 'full',
      },
      blockId: focusId.isEmpty ? null : focusId,
      chapterId: cid,
      blockIds: selected,
    );
  }

  /// 一个对话回合：读取上下文 →（提问规划）→ 流式回复 → 修订提案 / 批阅请求。
  /// 返回 [TaskSuspended] 表示在等用户回答问题，任务挂起但不阻塞其他任务。
  Future<Object?> _runChatTurn(
      String projectId, String turnId, CancelToken cancel) async {
    final p = projectById(projectId);
    if (p == null) return null;
    final uIdx =
        p.chatHistory.indexWhere((m) => m.id == turnId && m.role == 'user');
    if (uIdx < 0) return null;
    final userMsg = p.chatHistory[uIdx];
    final mode = chatModeParse(userMsg.mode);
    final scope = userMsg.scope.isEmpty ? 'chapter' : userMsg.scope;
    final proactivity = proactivityParse(data.settings.proactivity);
    final selected = List<String>.of(userMsg.selectedBlockIds);
    final focusId = userMsg.focusBlockId.isNotEmpty
        ? userMsg.focusBlockId
        : (scope == 'current' && selected.isNotEmpty ? selected.first : '');
    final questions = p.questions.where((q) => q.turnId == turnId).toList();
    final answersText = _answersTextOf(questions);
    final tools = <ToolCall>[];
    ToolCall tool(String name,
        {String status = 'success',
        String summary = '',
        String detail = '',
        String error = ''}) {
      final t = ToolCall(
        id: newId('tool'),
        name: name,
        status: status,
        summary: summary,
        detail: detail,
        error: error,
      );
      tools.add(t);
      if (_chatDrafts[projectId] != null) notifyListeners();
      return t;
    }

    final ctx = buildContext(
      p,
      scopeMode: scope,
      blockIds: selected,
      chapterId: userMsg.chapterId,
      forBlockId: focusId.isEmpty ? null : focusId,
    );
    final targets = _chatTargets(p,
        scope: scope,
        selected: selected,
        chapterId: userMsg.chapterId,
        focusId: focusId);
    tool('读取文档上下文',
        summary: '${chatScopeLabel(scope)} · 可处理 ${targets.length} 块',
        detail: '上下文 ${ctx.length} 字符；长文只带每块首句摘要 + 当前块/勾选块全文。');

    // 1) 动手前规划：只在非聊天 / 非批阅、主动程度不为安静时，先问清关键信息。
    if (!userMsg.skipPlan &&
        questions.isEmpty &&
        mode != ChatMode.chat &&
        mode != ChatMode.review &&
        proactivity != Proactivity.quiet &&
        targets.isNotEmpty) {
      try {
        final plan = await tasks.chatPlan(
          project: p,
          request: userMsg.content,
          context: ctx,
          deepThink: userMsg.deepThink,
          modelKeyOverride: p.chatModelKey.isEmpty ? null : p.chatModelKey,
          cancel: cancel,
          targets: targets,
          eager: proactivity == Proactivity.active,
        );
        if (plan.questions.isNotEmpty) {
          final msgId = newId('msg');
          final qs = <AiQuestion>[];
          for (final q in plan.questions) {
            final aq = AiQuestion(
              id: newId('q'),
              turnId: turnId,
              messageId: msgId,
              prompt: q.prompt,
              kind: q.kind,
              options: List<String>.of(q.options),
              allowCustom: q.allowCustom,
            );
            p.questions.add(aq);
            qs.add(aq);
          }
          tool('AI 规划',
              summary: '需要先确认 ${qs.length} 个问题',
              detail: qs.map((e) => '${questionKindLabel(e.kind)}：${e.prompt}').join('；'));
          p.chatHistory.add(ChatMessage(
            id: msgId,
            role: 'ai',
            content:
                '动手之前，我想先确认 ${qs.length} 个问题。你可以回答、跳过或稍后再答；回答后点「提交并继续」，我就接着处理。',
            mode: mode.name,
            status: 'done',
            replyTo: turnId,
            scope: scope,
            deepThink: userMsg.deepThink,
            questionIds: qs.map((e) => e.id).toList(),
            modelId: plan.meta.modelId,
            tokens: plan.meta.totalTokens,
            costUsd: plan.meta.costUsd,
            tools: tools,
          ));
          p.updatedAt = DateTime.now();
          _changed();
          return TaskSuspended('等待你回答 ${qs.length} 个问题');
        }
        tool('AI 规划',
            summary: '无需提问，直接开始',
            detail: plan.meta.modelId.isEmpty ? '' : '规划模型：${plan.meta.modelId}');
      } on AiError catch (e) {
        if (e.kind == AiErrorKind.cancelled || cancel.isCancelled) rethrow;
        tool('AI 规划', status: 'failed', summary: '提问规划失败，直接继续', error: e.message);
      }
    }

    // 2) 流式回复草稿（失败 / 取消后保留消息，可重试；重试复用同一条）。
    ChatMessage? reuse;
    for (final m in p.chatHistory.reversed) {
      if (m.role == 'ai' &&
          m.replyTo == turnId &&
          (m.status == 'error' || m.status == 'cancelled')) {
        reuse = m;
        break;
      }
    }
    final aiMsg = reuse ?? ChatMessage(id: newId('msg'), role: 'ai', content: '');
    if (reuse != null) p.chatHistory.remove(reuse);
    aiMsg
      ..role = 'ai'
      ..content = ''
      ..reasoning = ''
      ..error = ''
      ..status = 'streaming'
      ..mode = mode.name
      ..deepThink = userMsg.deepThink
      ..replyTo = turnId
      ..scope = scope
      ..proposalIds = []
      ..questionIds = []
      ..refBlockIds = []
      ..tools = tools;
    _chatDrafts[projectId] = aiMsg;
    p.updatedAt = DateTime.now();
    notifyListeners();

    // 生成回复工具先以「调用中」出现，完成后原地更新（工具可见：调用中 / 成功 / 失败）。
    final replyTool = tool('生成回复', status: 'running', summary: '流式生成中…');
    try {
      final res = await tasks.chatReply(
        project: p,
        history: p.chatHistory,
        context: ctx,
        selectedBlockIds: [...selected, if (focusId.isNotEmpty) focusId],
        deepThink: userMsg.deepThink,
        modelKeyOverride: p.chatModelKey.isEmpty ? null : p.chatModelKey,
        mode: mode.name,
        answers: answersText,
        onTextDelta: (delta) {
          aiMsg.content += delta;
          notifyListeners();
        },
        onReasoningDelta: (delta) {
          aiMsg.reasoning += delta;
          notifyListeners();
        },
        cancel: cancel,
      );
      _chatDrafts.remove(projectId);
      final text = res.text.trim();
      if (text.isEmpty) {
        throw AiError(AiErrorKind.invalidOutput, 'AI 没有返回内容，可点重试');
      }
      aiMsg.content = text;
      aiMsg.reasoning =
          res.meta.reasoning.isNotEmpty ? res.meta.reasoning : aiMsg.reasoning.trim();
      aiMsg.modelId = res.meta.modelId;
      aiMsg.tokens = res.meta.totalTokens;
      aiMsg.costUsd = res.meta.costUsd;
      replyTool
        ..status = 'success'
        ..summary = '${text.length} 字 · ${res.meta.modelId}'
        ..detail = aiMsg.reasoning.isEmpty
            ? '服务商未返回思考过程'
            : '思考过程 ${aiMsg.reasoning.length} 字（折叠展示，不写入正文）';

      final sortedNow = p.sortedBlocks();
      final refs = <String>{
        ...parseBlockRefs(text, sortedNow),
        ...selected,
        if (focusId.isNotEmpty) focusId,
      };

      // 3) 修订提案：编辑模式按指令改当前范围；建议模式只改确实需要的块。
      if ((mode == ChatMode.edit || mode == ChatMode.suggest) &&
          targets.isNotEmpty) {
        final propTool =
            tool('生成修订提案', status: 'running', summary: '正在生成提案…');
        try {
          final sres = await tasks.suggestRevisions(
            project: p,
            targets: targets,
            suggestion: userMsg.content,
            context: ctx,
            deepThink: userMsg.deepThink,
            modelKeyOverride:
                p.chatModelKey.isEmpty ? null : p.chatModelKey,
            cancel: cancel,
            requireAll: mode == ChatMode.edit,
            extra: answersText,
          );
          final created = <String>[];
          for (final it in sres.items) {
            final block = p.blockById(it.blockId);
            if (block == null || block.isLocked) continue;
            final revised = it.revisedText.trim();
            if (revised.isEmpty || revised == block.text.trim()) continue;
            final dup = p.proposals.any((x) =>
                x.status == ProposalStatus.pending &&
                x.targetBlockId == block.id &&
                x.revisedText.trim() == revised);
            if (dup) continue;
            final prop = RevisionProposal(
              id: newId('prop'),
              kind: ProposalKind.suggest,
              targetBlockId: block.id,
              title: it.title.trim().isEmpty ? '按你的话修改' : it.title.trim(),
              reason: it.reason.trim().isEmpty
                  ? '按你的指令：${_ex(userMsg.content, 40)}'
                  : it.reason.trim(),
              confidence: it.confidence,
              originalText: block.text,
              revisedText: revised,
              hunks: buildHunks(block.text, revised, idPrefix: 'h'),
              tokens: it == sres.items.first ? sres.meta.totalTokens : 0,
              costUsd: it == sres.items.first ? sres.meta.costUsd : 0,
              aiFlavor: false,
              lockOnAccept: p.skillParams.lockBlocks,
            );
            p.proposals.insert(0, prop);
            created.add(prop.id);
            refs.add(block.id);
          }
          aiMsg.proposalIds = created;
          aiMsg.tokens += sres.meta.totalTokens;
          aiMsg.costUsd += sres.meta.costUsd;
          propTool
            ..status = 'success'
            ..summary = created.isEmpty
                ? '没有需要改动的块'
                : '生成 ${created.length} 个修订提案（待接受）'
            ..detail = created.isEmpty
                ? '${mode == ChatMode.edit ? '各块按指令改写后与原文一致' : 'AI 认为按这条指令不需要改'}'
                : '接受 / 拒绝 / 改一改 / 部分接受由你决定；接受后才写入正文。';
          notifyListeners();
        } on AiError catch (e) {
          if (e.kind == AiErrorKind.cancelled || cancel.isCancelled) rethrow;
          propTool
            ..status = 'failed'
            ..summary = '修订提案生成失败'
            ..error = e.message;
          notifyListeners();
        }
      }

      // 4) 主动批阅：安静不主动；正常只提明显问题；积极 / 批阅模式调用 AI 批阅。
      final targetIds = targets.map((b) => b.id).toList();
      final allowProactive =
          mode == ChatMode.review || proactivity != Proactivity.quiet;
      if (allowProactive && targetIds.isNotEmpty) {
        final useAiReview =
            mode == ChatMode.review || proactivity == Proactivity.active;
        final n = await _generateReviews(
          projectId,
          targets: targets,
          context: ctx,
          turnId: turnId,
          useLocal: true,
          useAi: useAiReview,
          onlyObviousLocal:
              mode != ChatMode.review && proactivity == Proactivity.normal,
          deepThink: userMsg.deepThink,
          modelKeyOverride: p.chatModelKey.isEmpty ? null : p.chatModelKey,
          cancel: cancel,
          tools: tools,
        );
        if (n > 0) {
          for (final rv in p.reviews) {
            if (rv.turnId == turnId) refs.add(rv.blockId);
          }
        }
      }

      aiMsg
        ..refBlockIds = refs.toList()
        ..status = 'done'
        ..tools = tools;
      p.chatHistory.add(aiMsg);
      p.updatedAt = DateTime.now();
      _changed();
      return null;
    } on AiError catch (e) {
      _chatDrafts.remove(projectId);
      if (replyTool.status == 'running') {
        final cancelled = e.kind == AiErrorKind.cancelled || cancel.isCancelled;
        replyTool
          ..status = cancelled ? 'skipped' : 'failed'
          ..summary = cancelled ? '已取消' : '生成失败'
          ..error = cancelled ? '用户取消' : e.message;
      }
      aiMsg
        ..content = aiMsg.content.trim()
        ..tools = tools;
      if (e.kind == AiErrorKind.cancelled || cancel.isCancelled) {
        aiMsg
          ..status = 'cancelled'
          ..error = '已取消';
      } else {
        aiMsg
          ..status = 'error'
          ..error = e.message;
      }
      p.chatHistory.add(aiMsg);
      p.updatedAt = DateTime.now();
      _changed();
      rethrow;
    } catch (e) {
      _chatDrafts.remove(projectId);
      if (replyTool.status == 'running') {
        replyTool
          ..status = 'failed'
          ..summary = '生成失败'
          ..error = '$e';
      }
      aiMsg
        ..content = aiMsg.content.trim()
        ..status = 'error'
        ..error = '$e'
        ..tools = tools;
      p.chatHistory.add(aiMsg);
      p.updatedAt = DateTime.now();
      _changed();
      rethrow;
    }
  }

  bool _addReviewIfNew(Project p, ReviewRequest r) {
    final dup = p.reviews.any((x) =>
        x.status == 'pending' &&
        x.blockId == r.blockId &&
        x.type == r.type &&
        x.issue.trim() == r.issue.trim() &&
        x.quote == r.quote);
    if (dup) return false;
    p.reviews.insert(0, r);
    return true;
  }

  /// 生成批阅请求：本地规则（错别字 / 引用 / 口吻）与 AI 批阅（逻辑 / 口吻 / 引用）。
  /// 只新增请求、不改正文；结果进入待批阅队列。工具调用记录在 [tools] 中（只展示）。
  Future<int> _generateReviews(
    String projectId, {
    required List<Block> targets,
    required String context,
    String turnId = '',
    bool useLocal = true,
    bool useAi = false,
    bool onlyObviousLocal = false,
    bool deepThink = false,
    String? modelKeyOverride,
    CancelToken? cancel,
    List<ToolCall>? tools,
  }) async {
    final cur = projectById(projectId);
    if (cur == null) return 0;
    var added = 0;
    ToolCall addTool(String name, String status, String summary,
        {String detail = '', String error = ''}) {
      final t = ToolCall(
        id: newId('tool'),
        name: name,
        status: status,
        summary: summary,
        detail: detail,
        error: error,
      );
      tools?.add(t);
      if (_chatDrafts[projectId] != null) notifyListeners();
      return t;
    }

    final ids = targets.map((b) => b.id).toList();
    if (useLocal) {
      final local = reviewsFromLocalChecks(cur,
          blockIds: ids, onlyObvious: onlyObviousLocal, turnId: turnId);
      var n = 0;
      for (final r in local) {
        if (_addReviewIfNew(cur, r)) n++;
      }
      added += n;
      addTool(
        '规则批阅',
        'success',
        '发现 ${local.length} 条，新增 $n 条',
        detail: local.isEmpty
            ? '错别字、引用、口吻等本地规则未发现${onlyObviousLocal ? '明显' : ''}问题'
            : local
                .take(6)
                .map((e) => '${e.typeLabel}：${e.issue}')
                .join('；'),
      );
    }
    if (useAi && targets.isNotEmpty) {
      final aiTool = addTool('AI 批阅', 'running', 'AI 正在批阅…');
      try {
        final res = await tasks.reviewBlocks(
          project: cur,
          targets: targets,
          context: context,
          deepThink: deepThink,
          modelKeyOverride: modelKeyOverride,
          cancel: cancel,
        );
        var n = 0;
        for (final it in res.items) {
          final b = cur.blockById(it.blockId);
          if (b == null || b.isLocked) continue;
          var quote = it.quote;
          var replacement = it.replacement;
          var reason = it.reason.trim().isEmpty ? 'AI 批阅' : it.reason.trim();
          if (quote.isNotEmpty && !b.text.contains(quote)) {
            // 引用的原文片段对不上：不自动替换，只保留问题描述。
            quote = '';
            replacement = '';
            reason = '$reason（AI 引用的片段与原文不一致，已改为仅提示，请手动定位）';
          }
          final r = ReviewRequest(
            id: newId('rev'),
            blockId: it.blockId,
            type: it.type,
            issue: it.issue,
            quote: quote,
            replacement: replacement,
            reason: reason,
            source: 'ai',
            turnId: turnId,
          );
          if (_addReviewIfNew(cur, r)) n++;
        }
        added += n;
        aiTool
          ..status = 'success'
          ..summary = 'AI 发现 ${res.items.length} 条，新增 $n 条'
          ..detail = res.items.isEmpty
              ? 'AI 未发现值得改的问题'
              : res.items
                  .take(6)
                  .map((e) => '${reviewTypeLabel(e.type)}：${e.issue}')
                  .join('；');
        if (_chatDrafts[projectId] != null) notifyListeners();
      } on AiError catch (e) {
        if (e.kind == AiErrorKind.cancelled || (cancel?.isCancelled ?? false)) {
          aiTool
            ..status = 'skipped'
            ..summary = '已取消'
            ..error = '用户取消';
          rethrow;
        }
        aiTool
          ..status = 'failed'
          ..summary = 'AI 批阅失败'
          ..error = e.message;
        if (_chatDrafts[projectId] != null) notifyListeners();
      }
    }
    if (added > 0) {
      cur.updatedAt = DateTime.now();
      _changed();
    }
    return added;
  }

  // ------------------------------ 问题卡与答案 ------------------------------

  void setQuestionAnswer(
      String projectId, String questionId, List<String> answer) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.questions.where((q) => q.id == questionId).toList();
    if (list.isEmpty) return;
    final q = list.first;
    q.answer = answer
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    q.status = q.answer.isEmpty ? 'pending' : 'answered';
    p.updatedAt = DateTime.now();
    _changed();
  }

  void skipQuestion(String projectId, String questionId) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.questions.where((q) => q.id == questionId).toList();
    if (list.isEmpty) return;
    list.first
      ..status = 'skipped'
      ..answer = [];
    p.updatedAt = DateTime.now();
    _changed();
  }

  void _skipQuestionsOfTurn(String projectId, String turnId) {
    if (projectId.isEmpty || turnId.isEmpty) return;
    final p = projectById(projectId);
    if (p == null) return;
    var changed = false;
    for (final q in p.questions) {
      if (q.turnId == turnId && q.status == 'pending') {
        q.status = 'skipped';
        changed = true;
      }
    }
    if (changed) {
      p.updatedAt = DateTime.now();
      _changed();
    }
  }

  /// 提交某一轮的问题答案并继续：有挂起任务就恢复它，否则作为修改回答后的新回合重提。
  /// 未回答的问题按「跳过」处理（支持部分回答）。
  Future<void> submitAnswers(String projectId, String turnId) async {
    final p = projectById(projectId);
    if (p == null) return;
    final qs = p.questions.where((q) => q.turnId == turnId).toList();
    if (qs.isEmpty) return;
    TaskQueueItem? waiting;
    for (final j in queue) {
      if (j.turnId == turnId && j.status == QueueStatus.waitingInput) {
        waiting = j;
        break;
      }
    }
    if (waiting == null &&
        queue.any((j) => j.turnId == turnId && j.active)) {
      toast('AI 正在按你的回答处理，请稍候');
      return;
    }
    var skipped = 0;
    for (final q in qs) {
      if (q.status == 'pending') {
        q.status = 'skipped';
        skipped++;
      }
    }
    final origList = p.chatHistory
        .where((m) => m.id == turnId && m.role == 'user')
        .toList();
    if (origList.isEmpty) {
      toast('找不到对应的请求，可以重新发一条消息');
      return;
    }
    final o = origList.first;
    final answersText = _answersTextOf(qs);
    p.updatedAt = DateTime.now();
    if (waiting != null) {
      p.chatHistory.add(ChatMessage(
        id: newId('msg'),
        role: 'user',
        content: '（回答 AI 的问题）\n$answersText',
        mode: o.mode,
        status: 'done',
        selectedBlockIds: List<String>.of(o.selectedBlockIds),
        refBlockIds: List<String>.of(o.refBlockIds),
        replyTo: turnId,
        scope: o.scope,
        chapterId: o.chapterId,
        focusBlockId: o.focusBlockId,
        deepThink: o.deepThink,
        skipPlan: true,
      ));
      _changed();
      toast(skipped > 0
          ? '已提交回答（$skipped 个未回答按跳过处理），AI 继续处理…'
          : '已提交回答，AI 继续处理…');
      resumeTask(waiting.id);
    } else {
      final um = ChatMessage(
        id: newId('msg'),
        role: 'user',
        content: '（修改回答后重新提交）\n$answersText\n\n请按更新后的回答继续刚才的请求：${o.content}',
        mode: o.mode,
        status: 'done',
        selectedBlockIds: List<String>.of(o.selectedBlockIds),
        refBlockIds: List<String>.of(o.refBlockIds),
        scope: o.scope,
        chapterId: o.chapterId,
        focusBlockId: o.focusBlockId,
        deepThink: o.deepThink,
        skipPlan: true,
        snapshotId: _snapshotForChat(p, '重新提交回答前'),
      );
      p.chatHistory.add(um);
      _changed();
      toast('已重新提交回答，AI 继续处理…');
      await _enqueueChatTurn(projectId, um.id, 'AI 对话 · 补充回答');
    }
  }

  // ------------------------------ 批阅请求 ------------------------------

  /// 手动触发批阅（选区「让 AI 批阅」/ 批阅模式「立即批阅」）：本地规则 + AI 批阅。
  Future<void> reviewScopeAction(
    String projectId, {
    List<String> blockIds = const [],
    String scope = 'selected',
    String chapterId = '',
    String focusBlockId = '',
  }) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final focus = focusBlockId.isNotEmpty
        ? focusBlockId
        : (scope == 'current' && blockIds.isNotEmpty ? blockIds.first : '');
    final targets = _chatTargets(p0,
        scope: scope, selected: blockIds, chapterId: chapterId, focusId: focus);
    if (targets.isEmpty) {
      toast('这个范围里没有可批阅的块（锁定 / 空块 / 表格图片会跳过）');
      return;
    }
    final deepThink = p0.chatDeepThink;
    final useModelKey = p0.chatModelKey.isEmpty ? null : p0.chatModelKey;
    await runTask<void>(
      task: AiTask.gradeCheck,
      title: 'AI 批阅（${targets.length} 块）',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final ids = targets.map((t) => t.id).toSet();
        final now = cur
            .sortedBlocks()
            .where((b) =>
                ids.contains(b.id) &&
                !b.isLocked &&
                b.type != BlockType.image &&
                b.type != BlockType.table &&
                b.text.trim().isNotEmpty)
            .toList();
        if (now.isEmpty) {
          toast('目标块已变化，请重试');
          return;
        }
        final ctx = buildContext(cur,
            scopeMode: scope,
            blockIds: blockIds,
            chapterId: chapterId,
            forBlockId: focus.isEmpty ? null : focus);
        final n = await _generateReviews(
          projectId,
          targets: now,
          context: ctx,
          turnId: '',
          useLocal: true,
          useAi: true,
          onlyObviousLocal: false,
          deepThink: deepThink,
          modelKeyOverride: useModelKey,
          cancel: cancel,
        );
        toast(n == 0 ? '批阅完成：没有发现新的问题' : '批阅完成：新增 $n 条待批阅请求');
      },
    );
  }

  /// 接受一条批阅请求：能自动替换就替换原文（先快照），引用类标记已核实，其余仅标记已处理。
  String? acceptReview(String projectId, String reviewId) {
    final p = projectById(projectId);
    if (p == null) return '项目不存在';
    final list = p.reviews.where((r) => r.id == reviewId).toList();
    if (list.isEmpty) return '批阅请求不存在';
    final r = list.first;
    if (r.status != 'pending') return '这条批阅请求已经处理过了';
    final block = p.blockById(r.blockId);
    if (r.citationId.isNotEmpty) {
      for (final c in p.citations) {
        if (c.id == r.citationId) c.status = 'verified';
      }
      r.status = 'accepted';
      p.updatedAt = DateTime.now();
      _changed();
      return null;
    }
    if (block != null && r.quote.isNotEmpty && r.replacement.isNotEmpty) {
      if (block.isLocked) return '目标块已锁定，解锁后才能应用修改';
      if (!block.text.contains(r.quote)) {
        r.status = 'rejected';
        p.updatedAt = DateTime.now();
        _changed();
        return '原文已变化，这条批阅请求不再适用，已自动拒绝';
      }
      _snapshot(p, '接受批阅前：${_ex(r.issue, 12)}', 'beforeAccept');
      block.text = block.text.replaceFirst(r.quote, r.replacement);
      block.updatedAt = DateTime.now();
      block.source = 'ai';
      block.verified = true;
    }
    r.status = 'accepted';
    p.updatedAt = DateTime.now();
    _changed();
    return null;
  }

  void rejectReview(String projectId, String reviewId) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.reviews.where((r) => r.id == reviewId).toList();
    if (list.isEmpty || list.first.status != 'pending') return;
    list.first.status = 'rejected';
    p.updatedAt = DateTime.now();
    _changed();
  }

  /// 批量接受待批阅请求；返回实际处理数量。
  int acceptReviews(String projectId, Iterable<String> reviewIds) {
    var n = 0;
    for (final id in reviewIds.toList()) {
      final err = acceptReview(projectId, id);
      if (err == null) n++;
    }
    return n;
  }

  /// 批量拒绝待批阅请求；返回实际处理数量。
  int rejectReviews(String projectId, Iterable<String> reviewIds) {
    var n = 0;
    for (final id in reviewIds.toList()) {
      final p = projectById(projectId);
      if (p == null) break;
      final list = p.reviews.where((r) => r.id == id && r.status == 'pending');
      if (list.isEmpty) continue;
      list.first.status = 'rejected';
      n++;
    }
    if (n > 0) {
      final p = projectById(projectId);
      if (p != null) {
        p.updatedAt = DateTime.now();
        _changed();
      }
    }
    return n;
  }

  // ------------------------------ 消息状态 / 回滚 / 导出 ------------------------------

  /// 重试失败或已取消的 AI 回复（复用同一回合，不重复用户消息）。
  Future<void> retryChatMessage(String projectId, String messageId) async {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.chatHistory.where((m) => m.id == messageId).toList();
    if (list.isEmpty) return;
    final m = list.first;
    if (m.role != 'ai' || m.replyTo.isEmpty) return;
    final turnId = m.replyTo;
    if (queue.any((j) => j.turnId == turnId && j.active)) {
      toast('AI 还在处理这一轮，请稍候');
      return;
    }
    p.chatHistory.removeWhere((x) =>
        x.role == 'ai' &&
        x.replyTo == turnId &&
        (x.status == 'error' || x.status == 'cancelled'));
    _changed();
    await _enqueueChatTurn(projectId, turnId, 'AI 对话 · 重试');
  }

  /// 回滚到某条消息发送时的文档状态（消息关联的快照）。
  void rollbackToMessage(String projectId, String messageId) {
    final p = projectById(projectId);
    if (p == null) return;
    final list = p.chatHistory.where((m) => m.id == messageId).toList();
    if (list.isEmpty) return;
    var snapId = list.first.snapshotId;
    if (snapId.isEmpty && list.first.replyTo.isNotEmpty) {
      final turn = p.chatHistory
          .where((m) => m.id == list.first.replyTo && m.role == 'user')
          .toList();
      if (turn.isNotEmpty) snapId = turn.first.snapshotId;
    }
    if (snapId.isEmpty) {
      toast('这条消息没有关联的文档版本');
      return;
    }
    final s = p.snapshotById(snapId);
    if (s == null) {
      toast('这条消息对应的快照已被清理，无法回滚');
      return;
    }
    restoreSnapshot(projectId, snapId);
    toast('已回滚到〈${_ex(list.first.content.replaceAll('\n', ' '), 14)}〉发送时的文档');
  }

  /// 设置 AI 对话 / AI 优化的模型覆盖（'' 表示自动）与深度思考开关。
  void setChatOptions(String projectId, {String? modelKey, bool? deepThink}) {
    final p = projectById(projectId);
    if (p == null) return;
    if (modelKey != null) p.chatModelKey = modelKey;
    if (deepThink != null) p.chatDeepThink = deepThink;
    p.updatedAt = DateTime.now();
    _changed();
  }

  void clearChat(String projectId) {
    final p = projectById(projectId);
    if (p == null) return;
    for (final j in queue) {
      if (j.projectId == projectId && j.status == QueueStatus.waitingInput) {
        j.status = QueueStatus.cancelled;
        j.error = '已取消等待';
      }
    }
    for (final q in p.questions) {
      if (q.status == 'pending') q.status = 'skipped';
    }
    p.chatHistory.clear();
    p.updatedAt = DateTime.now();
    _changed();
    toast('已清空对话记录（待批阅队列保留）');
  }

  Future<void> generateOutline(String projectId) async {
    final p = projectById(projectId);
    if (p == null) return;
    await runTask<void>(
      task: AiTask.outlineGenerate,
      title: '生成大纲',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final result =
            await tasks.generateOutline(cur, context: buildContext(cur), cancel: cancel);
        if (result.items.isEmpty) {
          toast('AI 没有返回可用的大纲项');
          return;
        }
        final snap = _snapshot(cur, 'AI 生成大纲前', 'beforeAi');
        cur.aiRoundSnapshotId = snap?.id ?? '';
        cur.outline = [
          for (var i = 0; i < result.items.length; i++)
            OutlineItem(
              id: newId('ol'),
              text: result.items[i].text,
              order: i,
              estimatedWords: result.items[i].estimatedWords,
              note: result.items[i].note,
              aiChanged: true,
              checked: true,
            )
        ];
        cur.stage = Stage.outline;
        cur.updatedAt = DateTime.now();
        _changed();
        toast('已生成 ${cur.outline.length} 个大纲项，可增删改、加批注后发送整改');
      },
    );
  }

  Future<void> reviseOutlineAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final targets = p0.sortedOutline().where((o) =>
        o.edited ||
        o.note.trim().isNotEmpty ||
        p0.annotationsFor(o.id).any((a) => a.status == AnnotationStatus.open)).toList();
    if (targets.isEmpty) {
      toast('没有改动过或带批注的大纲项，无需整改');
      return;
    }
    await runTask<void>(
      task: AiTask.outlineRevise,
      title: '大纲整改（${targets.length} 项）',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final targetIds = targets.map((t) => t.id).toSet();
        final currentTargets =
            cur.sortedOutline().where((o) => targetIds.contains(o.id)).toList();
        if (currentTargets.isEmpty) return;
        final result = await tasks.reviseOutline(cur, currentTargets,
            context: buildContext(cur), cancel: cancel);
        if (result.items.isEmpty) {
          toast('AI 没有返回整改结果');
          return;
        }
        _snapshot(cur, '大纲整改前', 'beforeAi');
        final map = {for (final it in result.items) it.id: it};
        var changed = 0;
        for (final o in currentTargets) {
          final r = map[o.id];
          if (r == null) continue;
          o.text = r.text;
          if (r.estimatedWords > 0) o.estimatedWords = r.estimatedWords;
          o.aiChanged = true;
          o.edited = false;
          o.note = '';
          changed++;
        }
        for (final o in cur.outline) {
          if (!targetIds.contains(o.id)) o.aiChanged = false;
        }
        cur.stage = Stage.outline;
        cur.updatedAt = DateTime.now();
        _changed();
        toast('已只整改 $changed 个被修改/批注的大纲项，其余未动');
      },
    );
  }

  Future<void> draftBodyAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final items = p0
        .sortedOutline()
        .where((o) => o.checked && o.text.trim().isNotEmpty)
        .toList();
    if (items.isEmpty) {
      toast('请先勾选至少一个大纲项');
      return;
    }
    await runTask<void>(
      task: AiTask.bodyDraft,
      title: '按大纲起草正文',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final result = await tasks.draftBody(cur, items,
            context: buildContext(cur), cancel: cancel);
        if (result.blocks.isEmpty) {
          toast('AI 没有返回正文内容');
          return;
        }
        final snap = _snapshot(cur, '按大纲起草前', 'beforeAi');
        cur.aiRoundSnapshotId = snap?.id ?? '';
        if (cur.chapters.isEmpty) {
          cur.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
        }
        final ch = cur.chapters.first;
        var order = cur
                .blocksOfChapter(ch.id)
                .fold<int>(-1, (m, b) => b.order > m ? b.order : m) +
            1;
        for (final db in result.blocks) {
          cur.blocks.add(Block(
            id: newId('blk'),
            chapterId: ch.id,
            type: db.type,
            text: db.text,
            order: order++,
            tag: db.tag,
            source: 'ai',
            verified: true,
          ));
        }
        cur.stage = Stage.body;
        cur.outlineConfirmed = true;
        cur.updatedAt = DateTime.now();
        _changed();
        toast('已起草 ${result.blocks.length} 个正文块，可逐块审阅修改');
      },
    );
  }

  Future<void> reviseBlockAction(
    String projectId,
    String blockId, {
    required ProposalKind kind,
    String instruction = '',
    String annotationId = '',
    String extraContext = '',
    SkillParams? params,
  }) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final b0 = p0.blockById(blockId);
    if (b0 == null) {
      toast('找不到这个块');
      return;
    }
    if (b0.isLocked) {
      toast('该块已锁定，请先解锁再让 AI 修改');
      return;
    }
    if (kind == ProposalKind.deleteBlock) {
      proposeDeleteBlock(projectId, blockId, reason: instruction);
      return;
    }
    if (b0.text.trim().isEmpty) {
      toast('这个块还没有内容');
      return;
    }
    await runTask<void>(
      task: kind == ProposalKind.refine ? AiTask.refine : AiTask.blockRevise,
      title: '${kind.label}：${_ex(b0.text)}',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final block = cur.blockById(blockId);
        if (block == null) {
          toast('目标块已不存在');
          return;
        }
        if (block.isLocked) {
          toast('该块已锁定，已跳过');
          return;
        }
        var annContext = '';
        if (annotationId.isNotEmpty) {
          final anns = cur.annotations.where((a) => a.id == annotationId).toList();
          if (anns.isNotEmpty) {
            final a = anns.first;
            annContext =
                '[${a.type.label}] ${a.content}${a.quote.trim().isEmpty ? '' : '（针对：${a.quote.trim()}）'}';
          }
        }
        final useParams = params ?? cur.skillParams.copy();
        final draft = await tasks.reviseBlock(
          project: cur,
          block: block,
          kind: kind,
          instruction: instruction,
          params: useParams,
          context: buildContext(cur, forBlockId: blockId),
          annotationContext: annContext,
          styleHint: _styleHint(cur),
          extraContext: extraContext,
          deepThink: useParams.deepThink,
          modelKeyOverride:
              useParams.modelKey.isEmpty ? null : useParams.modelKey,
          cancel: cancel,
        );
        final revised = draft.revisedText.trim();
        if (revised.isEmpty) {
          toast('AI 未返回修改内容${draft.reason.isEmpty ? '' : '：${draft.reason}'}');
          return;
        }
        if (revised == block.text.trim()) {
          toast('AI 认为无需修改${draft.reason.isEmpty ? '' : '：${draft.reason}'}');
          return;
        }
        final original = block.text;
        cur.proposals.insert(
          0,
          RevisionProposal(
            id: newId('prop'),
            kind: kind,
            targetBlockId: blockId,
            title: draft.title,
            reason: draft.reason,
            confidence: draft.confidence,
            originalText: original,
            revisedText: revised,
            hunks: buildHunks(original, revised, idPrefix: 'h'),
            annotationId: annotationId,
            tokens: draft.meta.totalTokens,
            costUsd: draft.meta.costUsd,
            aiFlavor: draft.aiFlavor,
            lockOnAccept: useParams.lockBlocks,
          ),
        );
        cur.updatedAt = DateTime.now();
        _changed();
        toast('已生成修订提案，待你审阅');
      },
    );
  }

  Future<void> refineProject(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final candidates = p0.sortedBlocks().where((b) =>
        !b.isLocked &&
        b.text.trim().isNotEmpty &&
        b.type != BlockType.image &&
        b.type != BlockType.table).toList();
    final lockedCount = p0.blocks.where((b) => b.isLocked).length;
    if (candidates.isEmpty) {
      toast(lockedCount > 0 ? '没有可精修的块（全部已锁定或为空）' : '正文还是空的');
      return;
    }
    await runTask<void>(
      task: AiTask.refine,
      title: '精修 ${candidates.length} 个未锁定块',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final snap = _snapshot(cur, 'AI 精修前', 'beforeRefine');
        cur.aiRoundSnapshotId = snap?.id ?? '';
        var created = 0;
        for (final target in candidates) {
          if (cancel.isCancelled) {
            throw AiError(AiErrorKind.cancelled, '已取消');
          }
          final block = cur.blockById(target.id);
          if (block == null || block.isLocked || block.text.trim().isEmpty) {
            continue;
          }
          final draft = await tasks.reviseBlock(
            project: cur,
            block: block,
            kind: ProposalKind.refine,
            instruction: '精修这个块，保持原意，让表达更准确、流畅、有细节。',
            params: cur.skillParams.copy(),
            context: buildContext(cur, forBlockId: block.id),
            styleHint: _styleHint(cur),
            deepThink: cur.skillParams.deepThink,
            modelKeyOverride: cur.skillParams.modelKey.isEmpty
                ? null
                : cur.skillParams.modelKey,
            cancel: cancel,
          );
          final revised = draft.revisedText.trim();
          if (revised.isEmpty || revised == block.text.trim()) continue;
          final original = block.text;
          cur.proposals.insert(
            0,
            RevisionProposal(
              id: newId('prop'),
              kind: ProposalKind.refine,
              targetBlockId: block.id,
              title: draft.title,
              reason: draft.reason,
              confidence: draft.confidence,
              originalText: original,
              revisedText: revised,
              hunks: buildHunks(original, revised, idPrefix: 'h'),
              tokens: draft.meta.totalTokens,
              costUsd: draft.meta.costUsd,
              aiFlavor: draft.aiFlavor,
              lockOnAccept: cur.skillParams.lockBlocks,
            ),
          );
          created++;
          cur.updatedAt = DateTime.now();
          notifyListeners();
        }
        _changed();
        toast(created == 0
            ? '精修完成，未发现需要修改的块'
            : '精修完成：生成 $created 个提案（跳过 $lockedCount 个锁定块）');
      },
    );
  }

  Future<void> generateReviewPlanAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    if (p0.blocks.isEmpty) {
      toast('正文为空，先写一点内容再生成修改计划');
      return;
    }
    await runTask<void>(
      task: AiTask.reviewPlan,
      title: '生成修改计划',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final res = await tasks.reviewPlan(cur,
            context: buildContext(cur), cancel: cancel);
        cur.planItems.removeWhere((i) => i.source == 'ai');
        for (final it in res.items) {
          cur.planItems.add(PlanItem(
            id: newId('plan'),
            priority: it.priority,
            text: it.text,
            blockId: it.blockId,
            source: 'ai',
          ));
        }
        cur.updatedAt = DateTime.now();
        _changed();
        toast(res.summary.trim().isEmpty
            ? '修改计划已生成：${res.items.length} 项'
            : '修改计划已生成：${res.items.length} 项；${res.summary.trim()}');
      },
    );
  }

  Future<void> runGradeCheckAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    if (p0.blocks.isEmpty) {
      toast('正文为空，先写一点内容再检查');
      return;
    }
    await runTask<void>(
      task: AiTask.gradeCheck,
      title: 'AI 年级要求检查',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final local = runLocalChecks(cur);
        final failed = local.checklist.where((c) => !c.passed).map((c) => '${c.label}：${c.detail}').join('；');
        final res = await tasks.gradeCheck(cur,
            localSummary: failed.isEmpty ? '本地检查全部通过' : failed,
            context: buildContext(cur),
            cancel: cancel);
        final overrides = <CheckIssue>[];
        cur.issues.removeWhere((i) => i.source == 'ai-grade');
        for (final it in res.issues) {
          overrides.add(CheckIssue(
            id: newId('chk-ai'),
            severity: it.severity,
            category: it.category,
            message: it.message,
            blockId: it.blockId,
            suggestion: it.suggestion,
            source: 'ai-grade',
          ));
        }
        cur.issues.addAll(overrides);
        cur.checkSummary = res.summary;
        cur.checklist = local.checklist;
        cur.checkStats = local.stats;
        cur.updatedAt = DateTime.now();
        _changed();
        toast('AI 检查完成：发现 ${res.issues.length} 条问题');
      },
    );
  }

  Future<void> runLogicCheckAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    if (p0.blocks.isEmpty) {
      toast('正文为空');
      return;
    }
    await runTask<void>(
      task: AiTask.logicCheck,
      title: '逻辑与论据检查',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final res = await tasks.logicCheck(cur,
            context: buildContext(cur), cancel: cancel);
        cur.issues.removeWhere((i) => i.source == 'ai-logic');
        for (final it in res.issues) {
          cur.issues.add(CheckIssue(
            id: newId('chk-ai'),
            severity: it.severity,
            category: it.category,
            message: it.message,
            blockId: it.blockId,
            suggestion: it.suggestion,
            source: 'ai-logic',
          ));
        }
        cur.updatedAt = DateTime.now();
        _changed();
        toast('逻辑检查完成：发现 ${res.issues.length} 条问题');
      },
    );
  }

  Future<void> runRepetitionCheckAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    if (p0.blocks.isEmpty) {
      toast('正文为空');
      return;
    }
    await runTask<void>(
      task: AiTask.repetitionCheck,
      title: '重复与句式检查',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final res = await tasks.repetitionCheck(cur,
            context: buildContext(cur), cancel: cancel);
        cur.issues.removeWhere((i) => i.source == 'ai-repeat');
        for (final it in res.issues) {
          cur.issues.add(CheckIssue(
            id: newId('chk-ai'),
            severity: it.severity,
            category: it.category,
            message: it.message,
            blockId: it.blockId,
            suggestion: it.suggestion,
            source: 'ai-repeat',
          ));
        }
        cur.updatedAt = DateTime.now();
        _changed();
        toast('重复与句式检查完成：发现 ${res.issues.length} 条问题');
      },
    );
  }

  Future<void> runReaderSimAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    if (p0.blocks.isEmpty) {
      toast('正文为空');
      return;
    }
    await runTask<void>(
      task: AiTask.readerSim,
      title: '读者视角模拟',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final res = await tasks.readerSim(cur,
            context: buildContext(cur), cancel: cancel);
        cur.readerFeedback = [
          for (final f in res.feedbacks)
            ReaderFeedback(
              id: newId('rf'),
              persona: f.persona,
              content: f.content,
            )
        ];
        cur.updatedAt = DateTime.now();
        _changed();
        toast('已生成 ${cur.readerFeedback.length} 条读者反馈，可转为批注');
      },
    );
  }

  Future<void> runRadarAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    if (p0.blocks.isEmpty) {
      toast('正文为空');
      return;
    }
    await runTask<void>(
      task: AiTask.radar,
      title: '评分雷达',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final res = await tasks.radar(cur,
            context: buildContext(cur), cancel: cancel);
        cur.radar = res.scores;
        cur.radarComment = res.comment;
        cur.updatedAt = DateTime.now();
        _changed();
        toast('评分雷达已更新');
      },
    );
  }

  Future<void> runStylePolishAction(String projectId) async {
    final p0 = projectById(projectId);
    if (p0 == null) return;
    final targets = p0.sortedBlocks().where((b) =>
        !b.isLocked &&
        b.text.trim().isNotEmpty &&
        b.type != BlockType.image &&
        b.type != BlockType.table &&
        detectAiFlavorPhrases(b.text).length >= 2).toList();
    if (targets.isEmpty) {
      toast('未检测到明显的模板化表达（AI 味）；可直接对单块使用「去 AI 味」');
      return;
    }
    await runTask<void>(
      task: AiTask.stylePolish,
      title: '去 AI 味（${targets.length} 块）',
      projectId: projectId,
      work: (cancel) async {
        final cur = projectById(projectId);
        if (cur == null) return;
        final snap = _snapshot(cur, '去 AI 味前', 'beforeRefine');
        cur.aiRoundSnapshotId = snap?.id ?? '';
        var created = 0;
        for (final t in targets) {
          if (cancel.isCancelled) {
            throw AiError(AiErrorKind.cancelled, '已取消');
          }
          final block = cur.blockById(t.id);
          if (block == null || block.isLocked || block.text.trim().isEmpty) {
            continue;
          }
          final draft = await tasks.reviseBlock(
            project: cur,
            block: block,
            kind: ProposalKind.stylePolish,
            instruction: '这段话有模板化表达（${detectAiFlavorPhrases(block.text).join('、')}），请去掉 AI 味，改成自然真实的中学生写法，保留原意。',
            params: cur.skillParams.copy(),
            context: buildContext(cur, forBlockId: block.id),
            styleHint: _styleHint(cur),
            deepThink: cur.skillParams.deepThink,
            modelKeyOverride: cur.skillParams.modelKey.isEmpty
                ? null
                : cur.skillParams.modelKey,
            cancel: cancel,
          );
          final revised = draft.revisedText.trim();
          if (revised.isEmpty || revised == block.text.trim()) continue;
          final original = block.text;
          cur.proposals.insert(
            0,
            RevisionProposal(
              id: newId('prop'),
              kind: ProposalKind.stylePolish,
              targetBlockId: block.id,
              title: draft.title,
              reason: draft.reason,
              confidence: draft.confidence,
              originalText: original,
              revisedText: revised,
              hunks: buildHunks(original, revised, idPrefix: 'h'),
              tokens: draft.meta.totalTokens,
              costUsd: draft.meta.costUsd,
              aiFlavor: true,
              lockOnAccept: cur.skillParams.lockBlocks,
            ),
          );
          created++;
          cur.updatedAt = DateTime.now();
          notifyListeners();
        }
        _changed();
        toast(created == 0 ? '去 AI 味完成，未生成提案' : '已生成 $created 个去 AI 味提案（标有「AI 味较重」）');
      },
    );
  }

  Future<String?> askMaterialFit(String projectId, String materialId) async {
    final p = projectById(projectId);
    if (p == null) return null;
    final list = p.materials.where((m) => m.id == materialId).toList();
    if (list.isEmpty) return null;
    return runTask<String>(
      task: AiTask.materialFit,
      title: '素材适配分析：${_ex(list.first.title, 10)}',
      projectId: projectId,
      work: (cancel) async {
        final res = await tasks.materialFit(
          project: p,
          material: list.first,
          context: buildContext(p),
          cancel: cancel,
        );
        return '适配度 ${res.score}：${res.reason}';
      },
    );
  }

  void generateReviewReportAction(String projectId) {
    final p = projectById(projectId);
    if (p == null) return;
    final buf = StringBuffer();
    buf.writeln('# 写作复盘报告 · 《${p.title}》');
    buf.writeln();
    buf.writeln('- 生成时间：${_fmtTime(DateTime.now())}');
    buf.writeln('- 当前字数：${p.wordCount} 字（要求 ${p.requirement.wordCount} 字）');
    buf.writeln('- 正文块 ${p.blocks.length} 个 · 章节 ${p.chapters.length} 个 · 大纲 ${p.outline.length} 项');
    buf.writeln();
    final accepted = p.proposals
        .where((x) =>
            x.status == ProposalStatus.accepted ||
            x.status == ProposalStatus.partial)
        .length;
    final rejected = p.proposals
        .where((x) => x.status == ProposalStatus.rejected)
        .length;
    buf.writeln('## 一、改了什么');
    buf.writeln();
    buf.writeln('共产生 ${p.proposals.length} 个修订提案：接受/部分接受 $accepted 个，拒绝 $rejected 个，待审阅 ${p.pendingProposals.length} 个；保存快照 ${p.snapshots.length} 个。');
    if (p.proposals.isNotEmpty) {
      final byKind = <String, int>{};
      for (final x in p.proposals) {
        byKind[x.kind.label] = (byKind[x.kind.label] ?? 0) + 1;
      }
      buf.writeln();
      for (final e in byKind.entries) {
        buf.writeln('- ${e.key}：${e.value} 个');
      }
      buf.writeln();
      buf.writeln('### 为什么改（提案理由摘录）');
      buf.writeln();
      var n = 0;
      for (final x in p.proposals) {
        if (x.reason.trim().isEmpty) continue;
        n++;
        if (n > 12) {
          buf.writeln('- ……（其余 ${p.proposals.length - 12} 条略）');
          break;
        }
        buf.writeln('- [${x.kind.label}·${x.status.label}] ${_ex(x.reason.trim(), 80)}');
      }
    }
    buf.writeln();
    buf.writeln('## 二、哪些问题反复出现');
    buf.writeln();
    final catCount = <String, int>{};
    for (final i in p.issues) {
      catCount[i.category] = (catCount[i.category] ?? 0) + 1;
    }
    if (catCount.isEmpty) {
      buf.writeln('还没有运行检查，暂无问题统计。');
    } else {
      final entries = catCount.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final e in entries) {
        buf.writeln('- ${e.key}：${e.value} 条');
      }
    }
    buf.writeln();
    buf.writeln('## 三、修改计划完成情况');
    buf.writeln();
    if (p.planItems.isEmpty) {
      buf.writeln('还没有修改计划或待办。');
    } else {
      final done = p.planItems.where((i) => i.done).length;
      buf.writeln('共 ${p.planItems.length} 项，已完成 $done 项：');
      for (final i in p.planItems) {
        buf.writeln('- [${i.done ? 'x' : ' '}] (${i.priority.label}) ${i.text}');
      }
    }
    buf.writeln();
    buf.writeln('## 四、下一步建议');
    buf.writeln();
    final tips = <String>[];
    if (p.pendingProposals.isNotEmpty) {
      tips.add('还有 ${p.pendingProposals.length} 个待审阅提案，先逐条处理或一键撤销本轮 AI 修改。');
    }
    if (p.requirement.wordCount > 0 && p.wordCount < (p.requirement.wordCount * 0.9).round()) {
      tips.add('字数离要求还差 ${p.requirement.wordCount - p.wordCount} 字左右，可对关键段落扩写。');
    }
    if (p.openAnnotations.isNotEmpty) {
      tips.add('还有 ${p.openAnnotations.length} 条批注未解决，可选中批注让 AI 先确认理解再给提案。');
    }
    final undone = p.planItems.where((i) => !i.done).length;
    if (undone > 0) tips.add('修改计划还有 $undone 项未完成，优先处理「必须改」。');
    if (tips.isEmpty) tips.add('当前状态不错：建议通读一遍，确认引用来源与事实无误后导出审阅包。');
    for (final t in tips) {
      buf.writeln('- $t');
    }
    p.reviewReport = buf.toString();
    p.updatedAt = DateTime.now();
    _changed();
    toast('复盘报告已生成');
  }

  // -------------------------------------------------------------------------
  // API 厂商 / 模型 / 路由 / 配置导入导出
  // -------------------------------------------------------------------------

  ProviderConfig addProvider({
    required String name,
    required String protocol,
    required String baseUrl,
    String presetId = 'custom',
    String apiKey = '',
    String orgId = '',
    Map<String, String> customHeaders = const {},
    String proxy = '',
    int timeoutSec = 90,
    int retries = 1,
    List<String> seedModels = const [],
    bool isDefault = false,
  }) {
    final cfg = ProviderConfig(
      id: newId('prov'),
      name: name.trim().isEmpty ? '未命名厂商' : name.trim(),
      presetId: presetId,
      protocol: protocol,
      baseUrl: baseUrl.trim(),
      orgId: orgId.trim(),
      customHeaders: Map<String, String>.of(customHeaders),
      proxy: proxy.trim(),
      timeoutSec: timeoutSec <= 0 ? 90 : timeoutSec,
      retries: retries < 0 ? 0 : retries,
      isDefault: isDefault || data.providers.isEmpty,
      seedModels: List<String>.of(seedModels),
      order: data.providers.length,
    );
    data.providers.add(cfg);
    if (cfg.isDefault) {
      for (final p in data.providers) {
        if (p.id != cfg.id) p.isDefault = false;
      }
    }
    // 种子模型：只补充缺失的，不覆盖已有状态
    for (final id in seedModels) {
      final mid = id.trim();
      if (mid.isEmpty) continue;
      if (data.models.any((m) => m.providerId == cfg.id && m.id == mid)) continue;
      data.models.add(ModelInfo(
        id: mid,
        displayName: mid,
        providerId: cfg.id,
        source: 'preset',
        capabilities: inferCapabilities(mid, protocol: protocol),
        enabled: true,
      ));
    }
    if (apiKey.trim().isNotEmpty) {
      _apiKeys[cfg.id] = apiKey.trim();
      _storeKeyAsync(cfg.id, apiKey.trim());
    }
    _changed();
    return cfg;
  }

  void updateProvider(ProviderConfig cfg) {
    final idx = data.providers.indexWhere((p) => p.id == cfg.id);
    if (idx < 0) return;
    data.providers[idx] = cfg;
    if (cfg.isDefault) {
      for (final p in data.providers) {
        if (p.id != cfg.id) p.isDefault = false;
      }
    }
    _changed();
  }

  void _storeKeyAsync(String providerId, String key) {
    _keyStore.write(providerId, key).then((_) {}, onError: (Object _) {});
  }

  Future<void> setApiKey(String providerId, String key) async {
    final k = key.trim();
    if (k.isEmpty) {
      _apiKeys.remove(providerId);
      try {
        await _keyStore.delete(providerId);
      } catch (_) {}
    } else {
      _apiKeys[providerId] = k;
      try {
        await _keyStore.write(providerId, k);
      } catch (_) {}
    }
    notifyListeners();
  }

  void setDefaultProvider(String id) {
    if (!data.providers.any((p) => p.id == id)) return;
    for (final p in data.providers) {
      p.isDefault = p.id == id;
    }
    _changed();
  }

  String? deleteProvider(String id) {
    final idx = data.providers.indexWhere((p) => p.id == id);
    if (idx < 0) return null;
    final cfg = data.providers.removeAt(idx);
    data.models.removeWhere((m) => m.providerId == id);
    for (final r in data.routes) {
      if (r.modelKey.startsWith('$id::')) r.modelKey = '';
      if (r.fallbackKey.startsWith('$id::')) r.fallbackKey = '';
    }
    _apiKeys.remove(id);
    _keyStore.delete(id).then((_) {}, onError: (Object _) {});
    connResults.remove(id);
    if (cfg.isDefault && data.providers.isNotEmpty) {
      data.providers.first.isDefault = true;
    }
    _changed();
    return id;
  }

  Future<ConnResult> testProvider(String providerId) async {
    final cfg = providerById(providerId);
    if (cfg == null) {
      return const ConnResult(ok: false, message: '厂商不存在');
    }
    final r = await ai.testConnection(cfg);
    connResults[providerId] = r;
    _changed();
    return r;
  }

  Future<FetchOutcome> fetchModels(String providerId) async {
    final cfg = providerById(providerId);
    if (cfg == null) {
      return FetchOutcome(
          ok: false, providerId: providerId, message: '厂商不存在', errorKind: AiErrorKind.unknown);
    }
    final existing =
        data.models.where((m) => m.providerId == providerId).toList();
    final cachedCount = existing.where((m) => m.source != 'manual').length;
    final manualCount = existing.where((m) => m.source == 'manual').length;
    final res = await ai.fetchModels(cfg);
    if (!res.ok) {
      return FetchOutcome(
        ok: false,
        providerId: providerId,
        cachedCount: cachedCount,
        manualCount: manualCount,
        errorKind: res.errorKind,
        httpStatus: res.httpStatus,
        message: res.message,
        usedCache: existing.isNotEmpty,
      );
    }
    final now = DateTime.now();
    final byId = {for (final m in existing) m.id: m};
    final fetchedIds = <String>{};
    final newKeys = <String>{};
    var added = 0;
    for (final raw in res.models) {
      fetchedIds.add(raw.id);
      final old = byId[raw.id];
      if (old != null) {
        if (old.source != 'manual') {
          if (raw.displayName.trim().isNotEmpty) old.displayName = raw.displayName;
          if (raw.capabilities.isNotEmpty) old.capabilities = raw.capabilities;
          if (raw.contextWindow > 0) old.contextWindow = raw.contextWindow;
          old.source = 'fetched';
        }
        old.hidden = false;
        old.lastFetchedAt = now;
      } else {
        data.models.add(ModelInfo(
          id: raw.id,
          displayName: raw.displayName.trim().isEmpty ? raw.id : raw.displayName,
          providerId: providerId,
          source: 'fetched',
          capabilities: raw.capabilities,
          contextWindow: raw.contextWindow,
          enabled: true,
          lastFetchedAt: now,
        ));
        newKeys.add('$providerId::${raw.id}');
        added++;
      }
    }
    // 旧拉取模型不再出现：隐藏而不删除（保留历史引用）
    for (final m in existing) {
      if (m.source == 'fetched' && !fetchedIds.contains(m.id)) {
        m.hidden = true;
      }
    }
    newModelKeysByProvider[providerId] = newKeys;
    _changed();
    return FetchOutcome(
      ok: true,
      providerId: providerId,
      fetchedCount: res.models.length,
      newCount: added,
      cachedCount: cachedCount,
      manualCount: manualCount,
      httpStatus: res.httpStatus,
    );
  }

  void addManualModel(
    String providerId, {
    required String modelId,
    String displayName = '',
    List<String>? capabilities,
    int contextWindow = 0,
  }) {
    final id = modelId.trim();
    if (id.isEmpty) {
      toast('模型 ID 不能为空');
      return;
    }
    if (data.models.any((m) => m.providerId == providerId && m.id == id)) {
      toast('模型 $id 已存在');
      return;
    }
    final cfg = providerById(providerId);
    data.models.add(ModelInfo(
      id: id,
      displayName: displayName.trim().isEmpty ? id : displayName.trim(),
      providerId: providerId,
      source: 'manual',
      capabilities: capabilities ??
          inferCapabilities(id, protocol: cfg?.protocol ?? 'openai'),
      contextWindow: contextWindow,
      enabled: true,
    ));
    _changed();
    toast('已手动添加模型 $id');
  }

  void toggleModelEnabled(String modelKey) {
    for (final m in data.models) {
      if (m.key == modelKey) m.enabled = !m.enabled;
    }
    _changed();
  }

  void setModelEnabled(String modelKey, bool enabled) {
    for (final m in data.models) {
      if (m.key == modelKey) m.enabled = enabled;
    }
    _changed();
  }

  void setModelHidden(String modelKey, bool hidden) {
    for (final m in data.models) {
      if (m.key == modelKey) m.hidden = hidden;
    }
    _changed();
  }

  void setModelCapabilities(String modelKey, List<String> caps) {
    for (final m in data.models) {
      if (m.key == modelKey) m.capabilities = caps;
    }
    _changed();
  }

  void updateRoute(TaskRoute route) {
    final idx = data.routes.indexWhere((r) => r.task == route.task);
    if (idx >= 0) {
      data.routes[idx] = route;
    } else {
      data.routes.add(route);
    }
    _changed();
  }

  void resetRoutes() {
    data.routes = defaultTaskRoutes();
    _changed();
    toast('已恢复默认任务路由参数');
  }

  void setRoutingMode(String mode) {
    data.settings.routingMode = mode;
    _changed();
  }

  String exportConfigJson() {
    final map = sanitizedConfig(
      providers: data.providers,
      models: data.models,
      routes: data.routes,
      skills: data.skills,
      skillPresets: data.skillPresets,
    );
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  void importConfigJson(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) throw const FormatException('不是 JSON 对象');
      final map = Map<String, dynamic>.from(decoded);
      var addedProviders = 0;
      for (final raw in jList(map['providers'])) {
        final cfg = ProviderConfig.fromJson(raw);
        if (cfg.id.isEmpty) cfg.id = newId('prov');
        if (data.providers.any((p) => p.id == cfg.id)) continue;
        data.providers.add(cfg);
        addedProviders++;
      }
      for (final raw in jList(map['models'])) {
        final m = ModelInfo.fromJson(raw);
        if (m.id.isEmpty) continue;
        if (data.models.any((x) => x.providerId == m.providerId && x.id == m.id)) {
          continue;
        }
        data.models.add(m);
      }
      for (final raw in jList(map['routes'])) {
        final r = TaskRoute.fromJson(raw);
        final idx = data.routes.indexWhere((x) => x.task == r.task);
        if (idx >= 0) {
          data.routes[idx] = r;
        } else {
          data.routes.add(r);
        }
      }
      for (final raw in jList(map['customSkills'])) {
        final s = Skill.fromJson(raw);
        s.builtIn = false;
        if (!data.skills.any((x) => x.id == s.id)) data.skills.add(s);
      }
      for (final raw in jList(map['customPresets'])) {
        final p = SkillPreset.fromJson(raw);
        p.builtIn = false;
        if (!data.skillPresets.any((x) => x.id == p.id)) data.skillPresets.add(p);
      }
      _changed();
      toast('已导入配置：新增 $addedProviders 个厂商（API Key 不随配置导出，需重新填写）');
    } catch (e) {
      toast('配置导入失败：${e is FormatException ? e.message : '格式不正确'}');
    }
  }

  // -------------------------------------------------------------------------
  // 风格档案
  // -------------------------------------------------------------------------

  List<String> extractStyleFeatures(String sample) {
    final text = sample.trim();
    final features = <String>[];
    if (text.isEmpty) return features;
    final spans = sentenceSpans(text);
    final avg = spans.isEmpty ? 0.0 : text.length / spans.length;
    if (avg > 0 && avg <= 15) {
      features.add('句子偏短，节奏明快');
    } else if (avg > 35) {
      features.add('句子较长，叙述舒缓');
    } else if (avg > 0) {
      features.add('长短句交替，节奏平稳');
    }
    final marks = RegExp(r'[！!？?]').allMatches(text).length;
    if (marks >= 3) {
      features.add('多用疑问/感叹句，情绪外露');
    } else {
      features.add('以陈述句为主，情绪克制');
    }
    if (RegExp(r'(像|仿佛|犹如|好似|好像|似的)').hasMatch(text)) {
      features.add('善用比喻，画面感强');
    } else {
      features.add('少用比喻，以白描见长');
    }
    if (RegExp(r'(奶奶|爷爷|妈妈|爸爸|老师|朋友|同学|我)').hasMatch(text)) {
      features.add('多用第一人称与身边人物，贴近生活');
    }
    final quotes = RegExp(r'[“「《]').allMatches(text).length;
    if (quotes >= 2) features.add('善用引用与对话推动叙述');
    return features;
  }

  StyleProfile addStyleProfile(String name, String sample) {
    final s = StyleProfile(
      id: newId('style'),
      name: name.trim().isEmpty ? '我的风格' : name.trim(),
      sample: sample.trim(),
      features: extractStyleFeatures(sample),
    );
    data.styleProfiles.add(s);
    _changed();
    return s;
  }

  String? deleteStyleProfile(String id) {
    final list = data.styleProfiles.where((s) => s.id == id).toList();
    if (list.isEmpty || list.first.builtIn) return null;
    data.styleProfiles.remove(list.first);
    for (final p in data.projects) {
      if (p.styleProfileId == id) p.styleProfileId = '';
    }
    final rec = TrashRecord(
      id: newId('trash'),
      kind: TrashKind.styleProfile,
      title: list.first.name,
      payload: {'style': list.first.toJson()},
    );
    data.trash.insert(0, rec);
    _changed();
    return rec.id;
  }

  void setProjectStyle(String projectId, String styleId) {
    final p = projectById(projectId);
    if (p == null) return;
    p.styleProfileId = styleId;
    p.updatedAt = DateTime.now();
    _changed();
  }

  // -------------------------------------------------------------------------
  // 回收站
  // -------------------------------------------------------------------------

  void _autoCleanTrash() {
    final days = data.settings.trashAutoCleanDays;
    if (days <= 0) return;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    final before = data.trash.length;
    data.trash.removeWhere((t) => t.deletedAt.isBefore(cutoff));
    if (data.trash.length != before) _dirty = true;
  }

  Future<void> restoreTrash(String trashId) async {
    final idx = data.trash.indexWhere((t) => t.id == trashId);
    if (idx < 0) return;
    final rec = data.trash[idx];
    final payload = rec.payload;
    var ok = false;
    switch (rec.kind) {
      case TrashKind.document:
        final proj = Project.fromJson(payload);
        data.projects.removeWhere((p) => p.id == proj.id);
        data.projects.insert(0, proj);
        ok = true;
        break;
      case TrashKind.chapter:
        final p = projectById(rec.projectId);
        if (p != null && payload['chapter'] != null) {
          final ch = Chapter.fromJson(jMap(payload['chapter']));
          if (!p.chapters.any((c) => c.id == ch.id)) {
            ch.order = p.chapters.fold<int>(-1, (m, c) => c.order > m ? c.order : m) + 1;
            p.chapters.add(ch);
          }
          for (final raw in jList(payload['blocks'])) {
            final b = Block.fromJson(raw);
            if (!p.blocks.any((x) => x.id == b.id)) p.blocks.add(b);
          }
          p.updatedAt = DateTime.now();
          ok = true;
        }
        break;
      case TrashKind.outlineItem:
        final p = projectById(rec.projectId);
        if (p != null && payload['item'] != null) {
          final o = OutlineItem.fromJson(jMap(payload['item']));
          if (!p.outline.any((x) => x.id == o.id)) {
            o.order = p.outline.length;
            p.outline.add(o);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.block:
        final p = projectById(rec.projectId);
        if (p != null && payload['block'] != null) {
          final b = Block.fromJson(jMap(payload['block']));
          if (!p.blocks.any((x) => x.id == b.id)) {
            if (p.chapterById(b.chapterId) == null) {
              if (p.chapters.isEmpty) {
                p.chapters.add(Chapter(id: newId('ch'), title: '正文', order: 0));
              }
              b.chapterId = p.chapters.first.id;
            }
            b.order = p
                    .blocksOfChapter(b.chapterId)
                    .fold<int>(-1, (m, x) => x.order > m ? x.order : m) +
                1;
            p.blocks.add(b);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.annotation:
        final p = projectById(rec.projectId);
        if (p != null && payload['annotation'] != null) {
          final a = Annotation.fromJson(jMap(payload['annotation']));
          if (!p.annotations.any((x) => x.id == a.id)) {
            p.annotations.insert(0, a);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.proposal:
        final p = projectById(rec.projectId);
        if (p != null && payload['proposal'] != null) {
          final prop = RevisionProposal.fromJson(jMap(payload['proposal']));
          if (!p.proposals.any((x) => x.id == prop.id)) {
            p.proposals.insert(0, prop);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.material:
        final p = projectById(rec.projectId);
        if (p != null && payload['material'] != null) {
          final m = MaterialItem.fromJson(jMap(payload['material']));
          if (!p.materials.any((x) => x.id == m.id)) {
            p.materials.insert(0, m);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.snapshot:
        final p = projectById(rec.projectId);
        if (p != null && payload['snapshot'] != null) {
          final s = RevisionSnapshot.fromJson(jMap(payload['snapshot']));
          if (!p.snapshots.any((x) => x.id == s.id)) {
            p.snapshots.add(s);
            p.snapshots.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.planItem:
        final p = projectById(rec.projectId);
        if (p != null && payload['item'] != null) {
          final i = PlanItem.fromJson(jMap(payload['item']));
          if (!p.planItems.any((x) => x.id == i.id)) {
            p.planItems.insert(0, i);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.memory:
        final p = projectById(rec.projectId);
        if (p != null && payload['memory'] != null) {
          final m = MemorySummary.fromJson(jMap(payload['memory']));
          if (!p.memories.any((x) => x.id == m.id)) {
            p.memories.add(m);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.inspiration:
        final p = projectById(rec.projectId);
        if (p != null && payload['item'] != null) {
          final x = InspirationCard.fromJson(jMap(payload['item']));
          if (!p.inspirations.any((e) => e.id == x.id)) {
            p.inspirations.insert(0, x);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.character:
        final p = projectById(rec.projectId);
        if (p != null && payload['item'] != null) {
          final x = CharacterCard.fromJson(jMap(payload['item']));
          if (!p.characters.any((e) => e.id == x.id)) {
            p.characters.add(x);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.timelineEvent:
        final p = projectById(rec.projectId);
        if (p != null && payload['item'] != null) {
          final x = TimelineEvent.fromJson(jMap(payload['item']));
          if (!p.timeline.any((e) => e.id == x.id)) {
            p.timeline.add(x);
            p.updatedAt = DateTime.now();
            ok = true;
          }
        }
        break;
      case TrashKind.skill:
        if (payload['skill'] != null) {
          final s = Skill.fromJson(jMap(payload['skill']));
          s.builtIn = false;
          if (!data.skills.any((x) => x.id == s.id)) {
            data.skills.add(s);
            ok = true;
          }
        }
        break;
      case TrashKind.skillPreset:
        if (payload['preset'] != null) {
          final s = SkillPreset.fromJson(jMap(payload['preset']));
          s.builtIn = false;
          if (!data.skillPresets.any((x) => x.id == s.id)) {
            data.skillPresets.add(s);
            ok = true;
          }
        }
        break;
      case TrashKind.requirementTemplate:
        if (payload['template'] != null) {
          final t = RequirementTemplate.fromJson(jMap(payload['template']));
          t.builtIn = false;
          if (!data.requirementTemplates.any((x) => x.id == t.id)) {
            data.requirementTemplates.add(t);
            ok = true;
          }
        }
        break;
      case TrashKind.styleProfile:
        if (payload['style'] != null) {
          final s = StyleProfile.fromJson(jMap(payload['style']));
          s.builtIn = false;
          if (!data.styleProfiles.any((x) => x.id == s.id)) {
            data.styleProfiles.add(s);
            ok = true;
          }
        }
        break;
    }
    if (!ok) {
      toast('无法恢复：原文档可能已不存在');
      return;
    }
    data.trash.removeAt(idx);
    _changed();
    toast('已恢复${rec.kind.label}');
  }

  Future<void> restoreTrashBatch(List<String> ids) async {
    for (final id in ids) {
      await restoreTrash(id);
    }
  }

  void purgeTrash(String id) {
    data.trash.removeWhere((t) => t.id == id);
    _changed();
  }

  void emptyTrash() {
    data.trash.clear();
    _changed();
    toast('回收站已清空');
  }

  // -------------------------------------------------------------------------
  // 备份 / 导入 / 导出
  // -------------------------------------------------------------------------

  Uint8List exportProjectsZip(List<String> projectIds,
      {bool includeConfig = false}) {
    final list = <Project>[];
    for (final id in projectIds) {
      final p = projectById(id);
      if (p != null) list.add(p);
    }
    Map<String, dynamic>? cfg;
    if (includeConfig) {
      cfg = sanitizedConfig(
        providers: data.providers,
        models: data.models,
        routes: data.routes,
        skills: data.skills,
        skillPresets: data.skillPresets,
      );
    }
    return buildProjectBackupZip(list, config: cfg);
  }

  /// 完整备份：项目 + 全部设置/厂商/模型/路由/Skill/模板/风格/用量/日志/回收站
  /// + 明文 API Key（不加密）。导出文件含敏感凭据，由用户自行妥善保管。
  Uint8List exportFullBackupZip() {
    return buildFullBackupZip(
      dataJson: data.toJson(),
      apiKeys: Map<String, String>.of(_apiKeys),
    );
  }

  void _applyFullBackup(Map<String, dynamic> raw) {
    final oldProviderIds = data.providers.map((p) => p.id).toSet();
    // 替换项目
    data.projects = jList(raw['projects']).map(Project.fromJson).toList();
    if (raw['settings'] is Map) {
      data.settings = AppSettings.fromJson(jMap(raw['settings']));
    }
    if (raw['providers'] is List) {
      data.providers =
          jList(raw['providers']).map(ProviderConfig.fromJson).toList();
    }
    if (raw['models'] is List) {
      data.models = jList(raw['models']).map(ModelInfo.fromJson).toList();
    }
    if (raw['routes'] is List) {
      data.routes = jList(raw['routes']).map(TaskRoute.fromJson).toList();
    }
    if (raw['skills'] is List) {
      data.skills = jList(raw['skills']).map(Skill.fromJson).toList();
    }
    if (raw['skillPresets'] is List) {
      data.skillPresets =
          jList(raw['skillPresets']).map(SkillPreset.fromJson).toList();
    }
    if (raw['requirementTemplates'] is List) {
      data.requirementTemplates = jList(raw['requirementTemplates'])
          .map(RequirementTemplate.fromJson)
          .toList();
    }
    if (raw['styleProfiles'] is List) {
      data.styleProfiles =
          jList(raw['styleProfiles']).map(StyleProfile.fromJson).toList();
    }
    if (raw['usage'] is List) {
      data.usage = jList(raw['usage']).map(UsageRecord.fromJson).toList();
    }
    if (raw['logs'] is List) {
      data.logs = jList(raw['logs']).map(RequestLog.fromJson).toList();
    }
    if (raw['trash'] is List) {
      data.trash = jList(raw['trash']).map(TrashRecord.fromJson).toList();
    }
    if (raw['recentSkillIds'] is List) {
      data.recentSkillIds = jStrs(raw['recentSkillIds']);
    }
    // 还原 API Key（明文）
    _apiKeys.clear();
    final keys = jStrMap(raw['apiKeys']);
    final validIds = data.providers.map((p) => p.id).toSet();
    for (final e in keys.entries) {
      if (validIds.contains(e.key) && e.value.trim().isNotEmpty) {
        _apiKeys[e.key] = e.value.trim();
        _storeKeyAsync(e.key, e.value.trim());
      }
    }
    // 清理已不存在厂商的旧 Key
    for (final oldId in oldProviderIds) {
      if (!validIds.contains(oldId)) {
        _keyStore.delete(oldId).then((_) {}, onError: (Object _) {});
      }
    }
    connResults.clear();
    _ensureDefaults();
  }

  void importBackupBytes(Uint8List bytes) {
    try {
      final bundle = parseProjectBackupZip(bytes);
      if (bundle.full) {
        _applyFullBackup(bundle.raw);
        _changed();
        toast(
            '已从完整备份恢复全部数据：${data.projects.length} 个项目、${data.providers.length} 个厂商、${data.models.length} 个模型，API Key 已一并还原');
        return;
      }
      var count = 0;
      for (final p in bundle.projects) {
        final idx = data.projects.indexWhere((x) => x.id == p.id);
        if (idx >= 0) {
          data.projects[idx] = p;
        } else {
          data.projects.add(p);
        }
        count++;
      }
      final cfg = bundle.config;
      if (cfg != null) {
        final text = jsonEncode(cfg);
        // 仅在包含配置内容时导入
        if (cfg['providers'] is List) importConfigJson(text);
      }
      _changed();
      toast('已导入恢复 $count 个项目${cfg != null ? '（配置已合并，API Key 需重新填写）' : ''}');
    } catch (e) {
      toast('备份恢复失败：${e is FormatException ? e.message : '文件格式不正确'}');
    }
  }

  Uint8List exportReviewZip(String projectId) {
    final p = projectById(projectId);
    if (p == null) throw const FormatException('项目不存在');
    return buildReviewZip(p);
  }

  // -------------------------------------------------------------------------
  // 设置
  // -------------------------------------------------------------------------

  void updateSettings(AppSettings settings) {
    data.settings = settings;
    _changed();
  }

  Future<void> resetAll() async {
    for (final p in data.providers) {
      try {
        await _keyStore.delete(p.id);
      } catch (_) {}
    }
    _apiKeys.clear();
    connResults.clear();
    data = _seed();
    _ensureDefaults();
    queue.clear();
    _changed();
    toast('已清空本机全部数据（项目、配置、Key、用量）');
  }

  // -------------------------------------------------------------------------
  // 任务队列（串行执行、可取消、可重试）
  // -------------------------------------------------------------------------

  bool get hasActiveTasks => queue.any((j) => j.active);

  Future<T?> runTask<T>({
    required AiTask task,
    required String title,
    String projectId = '',
    String turnId = '',
    required Future<T> Function(CancelToken cancel) work,
  }) {
    final job = TaskQueueItem(
      id: newId('job'),
      task: task,
      title: title,
      projectId: projectId,
      turnId: turnId,
    );
    queue.insert(0, job);
    final completer = Completer<T?>();
    final token = CancelToken();
    _tokens[job.id] = token;
    notifyListeners();

    Future<void> execute(CancelToken tk) async {
      if (job.status == QueueStatus.cancelled) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      job.status = QueueStatus.running;
      job.error = '';
      job.errorKind = AiErrorKind.none;
      job.finishedAt = null;
      notifyListeners();
      try {
        final value = await work(tk);
        if (value is TaskSuspended) {
          job.status = QueueStatus.waitingInput;
          job.error = value.reason;
          job.finishedAt = null;
          notifyListeners();
          if (!completer.isCompleted) completer.complete(value);
          return;
        }
        job.status = QueueStatus.success;
        job.finishedAt = DateTime.now();
        notifyListeners();
        if (!completer.isCompleted) completer.complete(value);
      } on AiError catch (e) {
        if (e.kind == AiErrorKind.cancelled || tk.isCancelled) {
          job.status = QueueStatus.cancelled;
          job.error = '已取消';
        } else {
          job.status = QueueStatus.failed;
          job.error = e.message;
          job.errorKind = e.kind;
          toast('「$title」失败（${e.kind.label}）：${e.message}');
        }
        job.finishedAt = DateTime.now();
        notifyListeners();
        if (!completer.isCompleted) completer.complete(null);
      } catch (e) {
        if (tk.isCancelled) {
          job.status = QueueStatus.cancelled;
          job.error = '已取消';
        } else {
          job.status = QueueStatus.failed;
          job.error = e is FormatException ? e.message : '$e';
          job.errorKind = AiErrorKind.unknown;
          toast('「$title」失败：${job.error}');
        }
        job.finishedAt = DateTime.now();
        notifyListeners();
        if (!completer.isCompleted) completer.complete(null);
      } finally {
        if (identical(_tokens[job.id], tk)) _tokens.remove(job.id);
      }
    }

    _retryFns[job.id] = () {
      final nt = CancelToken();
      _tokens[job.id] = nt;
      job.status = QueueStatus.queued;
      job.error = '';
      job.errorKind = AiErrorKind.none;
      notifyListeners();
      _chain = _chain.then((_) => execute(nt));
    };
    _chain = _chain.then((_) => execute(token));
    return completer.future;
  }

  void cancelTask(String jobId) {
    final token = _tokens[jobId];
    token?.cancel();
    for (final job in queue) {
      if (job.id != jobId) continue;
      if (job.status == QueueStatus.queued) {
        job.status = QueueStatus.cancelled;
        job.error = '已取消';
        notifyListeners();
      } else if (job.status == QueueStatus.waitingInput) {
        // 取消等待：这一轮还没回答的问题标记为跳过，之后仍可重新提交回答继续。
        _skipQuestionsOfTurn(job.projectId, job.turnId);
        job.status = QueueStatus.cancelled;
        job.error = '已取消等待';
        notifyListeners();
      }
    }
  }

  void retryTask(String jobId) {
    final fn = _retryFns[jobId];
    if (fn == null) return;
    fn();
  }

  /// 恢复等待回答的挂起任务（提交答案后自动调用）。
  void resumeTask(String jobId) {
    retryTask(jobId);
  }

  void clearFinishedTasks() {
    queue.removeWhere(
        (j) => !j.active && j.status != QueueStatus.waitingInput);
    notifyListeners();
  }
}
