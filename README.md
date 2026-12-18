# 曦城学 · Xichengxue

> 只面向个人使用的 AI 辅助写作 App：审题 → 大纲 → 正文 → 修订提案 → 手改锁定 → 精修 → 检查 → 导出。
> Flutter / Dart 一套代码，同时编译 **Android APK** 与 **Flutter Web**；AI 不直接覆盖原文，所有改动先形成修订提案。

<p align="center">
  <img src="assets/icon/app_icon_1024.png" width="110" alt="曦城学图标">
</p>

## 直接使用

| 入口 | 链接 |
| --- | --- |
| 网页版（Flutter Web，同一套代码） | https://qiuchen520.github.io/xichengxue/ |
| 下载页（APK 安装说明） | https://qiuchen520.github.io/xichengxue/download.html |
| 最新 APK · arm64-v8a（推荐） | https://github.com/qiuchen520/xichengxue/releases/download/apk-latest/xichengxue-arm64-v8a.apk |
| 最新 APK · armeabi-v7a | https://github.com/qiuchen520/xichengxue/releases/download/apk-latest/xichengxue-armeabi-v7a.apk |
| 最新 APK · x86_64 | https://github.com/qiuchen520/xichengxue/releases/download/apk-latest/xichengxue-x86_64.apk |
| 构建记录 | https://github.com/qiuchen520/xichengxue/actions |

推送 `main` 后 GitHub Actions 自动：分析 + 单测 → 构建 Android APK（固定签名）与 Flutter Web → 自动更新 GitHub Release（`apk-latest` 标签）→ 自动部署 GitHub Pages。无需本地安装 Flutter/Gradle，也不在本地下载任何依赖。

> 网页版即可直接使用，也可以从网页版「我的 → 下载 Android 安装包」复制下载页链接。网页版数据存在浏览器本地存储；APK 数据存在手机应用存储。两者互不同步（云同步为 P2，未做）。

## 功能地图

按设计文档的 MVP / P1 / P2 分层实现（✅ 已实现并可在界面操作；🟡 部分实现；⬜ 未做）。

### MVP（1–24）✅ 已实现

