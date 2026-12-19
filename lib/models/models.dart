import 'dart:convert';
import 'dart:math';

// ---------------------------------------------------------------------------
// JSON 辅助
// ---------------------------------------------------------------------------

String jStr(dynamic v, [String fallback = '']) =>
    v == null ? fallback : v.toString();

int jInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v') ?? fallback;
}

double jDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v') ?? fallback;
}

bool jBool(dynamic v, [bool fallback = false]) =>
    v is bool ? v : fallback;

DateTime jDate(dynamic v) {
  if (v is DateTime) return v;
  return DateTime.tryParse('$v') ?? DateTime.now();
}

Map<String, dynamic> jMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> jList(dynamic v) => v is List
    ? v.map((e) => jMap(e)).toList()
    : <Map<String, dynamic>>[];

List<String> jStrs(dynamic v) =>
    v is List ? v.map((e) => '$e').toList() : <String>[];

Map<String, String> jStrMap(dynamic v) {
  if (v is Map) {
    return v.map((k, val) => MapEntry('$k', '$val'));
  }
  return <String, String>{};
}

String nowIso() => DateTime.now().toIso8601String();

final Random _idRandom = Random();

/// 轻量唯一 id（不依赖后端）。
String newId(String prefix) {
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final r = _idRandom.nextInt(1 << 30).toRadixString(36);
  return '$prefix-$t-$r';
}

T jEnum<T extends Enum>(List<T> values, dynamic v, T fallback) {
  if (v == null) return fallback;
  for (final e in values) {
    if (e.name == v) return e;
  }
  return fallback;
}

// ---------------------------------------------------------------------------
// 枚举
// ---------------------------------------------------------------------------

/// 写作流程阶段。
enum Stage { clarify, outline, body, review }

extension StageX on Stage {
  String get label => switch (this) {
        Stage.clarify => '审题',
        Stage.outline => '大纲',
        Stage.body => '正文',
        Stage.review => '精修',
      };
}

/// 正文块类型。
enum BlockType { paragraph, heading, quote, poem, list, table, image }

extension BlockTypeX on BlockType {
  String get label => switch (this) {
        BlockType.paragraph => '段落',
        BlockType.heading => '标题',
        BlockType.quote => '引用',
        BlockType.poem => '古诗',
        BlockType.list => '列表',
        BlockType.table => '表格',
        BlockType.image => '图片',
      };
}

/// 批注类型。
enum AnnotationType { suggestion, question, mustFix, doubt, materialRequest }

extension AnnotationTypeX on AnnotationType {
  String get label => switch (this) {
        AnnotationType.suggestion => '建议',
        AnnotationType.question => '问题',
        AnnotationType.mustFix => '必须改',
        AnnotationType.doubt => '疑问',
        AnnotationType.materialRequest => '素材请求',
      };
}

enum AnnotationStatus { open, resolved }

extension AnnotationStatusX on AnnotationStatus {
  String get label => switch (this) {
        AnnotationStatus.open => '未解决',
        AnnotationStatus.resolved => '已解决',
      };
}

/// 修改优先级。
enum Priority { must, should, optional }

extension PriorityX on Priority {
  String get label => switch (this) {
        Priority.must => '必须改',
        Priority.should => '建议改',
        Priority.optional => '可选',
      };

  int get rank => switch (this) {
        Priority.must => 0,
        Priority.should => 1,
        Priority.optional => 2,
      };
}

/// 修订提案的类型。
enum ProposalKind {
  rewrite,
  expand,
  shorten,
  addExample,
  addPoem,
  changeTone,
  addTransition,
  deleteBlock,
  refine,
  annotationFix,
  materialInsert,
  stylePolish,
  suggest,
}

extension ProposalKindX on ProposalKind {
  String get label => switch (this) {
        ProposalKind.rewrite => '改写',
        ProposalKind.expand => '扩写',
        ProposalKind.shorten => '缩写',
        ProposalKind.addExample => '加例子',
        ProposalKind.addPoem => '加古诗',
        ProposalKind.changeTone => '换语气',
        ProposalKind.addTransition => '加过渡',
        ProposalKind.deleteBlock => '删除块',
        ProposalKind.refine => '精修',
        ProposalKind.annotationFix => '批注整改',
        ProposalKind.materialInsert => '素材插入',
        ProposalKind.stylePolish => '去 AI 味',
        ProposalKind.suggest => '按建议修改',
      };
}

enum ProposalStatus { pending, accepted, rejected, partial, expired }

extension ProposalStatusX on ProposalStatus {
  String get label => switch (this) {
        ProposalStatus.pending => '待审阅',
        ProposalStatus.accepted => '已接受',
        ProposalStatus.rejected => '已拒绝',
        ProposalStatus.partial => '部分接受',
        ProposalStatus.expired => '已过期',
      };
}

enum HunkKind { insert, delete, replace }

enum HunkState { pending, accepted, rejected }

/// AI 任务类型，同时也作为按任务路由的键。
enum AiTask {
  clarify,
  outlineGenerate,
  outlineRevise,
  bodyDraft,
  blockRevise,
  refine,
  reviewPlan,
  annotationReply,
  gradeCheck,
  logicCheck,
  repetitionCheck,
  readerSim,
  radar,
  stylePolish,
  titleSummary,
  materialFit,
  suggestRevise,
  chat,
}

extension AiTaskX on AiTask {
  String get label => switch (this) {
        AiTask.clarify => '审题澄清',
        AiTask.outlineGenerate => '生成大纲',
        AiTask.outlineRevise => '大纲整改',
        AiTask.bodyDraft => '按大纲起草',
        AiTask.blockRevise => '正文改写',
        AiTask.refine => '精修',
        AiTask.reviewPlan => '修改计划',
        AiTask.annotationReply => '批注整改',
        AiTask.gradeCheck => '年级要求检查',
        AiTask.logicCheck => '逻辑论据检查',
        AiTask.repetitionCheck => '重复句式检查',
        AiTask.readerSim => '读者视角模拟',
        AiTask.radar => '评分雷达',
        AiTask.stylePolish => '去 AI 味',
        AiTask.titleSummary => '标题摘要',
        AiTask.materialFit => '素材适配',
        AiTask.suggestRevise => '按建议修改',
        AiTask.chat => 'AI 对话',
      };

  /// 自动路由（质量优先）时的模型偏好关键词。
  bool get prefersStrong => switch (this) {
        AiTask.clarify ||
        AiTask.outlineGenerate ||
        AiTask.outlineRevise ||
        AiTask.bodyDraft ||
        AiTask.refine ||
        AiTask.reviewPlan ||
        AiTask.readerSim ||
        AiTask.radar ||
        AiTask.stylePolish ||
        AiTask.suggestRevise ||
        AiTask.chat =>
          true,
        _ => false,
      };
}

/// AI 错误分类。
enum AiErrorKind {
  none,
  noProvider,
  auth,
  network,
  modelNotFound,
  rateLimit,
  insufficientQuota,
  timeout,
  cancelled,
  invalidOutput,
  server,
  unknown,
}

extension AiErrorKindX on AiErrorKind {
  String get label => switch (this) {
        AiErrorKind.none => '正常',
        AiErrorKind.noProvider => '未配置模型',
        AiErrorKind.auth => '鉴权失败',
        AiErrorKind.network => '网络失败',
        AiErrorKind.modelNotFound => '模型不存在',
        AiErrorKind.rateLimit => '限流',
        AiErrorKind.insufficientQuota => '余额不足',
        AiErrorKind.timeout => '超时',
        AiErrorKind.cancelled => '已取消',
        AiErrorKind.invalidOutput => '输出格式不合格',
        AiErrorKind.server => '服务端错误',
        AiErrorKind.unknown => '未知错误',
      };

  bool get retryable => switch (this) {
        AiErrorKind.network ||
        AiErrorKind.timeout ||
        AiErrorKind.rateLimit ||
        AiErrorKind.server ||
        AiErrorKind.invalidOutput =>
          true,
        _ => false,
      };
}

/// 回收站对象类型。
enum TrashKind {
  document,
  chapter,
  outlineItem,
  block,
  annotation,
  proposal,
  material,
  snapshot,
  skill,
  skillPreset,
  requirementTemplate,
  planItem,
  memory,
  inspiration,
  character,
  timelineEvent,
  styleProfile,
}

extension TrashKindX on TrashKind {
  String get label => switch (this) {
        TrashKind.document => '文档',
        TrashKind.chapter => '章节',
        TrashKind.outlineItem => '大纲项',
        TrashKind.block => '正文块',
        TrashKind.annotation => '批注',
        TrashKind.proposal => '提案',
        TrashKind.material => '素材',
        TrashKind.snapshot => '快照',
        TrashKind.skill => 'Skill',
        TrashKind.skillPreset => 'Skill 组合',
        TrashKind.requirementTemplate => '要求模板',
        TrashKind.planItem => '待办',
        TrashKind.memory => '摘要',
        TrashKind.inspiration => '灵感卡',
        TrashKind.character => '人物卡',
        TrashKind.timelineEvent => '时间线事件',
        TrashKind.styleProfile => '风格档案',
      };
}

// ---------------------------------------------------------------------------
// 写作要求 / 模板
// ---------------------------------------------------------------------------

