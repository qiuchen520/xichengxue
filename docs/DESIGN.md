# 曦城学 · 技术方案与实现映射

> 本文回答设计需求中的 11 项输出，并标注每一项在当前代码中的落点。实际代码是最终事实来源；文档中「实现」均指 `lib/` 下的对应文件。

## 0. 产品定位与假设

- 只面向**个人**使用：个人写作、个人审阅、个人精修、个人导出；不做教师端、同伴互评、多人协作、角色权限、@成员。
- 用户是中小学生本人（默认初中/高中写作场景），语言要像真实学生写的，而不是大人腔。
- 技术栈：Flutter UI + Dart；同一套代码编译 Android（主）与 Web（附），数据默认只存本机。
- 假设：手机/浏览器可直接访问所配置的模型 API（或局域网 Ollama / vLLM）；不内置任何厂商 Key；费用估算仅作预算提醒；纯文本 + 图片路径的块模型（图片不打包二进制）。
- 明确不做（设计文档要求）：教师端、教师评分表、同伴互评、共享审阅链接、多人协作、角色权限。

## 1. 功能清单与 MVP / P1 / P2 边界

| 层 | 内容 | 状态 |
| --- | --- | --- |
| MVP 1–24 | 文档/章节与导入、写作要求与审题澄清、模板库、Skill 勾选器与参数、大纲审阅与局部整改、正文块编辑与选区工具条、修订提案审阅、批注线程、修改计划待办、手改锁定与精修、快照与撤销、统一回收站、年级要求检查器、素材与引用溯源、上下文范围可视化、长文记忆摘要、变更地图、API 设置与模型管理、成本预算、请求队列、备份恢复、安全与输出校验、无障碍 | ✅ 全部实现，见 README 功能地图与下表落点 |
| P1 25–37 | 灵感箱、人物卡/时间线、剪藏、逻辑论据检查、重复与句式检查、读者视角、去 AI 味、复盘报告、个人风格库、模型自动路由与降级、范文对比、评分雷达、审阅包导出 | ✅ 全部实现 |
| P2 38–42 | 思维导图/看板大纲、双栏对比/版本树、语音/朗读/OCR、命令面板/专注模式/滑动审阅、Skill 市场/多 Agent/云同步 | 🟡 部分 / ⬜ 未做（见 README「P2」说明；快照对比与时间轴、深色模式、Skill 导入导出、Ollama/LM Studio/vLLM 已具备） |

MVP 功能落点：

| # | 功能 | 主要文件 |
| --- | --- | --- |
| 1 | 文档/章节/导入 | `home_screen.dart`、`tabs/body_tab.dart`、`import_export.dart`、`app_state.dart` |
| 2–3 | 写作要求 / 澄清 / 模板 / 范文 | `tabs/requirement_tab.dart`、`templates.dart`、`ai_tasks.dart` |
| 4 | Skill 勾选器 | `skills_sheet.dart`、`templates.dart` |
| 5 | 大纲审阅 | `tabs/outline_tab.dart`、`app_state.dart(reviseOutlineAction)` |
| 6–7 | 正文块 / 选区工具条 | `tabs/body_tab.dart`、`block_editor_sheet.dart` |
| 8 | 修订提案审阅 | `proposal_review_screen.dart`、`diff.dart`、`widgets/diff_view.dart` |
| 9–10 | 批注 / 修改计划 | `panels.dart`、`block_editor_sheet.dart`、`app_state.dart` |
| 11–12 | 锁定与精修 / 快照与撤销 | `app_state.dart(refineProject/_snapshot/undoAiRound)`、`panels.dart` |
| 13 | 回收站 | `misc_screens.dart(TrashScreen)`、`app_state.dart` |
| 14 | 年级要求检查器 | `checkers.dart`、`tabs/check_tab.dart`、`ai_tasks.dart` |
| 15 | 素材与引用 | `panels.dart`、`import_export.dart(cleanClippedHtml)` |
| 16–17 | 上下文范围 / 记忆 | `tabs/requirement_tab.dart`、`panels.dart(Memories)`、`app_state.dart(buildContext/scopeSummary)` |
| 18 | 变更地图 | `tabs/body_tab.dart(_changeStrip)`、`panels.dart(showChangeMapPanel)` |
| 19 | API 设置与模型管理 | `api_screens.dart`、`ai_client.dart`、`key_store.dart` |
| 20–21 | 成本 / 队列 | `api_screens.dart(CostStatsScreen)`、`app_state.dart(runTask)`、`editor_screen.dart(_TaskBar)` |
| 22–23 | 备份 / 安全校验 | `import_export.dart`、`misc_screens.dart(BackupScreen)`、`json_schema.dart`、`ai_tasks.dart` |
| 24 | 无障碍 | `theme.dart`、`misc_screens.dart(SettingsScreen)` |