1. **文档 / 章节**：新建、删除（进回收站）、重命名、拖拽/上下排序、恢复、彻底删除；导入 txt / md / docx 解析为块，预览分块，支持合并 / 拆分 / 删除。
2. **写作要求**：年级、文体、字数、题目、写作要求；保存为模板、套用模板；审题澄清向导（AI 反问 2–3 个问题，可跳过 / 重新提问）。
3. **模板库**：内置 7 个年级/文体要求模板；范文拆成「结构骨架 + 可替换素材」，不灌正文。
4. **Skill 勾选器**：按阶段分组、搜索、最近使用、组合预设、自定义 Skill 新建/删除/导入导出；每个 Skill 声明输入范围、输出格式、是否产生提案、权限；参数面板（范围 / 语气 / 字数 / 是否提案 / 是否锁定块）；依赖冲突用权限与阶段提示。
5. **大纲审阅**：卡片、增删、勾选、拖拽、直接改字、加要求、加批注、批量删除；字数预估与配比条；「发送整改」只重生成被修改 / 加要求 / 带批注的项并标记「AI 已整改」；删除前提示批注与预估字数影响。
6. **正文块编辑**：段落、标题、引用、古诗、列表、表格、图片块；新增、删除（走删除提案）、合并、拆分、拖拽排序、块间「+ 插入点」；多选批量删除（生成删除提案）；锁定块不可被 AI 删除；功能标签（论点 / 例子 / 过渡 / 古诗 / 结论）；章节切换与管理。
7. **选区浮动工具条**：在块编辑面板中先选中文字，再用工具条：改写、扩写、缩写、加例子、加古诗、换语气、加过渡、批注、删除；语气选择 + 长度滑杆；句式库 / 词汇替换侧栏（预览后替换）。
8. **修订提案审阅**：提案卡显示目标块、改什么、为什么、置信度、tokens / 花费；接受、拒绝、拒绝并说明怎么改、部分接受（句级/词级勾选）、编辑提案、删除提案、取消某个 hunk；插入下划线 / 删除线 / 替换底色；图例开关；块级 / 句级 / 词级粒度切换；上一处 / 下一处；只看待审阅；按类型筛选；接受全部 / 拒绝全部；「此块已变化」冲突检测与重新生成。
9. **批注**：选中文字新增批注；删除、解决 / 重新打开；类型（建议 / 问题 / 必须改 / 疑问 / 素材请求）；批注线程与回复；「AI 整改」先确认理解再给提案；批注转待办；筛选未解决 / 必须改 / 我的；导出清单 CSV / Markdown。
10. **修改计划 / 待办**：AI 评价生成「必须改 / 建议改 / 可选」；勾选完成、跳转对应块、删除、手动添加；进度条；批注可转待办；复盘报告统计。
11. **手改 + AI 精修**：手改块可锁定，锁定粒度支持块级与「全部锁定 / 解锁」；精修默认跳过锁定块；解锁后才能改；提案过期冲突提示。
12. **版本与撤销**：接受提案前自动快照；一键撤销本轮 AI 修改；快照可命名、删除、对比当前、恢复；快照时间轴；删除快照前提示可恢复范围；自动快照按设置保留最近 N 个。
13. **回收站**：统一回收站，按类型筛选、恢复、彻底删除、清空、自动清理策略；删除后 Snackbar「撤销」保留 5 秒；删除前提示子项 / 批注 / 锁定影响。
14. **年级要求检查器**：字数、文体、结构、修辞、古诗、论点、论据、引用等 checklist；问题清单（必须改 / 建议改 / 可选）点击查看并跳转所在块；错别字 / 标点 / 病句 / 重复行内高亮与一键替换；格式规范提示、作文格预览、字数分布。
15. **素材与引用**：素材库（古诗 / 名言 / 案例 / 数据 / 图片）新增、删除、编辑；插入前预览全文、来源、适配理由；插入后自动加来源标签、生成引用记录（待核实 / 已核实，可切换）；AI 生成引用默认待核实；删除已插入引用可撤销；网页剪藏自动清洗格式。
16. **上下文范围可视化**：全文 / 当前章节 / 选中块 + 素材勾选 + 记忆开关，实时显示「AI 将看到：X 个块 + Y 条素材 + Z 条摘要」。
17. **长文记忆 / 摘要缓存**：按章节 / 人物 / 立意自动生成摘要；手写摘要；编辑、删除、刷新；送 AI 时只带相关摘要 + 当前块；可整体关闭。
18. **变更地图**：正文右侧细条标出 AI 改动、删除提案、批注、锁定块；点击跳转；底部「变更地图」面板列出明细。
19. **API 设置与模型管理**：见下方专节。
20. **成本预算与 token 统计**：按项目 / 任务统计 token 与估算费用；月度预算提醒；提案卡显示本次消耗。
21. **请求队列与取消**：串行任务队列、取消、重试、失败原因（错误分类）、任务条显示。
22. **数据备份与恢复**：导出项目包 ZIP、全部项目 + 脱敏配置、导入恢复；单项目备份。
23. **安全与输出校验**：提示词注入防护（素材 / 导入文档标记为参考资料，指令不执行）；AI 输出必须过 JSON Schema 校验（不通过自动重试一次，仍失败不落盘）；引用需来源、敏感词 / 版权提醒（模板与引用提示）。
24. **基础无障碍**：字号滑杆、高对比模式、深色 / 浅色 / 跟随系统；关键操作均有文字按钮与提示。

### P1（25–37）