class WritingRequirement {
  String grade;
  String genre;
  int wordCount;
  String topic;
  String requirements;

  WritingRequirement({
    this.grade = '初一',
    this.genre = '记叙文',
    this.wordCount = 600,
    this.topic = '',
    this.requirements = '',
  });

  factory WritingRequirement.fromJson(Map<String, dynamic> j) =>
      WritingRequirement(
        grade: jStr(j['grade'], '初一'),
        genre: jStr(j['genre'], '记叙文'),
        wordCount: jInt(j['wordCount'], 600),
        topic: jStr(j['topic']),
        requirements: jStr(j['requirements']),
      );

  Map<String, dynamic> toJson() => {
        'grade': grade,
        'genre': genre,
        'wordCount': wordCount,
        'topic': topic,
        'requirements': requirements,
      };

  WritingRequirement copy() => WritingRequirement.fromJson(toJson());
}

class RequirementTemplate {
  String id;
  String name;
  WritingRequirement requirement;
  bool builtIn;

  RequirementTemplate({
    required this.id,
    required this.name,
    required this.requirement,
    this.builtIn = false,
  });

  factory RequirementTemplate.fromJson(Map<String, dynamic> j) =>
      RequirementTemplate(
        id: jStr(j['id']),
        name: jStr(j['name']),
        requirement: WritingRequirement.fromJson(jMap(j['requirement'])),
        builtIn: jBool(j['builtIn']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'requirement': requirement.toJson(),
        'builtIn': builtIn,
      };
}

// ---------------------------------------------------------------------------
// Skill
// ---------------------------------------------------------------------------

class SkillParams {
  String scope;
  String tone;
  int length;
  bool propose;
  bool lockBlocks;

  /// 深度思考模式与模型覆盖（'auto'/'': 按任务路由自动选）。
  bool deepThink;
  String modelKey;

  SkillParams({
    this.scope = '选中块',
    this.tone = '保持原风格',
    this.length = 0,
    this.propose = true,
    this.lockBlocks = false,
    this.deepThink = false,
    this.modelKey = '',
  });

  factory SkillParams.fromJson(Map<String, dynamic> j) => SkillParams(
        scope: jStr(j['scope'], '选中块'),
        tone: jStr(j['tone'], '保持原风格'),
        length: jInt(j['length'], 0),
        propose: jBool(j['propose'], true),
        lockBlocks: jBool(j['lockBlocks'], false),
        deepThink: jBool(j['deepThink']),
        modelKey: jStr(j['modelKey']),
      );

  Map<String, dynamic> toJson() => {
        'scope': scope,
        'tone': tone,
        'length': length,
        'propose': propose,
        'lockBlocks': lockBlocks,
        'deepThink': deepThink,
        'modelKey': modelKey,
      };

  SkillParams copy() => SkillParams.fromJson(toJson());
}

class Skill {
  String id;
  String name;
  String stage; // clarify | outline | body | review | any
  String description;
  String inputScope;
  String outputFormat;
  bool producesProposal;
  String permission; // suggest | proposal | writeMaterial
  SkillParams defaultParams;
  bool builtIn;

  Skill({
    required this.id,
    required this.name,
    this.stage = 'body',
    this.description = '',
    this.inputScope = '当前块',
    this.outputFormat = '修订提案',
    this.producesProposal = true,
    this.permission = 'proposal',
    SkillParams? defaultParams,
    this.builtIn = false,
  }) : defaultParams = defaultParams ?? SkillParams();

  factory Skill.fromJson(Map<String, dynamic> j) => Skill(
        id: jStr(j['id']),
        name: jStr(j['name']),
        stage: jStr(j['stage'], 'body'),
        description: jStr(j['description']),
        inputScope: jStr(j['inputScope'], '当前块'),
        outputFormat: jStr(j['outputFormat'], '修订提案'),
        producesProposal: jBool(j['producesProposal'], true),
        permission: jStr(j['permission'], 'proposal'),
        defaultParams: SkillParams.fromJson(jMap(j['defaultParams'])),
        builtIn: jBool(j['builtIn']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'stage': stage,
        'description': description,
        'inputScope': inputScope,
        'outputFormat': outputFormat,
        'producesProposal': producesProposal,
        'permission': permission,
        'defaultParams': defaultParams.toJson(),
        'builtIn': builtIn,
      };
}

String skillStageLabel(String stage) => switch (stage) {
      'clarify' => '审题',
      'outline' => '大纲',
      'body' => '正文',
      'review' => '审阅精修',
      'any' => '通用',
      _ => stage,
    };

String skillPermissionLabel(String p) => switch (p) {
      'suggest' => '只给建议',
      'proposal' => '产生提案',
      'writeMaterial' => '可写素材',
      _ => p,
    };

class SkillPreset {
  String id;
  String name;
  List<String> skillIds;
  bool builtIn;

  SkillPreset({
    required this.id,
    required this.name,
    List<String>? skillIds,
    this.builtIn = false,
  }) : skillIds = skillIds ?? [];

  factory SkillPreset.fromJson(Map<String, dynamic> j) => SkillPreset(
        id: jStr(j['id']),
        name: jStr(j['name']),
        skillIds: jStrs(j['skillIds']),
        builtIn: jBool(j['builtIn']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'skillIds': skillIds,
        'builtIn': builtIn,
      };
}

// ---------------------------------------------------------------------------
// 大纲 / 章节 / 正文块
// ---------------------------------------------------------------------------

class OutlineItem {
  String id;
  String text;
  bool checked;
  int order;
  String note;
  int estimatedWords;
  bool aiChanged;
  bool edited;
  String parentId;

  OutlineItem({
    required this.id,
    required this.text,
    this.checked = true,
    this.order = 0,
    this.note = '',
    this.estimatedWords = 0,
    this.aiChanged = false,
    this.edited = false,
    this.parentId = '',
  });

  factory OutlineItem.fromJson(Map<String, dynamic> j) => OutlineItem(
        id: jStr(j['id']),
        text: jStr(j['text']),
        checked: jBool(j['checked'], true),
        order: jInt(j['order']),
        note: jStr(j['note']),
        estimatedWords: jInt(j['estimatedWords']),
        aiChanged: jBool(j['aiChanged']),
        edited: jBool(j['edited']),
        parentId: jStr(j['parentId']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'checked': checked,
        'order': order,
        'note': note,
        'estimatedWords': estimatedWords,
        'aiChanged': aiChanged,
        'edited': edited,
        'parentId': parentId,
      };

  OutlineItem copy() => OutlineItem.fromJson(toJson());
}

class Chapter {
  String id;
  String title;
  int order;

  Chapter({required this.id, required this.title, this.order = 0});

  factory Chapter.fromJson(Map<String, dynamic> j) => Chapter(
        id: jStr(j['id']),
        title: jStr(j['title']),
        order: jInt(j['order']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'order': order,
      };

  Chapter copy() => Chapter.fromJson(toJson());
}

class Block {
  String id;
  String chapterId;
  BlockType type;
  String text;
  int order;
  bool isLocked;
  String tag;
  String source; // manual | ai | material | import
  bool verified;
  String imagePath;
  DateTime createdAt;
  DateTime updatedAt;