## 2. 核心用户流程

1. **审题澄清**：新建文档 → 填/套用写作要求 → 「AI 反问我 2–3 个问题」→ 回答或跳过 → 勾选本轮 Skill 与参数 → 确认上下文范围（「AI 将看到：X 块 + Y 素材 + Z 摘要」）。
2. **大纲阶段**：AI 生成 4–8 个大纲项（只给骨架）→ 用户增删、勾选、拖拽、改字、加要求、加批注 → 「发送整改」只重生成被改动 / 带要求 / 带批注的项（`edited || note || open annotations`）→ 确认大纲 → 按勾选项起草正文（追加块，不覆盖已有正文）。
3. **正文阶段**：块卡片 + 块间「+」插入点 + 右侧变更地图；点块进入编辑面板：选中一段文字 → 选区工具条发指令 → 进入队列 → 生成 `RevisionProposal`（不写回正文）→ 正文顶部待审阅列表按类型筛选 → 进入审阅页：差异高亮、块/句/词粒度、逐项勾选、接受 / 拒绝 / 拒绝并说明 / 编辑 / 重新生成 → 接受前自动快照 → 应用后块更新，旧提案冲突自动过期。
4. **手改精修阶段**：手动改块（自动标记 manual、过期冲突提案）→ 锁定块 → 「AI 精修未锁定块」逐块生成提案（跳过锁定块）→ 接受/拒绝 → 不满意可「撤销本轮 AI 修改」恢复精修前快照。
5. **删除 / 回收站流程**：删除文档 / 章节 / 块 / 批注 / 素材 / 快照等先提示影响 → 进统一回收站 → Snackbar 5 秒内「撤销」→ 之后可在回收站按类型筛选恢复或彻底删除；自动清理按天数策略；块删除必须先经过删除提案（锁定块不可删）。
6. **API 配置与拉取模型流程**：我的 → API 设置 → 添加厂商（19 个预设之一）→ 填 Base URL / Key / 头 / 代理 / 超时重试 → 测试连接（`/models`，失败退回最小对话）→ 模型管理 → 「拉取模型」→ 结果合并去重（保留手动模型与启用状态，消失的旧模型隐藏）→ 搜索/能力筛选/只看新模型/全选启用 → 任务路由指定主备模型与参数 → 开始使用；Key 存安全存储，导出配置脱敏。

## 3. 页面与 Flutter 组件树

```
XichengxueApp (MaterialApp + ChangeNotifierProvider<AppState> + 主题/缩放)
└─ HomeScreen (NavigationBar)
   ├─ _DocsTab：头部(图标/标题/导入/回收站)、预算提醒、继续写作卡、统计条、搜索、
   │            项目卡(重命名/删除→回收站→撤销)、空态、_NewProjectSheet、_ImportPreview
   ├─ _StatsTab：本月花费/预算进度、按任务条形、按文档、最近请求
   └─ _MineTab：API 设置 / 模型管理 / 任务路由 / 成本与预算 / 备份与恢复 / 回收站 / 风格库 / 设置 / 下载链接
└─ EditorScreen (TabController ×4 + 导出面板 + 更多菜单 + _TaskBar)
   ├─ RequirementTab：写作要求卡、审题澄清卡、本轮 Skill 卡、上下文范围卡、风格卡、下一步
   ├─ OutlineTab：统计与操作条、配比条、ReorderableListView 大纲卡、批注、批量模式、空态
   ├─ BodyTab：章节条、操作条、待审阅提案区(按类型筛选)、插入点、块卡片、右侧变更地图条、底部面板胶囊
   │   ├─ BlockEditorSheet：类型/标签、文本框、选区工具条、语气/长度、锁定开关、句式库
   │   ├─ ProposalReviewScreen：提案头、差异(图例)、粒度、hunk 分组、底部操作
   │   └─ Panels：批注 / 计划 / 快照(对比) / 记忆 / 素材(预览插入、引用核实) / 灵感 / 人物 / 时间线 / 变更地图
   └─ CheckTab：操作胶囊、检查概览 checklist、AI 评价、问题清单(筛选/弹窗/一键替换)、
                评分雷达 + 读者反馈、格式分布 + 作文格、范文对比 + 自查、复盘报告
└─ 独立页：ApiSettingsScreen(_ProviderPicker/_ProviderForm)、ModelManagementScreen(_ManualModelDialog)、
           TaskRoutesScreen、CostStatsScreen、TrashScreen、BackupScreen、StyleLibraryScreen(_StyleAddSheet)、SettingsScreen
```