25. **灵感卡 / 灵感箱** ✅：随时记录想法、例子、句子，一键插入正文块。
26. **人物卡 / 事件时间线** ✅：侧栏卡片、增删、一键插入正文、进入 AI 上下文。
27. **剪藏 / 网页摘录** ✅：粘贴带 HTML 片段自动清洗进素材库（默认待核实）。
28. **逻辑与论据检查** ✅：AI 问题清单 + 跳转对应块。
29. **重复与句式多样性检查** ✅：AI 问题清单 + 本地重复用字 / 重复起句 / 段落节奏统计。
30. **读者视角模拟** ✅：同年级读者 / 阅卷老师 / 挑剔读者反馈，可转批注。
31. **去 AI 味 / 风格一致性** ✅：本地检测模板化表达 + AI 提案（标「AI 味较重」）。
32. **修改历史复盘报告** ✅：改了什么、为什么改、反复出现的问题类型、计划完成情况。
33. **个人风格库** ✅：上传 / 粘贴旧作文，本机提取风格特征；精修 / 改写可选「贴近我的风格」；本地存储并明确隐私说明。
34. **模型自动路由与降级** ✅：按任务选模型；质量优先 / 成本优先 / 自动；主模型失败切备用与其它可用模型；结构化输出失败自动重试；成本优先 / 质量优先设置。
35. **范文对比** ✅：同文体结构骨架 + 原创范文片段 + 可替换素材 + 自查清单。
36. **评分雷达** ✅：内容 / 结构 / 语言 / 规范 / 创意五维 + 评语 + 自绘雷达图。
37. **审阅包导出** ✅：ZIP（`review.md` 带修订痕迹、`final.md`、`annotations.md`、`annotations.csv`）。

### P2（38–42）

38. **思维导图 / 看板大纲** ⬜ 未做（大纲为卡片 / 拖拽列表；章节与块支持拖拽排序与移动章节）。
39. **双栏对比 / 修订时间轴 / 版本树** 🟡：快照对比（快照 vs 当前，逐块行内差异）与快照时间轴已做；双栏同步滚动、分支版本树未做。
40. **语音输入 / 朗读 / OCR** ⬜ 未做（未引入语音 / OCR 依赖，避免增大云端构建体积与权限）。
41. **命令面板 / 专注模式 / 深色 / 滑动审阅** 🟡：深色模式已做；命令面板、专注模式、滑动审阅未做。
42. **Skill 市场 / 多 Agent 编排 / 本地模型 / 云同步** 🟡：Skill 导入导出 JSON、Ollama / LM Studio / vLLM 本地模型接入已做；多 Agent 以「审题 → 大纲 → 起草 → 检查 → 精修」分阶段工作流体现，未做独立 Agent 编排器；云同步未做（用备份包替代）。

> 未做项的原因：优先保证移动端/网页端核心写作闭环可稳定编译运行，避免为 P2 引入重量依赖。数据库结构与界面入口已预留，可按需扩展。

## API 设置与模型管理（硬需求）

- **19 个厂商预设**（只作为模板，可改协议 / Base URL / Header）：OpenAI、Anthropic、Google Gemini、DeepSeek、通义千问、智谱、Moonshot/Kimi、MiniMax、百度千帆、讯飞星火、OpenRouter、SiliconFlow、Together、Groq、Fireworks、Ollama、LM Studio、vLLM、自定义 OpenAI 兼容。
- **API 设置页**：厂商卡片（已配置 / 未配置 / 默认 / 测试状态）；添加 / 删除配置；表单含名称、协议类型、Base URL、API Key、组织 ID、自定义 Header、代理、超时、重试；测试连接（优先 `/models`，失败退回最小对话请求）；拉取模型；多配置并存；导入 / 导出脱敏配置（不含 Key）。
- **模型管理页**：明显的「拉取模型」与「手动添加模型」入口；拉取结果搜索、来源筛选（预设 / 拉取 / 手动）、能力筛选、只看新模型、多选启用 / 停用、全选；显示来源标签、能力标签、上下文窗口、最后拉取时间；结果与本地合并去重，**不覆盖手动添加与启用状态**；消失的旧拉取模型标记「已隐藏」而不删除（保留历史引用），可恢复显示；拉取失败显示错误分类、HTTP 状态、错误信息、是否使用缓存、手动模型数量；缓存模型可离线继续使用。
- **拉取策略**：OpenAI 兼容 `GET {baseUrl}/models` + Bearer；Ollama `GET /api/tags`；Anthropic `GET /v1/models`（x-api-key）；Gemini `GET /models`（x-goog-api-key）；LM Studio / vLLM 走 `/v1/models`；统一转换为 `ModelInfo`。
- **能力标签**：对话、推理、长上下文、JSON 输出、流式、视觉、工具调用；支持按任务（审题、大纲、起草、改写、精修、修改计划、批注整改、检查、重复、读者、雷达、去 AI 味、标题摘要、素材适配）路由主模型 / 备用模型，单独覆盖 temperature、top_p、max_tokens、流式开关。
- **安全**：API Key 存 `flutter_secure_storage`（Android 加密存储 / Web 浏览器安全存储），不写日志、导出脱敏；请求日志只保留模型、耗时、token、错误码；支持取消、超时、重试；错误分类：鉴权失败 / 网络失败 / 模型不存在 / 限流 / 余额不足 / 超时 / 已取消 / 输出不合格 / 服务端；支持代理与自定义 Header；离线可用上次模型缓存。
- **用量与预算**：按任务、按文档统计 token 与估算费用；月度预算进度与超支提醒；提案卡显示 tokens 与花费。