  Block({
    required this.id,
    this.chapterId = '',
    this.type = BlockType.paragraph,
    this.text = '',
    this.order = 0,
    this.isLocked = false,
    this.tag = '',
    this.source = 'manual',
    this.verified = true,
    this.imagePath = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Block.fromJson(Map<String, dynamic> j) => Block(
        id: jStr(j['id']),
        chapterId: jStr(j['chapterId']),
        type: jEnum(BlockType.values, j['type'], BlockType.paragraph),
        text: jStr(j['text']),
        order: jInt(j['order']),
        isLocked: jBool(j['isLocked']),
        tag: jStr(j['tag']),
        source: jStr(j['source'], 'manual'),
        verified: jBool(j['verified'], true),
        imagePath: jStr(j['imagePath']),
        createdAt: jDate(j['createdAt']),
        updatedAt: jDate(j['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'chapterId': chapterId,
        'type': type.name,
        'text': text,
        'order': order,
        'isLocked': isLocked,
        'tag': tag,
        'source': source,
        'verified': verified,
        'imagePath': imagePath,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  Block copy() => Block.fromJson(toJson());
}

/// 送 AI 时的上下文可见范围。
class ContextScope {
  String mode; // selected | chapter | full
  List<String> blockIds;
  String chapterId;
  List<String> materialIds;
  bool includeMemory;

  ContextScope({
    this.mode = 'full',
    List<String>? blockIds,
    this.chapterId = '',
    List<String>? materialIds,
    this.includeMemory = true,
  })  : blockIds = blockIds ?? [],
        materialIds = materialIds ?? [];

  factory ContextScope.fromJson(Map<String, dynamic> j) => ContextScope(
        mode: jStr(j['mode'], 'full'),
        blockIds: jStrs(j['blockIds']),
        chapterId: jStr(j['chapterId']),
        materialIds: jStrs(j['materialIds']),
        includeMemory: jBool(j['includeMemory'], true),
      );

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'blockIds': blockIds,
        'chapterId': chapterId,
        'materialIds': materialIds,
        'includeMemory': includeMemory,
      };

  ContextScope copy() => ContextScope.fromJson(toJson());
}

// ---------------------------------------------------------------------------
// 批注 / 提案 / 快照
// ---------------------------------------------------------------------------

class AnnotationReply {
  String id;
  String author; // user | ai
  String text;
  DateTime createdAt;

  AnnotationReply({
    required this.id,
    this.author = 'user',
    required this.text,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory AnnotationReply.fromJson(Map<String, dynamic> j) => AnnotationReply(
        id: jStr(j['id']),
        author: jStr(j['author'], 'user'),
        text: jStr(j['text']),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'author': author,
        'text': text,
        'createdAt': createdAt.toIso8601String(),
      };
}

class Annotation {
  String id;
  String targetType; // block | outline
  String targetId;
  String quote;
  String content;
  AnnotationType type;
  AnnotationStatus status;
  String author; // user | ai
  DateTime createdAt;
  List<AnnotationReply> replies;

  Annotation({
    required this.id,
    this.targetType = 'block',
    required this.targetId,
    this.quote = '',
    required this.content,
    this.type = AnnotationType.suggestion,
    this.status = AnnotationStatus.open,
    this.author = 'user',
    DateTime? createdAt,
    List<AnnotationReply>? replies,
  })  : createdAt = createdAt ?? DateTime.now(),
        replies = replies ?? [];

  factory Annotation.fromJson(Map<String, dynamic> j) => Annotation(
        id: jStr(j['id']),
        targetType: jStr(j['targetType'], 'block'),
        targetId: jStr(j['targetId']),
        quote: jStr(j['quote']),
        content: jStr(j['content']),
        type: jEnum(AnnotationType.values, j['type'], AnnotationType.suggestion),
        status: jEnum(AnnotationStatus.values, j['status'], AnnotationStatus.open),
        author: jStr(j['author'], 'user'),
        createdAt: jDate(j['createdAt']),
        replies: jList(j['replies'])
            .map(AnnotationReply.fromJson)
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'targetType': targetType,
        'targetId': targetId,
        'quote': quote,
        'content': content,
        'type': type.name,
        'status': status.name,
        'author': author,
        'createdAt': createdAt.toIso8601String(),
        'replies': replies.map((e) => e.toJson()).toList(),
      };

  Annotation copy() => Annotation.fromJson(toJson());
}

class ChangeHunk {
  String id;
  HunkKind kind;
  String originalText;
  String revisedText;
  int start;
  int end;
  HunkState state;

  ChangeHunk({
    required this.id,
    required this.kind,
    required this.originalText,
    required this.revisedText,
    required this.start,
    required this.end,
    this.state = HunkState.pending,
  });

  factory ChangeHunk.fromJson(Map<String, dynamic> j) => ChangeHunk(
        id: jStr(j['id']),
        kind: jEnum(HunkKind.values, j['kind'], HunkKind.replace),
        originalText: jStr(j['originalText']),
        revisedText: jStr(j['revisedText']),
        start: jInt(j['start']),
        end: jInt(j['end']),
        state: jEnum(HunkState.values, j['state'], HunkState.pending),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'originalText': originalText,
        'revisedText': revisedText,
        'start': start,
        'end': end,
        'state': state.name,
      };

  ChangeHunk copy() => ChangeHunk.fromJson(toJson());
}

class RevisionProposal {
  String id;
  ProposalKind kind;
  String targetBlockId;
  String title;
  String reason;
  double confidence;
  DateTime createdAt;
  ProposalStatus status;
  String originalText;
  String revisedText;
  List<ChangeHunk> hunks;
  String annotationId;
  int tokens;
  double costUsd;
  String snapshotId;
  bool aiFlavor;
  bool lockOnAccept;

  RevisionProposal({
    required this.id,
    required this.kind,
    required this.targetBlockId,
    this.title = '',
    this.reason = '',
    this.confidence = 0.8,
    DateTime? createdAt,
    this.status = ProposalStatus.pending,
    this.originalText = '',
    this.revisedText = '',
    List<ChangeHunk>? hunks,
    this.annotationId = '',
    this.tokens = 0,
    this.costUsd = 0,
    this.snapshotId = '',
    this.aiFlavor = false,
    this.lockOnAccept = false,
  })  : createdAt = createdAt ?? DateTime.now(),
        hunks = hunks ?? [];

  factory RevisionProposal.fromJson(Map<String, dynamic> j) => RevisionProposal(
        id: jStr(j['id']),
        kind: jEnum(ProposalKind.values, j['kind'], ProposalKind.rewrite),
        targetBlockId: jStr(j['targetBlockId']),
        title: jStr(j['title']),
        reason: jStr(j['reason']),
        confidence: jDouble(j['confidence'], 0.8),
        createdAt: jDate(j['createdAt']),
        status: jEnum(ProposalStatus.values, j['status'], ProposalStatus.pending),
        originalText: jStr(j['originalText']),
        revisedText: jStr(j['revisedText']),
        hunks: jList(j['hunks']).map(ChangeHunk.fromJson).toList(),
        annotationId: jStr(j['annotationId']),
        tokens: jInt(j['tokens']),
        costUsd: jDouble(j['costUsd']),
        snapshotId: jStr(j['snapshotId']),
        aiFlavor: jBool(j['aiFlavor']),
        lockOnAccept: jBool(j['lockOnAccept']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'targetBlockId': targetBlockId,
        'title': title,
        'reason': reason,
        'confidence': confidence,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'originalText': originalText,
        'revisedText': revisedText,
        'hunks': hunks.map((e) => e.toJson()).toList(),
        'annotationId': annotationId,
        'tokens': tokens,
        'costUsd': costUsd,
        'snapshotId': snapshotId,
        'aiFlavor': aiFlavor,
        'lockOnAccept': lockOnAccept,
      };

  RevisionProposal copy() => RevisionProposal.fromJson(toJson());
}

/// 快照中保存的文档内容。
class DocSnapshot {
  List<Chapter> chapters;
  List<Block> blocks;
  List<OutlineItem> outline;
  List<Annotation> annotations;

  DocSnapshot({
    List<Chapter>? chapters,
    List<Block>? blocks,
    List<OutlineItem>? outline,
    List<Annotation>? annotations,
  })  : chapters = chapters ?? [],
        blocks = blocks ?? [],
        outline = outline ?? [],
        annotations = annotations ?? [];

  factory DocSnapshot.fromJson(Map<String, dynamic> j) => DocSnapshot(
        chapters: jList(j['chapters']).map(Chapter.fromJson).toList(),
        blocks: jList(j['blocks']).map(Block.fromJson).toList(),
        outline: jList(j['outline']).map(OutlineItem.fromJson).toList(),
        annotations: jList(j['annotations']).map(Annotation.fromJson).toList(),
      );

  Map<String, dynamic> toJson() => {
        'chapters': chapters.map((e) => e.toJson()).toList(),
        'blocks': blocks.map((e) => e.toJson()).toList(),
        'outline': outline.map((e) => e.toJson()).toList(),
        'annotations': annotations.map((e) => e.toJson()).toList(),
      };
}

class RevisionSnapshot {
  String id;
  String title;
  String note;
  DateTime createdAt;
  String trigger; // manual | beforeAccept | beforeAi | beforeRefine
  DocSnapshot doc;

  RevisionSnapshot({
    required this.id,
    required this.title,
    this.note = '',
    DateTime? createdAt,
    this.trigger = 'manual',
    required this.doc,
  }) : createdAt = createdAt ?? DateTime.now();

  factory RevisionSnapshot.fromJson(Map<String, dynamic> j) => RevisionSnapshot(
        id: jStr(j['id']),
        title: jStr(j['title']),
        note: jStr(j['note']),
        createdAt: jDate(j['createdAt']),
        trigger: jStr(j['trigger'], 'manual'),
        doc: DocSnapshot.fromJson(jMap(j['doc'])),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'trigger': trigger,
        'doc': doc.toJson(),
      };

  RevisionSnapshot copy() => RevisionSnapshot.fromJson(toJson());
}

// ---------------------------------------------------------------------------
// 回收站
// ---------------------------------------------------------------------------

class TrashRecord {
  String id;
  TrashKind kind;
  String title;
  String projectId;
  String projectTitle;
  Map<String, dynamic> payload;
  DateTime deletedAt;
  String note;

  TrashRecord({
    required this.id,
    required this.kind,
    required this.title,
    this.projectId = '',
    this.projectTitle = '',
    Map<String, dynamic>? payload,
    DateTime? deletedAt,
    this.note = '',
  })  : payload = payload ?? <String, dynamic>{},
        deletedAt = deletedAt ?? DateTime.now();

  factory TrashRecord.fromJson(Map<String, dynamic> j) => TrashRecord(
        id: jStr(j['id']),
        kind: jEnum(TrashKind.values, j['kind'], TrashKind.block),
        title: jStr(j['title']),
        projectId: jStr(j['projectId']),
        projectTitle: jStr(j['projectTitle']),
        payload: jMap(j['payload']),
        deletedAt: jDate(j['deletedAt']),
        note: jStr(j['note']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'projectId': projectId,
        'projectTitle': projectTitle,
        'payload': payload,
        'deletedAt': deletedAt.toIso8601String(),
        'note': note,
      };
}

// ---------------------------------------------------------------------------
// 素材 / 引用 / 记忆 / 计划 / 卡片
// ---------------------------------------------------------------------------

class MaterialItem {
  String id;
  String category; // poem | quote | case | data | image
  String title;
  String content;
  String source;
  String note;
  bool verified;
  DateTime createdAt;

  MaterialItem({
    required this.id,
    this.category = 'case',
    required this.title,
    this.content = '',
    this.source = '',
    this.note = '',
    this.verified = true,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory MaterialItem.fromJson(Map<String, dynamic> j) => MaterialItem(
        id: jStr(j['id']),
        category: jStr(j['category'], 'case'),
        title: jStr(j['title']),
        content: jStr(j['content']),
        source: jStr(j['source']),
        note: jStr(j['note']),
        verified: jBool(j['verified'], true),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'title': title,
        'content': content,
        'source': source,
        'note': note,
        'verified': verified,
        'createdAt': createdAt.toIso8601String(),
      };

  MaterialItem copy() => MaterialItem.fromJson(toJson());
}

String materialCategoryLabel(String c) => switch (c) {
      'poem' => '古诗',
      'quote' => '名言',
      'case' => '案例',
      'data' => '数据',
      'image' => '图片',
      _ => c,
    };

class Citation {
  String id;
  String blockId;
  String materialId;
  String title;
  String source;
  String status; // pending | verified
  DateTime createdAt;

  Citation({
    required this.id,
    required this.blockId,
    this.materialId = '',
    required this.title,
    this.source = '',
    this.status = 'pending',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory Citation.fromJson(Map<String, dynamic> j) => Citation(
        id: jStr(j['id']),
        blockId: jStr(j['blockId']),
        materialId: jStr(j['materialId']),
        title: jStr(j['title']),
        source: jStr(j['source']),
        status: jStr(j['status'], 'pending'),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'blockId': blockId,
        'materialId': materialId,
        'title': title,
        'source': source,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
      };

  Citation copy() => Citation.fromJson(toJson());
}

class MemorySummary {
  String id;
  String kind; // chapter | character | argument
  String title;
  String content;
  String targetId;
  bool auto;
  DateTime updatedAt;

  MemorySummary({
    required this.id,
    this.kind = 'chapter',
    required this.title,
    required this.content,
    this.targetId = '',
    this.auto = true,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  factory MemorySummary.fromJson(Map<String, dynamic> j) => MemorySummary(
        id: jStr(j['id']),
        kind: jStr(j['kind'], 'chapter'),
        title: jStr(j['title']),
        content: jStr(j['content']),
        targetId: jStr(j['targetId']),
        auto: jBool(j['auto'], true),
        updatedAt: jDate(j['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'content': content,
        'targetId': targetId,
        'auto': auto,
        'updatedAt': updatedAt.toIso8601String(),
      };

  MemorySummary copy() => MemorySummary.fromJson(toJson());
}

class PlanItem {
  String id;
  Priority priority;
  String text;
  String blockId;
  bool done;
  DateTime createdAt;
  String source; // ai | user | annotation
  String annotationId;

  PlanItem({
    required this.id,
    this.priority = Priority.should,
    required this.text,
    this.blockId = '',
    this.done = false,
    DateTime? createdAt,
    this.source = 'ai',
    this.annotationId = '',
  }) : createdAt = createdAt ?? DateTime.now();

  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(
        id: jStr(j['id']),
        priority: jEnum(Priority.values, j['priority'], Priority.should),
        text: jStr(j['text']),
        blockId: jStr(j['blockId']),
        done: jBool(j['done']),
        createdAt: jDate(j['createdAt']),
        source: jStr(j['source'], 'ai'),
        annotationId: jStr(j['annotationId']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'priority': priority.name,
        'text': text,
        'blockId': blockId,
        'done': done,
        'createdAt': createdAt.toIso8601String(),
        'source': source,
        'annotationId': annotationId,
      };

  PlanItem copy() => PlanItem.fromJson(toJson());
}

class InspirationCard {
  String id;
  String text;
  DateTime createdAt;
  bool used;

  InspirationCard({
    required this.id,
    required this.text,
    DateTime? createdAt,
    this.used = false,
  }) : createdAt = createdAt ?? DateTime.now();

  factory InspirationCard.fromJson(Map<String, dynamic> j) => InspirationCard(
        id: jStr(j['id']),
        text: jStr(j['text']),
        createdAt: jDate(j['createdAt']),
        used: jBool(j['used']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'createdAt': createdAt.toIso8601String(),
        'used': used,
      };
}

class CharacterCard {
  String id;
  String name;
  String role;
  String traits;
  String description;
  DateTime createdAt;

  CharacterCard({
    required this.id,
    required this.name,
    this.role = '',
    this.traits = '',
    this.description = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory CharacterCard.fromJson(Map<String, dynamic> j) => CharacterCard(
        id: jStr(j['id']),
        name: jStr(j['name']),
        role: jStr(j['role']),
        traits: jStr(j['traits']),
        description: jStr(j['description']),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'traits': traits,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
      };

  CharacterCard copy() => CharacterCard.fromJson(toJson());
}

class TimelineEvent {
  String id;
  String time;
  String title;
  String description;
  DateTime createdAt;

  TimelineEvent({
    required this.id,
    this.time = '',
    required this.title,
    this.description = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory TimelineEvent.fromJson(Map<String, dynamic> j) => TimelineEvent(
        id: jStr(j['id']),
        time: jStr(j['time']),
        title: jStr(j['title']),
        description: jStr(j['description']),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'title': title,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
      };

  TimelineEvent copy() => TimelineEvent.fromJson(toJson());
}

class StyleProfile {
  String id;
  String name;
  String sample;
  List<String> features;
  DateTime createdAt;
  bool builtIn;

  StyleProfile({
    required this.id,
    required this.name,
    this.sample = '',
    List<String>? features,
    DateTime? createdAt,
    this.builtIn = false,
  })  : features = features ?? [],
        createdAt = createdAt ?? DateTime.now();

  factory StyleProfile.fromJson(Map<String, dynamic> j) => StyleProfile(
        id: jStr(j['id']),
        name: jStr(j['name']),
        sample: jStr(j['sample']),
        features: jStrs(j['features']),
        createdAt: jDate(j['createdAt']),
        builtIn: jBool(j['builtIn']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sample': sample,
        'features': features,
        'createdAt': createdAt.toIso8601String(),
        'builtIn': builtIn,
      };
}

// ---------------------------------------------------------------------------
// 检查 / 评分 / 读者反馈
// ---------------------------------------------------------------------------

class CheckIssue {
  String id;
  Priority severity;
  String category;
  String message;
  String blockId;
  int start; // -1 表示无行内位置
  int end;
  String suggestion;
  String source; // local | ai
  DateTime createdAt;

  CheckIssue({
    required this.id,
    this.severity = Priority.should,
    this.category = '格式',
    required this.message,
    this.blockId = '',
    this.start = -1,
    this.end = -1,
    this.suggestion = '',
    this.source = 'local',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory CheckIssue.fromJson(Map<String, dynamic> j) => CheckIssue(
        id: jStr(j['id']),
        severity: jEnum(Priority.values, j['severity'], Priority.should),
        category: jStr(j['category'], '格式'),
        message: jStr(j['message']),
        blockId: jStr(j['blockId']),
        start: jInt(j['start'], -1),
        end: jInt(j['end'], -1),
        suggestion: jStr(j['suggestion']),
        source: jStr(j['source'], 'local'),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'severity': severity.name,
        'category': category,
        'message': message,
        'blockId': blockId,
        'start': start,
        'end': end,
        'suggestion': suggestion,
        'source': source,
        'createdAt': createdAt.toIso8601String(),
      };

  CheckIssue copy() => CheckIssue.fromJson(toJson());
}

class ChecklistItem {
  String id;
  String category;
  String label;
  bool passed;
  String detail;

  ChecklistItem({
    required this.id,
    this.category = '要求',
    required this.label,
    this.passed = false,
    this.detail = '',
  });

  factory ChecklistItem.fromJson(Map<String, dynamic> j) => ChecklistItem(
        id: jStr(j['id']),
        category: jStr(j['category'], '要求'),
        label: jStr(j['label']),
        passed: jBool(j['passed']),
        detail: jStr(j['detail']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'label': label,
        'passed': passed,
        'detail': detail,
      };
}


// ---------------------------------------------------------------------------
// 文档操作台：模式 / 工具调用 / 问题卡 / 批阅请求
// ---------------------------------------------------------------------------

/// 对话模式：聊天只聊不改；建议只在必要时提提案；编辑按指令改当前范围；批阅主动找问题。
enum ChatMode { chat, suggest, edit, review }

ChatMode chatModeParse(String s) {
  for (final m in ChatMode.values) {
    if (m.name == s) return m;
  }
  return ChatMode.edit;
}

extension ChatModeX on ChatMode {
  String get label => switch (this) {
        ChatMode.chat => '聊天',
        ChatMode.suggest => '建议',
        ChatMode.edit => '编辑',
        ChatMode.review => '批阅',
      };
  String get hint => switch (this) {
        ChatMode.chat => '只聊写法，绝不修改正文',
        ChatMode.suggest => 'AI 先给意见，只在确实需要时对相关块生成提案',
        ChatMode.edit => 'AI 按你的话修改当前范围，生成提案等你接受',
        ChatMode.review => 'AI 主动批阅，问题进入待批阅队列',
      };
}

/// 主动程度：安静只应答；正常明显问题才主动；积极常提建议进队列。
enum Proactivity { quiet, normal, active }

Proactivity proactivityParse(String s) {
  for (final v in Proactivity.values) {
    if (v.name == s) return v;
  }
  return Proactivity.normal;
}

extension ProactivityX on Proactivity {
  String get label => switch (this) {
        Proactivity.quiet => '安静',
        Proactivity.normal => '正常',
        Proactivity.active => '积极',
      };
  String get hint => switch (this) {
        Proactivity.quiet => '只回答你问的，不主动提问也不主动批阅',
        Proactivity.normal => '只在发现明显问题（错别字、待核实引用）时主动提批阅',
        Proactivity.active => '经常主动找问题、问问题，结果都放进待处理队列，不打断你',
      };
}

String msgStatusLabel(String s) => switch (s) {
      'sending' => '发送中',
      'streaming' => '生成中',
      'cancelled' => '已取消',
      'error' => '失败',
      _ => '完成',
    };

String questionKindLabel(String k) => switch (k) {
      'single' => '单选',
      'multi' => '多选',
      'fill' => '填空',
      'confirm' => '确认',
      'material' => '素材选择',
      _ => '问题',
    };

String reviewTypeLabel(String t) => switch (t) {
      'typo' => '错别字',
      'logic' => '逻辑',
      'citation' => '引用',
      'tone' => '口吻',
      _ => '其他',
    };

String reviewStatusLabel(String s) => switch (s) {
      'accepted' => '已接受',
      'rejected' => '已拒绝',
      _ => '待批阅',
    };

/// 一次工具调用的可见记录（只用于展示，不写进 AI 人格提示词）。
class ToolCall {
  String id;
  String name;
  String status; // running | success | failed | skipped
  String summary;
  String detail;
  String error;

  ToolCall({
    required this.id,
    required this.name,
    this.status = 'running',
    this.summary = '',
    this.detail = '',
    this.error = '',
  });

  factory ToolCall.fromJson(Map<String, dynamic> j) => ToolCall(
        id: jStr(j['id']),
        name: jStr(j['name']),
        status: jStr(j['status'], 'success'),
        summary: jStr(j['summary']),
        detail: jStr(j['detail']),
        error: jStr(j['error']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'status': status,
        'summary': summary,
        'detail': detail,
        'error': error,
      };

  ToolCall copy() => ToolCall.fromJson(toJson());
}

/// AI 抛给用户的问题卡（单选 / 多选 / 填空 / 确认 / 素材选择）。
class AiQuestion {
  String id;
  String turnId; // 所属用户消息 id（提交答案后据此恢复挂起任务）
  String messageId; // 提出问题的 AI 消息 id
  String prompt;
  String kind;
  List<String> options;
  bool allowCustom;
  List<String> answer;
  String status; // pending | answered | skipped
  DateTime createdAt;

  AiQuestion({
    required this.id,
    required this.turnId,
    this.messageId = '',
    required this.prompt,
    this.kind = 'single',
    List<String>? options,
    this.allowCustom = false,
    List<String>? answer,
    this.status = 'pending',
    DateTime? createdAt,
  })  : options = options ?? [],
        answer = answer ?? [],
        createdAt = createdAt ?? DateTime.now();

  factory AiQuestion.fromJson(Map<String, dynamic> j) => AiQuestion(
        id: jStr(j['id']),
        turnId: jStr(j['turnId']),
        messageId: jStr(j['messageId']),
        prompt: jStr(j['prompt']),
        kind: jStr(j['kind'], 'single'),
        options: jStrs(j['options']),
        allowCustom: jBool(j['allowCustom']),
        answer: jStrs(j['answer']),
        status: jStr(j['status'], 'pending'),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'turnId': turnId,
        'messageId': messageId,
        'prompt': prompt,
        'kind': kind,
        'options': options,
        'allowCustom': allowCustom,
        'answer': answer,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
      };

  String get answerText => answer.where((e) => e.trim().isNotEmpty).join('；');
}

/// 批阅请求卡（错别字 / 逻辑 / 引用 / 口吻 / 其他），未处理时留在待批阅队列。
class ReviewRequest {
  String id;
  String blockId;
  String type; // typo | logic | citation | tone | other
  String issue;
  String quote; // 要替换的原文片段（可用时）
  String replacement; // 替换为（可空：仅标记已处理）
  int start; // -1 表示无精确位置
  int end;
  String reason;
  String citationId;
  String status; // pending | accepted | rejected
  String source; // local | ai
  String turnId;
  DateTime createdAt;

  ReviewRequest({
    required this.id,
    this.blockId = '',
    this.type = 'other',
    required this.issue,
    this.quote = '',
    this.replacement = '',
    this.start = -1,
    this.end = -1,
    this.reason = '',
    this.citationId = '',
    this.status = 'pending',
    this.source = 'local',
    this.turnId = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory ReviewRequest.fromJson(Map<String, dynamic> j) => ReviewRequest(
        id: jStr(j['id']),
        blockId: jStr(j['blockId']),
        type: jStr(j['type'], 'other'),
        issue: jStr(j['issue']),
        quote: jStr(j['quote']),
        replacement: jStr(j['replacement']),
        start: jInt(j['start'], -1),
        end: jInt(j['end'], -1),
        reason: jStr(j['reason']),
        citationId: jStr(j['citationId']),
        status: jStr(j['status'], 'pending'),
        source: jStr(j['source'], 'local'),
        turnId: jStr(j['turnId']),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'blockId': blockId,
        'type': type,
        'issue': issue,
        'quote': quote,
        'replacement': replacement,
        'start': start,
        'end': end,
        'reason': reason,
        'citationId': citationId,
        'status': status,
        'source': source,
        'turnId': turnId,
        'createdAt': createdAt.toIso8601String(),
      };

  String get typeLabel => reviewTypeLabel(type);
  String get statusLabel => reviewStatusLabel(status);
  bool get pending => status == 'pending';
}

/// AI 对话消息（按项目保存，可随时继续聊）。
class ChatMessage {
  String id;
  String role; // user | ai
  String content;
  DateTime createdAt;

  /// AI 回复的思考过程（服务商返回 reasoning 时才有，如 DeepSeek / OpenRouter / o 系列）。
  String reasoning;

  /// AI 回复使用的模型（展示用）。
  String modelId;

  /// 本轮消耗的 token 与估算费用（展示用）。
  int tokens;
  double costUsd;

  /// 用户发这条消息时勾选的块（用于展示「针对 N 个勾选块」）。
  List<String> selectedBlockIds;

  /// 该消息是否在深度思考模式下产生。
  bool deepThink;

  /// 文档操作台：模式（chat | suggest | edit | review）。
  String mode;

  /// 消息状态：sending | streaming | done | cancelled | error。
  String status;
  String error;

  /// AI 回复 / 补充回答所属的用户消息 id（一次「回合」）。
  String replyTo;

  /// 发送时的上下文范围：current | selected | chapter | full。
  String scope;
  String chapterId;
  String focusBlockId;

  /// 发送这条消息时的文档快照 id（可回滚到那一刻的文档）。
  String snapshotId;

  /// 回答补充 / 修改重提时跳过提问规划，直接继续。
  bool skipPlan;

  /// 这条消息提到 / 关联的块（对话与文档双向绑定用）。
  List<String> refBlockIds;

  /// 本轮生成的修订提案 id。
  List<String> proposalIds;

  /// 本轮抛出的问题 id。
  List<String> questionIds;

  /// 本轮的工具调用记录（只展示，不进人格）。
  List<ToolCall> tools;

  ChatMessage({
    required this.id,
    this.role = 'user',
    required this.content,
    DateTime? createdAt,
    this.reasoning = '',
    this.modelId = '',
    this.tokens = 0,
    this.costUsd = 0,
    List<String>? selectedBlockIds,
    this.deepThink = false,
    this.mode = 'edit',
    this.status = 'done',
    this.error = '',
    this.replyTo = '',
    this.scope = '',
    this.chapterId = '',
    this.focusBlockId = '',
    this.snapshotId = '',
    this.skipPlan = false,
    List<String>? refBlockIds,
    List<String>? proposalIds,
    List<String>? questionIds,
    List<ToolCall>? tools,
  })  : createdAt = createdAt ?? DateTime.now(),
        selectedBlockIds = selectedBlockIds ?? [],
        refBlockIds = refBlockIds ?? [],
        proposalIds = proposalIds ?? [],
        questionIds = questionIds ?? [],
        tools = tools ?? [];

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: jStr(j['id']),
        role: jStr(j['role'], 'user'),
        content: jStr(j['content']),
        createdAt: jDate(j['createdAt']),
        reasoning: jStr(j['reasoning']),
        modelId: jStr(j['modelId']),
        tokens: jInt(j['tokens']),
        costUsd: jDouble(j['costUsd']),
        selectedBlockIds: jStrs(j['selectedBlockIds']),
        deepThink: jBool(j['deepThink']),
        mode: jStr(j['mode'], 'edit'),
        status: jStr(j['status'], 'done'),
        error: jStr(j['error']),
        replyTo: jStr(j['replyTo']),
        scope: jStr(j['scope']),
        chapterId: jStr(j['chapterId']),
        focusBlockId: jStr(j['focusBlockId']),
        snapshotId: jStr(j['snapshotId']),
        skipPlan: jBool(j['skipPlan']),
        refBlockIds: jStrs(j['refBlockIds']),
        proposalIds: jStrs(j['proposalIds']),
        questionIds: jStrs(j['questionIds']),
        tools: jList(j['tools']).map(ToolCall.fromJson).toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'createdAt': createdAt.toIso8601String(),
        'reasoning': reasoning,
        'modelId': modelId,
        'tokens': tokens,
        'costUsd': costUsd,
        'selectedBlockIds': selectedBlockIds,
        'deepThink': deepThink,
        'mode': mode,
        'status': status,
        'error': error,
        'replyTo': replyTo,
        'scope': scope,
        'chapterId': chapterId,
        'focusBlockId': focusBlockId,
        'snapshotId': snapshotId,
        'skipPlan': skipPlan,
        'refBlockIds': refBlockIds,
        'proposalIds': proposalIds,
        'questionIds': questionIds,
        'tools': tools.map((e) => e.toJson()).toList(),
      };
}

class ReaderFeedback {
  String id;
  String persona;
  String content;
  DateTime createdAt;

  ReaderFeedback({
    required this.id,
    required this.persona,
    required this.content,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory ReaderFeedback.fromJson(Map<String, dynamic> j) => ReaderFeedback(
        id: jStr(j['id']),
        persona: jStr(j['persona']),
        content: jStr(j['content']),
        createdAt: jDate(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'persona': persona,
        'content': content,
        'createdAt': createdAt.toIso8601String(),
      };
}

// ---------------------------------------------------------------------------
// API / 模型 / 路由 / 用量
// ---------------------------------------------------------------------------

class ProviderConfig {
  String id;
  String name;
  String presetId;
  String protocol; // openai | anthropic | gemini | ollama
  String baseUrl;
  String orgId;
  Map<String, String> customHeaders;
  String proxy;
  int timeoutSec;
  int retries;
  bool isDefault;
  List<String> seedModels;
  DateTime createdAt;
  int order;

  ProviderConfig({
    required this.id,
    required this.name,
    this.presetId = 'custom',
    this.protocol = 'openai',
    required this.baseUrl,
    this.orgId = '',
    Map<String, String>? customHeaders,
    this.proxy = '',
    this.timeoutSec = 90,
    this.retries = 1,
    this.isDefault = false,
    List<String>? seedModels,
    DateTime? createdAt,
    this.order = 0,
  })  : customHeaders = customHeaders ?? <String, String>{},
        seedModels = seedModels ?? <String>[],
        createdAt = createdAt ?? DateTime.now();

  factory ProviderConfig.fromJson(Map<String, dynamic> j) => ProviderConfig(
        id: jStr(j['id']),
        name: jStr(j['name']),
        presetId: jStr(j['presetId'], 'custom'),
        protocol: jStr(j['protocol'], 'openai'),
        baseUrl: jStr(j['baseUrl']),
        orgId: jStr(j['orgId']),
        customHeaders: jStrMap(j['customHeaders']),
        proxy: jStr(j['proxy']),
        timeoutSec: jInt(j['timeoutSec'], 90),
        retries: jInt(j['retries'], 1),
        isDefault: jBool(j['isDefault']),
        seedModels: jStrs(j['seedModels']),
        createdAt: jDate(j['createdAt']),
        order: jInt(j['order']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'presetId': presetId,
        'protocol': protocol,
        'baseUrl': baseUrl,
        'orgId': orgId,
        'customHeaders': customHeaders,
        'proxy': proxy,
        'timeoutSec': timeoutSec,
        'retries': retries,
        'isDefault': isDefault,
        'seedModels': seedModels,
        'createdAt': createdAt.toIso8601String(),
        'order': order,
      };

  ProviderConfig copy() => ProviderConfig.fromJson(toJson());
}

class ModelInfo {
  String id;
  String displayName;
  String providerId;
  String source; // preset | fetched | manual
  List<String> capabilities;
  int contextWindow;
  bool enabled;
  bool hidden;
  DateTime? lastFetchedAt;

  ModelInfo({
    required this.id,
    required this.displayName,
    required this.providerId,
    this.source = 'preset',
    List<String>? capabilities,
    this.contextWindow = 0,
    this.enabled = true,
    this.hidden = false,
    this.lastFetchedAt,
  }) : capabilities = capabilities ?? <String>[];

  factory ModelInfo.fromJson(Map<String, dynamic> j) => ModelInfo(
        id: jStr(j['id']),
        displayName: jStr(j['displayName']),
        providerId: jStr(j['providerId']),
        source: jStr(j['source'], 'preset'),
        capabilities: jStrs(j['capabilities']),
        contextWindow: jInt(j['contextWindow']),
        enabled: jBool(j['enabled'], true),
        hidden: jBool(j['hidden']),
        lastFetchedAt: j['lastFetchedAt'] == null ? null : jDate(j['lastFetchedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'providerId': providerId,
        'source': source,
        'capabilities': capabilities,
        'contextWindow': contextWindow,
        'enabled': enabled,
        'hidden': hidden,
        'lastFetchedAt': lastFetchedAt?.toIso8601String(),
      };

  ModelInfo copy() => ModelInfo.fromJson(toJson());

  /// 路由/历史引用用的唯一键。
  String get key => '$providerId::$id';
}

String capabilityLabel(String c) => switch (c) {
      'chat' => '对话',
      'reasoning' => '推理',
      'longContext' => '长上下文',
      'json' => 'JSON 输出',
      'stream' => '流式',
      'vision' => '视觉',
      'tools' => '工具调用',
      _ => c,
    };

const List<String> allCapabilities = [
  'chat',
  'reasoning',
  'longContext',
  'json',
  'stream',
  'vision',
  'tools',
];

class TaskRoute {
  AiTask task;
  String modelKey; // '' 表示自动
  String fallbackKey;
  double temperature;
  double topP;
  int maxTokens;
  bool stream;

  TaskRoute({
    required this.task,
    this.modelKey = '',
    this.fallbackKey = '',
    this.temperature = 0.7,
    this.topP = 1.0,
    this.maxTokens = 2048,
    this.stream = false,
  });

  factory TaskRoute.fromJson(Map<String, dynamic> j) => TaskRoute(
        task: jEnum(AiTask.values, j['task'], AiTask.blockRevise),
        modelKey: jStr(j['modelKey']),
        fallbackKey: jStr(j['fallbackKey']),
        temperature: jDouble(j['temperature'], 0.7),
        topP: jDouble(j['topP'], 1.0),
        maxTokens: jInt(j['maxTokens'], 2048),
        stream: jBool(j['stream']),
      );

  Map<String, dynamic> toJson() => {
        'task': task.name,
        'modelKey': modelKey,
        'fallbackKey': fallbackKey,
        'temperature': temperature,
        'topP': topP,
        'maxTokens': maxTokens,
        'stream': stream,
      };

  TaskRoute copy() => TaskRoute.fromJson(toJson());
}

class UsageRecord {
  String id;
  String projectId;
  AiTask task;
  String providerId;
  String modelId;
  int promptTokens;
  int completionTokens;
  double costUsd;
  DateTime createdAt;
  int durationMs;
  bool success;

  UsageRecord({
    required this.id,
    this.projectId = '',
    required this.task,
    this.providerId = '',
    this.modelId = '',
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.costUsd = 0,
    DateTime? createdAt,
    this.durationMs = 0,
    this.success = true,
  }) : createdAt = createdAt ?? DateTime.now();

  int get totalTokens => promptTokens + completionTokens;

  factory UsageRecord.fromJson(Map<String, dynamic> j) => UsageRecord(
        id: jStr(j['id']),
        projectId: jStr(j['projectId']),
        task: jEnum(AiTask.values, j['task'], AiTask.blockRevise),
        providerId: jStr(j['providerId']),
        modelId: jStr(j['modelId']),
        promptTokens: jInt(j['promptTokens']),
        completionTokens: jInt(j['completionTokens']),
        costUsd: jDouble(j['costUsd']),
        createdAt: jDate(j['createdAt']),
        durationMs: jInt(j['durationMs']),
        success: jBool(j['success'], true),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'task': task.name,
        'providerId': providerId,
        'modelId': modelId,
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'costUsd': costUsd,
        'createdAt': createdAt.toIso8601String(),
        'durationMs': durationMs,
        'success': success,
      };
}

/// 请求日志：只保留模型、耗时、token、错误码，不记录提示词与密钥。
class RequestLog {
  String id;
  DateTime createdAt;
  String task;
  String providerId;
  String modelId;
  int durationMs;
  int promptTokens;
  int completionTokens;
  bool success;
  String errorCode;
  String errorKind;

  RequestLog({
    required this.id,
    DateTime? createdAt,
    this.task = '',
    this.providerId = '',
    this.modelId = '',
    this.durationMs = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.success = true,
    this.errorCode = '',
    this.errorKind = '',
  }) : createdAt = createdAt ?? DateTime.now();

  factory RequestLog.fromJson(Map<String, dynamic> j) => RequestLog(
        id: jStr(j['id']),
        createdAt: jDate(j['createdAt']),
        task: jStr(j['task']),
        providerId: jStr(j['providerId']),
        modelId: jStr(j['modelId']),
        durationMs: jInt(j['durationMs']),
        promptTokens: jInt(j['promptTokens']),
        completionTokens: jInt(j['completionTokens']),
        success: jBool(j['success'], true),
        errorCode: jStr(j['errorCode']),
        errorKind: jStr(j['errorKind']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'task': task,
        'providerId': providerId,
        'modelId': modelId,
        'durationMs': durationMs,
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'success': success,
        'errorCode': errorCode,
        'errorKind': errorKind,
      };
}

// ---------------------------------------------------------------------------
// 设置
// ---------------------------------------------------------------------------

class AppSettings {
  String themeMode; // system | light | dark
  double fontScale;
  bool highContrast;
  double monthlyBudgetUsd;
  int trashAutoCleanDays; // 0 = 不自动清理
  int keepRecentSnapshots;
  String routingMode; // auto | cost | quality
  bool keyboardShortcuts;

  /// 配色方案 id（见 theme.dart 的 palettePresets）。
  String paletteId;

  /// 是否已把旧任务的「流式输出」默认值迁移为开启（v1.2）。
  bool streamingMigrated;

  /// AI 主动程度：quiet | normal | active（默认 normal）。
  String proactivity;

  AppSettings({
    this.themeMode = 'system',
    this.fontScale = 1.0,
    this.highContrast = false,
    this.monthlyBudgetUsd = 5.0,
    this.trashAutoCleanDays = 30,
    this.keepRecentSnapshots = 20,
    this.routingMode = 'auto',
    this.keyboardShortcuts = true,
    this.paletteId = 'ink',
    this.streamingMigrated = false,
    this.proactivity = 'normal',
  });

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        themeMode: jStr(j['themeMode'], 'system'),
        fontScale: jDouble(j['fontScale'], 1.0),
        highContrast: jBool(j['highContrast']),
        monthlyBudgetUsd: jDouble(j['monthlyBudgetUsd'], 5.0),
        trashAutoCleanDays: jInt(j['trashAutoCleanDays'], 30),
        keepRecentSnapshots: jInt(j['keepRecentSnapshots'], 20),
        routingMode: jStr(j['routingMode'], 'auto'),
        keyboardShortcuts: jBool(j['keyboardShortcuts'], true),
        paletteId: jStr(j['paletteId'], 'ink'),
        streamingMigrated: jBool(j['streamingMigrated']),
        proactivity: jStr(j['proactivity'], 'normal'),
      );

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode,
        'fontScale': fontScale,
        'highContrast': highContrast,
        'monthlyBudgetUsd': monthlyBudgetUsd,
        'trashAutoCleanDays': trashAutoCleanDays,
        'keepRecentSnapshots': keepRecentSnapshots,
        'routingMode': routingMode,
        'keyboardShortcuts': keyboardShortcuts,
        'paletteId': paletteId,
        'streamingMigrated': streamingMigrated,
        'proactivity': proactivity,
      };

  AppSettings copy() => AppSettings.fromJson(toJson());
}

// ---------------------------------------------------------------------------
// 项目（文档）
// ---------------------------------------------------------------------------

class Project {
  String id;
  String title;
  DateTime createdAt;
  DateTime updatedAt;
  WritingRequirement requirement;
  List<Chapter> chapters;
  List<Block> blocks;
  List<OutlineItem> outline;
  bool outlineConfirmed;
  Stage stage;
  List<Annotation> annotations;
  List<RevisionProposal> proposals;
  List<RevisionSnapshot> snapshots;
  List<MaterialItem> materials;
  List<Citation> citations;
  List<MemorySummary> memories;
  List<PlanItem> planItems;
  List<InspirationCard> inspirations;
  List<CharacterCard> characters;
  List<TimelineEvent> timeline;
  List<CheckIssue> issues;
  List<ChecklistItem> checklist;
  Map<String, dynamic> checkStats;
  String checkSummary;
  Map<String, double> radar;
  String radarComment;
  List<ReaderFeedback> readerFeedback;
  List<ChatMessage> chatHistory;
  List<AiQuestion> questions;
  List<ReviewRequest> reviews;

  /// 对话模式（chat | suggest | edit | review），默认编辑。
  String chatMode;

  /// AI 对话 / AI 优化的模型覆盖（'' = 按任务路由自动选）与深度思考开关。
  String chatModelKey;
  bool chatDeepThink;
  List<String> selectedSkillIds;
  SkillParams skillParams;
  ContextScope contextScope;
  String styleProfileId;
  String reviewReport;
  List<String> clarifyQuestions;
  Map<String, String> clarifyAnswers;
  String aiRoundSnapshotId;

  Project({
    required this.id,
    required this.title,
    DateTime? createdAt,
    DateTime? updatedAt,
    WritingRequirement? requirement,
    List<Chapter>? chapters,
    List<Block>? blocks,
    List<OutlineItem>? outline,
    this.outlineConfirmed = false,
    this.stage = Stage.clarify,
    List<Annotation>? annotations,
    List<RevisionProposal>? proposals,
    List<RevisionSnapshot>? snapshots,
    List<MaterialItem>? materials,
    List<Citation>? citations,
    List<MemorySummary>? memories,
    List<PlanItem>? planItems,
    List<InspirationCard>? inspirations,
    List<CharacterCard>? characters,
    List<TimelineEvent>? timeline,
    List<CheckIssue>? issues,
    List<ChecklistItem>? checklist,
    Map<String, dynamic>? checkStats,
    this.checkSummary = '',
    Map<String, double>? radar,
    this.radarComment = '',
    List<ReaderFeedback>? readerFeedback,
    List<ChatMessage>? chatHistory,
    List<AiQuestion>? questions,
    List<ReviewRequest>? reviews,
    this.chatMode = 'edit',
    this.chatModelKey = '',
    this.chatDeepThink = false,
    List<String>? selectedSkillIds,
    SkillParams? skillParams,
    ContextScope? contextScope,
    this.styleProfileId = '',
    this.reviewReport = '',
    List<String>? clarifyQuestions,
    Map<String, String>? clarifyAnswers,
    this.aiRoundSnapshotId = '',
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now(),
        requirement = requirement ?? WritingRequirement(),
        chapters = chapters ?? [],
        blocks = blocks ?? [],
        outline = outline ?? [],
        annotations = annotations ?? [],
        proposals = proposals ?? [],
        snapshots = snapshots ?? [],
        materials = materials ?? [],
        citations = citations ?? [],
        memories = memories ?? [],
        planItems = planItems ?? [],
        inspirations = inspirations ?? [],
        characters = characters ?? [],
        timeline = timeline ?? [],
        issues = issues ?? [],
        checklist = checklist ?? [],
        checkStats = checkStats ?? <String, dynamic>{},
        radar = radar ?? <String, double>{},
        readerFeedback = readerFeedback ?? [],
        chatHistory = chatHistory ?? [],
        questions = questions ?? [],
        reviews = reviews ?? [],
        selectedSkillIds = selectedSkillIds ?? [],
        skillParams = skillParams ?? SkillParams(),
        contextScope = contextScope ?? ContextScope(),
        clarifyQuestions = clarifyQuestions ?? [],
        clarifyAnswers = clarifyAnswers ?? {};

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: jStr(j['id']),
        title: jStr(j['title'], '未命名文档'),
        createdAt: jDate(j['createdAt']),
        updatedAt: jDate(j['updatedAt']),
        requirement: WritingRequirement.fromJson(jMap(j['requirement'])),
        chapters: jList(j['chapters']).map(Chapter.fromJson).toList(),
        blocks: jList(j['blocks']).map(Block.fromJson).toList(),
        outline: jList(j['outline']).map(OutlineItem.fromJson).toList(),
        outlineConfirmed: jBool(j['outlineConfirmed']),
        stage: jEnum(Stage.values, j['stage'], Stage.clarify),
        annotations: jList(j['annotations']).map(Annotation.fromJson).toList(),
        proposals: jList(j['proposals']).map(RevisionProposal.fromJson).toList(),
        snapshots: jList(j['snapshots']).map(RevisionSnapshot.fromJson).toList(),
        materials: jList(j['materials']).map(MaterialItem.fromJson).toList(),
        citations: jList(j['citations']).map(Citation.fromJson).toList(),
        memories: jList(j['memories']).map(MemorySummary.fromJson).toList(),
        planItems: jList(j['planItems']).map(PlanItem.fromJson).toList(),
        inspirations:
            jList(j['inspirations']).map(InspirationCard.fromJson).toList(),
        characters: jList(j['characters']).map(CharacterCard.fromJson).toList(),
        timeline: jList(j['timeline']).map(TimelineEvent.fromJson).toList(),
        issues: jList(j['issues']).map(CheckIssue.fromJson).toList(),
        checklist: jList(j['checklist']).map(ChecklistItem.fromJson).toList(),
        checkStats: jMap(j['checkStats']),
        checkSummary: jStr(j['checkSummary']),
        radar: jMap(j['radar']).map((k, v) => MapEntry(k, jDouble(v))),
        radarComment: jStr(j['radarComment']),
        readerFeedback:
            jList(j['readerFeedback']).map(ReaderFeedback.fromJson).toList(),
        chatHistory:
            jList(j['chatHistory']).map(ChatMessage.fromJson).toList(),
        questions: jList(j['questions']).map(AiQuestion.fromJson).toList(),
        reviews: jList(j['reviews']).map(ReviewRequest.fromJson).toList(),
        chatMode: jStr(j['chatMode'], 'edit'),
        chatModelKey: jStr(j['chatModelKey']),
        chatDeepThink: jBool(j['chatDeepThink']),
        selectedSkillIds: jStrs(j['selectedSkillIds']),
        skillParams: SkillParams.fromJson(jMap(j['skillParams'])),
        contextScope: ContextScope.fromJson(jMap(j['contextScope'])),
        styleProfileId: jStr(j['styleProfileId']),
        reviewReport: jStr(j['reviewReport']),
        clarifyQuestions: jStrs(j['clarifyQuestions']),
        clarifyAnswers: jStrMap(j['clarifyAnswers']),
        aiRoundSnapshotId: jStr(j['aiRoundSnapshotId']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'requirement': requirement.toJson(),
        'chapters': chapters.map((e) => e.toJson()).toList(),
        'blocks': blocks.map((e) => e.toJson()).toList(),
        'outline': outline.map((e) => e.toJson()).toList(),
        'outlineConfirmed': outlineConfirmed,
        'stage': stage.name,
        'annotations': annotations.map((e) => e.toJson()).toList(),
        'proposals': proposals.map((e) => e.toJson()).toList(),
        'snapshots': snapshots.map((e) => e.toJson()).toList(),
        'materials': materials.map((e) => e.toJson()).toList(),
        'citations': citations.map((e) => e.toJson()).toList(),
        'memories': memories.map((e) => e.toJson()).toList(),
        'planItems': planItems.map((e) => e.toJson()).toList(),
        'inspirations': inspirations.map((e) => e.toJson()).toList(),
        'characters': characters.map((e) => e.toJson()).toList(),
        'timeline': timeline.map((e) => e.toJson()).toList(),
        'issues': issues.map((e) => e.toJson()).toList(),
        'checklist': checklist.map((e) => e.toJson()).toList(),
        'checkStats': checkStats,
        'checkSummary': checkSummary,
        'radar': radar,
        'radarComment': radarComment,
        'readerFeedback': readerFeedback.map((e) => e.toJson()).toList(),
        'chatHistory': chatHistory.map((e) => e.toJson()).toList(),
        'questions': questions.map((e) => e.toJson()).toList(),
        'reviews': reviews.map((e) => e.toJson()).toList(),
        'chatMode': chatMode,
        'chatModelKey': chatModelKey,
        'chatDeepThink': chatDeepThink,
        'selectedSkillIds': selectedSkillIds,
        'skillParams': skillParams.toJson(),
        'contextScope': contextScope.toJson(),
        'styleProfileId': styleProfileId,
        'reviewReport': reviewReport,
        'clarifyQuestions': clarifyQuestions,
        'clarifyAnswers': clarifyAnswers,
        'aiRoundSnapshotId': aiRoundSnapshotId,
      };

  Project copy() => Project.fromJson(toJson());

  /// 正文总字数（中文按字、英文按词粗略统计）。
  int get wordCount {
    var n = 0;
    for (final b in blocks) {
      if (b.type == BlockType.image) continue;
      n += countWords(b.text);
    }
    return n;
  }

  int get outlineWordCount =>
      outline.fold(0, (sum, i) => sum + i.estimatedWords);

  List<Block> blocksOfChapter(String chapterId) {
    final list = blocks.where((b) => b.chapterId == chapterId).toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  List<Block> sortedBlocks() {
    final list = blocks.toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  List<OutlineItem> sortedOutline() {
    final list = outline.toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  List<Annotation> get openAnnotations =>
      annotations.where((a) => a.status == AnnotationStatus.open).toList();

  List<RevisionProposal> get pendingProposals =>
      proposals.where((p) => p.status == ProposalStatus.pending).toList();

  List<Annotation> annotationsFor(String targetId) =>
      annotations.where((a) => a.targetId == targetId).toList();

  Block? blockById(String id) {
    for (final b in blocks) {
      if (b.id == id) return b;
    }
    return null;
  }

  Chapter? chapterById(String id) {
    for (final c in chapters) {
      if (c.id == id) return c;
    }
    return null;
  }

  RevisionSnapshot? snapshotById(String id) {
    for (final s in snapshots) {
      if (s.id == id) return s;
    }
    return null;
  }

  DocSnapshot captureDoc() => DocSnapshot(
        chapters: chapters.map((e) => e.copy()).toList(),
        blocks: blocks.map((e) => e.copy()).toList(),
        outline: outline.map((e) => e.copy()).toList(),
        annotations: annotations.map((e) => e.copy()).toList(),
      );
}

/// 粗略字数：CJK 字符逐字计数，连续拉丁字母/数字按一个词计数。
int countWords(String text) {
  if (text.isEmpty) return 0;
  var count = 0;
  var inLatin = false;
  for (final rune in text.runes) {
    final isCjk = (rune >= 0x4E00 && rune <= 0x9FFF) ||
        (rune >= 0x3400 && rune <= 0x4DBF) ||
        (rune >= 0xF900 && rune <= 0xFAFF);
    final isLatin = (rune >= 0x30 && rune <= 0x39) ||
        (rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A);
    if (isCjk) {
      count++;
      inLatin = false;
    } else if (isLatin) {
      if (!inLatin) count++;
      inLatin = true;
    } else {
      inLatin = false;
    }
  }
  return count;
}

// ---------------------------------------------------------------------------
// 根数据
// ---------------------------------------------------------------------------

class AppData {
  AppSettings settings;
  List<ProviderConfig> providers;
  List<ModelInfo> models;
  List<TaskRoute> routes;
  List<UsageRecord> usage;
  List<RequestLog> logs;
  List<Skill> skills;
  List<SkillPreset> skillPresets;
  List<RequirementTemplate> requirementTemplates;
  List<StyleProfile> styleProfiles;
  List<TrashRecord> trash;
  List<Project> projects;
  List<String> recentSkillIds;

  AppData({
    AppSettings? settings,
    List<ProviderConfig>? providers,
    List<ModelInfo>? models,
    List<TaskRoute>? routes,
    List<UsageRecord>? usage,
    List<RequestLog>? logs,
    List<Skill>? skills,
    List<SkillPreset>? skillPresets,
    List<RequirementTemplate>? requirementTemplates,
    List<StyleProfile>? styleProfiles,
    List<TrashRecord>? trash,
    List<Project>? projects,
    List<String>? recentSkillIds,
  })  : settings = settings ?? AppSettings(),
        providers = providers ?? [],
        models = models ?? [],
        routes = routes ?? [],
        usage = usage ?? [],
        logs = logs ?? [],
        skills = skills ?? [],
        skillPresets = skillPresets ?? [],
        requirementTemplates = requirementTemplates ?? [],
        styleProfiles = styleProfiles ?? [],
        trash = trash ?? [],
        projects = projects ?? [],
        recentSkillIds = recentSkillIds ?? [];

  factory AppData.fromJson(Map<String, dynamic> j) => AppData(
        settings: AppSettings.fromJson(jMap(j['settings'])),
        providers: jList(j['providers']).map(ProviderConfig.fromJson).toList(),
        models: jList(j['models']).map(ModelInfo.fromJson).toList(),
        routes: jList(j['routes']).map(TaskRoute.fromJson).toList(),
        usage: jList(j['usage']).map(UsageRecord.fromJson).toList(),
        logs: jList(j['logs']).map(RequestLog.fromJson).toList(),
        skills: jList(j['skills']).map(Skill.fromJson).toList(),
        skillPresets: jList(j['skillPresets']).map(SkillPreset.fromJson).toList(),
        requirementTemplates: jList(j['requirementTemplates'])
            .map(RequirementTemplate.fromJson)
            .toList(),
        styleProfiles:
            jList(j['styleProfiles']).map(StyleProfile.fromJson).toList(),
        trash: jList(j['trash']).map(TrashRecord.fromJson).toList(),
        projects: jList(j['projects']).map(Project.fromJson).toList(),
        recentSkillIds: jStrs(j['recentSkillIds']),
      );

  Map<String, dynamic> toJson() => {
        'settings': settings.toJson(),
        'providers': providers.map((e) => e.toJson()).toList(),
        'models': models.map((e) => e.toJson()).toList(),
        'routes': routes.map((e) => e.toJson()).toList(),
        'usage': usage.map((e) => e.toJson()).toList(),
        'logs': logs.map((e) => e.toJson()).toList(),
        'skills': skills.map((e) => e.toJson()).toList(),
        'skillPresets': skillPresets.map((e) => e.toJson()).toList(),
        'requirementTemplates':
            requirementTemplates.map((e) => e.toJson()).toList(),
        'styleProfiles': styleProfiles.map((e) => e.toJson()).toList(),
        'trash': trash.map((e) => e.toJson()).toList(),
        'projects': projects.map((e) => e.toJson()).toList(),
        'recentSkillIds': recentSkillIds,
      };

  String encode() => jsonEncode(toJson());
}