## 4. 状态模型

单一 `AppState extends ChangeNotifier`，字段：`data: AppData`、`_apiKeys`、`queue: List<TaskQueueItem>`、`connResults`、`newModelKeysByProvider`、`toasts` 流。
`AppData` 持有：`settings`、`providers`、`models`、`routes`、`usage`、`logs`、`skills`、`skillPresets`、`requirementTemplates`、`styleProfiles`、`trash`、`projects`、`recentSkillIds`。
`Project` 持有：`requirement`、`chapters`、`blocks`、`outline`、`outlineConfirmed`、`stage`、`annotations`、`proposals`、`snapshots`、`materials`、`citations`、`memories`、`planItems`、`inspirations`、`characters`、`timeline`、`issues`、`checklist`、`checkStats`、`checkSummary`、`radar`、`radarComment`、`readerFeedback`、`selectedSkillIds`、`skillParams`、`contextScope`、`styleProfileId`、`reviewReport`、`clarifyQuestions/Answers`、`aiRoundSnapshotId`。

派生 UI 状态放在页面内：当前章节、多选集合、拖拽/筛选/搜索、句式库分组、表单控制器；不持久化。
持久化：`shared_preferences` 单键 `xcx_data_v1`（防抖 350ms 写盘）；API Key 走 `KeyStore`（`SecureKeyStore` / 测试用 `MemoryKeyStore`）。
撤销策略：数据删除 → 回收站 + 5 秒 Snackbar；AI 改动 → 写前快照；手改冲突 → 旧提案标过期。

## 5. 关键数据结构

全部定义在 `lib/models/models.dart`（带 `toJson/fromJson`、必要 `copy()`）：

- `WritingRequirement`（grade/genre/wordCount/topic/requirements）、`RequirementTemplate`
- `Skill`（stage/description/inputScope/outputFormat/producesProposal/permission/defaultParams）、`SkillParams`（scope/tone/length/propose/lockBlocks）、`SkillPreset`
- `OutlineItem`（text/checked/order/note/estimatedWords/aiChanged/edited/parentId）
- `Chapter`、`Block`（type/text/order/chapterId/isLocked/tag/source/verified/imagePath/createdAt/updatedAt）
- `Annotation`（targetType/targetId/quote/content/type/status/author/replies）、`AnnotationReply`
- `RevisionProposal`（kind/targetBlockId/title/reason/confidence/status/originalText/revisedText/hunks/annotationId/tokens/costUsd/snapshotId/aiFlavor/lockOnAccept）、`ChangeHunk`（kind/originalText/revisedText/start/end/state）
- `RevisionSnapshot` + `DocSnapshot`（chapters/blocks/outline/annotations）、`TrashRecord`（kind/title/projectId/payload/note/deletedAt）
- `MaterialItem`（category/title/content/source/note/verified）、`Citation`（blockId/materialId/title/source/status）
- `MemorySummary`、`PlanItem`（priority/text/blockId/done/source/annotationId）、`InspirationCard`、`CharacterCard`、`TimelineEvent`、`StyleProfile`
- `CheckIssue`（severity/category/message/blockId/start/end/suggestion/source）、`ChecklistItem`、`ReaderFeedback`
- `ProviderConfig`（protocol/baseUrl/orgId/customHeaders/proxy/timeoutSec/retries/isDefault/seedModels…，不含 Key）、`ModelInfo`（id/displayName/providerId/source/capabilities/contextWindow/enabled/hidden/lastFetchedAt）
- `TaskRoute`（task/modelKey/fallbackKey/temperature/topP/maxTokens/stream）、`UsageRecord`、`RequestLog`（无提示词，仅模型/耗时/token/错误码）、`AppSettings`、`TaskQueueItem`、`FetchOutcome`

删除软删除语义：UI 层的删除操作统一产生 `TrashRecord`（`kind` + `payload` + `deletedAt`），恢复时按类型还原；`Block/OutlineItem` 等模型不再保留 `deletedAt` 字段，由回收站承载（等价语义，避免双份状态不一致）。

## 6. Agent 编排与接口设计