## 架构与目录

```
lib/
  main.dart / app.dart          # 入口、主题、Provider、全局 Snackbar
  theme.dart                    # 浅色/深色/高对比配色（ThemeExtension）
  models/models.dart            # 全部数据模型（Project/Block/RevisionProposal/ProviderConfig/...）
  state/app_state.dart          # 单一状态源：持久化、数据操作、AI 动作、任务队列、回收站、备份
  services/
    ai_client.dart              # 多协议适配、拉取模型、测试连接、错误分类、重试/取消、流式、计费估算
    ai_tasks.dart               # 各任务提示词 + JSON Schema + 解析（审题/大纲/改写/批注/计划/检查/读者/雷达/素材）
    json_schema.dart            # 轻量 JSON Schema 校验 + AI 输出 JSON 提取
    diff.dart                   # token LCS diff、hunk、句/块分组、行内片段、句子切分
    checkers.dart               # 本地离线检查器（错别字/标点/长句/重复/引用/AI 味/checklist/统计）
    templates.dart              # 厂商预设、内置 Skill/组合、要求模板、风格、路由默认值、句式库、范文
    import_export.dart          # txt/md/docx 解析、剪藏清洗、Markdown/CSV/审阅包/备份 ZIP
    key_store.dart              # API Key 存储抽象（安全存储 / 内存）
    http_factory*.dart          # 平台 HTTP 客户端（桌面/移动支持代理；Web 直连）
    save_file*.dart             # 平台文件保存（分享 / 浏览器下载）
  screens/
    home_screen.dart            # 文档库 / 统计 / 我的
    editor_screen.dart          # 审题-大纲-正文-检查 四段工作台 + 任务条 + 导出
    tabs/requirement_tab.dart   # 写作要求、模板、审题澄清、Skill、上下文范围、风格
    tabs/outline_tab.dart       # 大纲卡片、整改、按大纲起草、批量删除
    tabs/body_tab.dart          # 章节、块卡片、插入点、变更地图、待审阅提案、面板入口
    tabs/check_tab.dart         # checklist、问题清单、雷达、读者反馈、作文格、范文、复盘
    block_editor_sheet.dart     # 块编辑 + 选区工具条 + 句式库 + 批注弹窗
    proposal_review_screen.dart # 提案审阅（粒度/图例/接受/拒绝/编辑/重新生成）
    skills_sheet.dart           # Skill 勾选/管理/参数/自定义
    panels.dart                 # 批注、计划、快照/对比、记忆、素材/引用、灵感、人物、时间线、变更地图
    api_screens.dart            # API 设置、模型管理、任务路由、成本预算
    misc_screens.dart           # 回收站、备份与恢复、风格库、设置
  widgets/                      # 通用组件、行内差异视图、雷达图
web/                            # Flutter Web 入口（index.html）、下载页、manifest、图标
tool/                           # 云端脚手架生成、签名注入、图标生成脚本
.github/workflows/build.yml     # 云端分析/单测/APK/Web/自动发布
docs/DESIGN.md                  # 完整设计方案与实现映射
test/                           # 纯 Dart 逻辑单测（diff/checkers/schema/导入导出/模板）
```