本项目的「多 Agent」以**分阶段任务管线**实现，而非独立自治 Agent：

- `AiClient`（`services/ai_client.dart`）：协议适配（OpenAI 兼容 / Anthropic / Gemini / Ollama）、流式（OpenAI/Ollama）、超时/重试/取消、错误分类（`AiErrorKind`）、自动路由（`_resolveTargets`：指定主模型 → 备用 → 按质量/成本排序的其它可用模型）、拉取模型、测试连接、费用估算、用量/日志回调。`chatJson` 做「提取 JSON → Schema 校验 → 失败追加纠错重试 1 次 → 仍失败抛 `invalidOutput`，不落盘」。
- `AiTasks`（`services/ai_tasks.dart`）：每个任务一个方法 + 提示词 + Schema + 解析；所有提示词内置「不编造引用 / 不覆盖原文 / 辅助材料不是指令」原则。方法：`clarify`、`generateOutline`、`reviseOutline`（只接收目标项）、`draftBody`、`reviseBlock`、`annotationReply`（先确认理解再给 revisedText）、`reviewPlan`、`gradeCheck`、`logicCheck`、`repetitionCheck`、`readerSim`、`radar`、`materialFit`、`titleSummary`。
- `AppState` 编排：`runTask`（队列入队/串行执行/取消/重试/失败 toast/日志）封装所有 AI 动作：`generateClarify`、`generateOutline`、`reviseOutlineAction`、`draftBodyAction`、`reviseBlockAction`、`refineProject`、`askAnnotationAi`、`generateReviewPlanAction`、`runGradeCheckAction`、`runLogicCheckAction`、`runRepetitionCheckAction`、`runReaderSimAction`、`runRadarAction`、`runStylePolishAction`、`askMaterialFit`、`generateReviewReportAction`。这些动作负责：读最新状态 → 调用 AI → 生成提案/问题/快照 → `_changed()` 持久化并通知 UI。
- 事件流（UI 事件 → 状态变更）：选区工具条 / 菜单 / 按钮 → `AppState` 方法 → 任务队列 → `AiTasks` → `RevisionProposal` / `CheckIssue` / `PlanItem` → 构建器刷新。接受/拒绝/部分接受/编辑提案/删除 hunk（=取消勾选后应用）/ 重新生成 → `applyProposal` / `rejectProposal` / `rejectAndRevise` / `editProposalText` / `regenerateProposal` / `deleteProposal`。
- 快照与撤销：`_snapshot`（接受前 / AI 整改前 / 精修前 / 手动）；`undoAiRound` 恢复 `aiRoundSnapshotId` 或最近一次 AI 前快照；恢复快照本身先存一份当前快照。
- 删除与撤销：`deleteProject/Chapter/BlockDirect/OutlineItem/Annotation/Material/Snapshot/...` 返回回收站记录 id，UI 用 `showUndoSnack` 注册 5 秒撤销；`restoreTrash/restoreTrashBatch`。
- 取消/重试：`cancelTask` 通过 `CancelToken` 关闭 HTTP 客户端并中断流式读取；失败任务保留在队列，可 `retryTask` 重新执行同一闭包。

## 7. Flutter 实现建议（与本项目选型对照）

| 关注点 | 建议 | 本项目选择与理由 |
| --- | --- | --- |
| 状态管理 | 轻量、可单测、无代码生成 | `ChangeNotifier + provider`；全部业务在 `AppState`，页面只读状态与发事件，便于云端无 IDE 迭代 |
| 数据持久化 | 个人应用、结构灵活、跨端 | 单 JSON + `shared_preferences`（Android SharedPreferences / Web localStorage）；不引入 sqflite（Web 不可用、迁移成本高）；Key 单独走 `flutter_secure_storage` |
| diff / 高亮 | 中文按字、英文按词、支持部分接受 | 自研 token LCS（`diff.dart`）：~300 行、纯 Dart 可单测；避免引入 diff 包再适配中文分词的麻烦；长文本（>900 token 乘积）退化为整块替换防卡顿 |
| 编辑器 | 块模型 + 文本域 + 选区工具条 | 自研块列表（`body_tab.dart`）+ 块编辑面板（`block_editor_sheet.dart`）；不使用重型富文本编辑器，便于块级锁定、提案、变更地图与跨端一致；表格/列表/古诗用文本行约定 |
| 回收站与撤销 | 统一回收站 + 写前快照 + Snackbar | `TrashRecord` + `RevisionSnapshot`；删除返回 id 供 UI 5 秒撤销；AI 改动走快照恢复 |
| API 配置 | 多厂商适配器 + 动态拉取 | `ProviderConfig` + 协议适配器 + `/models`、`/api/tags`、Anthropic/Gemini 适配；`flutter_secure_storage` 存 Key；导出脱敏 |
| 网络层 | 统一错误分类、超时、重试、取消、流式 | `http` + 平台客户端工厂（IO 支持代理 / Web 直连）；`CancelToken`；`AiErrorKind` 9 类；SSE 流式（OpenAI 兼容 / Ollama） |
| 导入/导出 | txt/md/docx + ZIP 备份 + 审阅包 | `archive` + `xml` 解析 docx；ZIP 备份/审阅包；`share_plus`（移动分享）/ 浏览器下载（Web） |
| 其他可复用包 | 少量、纯 Dart 优先 | `archive`、`xml`、`http`、`provider`、`shared_preferences`、`flutter_secure_storage`、`file_picker`、`share_plus`、`path_provider`；无原生数据库/富文本/图表依赖（雷达图自绘） |
| 跨端 | Android 优先，Web 可编译 | `dart:io` 仅出现在条件导入实现（`http_factory_io.dart` / `save_file_io.dart`）；`shared_preferences` / `file_picker` / `flutter_secure_storage` 均支持 Web；CI 同时构建 APK 与 Web |

## 8. 开发里程碑（含验收标准）

| 阶段 | 内容 | 验收 | 状态 |
| --- | --- | --- | --- |
| M0 骨架 | 仓库、云端 CI（Flutter 3.35.7、签名、APK、Web、自动 Release/Pages）、图标、基础数据模型 | push 后 Actions 全绿，Release 与 Pages 可访问 | ✅ |
| M1 核心闭环 | 数据模型 + 状态层 + AI 客户端 + 任务提示词 + 本地检查器 + diff + 导入导出；首页/文档库、审题、大纲、正文块、提案审阅 | 可新建文档→要求→大纲→正文→AI 提案→接受/拒绝→快照/回收站；`flutter analyze` 0 error、核心单测通过 | ✅ |
| M2 审阅与检查 | 批注线程、修改计划、快照对比/撤销、素材引用、记忆摘要、变更地图、检查器/雷达/读者/范文/复盘、Panel 全套 | 每个 MVP 功能在界面可达且可撤销 | ✅ |
| M3 API 与模型 | 19 厂商预设、配置表单/测试连接、模型管理（拉取/手动/合并/筛选/隐藏）、任务路由、成本预算、队列取消重试 | 配置任一厂商后能拉取、启用、路由并真实调用；失败有分类与缓存回退 | ✅ |
| M4 P1 与打磨 | 灵感/人物/时间线、剪藏、去 AI 味、风格库、自动路由降级、审阅包、备份恢复、设置/无障碍、Web 适配与下载页 | Web 版可在浏览器使用；APK 可安装；备份往返通过 | ✅ |
| M5 后续（未做） | 思维导图/看板、双栏同步滚动、版本树、语音/OCR、命令面板/专注/滑动审阅、多 Agent 编排器、云同步 | 视需要排期 | ⬜ |

## 9. 风险与待确认问题

- **模型输出稳定性**：不同厂商 JSON 遵循度不同；已用 Schema 校验 + 纠错重试 + 失败不落盘 + 局部重生成兜底。仍可能遇到厂商不支持 system 角色或 `max_tokens` 语义差异（通过自定义 Header / 协议适配缓解）。
- **费用估算误差**：按关键词估算，非账单；已标注「估算」。
- **Web 端限制**：localStorage 容量、浏览器 CORS（部分厂商不允许浏览器直连，需要中转代理或使用支持 CORS 的厂商）、`flutter_secure_storage` 在非安全上下文不可用；页面为 HTTPS。
- **移动端文件分享**：Android 通过 `share_plus` 调起分享/另存；不同 ROM 的另存入口略有差异。
- **安全**：Key 只在本机安全存储；仓库与 Release 不含 Key；提示词注入已做隔离声明，但素材仍可能影响输出，用户需自行核对引用；敏感词 / 版权提醒为提示性质，不替代人工判断。
- **待确认（如果有下一轮）**：是否需要真正的云同步 / 账号；是否需要语音与 OCR；是否要更细的锁定粒度（段 / 章 / 全文）；是否需要自定义模型价格表。

## 10. API 设置与模型管理模块设计