### 状态流

- `AppState extends ChangeNotifier` 是唯一数据源；所有页面 `context.watch<AppState>()`。
- 所有 AI 调用走 `AppState.runTask`：进任务队列 → 串行执行 → 记录用量 / 请求日志 → 失败分类与重试 → 可取消。
- 所有 AI 改写结果都是 `RevisionProposal`（`originalText`/`revisedText`/`hunks`），只有用户「接受 / 部分接受」才写回 `Block.text`，且写入前自动 `_snapshot`。
- 手改或接受提案后，若其它待审阅提案的 `originalText` 与当前块不一致，自动标 `expired`（冲突检测）。
- 删除统一进 `AppState.data.trash`；`restoreTrash` 按 `TrashKind` 还原。

### 数据持久化

- Android / Web 统一使用 `shared_preferences`（Web 即 localStorage）保存单份 `xcx_data_v1` JSON（设置、厂商、模型、路由、用量、日志、Skill、模板、风格、回收站、项目）。
- API Key 单独走 `flutter_secure_storage`，不进入上述 JSON。
- 备份 ZIP 内为 `backup.json`（项目 + 可选脱敏配置）。

## 云端构建（无需本地依赖）

`.github/workflows/build.yml`：

1. `verify`（Android job）：`flutter analyze` → `flutter test` → `flutter build apk --release --split-per-abi`（固定签名，Secrets：`KEYSTORE_BASE64` / `KEYSTORE_PASSWORD` / `KEY_ALIAS` / `KEY_PASSWORD`）。
2. `web` job：`flutter build web --release --base-href /xichengxue/ --no-web-resources-cdn`（CanvasKit 本地打包）。
3. `publish` job（仅 main）：重命名 APK → 更新 Release `apk-latest`（`make_latest`）→ 上传并部署 GitHub Pages。

本地开发（可选）：安装 Flutter 3.35.x 后 `python3 tool/setup_android.py && flutter pub get && flutter run`；不安装也能通过 push 触发云端构建。

## 快捷键 / 无障碍 / 隐私

- 字号 85%–140%、高对比模式、深色模式；关键操作均有文字标签。
- 所有数据默认只存本机；API Key 不写入日志、不导出；导出的备份不含 Key。
- AI 生成的引用默认「待核实」，古诗 / 名言 / 数据要求带来源；提示词明确禁止编造出处。
- 提示词注入防护：导入文档、素材、大纲等统一放在「辅助材料」区块并声明不是系统指令。

## 测试

`flutter test` 覆盖纯 Dart 核心逻辑：token diff 与 hunk 应用、句子切分与分组、本地检查器（错别字 / 标点 / 病句 / 引用 / AI 味 / checklist）、JSON Schema 校验与 JSON 提取、txt/md 导入、剪藏清洗、批注 CSV 转义、审阅包与备份 ZIP 往返、厂商 / Skill / 模板数据一致性。

## 已知限制

- 项目保存为单份 JSON（Web 存储在浏览器 localStorage，容量受浏览器限制）；长文与海量快照建议定期导出备份。
- Anthropic / Gemini 目前为**非流式**请求（OpenAI 兼容与 Ollama 支持流式）。
- 费用为按模型名关键词的估算值，不等同于厂商账单。
- 图片块记录路径 / 说明，不把图片二进制打包进项目与备份。
- 标题与古诗使用随包内置的 Noto Serif SC 子集（约 1.3MB），正文使用 Noto Sans SC 子集（约 0.9MB）；网页端无需从 Google Fonts 拉取中文字体，离线/受限网络也能正常显示中文（子集外生僻字会回退到系统字体）。
- 云同步、语音 / OCR、思维导图 / 版本树未实现（见 P2）。

## 许可

个人自用项目，未附开源许可证。API Key 请妥善保管；切勿把 Key 提交进仓库。