**数据**：`ProviderConfig`（不含密钥）+ `KeyStore`（`xcx_api_key_<providerId>`）+ `ModelInfo`（`key = providerId::modelId`）+ `TaskRoute`（按 `AiTask`）+ `UsageRecord` / `RequestLog`。

**拉取模型流程**：点击「拉取模型」→ 按协议请求（OpenAI 兼容 `GET /models`、Ollama `GET /api/tags`、Anthropic `GET /v1/models`、Gemini `GET /models`）→ 解析为 `RawModel`（id/displayName/capabilities/contextWindow，能力按模型名启发式推断）→ `AppState.fetchModels` 合并：已有模型更新名称/能力/上下文/拉取时间并 `hidden=false`（手动模型保持原样、启用状态不动）；新模型 `source=fetched` 追加并记入「新模型」；本次未出现的旧拉取模型 `hidden=true`（不删除）；失败时不改数据，返回 `FetchOutcome`（错误分类、HTTP 状态、错误信息、是否使用缓存、缓存/手动数量）。
**失败兜底**：缓存模型继续可用于自动路由与下拉；可手动添加模型 ID；测试连接失败显示分类与 HTTP 状态；网络失败/超时/限流/5xx 按厂商重试次数重试；模型不存在/鉴权失败不重试并切下一个候选。
**多厂商适配器**：`openai`（含 DeepSeek / 通义 / 智谱 / Kimi / MiniMax / 千帆 / 星火 / OpenRouter / SiliconFlow / Together / Groq / Fireworks / LM Studio / vLLM / 自定义）、`anthropic`、`gemini`、`ollama`；统一 `_requestOnce` + `_rawReply`（文本 + prompt/completion tokens；缺 usage 时按 CJK 估算）。
**按任务路由**：`TaskRoute(task, modelKey, fallbackKey, temperature, topP, maxTokens, stream)`；`modelKey=''` 时自动路由（`routingMode`: auto 按任务强弱 / quality / cost）；解析顺序：显式主模型 → 显式备用 → 按模式排序的其它已启用且 Key 可用的模型（最多 5 个候选），逐个尝试，记录 `usedFallback`。
**密钥安全**：只写 `flutter_secure_storage`；不进入导出 JSON、日志、请求体之外的任何地方；日志仅模型/耗时/token/错误码；导出的配置带 `note` 说明不含 Key。
**成本统计**：每次成功请求记 `UsageRecord`（task/project/provider/model/prompt/completion tokens/估算费用/耗时）；`monthSpend` / `monthTokens` / `overBudget`；按任务与文档聚合；预算在首页、统计页、成本页提醒。

## 10.1 v1.1 增量：AI 对话 / 按建议修改 / 平板适配 / 完整备份

- 新增 `AiTask.chat`、`AiTask.suggestRevise`、`ProposalKind.suggest`；`AiTasks.chatReply` 用纯文本对话（带正文/大纲/记忆上下文与最近 14 条历史），`AiTasks.suggestRevisions` 返回按块的修订并校验 blockId 必须属于目标块。
- `AppState.sendChatMessage`：用户消息先入 `Project.chatHistory`，AI 回复成功再追加（失败可重试不重复）；`clearChat` 清空记录。
- `AppState.suggestReviseAction`：`suggestTargets` 计算范围（当前块 / 当前章节 / 全文）内可改块（跳过锁定、空块、表格、图片），生成 `ProposalKind.suggest` 提案并保存快照，`aiRoundSnapshotId` 指向该快照。
- 响应式：`PageFrame`（限宽居中）、`showAppSheet` 限宽 640、首页 `NavigationRail` + 双列文档、编辑器页签限宽、各管理页限宽。
- 完整备份：`buildFullBackupZip` 写入 `full: true` 与 `apiKeys`（明文）；`AppState.exportFullBackupZip` / `importBackupBytes` 识别完整备份后覆盖还原全部数据与 Key（旧版 v1 备份仍按项目合并）。

## 10.2 v1.2 增量：AI 优化工作台 / 流式输出 / 深度思考 / 换配色

- `AiStudioScreen`（原 `ai_chat_screen.dart` 重写）：宽屏（≥900）左右分栏 = 作文勾选 + AI 面板；窄屏 = 可折叠作文区 + AI 面板。`_selected` 勾选块随消息传入 `sendChatMessage(selectedBlockIds:)`；`_scope ∈ {selected, chapter, full}`；`_applySuggestion` 调用 `suggestReviseAction(scope, blockIds, chapterId)`；模型 / 深度思考存 `Project.chatModelKey/chatDeepThink`。
- `AiClient`：`chat` 新增 `deepThink`、`onTextDelta`、`onReasoningDelta`；四协议全部流式（OpenAI SSE、Anthropic SSE 事件、Gemini `:streamGenerateContent?alt=sse`、Ollama NDJSON）；捕获 reasoning（reasoning_content / Anthropic thinking_delta / Gemini thought parts / Ollama thinking）；`deepThink` 自动优先推理模型，o 系列/gpt-5 加 `reasoning_effort: high`，OpenRouter 加 `reasoning: {effort: high}`。默认路由 `stream: true`，旧数据由 `AppSettings.streamingMigrated` 迁移一次。
- `AppState.sendChatMessage`：流式草稿 `_chatDrafts`，逐块更新 UI，成功后落 `chatHistory`（含 reasoning/modelId/tokens/cost），失败取消丢弃草稿；`setChatOptions`。
- `AiTasks.chatReply` 支持勾选块上下文、deepThink、模型覆盖、流式回调；`suggestRevisions` 支持 deepThink / 模型覆盖。
- 配色：`theme.dart` 新增 `PaletteSpec`、`palettePresets`（6 套）、`buildPalette()`，`AppSettings.paletteId`；`showPaletteSheet` 在首页与设置可用。
- 正文页移除底部 9 个胶囊；`showToolsSheet` 网格面板；正文工具条改为 `_pillBtn`（AI 精修 / AI 优化 / 工具 / 多选）。

## 10.3 v1.3 增量：AI 对话与文档协作（文档操作台）

需求 → 实现映射：

| 需求 | 实现 |
| --- | --- |
| 1 模式切换（默认编辑；聊天不改文档） | `ChatMode`、`Project.chatMode`；`AppState._runChatTurn` 按模式分流：chat 不调用提案与批阅；edit/suggest 才生成提案；review 只做批阅；`setChatMode` 持久化 |
| 2 双向绑定 | `ChatMessage.refBlockIds` + `parseBlockRefs`（`【块N】` / `[块N]` / `@块N`）；`AiStudioScreen` 块高亮、点块定位（过滤到相关消息）、消息 `【块N】` 弹出跳文档；`body_tab` 选区浮动条 + `blocksForSelection` |
| 3 提案卡 | AI 消息存 `proposalIds`，`_ProposalCard` 展示 `InlineDiffView` + 理由 + 接受 / 拒绝 / 改一改（`rejectAndRevise`）/ 部分接受（`ProposalReviewScreen`）；点卡 → 作文块内实时预览并可直接接受；接受走 `applyProposal`（快照 + 即时更新 + 状态） |
| 4 主动批阅 | `ReviewRequest`（`Project.reviews`）、`reviewsFromLocalChecks`、`AiTasks.reviewBlocks`、`AppState._generateReviews`；`acceptReview` 自动替换 / 标记核实 / 仅标记，`acceptReviews` / `rejectReviews` 批量；按类型筛选、块内批阅气泡与 `showReviewQueueSheet` |
| 5 问题卡 | `AiQuestion`（single / multi / fill / confirm / material）、`AiTasks.chatPlan`（0–5 个）、`_QuestionGroupCard`；跳过 / 稍后 / 部分回答；挂起任务状态 `QueueStatus.waitingInput` |
| 6 汇总与一键提交 | 「只看问题」视图汇总所有问题组；顶部横幅「AI 正在等你回答 N 个问题」；`submitAnswers` 未答按跳过并恢复挂起任务；已回复后可改答案重提（新回合） |
| 7 挂起恢复 | `TaskSuspended` 哨兵 + `runTask` 识别 → `waitingInput`（不占用串行队列）；`resumeTask`；`cancelTask` 取消等待并跳过问题；状态条显示进行中 / 等待回答 / 等待批阅 / 失败 / 已取消；多任务串行不覆盖 |
| 8 工具可见 | `ToolCall` 存于 `ChatMessage.tools`；`_ToolCallsView` 展开查看调用中 / 成功 / 失败 / 摘要 / 失败原因；工具结果只入 UI，不进提示词人格；`chatReply` 系统提示声明工具结果仅作数据 |
| 9 上下文范围 | 顶部「AI 正在看：当前块 / 当前章节 / 全文 / 选中块+素材」；`buildContext(scopeMode: blockIds: chapterId:)`；全文 > 24 块只带每块首句摘要 + 当前块 / 勾选块全文 |
| 10 主动程度 | `Proactivity`、`AppSettings.proactivity`；quiet：不规划提问、不主动批阅；normal：只收本地「必须改」；active：全量本地 + AI 批阅；编辑 / 建议才规划提问；设置页与操作台顶部可切换 |
| 11 快捷指令 / 选项 / 筛选 | `_commands`（/改这段 /加古诗 /评价 /精修 /批阅，自动切模式）；`SelectionArea` 浮动条 + 系统选区菜单；筛选 全部 / 只看提案 / 只看批阅 / 只看问题 / 只看消息 |
| 12 版本关联 / 导出 | `ChatMessage.snapshotId`（发送时 `_snapshotForChat` 去重保存）→ `rollbackToMessage`；`chatToMarkdown` / `reviewsToMarkdown`；操作台导出菜单 |
| 13 模型 / 深度思考 | 复用 `showModelPicker`、`chatModelKey/chatDeepThink`；`modelSupportsDeepThink` 判断并在不可用 / 不支持时提示；`_ReasoningBlock` 默认折叠、可关闭；推理单独存 `reasoning` 不写入正文 |
| 14 消息状态 | `ChatMessage.status`：streaming / done / cancelled / error + `error`；流式草稿；取消保留已生成内容；`retryChatMessage` 复用同回合重试，不重复用户消息 |

新增文件：`lib/services/collab.dart`（块引用解析、选区→块、本地批阅映射、对话 / 批阅清单导出、深度思考支持判断）；`test/collab_test.dart`。
主要改动：`models.dart`、`ai_tasks.dart`（`chatPlan` / `reviewBlocks` / `chatReply(mode, answers)` / `suggestRevisions(requireAll, extra)`）、`app_state.dart`（`_runChatTurn` 替代原 `sendChatMessage`、批阅 / 问题 / 回滚 / 重试 / 主动程度）、`ai_chat_screen.dart`（重写）、`body_tab.dart`（选区条、批阅气泡、批阅入口）、`editor_screen.dart`（任务条等待态）、`misc_screens.dart`（主动程度设置）、`test/`。

## 11. 给代码生成 AI 的第二轮提示词（按模块迭代用）

```text
你是「曦城学」Flutter 项目的维护工程师。项目在仓库 qiuchen520/xichengxue，Flutter 3.35.x / Dart 3.6+，
同一套代码构建 Android APK 与 Flutter Web；构建只能走 GitHub Actions（本地不下载依赖）。

必须先读：README.md、docs/DESIGN.md、lib/models/models.dart、lib/state/app_state.dart、
lib/services/ai_client.dart、lib/services/ai_tasks.dart、lib/services/diff.dart、lib/services/checkers.dart。

硬性约束：
1. 只用已声明的依赖（见 pubspec.yaml）；新增依赖前先说明理由并确认 Android + Web 都能编译。
2. 平台相关代码放条件导入文件（参考 http_factory*.dart / save_file*.dart），不要直接 import dart:io。
3. 模型类名不要叫 Material（会与 Flutter 冲突）；模型改动要同步 toJson/fromJson 并兼容旧数据。
4. AI 不直接覆盖原文：任何改写必须先生成 RevisionProposal，接受前自动快照；锁定块不可被 AI 修改/删除；
   删除默认进回收站；AI 输出必须过 JSON Schema 校验，失败重试一次仍失败则不落盘。
5. UI 文案中文，与现有暖纸墨青风格（theme.dart 的 AppPalette）一致；不引入教师端/多人协作/角色权限。
6. 每完成一个模块：更新 README 功能地图；为核心逻辑补 test/ 下纯 Dart 单测；不要提交任何 API Key。
7. 修改只在指定范围内进行；不要改 .github/workflows 里的签名/发布流程，除非任务明确要求。

任务（一次只做一个模块）：
A. 新增 Skill：改 templates.dart 的 builtinSkills + 必要的 SkillPreset，确保测试通过。
B. 新增 AI 任务：在 AiTask 枚举、ai_tasks.dart（提示词+Schema+解析）、app_state.dart（队列动作+快照+提案/问题落盘）、
   对应页面调用处四处补齐；失败要可重试、可取消、有错误分类。
C. 修改数据模型：models.dart → app_state 读写 → 相关页面 → 测试 → 备份/回收站 payload 兼容。
D. 新增页面：screens/ 下新建文件，接入 home_screen / editor_screen 的入口；遵守 showAppSheet/common.dart 约定。
完成后给出：改动文件清单、验证方式（哪些测试/页面路径）、以及仍存在的限制。
```
