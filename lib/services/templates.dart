import '../models/models.dart';

// ---------------------------------------------------------------------------
// 厂商预设（只作为模板：默认 Base URL / 协议 / 鉴权 / 推荐种子模型）
// ---------------------------------------------------------------------------

class ProviderPreset {
  final String id;
  final String name;
  final String protocol; // openai | anthropic | gemini | ollama
  final String baseUrl;
  final String description;
  final String authHint;
  final List<String> seedModels;
  final Map<String, String> defaultHeaders;

  const ProviderPreset({
    required this.id,
    required this.name,
    required this.protocol,
    required this.baseUrl,
    this.description = '',
    this.authHint = '',
    this.seedModels = const [],
    this.defaultHeaders = const {},
  });
}

List<ProviderPreset> providerPresets() => const [
      ProviderPreset(
        id: 'openai',
        name: 'OpenAI',
        protocol: 'openai',
        baseUrl: 'https://api.openai.com/v1',
        description: 'GPT 系列官方接口，支持 /models 拉取。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['gpt-4o-mini', 'gpt-4o', 'gpt-4.1-mini', 'gpt-4.1'],
      ),
      ProviderPreset(
        id: 'anthropic',
        name: 'Anthropic',
        protocol: 'anthropic',
        baseUrl: 'https://api.anthropic.com',
        description: 'Claude 系列官方接口（Messages API）。',
        authHint: 'API Key 通过 x-api-key 发送。',
        seedModels: [
          'claude-sonnet-4-20250514',
          'claude-3-5-haiku-20241022',
          'claude-3-7-sonnet-20250219',
        ],
      ),
      ProviderPreset(
        id: 'gemini',
        name: 'Google Gemini',
        protocol: 'gemini',
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        description: 'Gemini 系列官方接口（generateContent）。',
        authHint: 'API Key 通过 x-goog-api-key 发送。',
        seedModels: ['gemini-2.5-flash', 'gemini-2.5-pro', 'gemini-2.0-flash'],
      ),
      ProviderPreset(
        id: 'deepseek',
        name: 'DeepSeek',
        protocol: 'openai',
        baseUrl: 'https://api.deepseek.com/v1',
        description: '深度求索官方接口，中文写作性价比高。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['deepseek-chat', 'deepseek-reasoner'],
      ),
      ProviderPreset(
        id: 'qwen',
        name: '通义千问',
        protocol: 'openai',
        baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
        description: '阿里云百炼 DashScope 的 OpenAI 兼容接口。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['qwen-plus', 'qwen-max', 'qwen-turbo'],
      ),
      ProviderPreset(
        id: 'zhipu',
        name: '智谱 GLM',
        protocol: 'openai',
        baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
        description: '智谱开放平台 GLM 系列，兼容 OpenAI 协议。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['glm-4-flash', 'glm-4-plus', 'glm-4-air'],
      ),
      ProviderPreset(
        id: 'moonshot',
        name: 'Moonshot / Kimi',
        protocol: 'openai',
        baseUrl: 'https://api.moonshot.cn/v1',
        description: '月之暗面 Kimi 系列，长文本友好。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['kimi-latest', 'moonshot-v1-8k', 'moonshot-v1-32k'],
      ),
      ProviderPreset(
        id: 'minimax',
        name: 'MiniMax',
        protocol: 'openai',
        baseUrl: 'https://api.minimaxi.com/v1',
        description: 'MiniMax 开放平台，兼容 OpenAI 协议。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['MiniMax-Text-01', 'abab6.5s-chat'],
      ),
      ProviderPreset(
        id: 'qianfan',
        name: '百度千帆',
        protocol: 'openai',
        baseUrl: 'https://qianfan.baidubce.com/v2',
        description: '百度智能云千帆大模型平台 v2，兼容 OpenAI 协议。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['ernie-4.0-8k', 'ernie-3.5-8k', 'ernie-speed-8k'],
      ),
      ProviderPreset(
        id: 'spark',
        name: '讯飞星火',
        protocol: 'openai',
        baseUrl: 'https://spark-api-open.xf-yun.com/v1',
        description: '讯飞星火官方 OpenAI 兼容接口。',
        authHint: 'API Key 通过 Authorization: Bearer 发送（形如 APIPassword）。',
        seedModels: ['generalv3.5', '4.0Ultra'],
      ),
      ProviderPreset(
        id: 'openrouter',
        name: 'OpenRouter',
        protocol: 'openai',
        baseUrl: 'https://openrouter.ai/api/v1',
        description: '聚合多家模型的统一接口，可在拉取模型后筛选。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['openai/gpt-4o-mini', 'anthropic/claude-3.5-sonnet'],
      ),
      ProviderPreset(
        id: 'siliconflow',
        name: 'SiliconFlow 硅基流动',
        protocol: 'openai',
        baseUrl: 'https://api.siliconflow.cn/v1',
        description: '硅基流动模型广场，提供多种开源模型。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['deepseek-ai/DeepSeek-V3', 'Qwen/Qwen2.5-72B-Instruct'],
      ),
      ProviderPreset(
        id: 'together',
        name: 'Together AI',
        protocol: 'openai',
        baseUrl: 'https://api.together.xyz/v1',
        description: 'Together 推理云，托管开源模型。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: [
          'meta-llama/Llama-3.3-70B-Instruct-Turbo',
          'Qwen/Qwen2.5-72B-Instruct-Turbo',
        ],
      ),
      ProviderPreset(
        id: 'groq',
        name: 'Groq',
        protocol: 'openai',
        baseUrl: 'https://api.groq.com/openai/v1',
        description: 'Groq 高速推理接口，兼容 OpenAI 协议。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['llama-3.3-70b-versatile', 'llama-3.1-8b-instant'],
      ),
      ProviderPreset(
        id: 'fireworks',
        name: 'Fireworks AI',
        protocol: 'openai',
        baseUrl: 'https://api.fireworks.ai/inference/v1',
        description: 'Fireworks 推理平台，兼容 OpenAI 协议。',
        authHint: 'API Key 通过 Authorization: Bearer 发送。',
        seedModels: ['accounts/fireworks/models/llama-v3p3-70b-instruct'],
      ),
      ProviderPreset(
        id: 'ollama',
        name: 'Ollama',
        protocol: 'ollama',
        baseUrl: 'http://localhost:11434',
        description: '本机或局域网 Ollama 服务（手机访问电脑请填局域网 IP）。',
        authHint: 'Ollama 默认不需要 API Key。',
        seedModels: ['qwen2.5:7b', 'llama3.2', 'deepseek-r1:7b'],
      ),
      ProviderPreset(
        id: 'lmstudio',
        name: 'LM Studio',
        protocol: 'openai',
        baseUrl: 'http://localhost:1234/v1',
        description: 'LM Studio 本地服务，优先走 /v1/models。',
        authHint: '默认不需要 API Key；如启用鉴权再填写。',
        seedModels: ['local-model'],
      ),
      ProviderPreset(
        id: 'vllm',
        name: 'vLLM',
        protocol: 'openai',
        baseUrl: 'http://localhost:8000/v1',
        description: 'vLLM 自建推理服务，优先走 /v1/models。',
        authHint: '按部署配置填写 API Key（可留空）。',
        seedModels: ['Qwen/Qwen2.5-7B-Instruct'],
      ),
      ProviderPreset(
        id: 'custom',
        name: '自定义 OpenAI 兼容',
        protocol: 'openai',
        baseUrl: '',
        description: '任意兼容 /chat/completions 与 /models 的网关或中转。',
        authHint: 'API Key 通过 Authorization: Bearer 发送，可再用自定义 Header 覆盖。',
        seedModels: [],
      ),
    ];

// ---------------------------------------------------------------------------
// 内置 Skill
// ---------------------------------------------------------------------------

List<Skill> builtinSkills() => [
      Skill(
        id: 'sk-clarify',
        name: '审题澄清',
        stage: 'clarify',
        description: '先反问你 2-3 个关键问题（写作对象、重点、想表达的情感），再进入大纲。',
        inputScope: '写作要求',
        outputFormat: '问题清单',
        producesProposal: false,
        permission: 'suggest',
        defaultParams: SkillParams(scope: '写作要求', tone: '教练', propose: false),
        builtIn: true,
      ),
      Skill(
        id: 'sk-theme',
        name: '立意提升',
        stage: 'outline',
        description: '把题目从“写一件事”提升到“写出成长与感悟”，给出 2-3 个可选立意角度。',
        inputScope: '题目与写作要求',
        outputFormat: '大纲建议',
        builtIn: true,
      ),
      Skill(
        id: 'sk-structure',
        name: '结构提纲',
        stage: 'outline',
        description: '按文体给出开头、主体、结尾的结构骨架与详略安排，生成为可编辑大纲项。',
        inputScope: '题目与写作要求',
        outputFormat: '大纲项列表',
        builtIn: true,
      ),
      Skill(
        id: 'sk-material',
        name: '素材匹配',
        stage: 'outline',
        description: '从素材库或常识中为每个大纲项匹配可用素材、古诗或事例，并标注来源。',
        inputScope: '大纲 + 素材库',
        outputFormat: '大纲建议',
        builtIn: true,
      ),
      Skill(
        id: 'sk-detail',
        name: '详略安排',
        stage: 'outline',
        description: '标出哪些段落应详写（动作、神态、心理、环境），哪些应略写，并给出预估字数。',
        inputScope: '大纲',
        outputFormat: '大纲建议',
        builtIn: true,
      ),
      Skill(
        id: 'sk-expand',
        name: '段落扩写',
        stage: 'body',
        description: '围绕原意补充细节、动作、感官与心理描写，不跑题、不堆砌辞藻。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '生动具体', length: 200),
        builtIn: true,
      ),
      Skill(
        id: 'sk-detail-desc',
        name: '细节描写',
        stage: 'body',
        description: '把概括的叙述改成可见的动作、神态、环境与感官细节，写出画面感。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '细腻生动', length: 160),
        builtIn: true,
      ),
      Skill(
        id: 'sk-argument',
        name: '论证加强',
        stage: 'body',
        description: '为论点补充“观点 + 论据 + 分析”的完整链条，让论据真正支持论点。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '严谨有力', length: 220),
        builtIn: true,
      ),
      Skill(
        id: 'sk-transition',
        name: '过渡衔接',
        stage: 'body',
        description: '在段落或层次之间补一句自然过渡，让上下文衔接不生硬。',
        inputScope: '选中块及前后块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '自然流畅', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-poem',
        name: '古诗引用',
        stage: 'body',
        description: '在合适位置引用一句贴切的古诗并标注出处，贴合语境、不生搬硬套。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '典雅自然', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-polish',
        name: '语言润色',
        stage: 'body',
        description: '保留原意，让句子更通顺、准确、有节奏；避免辞藻堆砌与网络用语。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '保持原风格', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-deoral',
        name: '去口语化',
        stage: 'body',
        description: '把“然后、就是、特别特别”等口语表达改成书面语，同时保留学生口吻。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '书面得体', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-proofread',
        name: '错别字标点',
        stage: 'review',
        description: '只指出错别字、标点与格式问题，并给出修改建议，不重写句子。',
        inputScope: '当前章节 / 全文',
        outputFormat: '问题清单（只给建议）',
        producesProposal: false,
        permission: 'suggest',
        defaultParams: SkillParams(scope: '当前章节', tone: '校对', propose: false),
        builtIn: true,
      ),
      Skill(
        id: 'sk-sentence',
        name: '病句修改',
        stage: 'review',
        description: '找出成分残缺、搭配不当、语序不当、重复啰嗦等病句并给出改法。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '准确通顺', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-logic',
        name: '逻辑论据检查',
        stage: 'review',
        description: '检查论点是否有论据支撑、论据是否匹配、段落过渡是否自然、有无重复论证。',
        inputScope: '全文',
        outputFormat: '问题清单（只给建议）',
        producesProposal: false,
        permission: 'suggest',
        defaultParams: SkillParams(scope: '全文', tone: '审稿人', propose: false),
        builtIn: true,
      ),
      Skill(
        id: 'sk-repeat',
        name: '重复句式检查',
        stage: 'review',
        description: '找出重复用词、重复句式和段落节奏单一的问题，给出替代表达。',
        inputScope: '全文',
        outputFormat: '问题清单（只给建议）',
        producesProposal: false,
        permission: 'suggest',
        defaultParams: SkillParams(scope: '全文', tone: '审稿人', propose: false),
        builtIn: true,
      ),
      Skill(
        id: 'sk-ai-flavor',
        name: '去 AI 味',
        stage: 'review',
        description: '去掉“综上所述、首先其次最后”等模板化表达，改回符合年级口吻的自然写法。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '自然真实', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-grade',
        name: '年级口吻校准',
        stage: 'review',
        description: '把语言难度校准到所选年级：不超纲、不幼稚，保留真实的中学生语气。',
        inputScope: '选中块',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '符合年级', length: 0),
        builtIn: true,
      ),
      Skill(
        id: 'sk-ending',
        name: '结尾升华',
        stage: 'review',
        description: '结尾回扣题目与中心，把感悟落到具体细节上，避免空喊口号。',
        inputScope: '末段',
        outputFormat: '修订提案',
        defaultParams: SkillParams(scope: '选中块', tone: '含蓄有余味', length: 120),
        builtIn: true,
      ),
      Skill(
        id: 'sk-reader',
        name: '读者视角',
        stage: 'any',
        description: '分别模拟同年级读者、阅卷老师和挑剔读者，给出 3-5 条自查反馈，不代写。',
        inputScope: '全文',
        outputFormat: '反馈清单（只给建议）',
        producesProposal: false,
        permission: 'suggest',
        defaultParams: SkillParams(scope: '全文', tone: '读者', propose: false),
        builtIn: true,
      ),
    ];

List<SkillPreset> builtinSkillPresets() => [
      SkillPreset(
        id: 'preset-exam',
        name: '考场作文快速整改',
        skillIds: ['sk-theme', 'sk-structure', 'sk-detail-desc', 'sk-proofread', 'sk-ending'],
        builtIn: true,
      ),
      SkillPreset(
        id: 'preset-narrative',
        name: '记叙文升格',
        skillIds: ['sk-detail-desc', 'sk-expand', 'sk-transition', 'sk-grade', 'sk-ending'],
        builtIn: true,
      ),
      SkillPreset(
        id: 'preset-argument',
        name: '议论文强化',
        skillIds: ['sk-theme', 'sk-argument', 'sk-material', 'sk-logic', 'sk-transition'],
        builtIn: true,
      ),
      SkillPreset(
        id: 'preset-language',
        name: '语言精修',
        skillIds: ['sk-polish', 'sk-deoral', 'sk-ai-flavor', 'sk-grade', 'sk-sentence'],
        builtIn: true,
      ),
      SkillPreset(
        id: 'preset-basic',
        name: '基础校对',
        skillIds: ['sk-proofread', 'sk-sentence', 'sk-repeat'],
        builtIn: true,
      ),
    ];

// ---------------------------------------------------------------------------
// 写作要求模板
// ---------------------------------------------------------------------------

List<RequirementTemplate> builtinRequirementTemplates() => [
      RequirementTemplate(
        id: 'tpl-g7-narrative',
        name: '初一记叙文 · 500 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '初一',
          genre: '记叙文',
          wordCount: 500,
          requirements: '围绕中心选材，写清事情的起因、经过、结果；至少一处细节描写；结构完整，有开头和结尾；字数不少于 500 字。',
        ),
      ),
      RequirementTemplate(
        id: 'tpl-g8-narrative',
        name: '初二记叙文 · 600 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '初二',
          genre: '记叙文',
          wordCount: 600,
          requirements: '通过具体事件表现人物品质或成长感悟；运用动作、神态、心理描写；适当使用比喻或环境描写；字数不少于 600 字。',
        ),
      ),
      RequirementTemplate(
        id: 'tpl-zhongkao-narrative',
        name: '中考记叙文 · 600 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '初三',
          genre: '记叙文',
          wordCount: 600,
          requirements: '紧扣题目，中心明确；选材真实具体，有细节、有波澜；叙事完整，详略得当；结尾扣题、有真情实感；字数不少于 600 字。',
        ),
      ),
      RequirementTemplate(
        id: 'tpl-zhongkao-argument',
        name: '中考议论文 · 600 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '初三',
          genre: '议论文',
          wordCount: 600,
          requirements: '观点明确，开头亮明中心论点；至少两个分论点，各配一个事实或道理论据并作分析；论证层次清楚；结尾回扣观点；字数不少于 600 字。',
        ),
      ),
      RequirementTemplate(
        id: 'tpl-reading',
        name: '读后感 · 500 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '初二',
          genre: '读后感',
          wordCount: 500,
          requirements: '简述所读内容（不超过 1/3 篇幅）；抓住一处感受最深的地方展开；联系自己的生活或经历谈体会；不空喊口号；字数不少于 500 字。',
        ),
      ),
      RequirementTemplate(
        id: 'tpl-speech',
        name: '演讲稿 · 600 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '初二',
          genre: '演讲稿',
          wordCount: 600,
          requirements: '开头称呼与问候，迅速点题；观点鲜明，可结合一两个具体事例；使用排比或设问增强感染力；有号召性的结尾；字数不少于 600 字。',
        ),
      ),
      RequirementTemplate(
        id: 'tpl-exam',
        name: '考试作文 · 800 字',
        builtIn: true,
        requirement: WritingRequirement(
          grade: '高一',
          genre: '考试作文',
          wordCount: 800,
          requirements: '审清题意，自拟标题；中心突出，结构清晰完整；至少引用一处名言或古诗并注明出处；语言有文采但不堆砌；字数不少于 800 字。',
        ),
      ),
    ];

// ---------------------------------------------------------------------------
// 内置风格档案
// ---------------------------------------------------------------------------

List<StyleProfile> builtinStyleProfiles() => [
      StyleProfile(
        id: 'style-plain',
        name: '平实清晰',
        builtIn: true,
        sample: '奶奶的菜园不大，却被她收拾得整整齐齐。清晨的露水还挂在菜叶上，她弯着腰，一株一株地查看。我问她累不累，她直起身笑了笑，说菜和人一样，你用心待它，它不会亏待你。',
        features: ['多用短句', '以细节代替抒情', '少用成语堆砌', '结尾点到即止'],
      ),
    ];

// ---------------------------------------------------------------------------
// 任务默认路由参数
// ---------------------------------------------------------------------------

List<TaskRoute> defaultTaskRoutes() => [
      TaskRoute(task: AiTask.clarify, temperature: 0.5, maxTokens: 800),
      TaskRoute(task: AiTask.outlineGenerate, temperature: 0.8, maxTokens: 3000),
      TaskRoute(task: AiTask.outlineRevise, temperature: 0.7, maxTokens: 2500),
      TaskRoute(task: AiTask.bodyDraft, temperature: 0.8, maxTokens: 3500),
      TaskRoute(task: AiTask.blockRevise, temperature: 0.6, maxTokens: 1500),
      TaskRoute(task: AiTask.refine, temperature: 0.6, maxTokens: 1500),
      TaskRoute(task: AiTask.reviewPlan, temperature: 0.3, maxTokens: 2000),
      TaskRoute(task: AiTask.annotationReply, temperature: 0.5, maxTokens: 1200),
      TaskRoute(task: AiTask.gradeCheck, temperature: 0.2, maxTokens: 2000),
      TaskRoute(task: AiTask.logicCheck, temperature: 0.2, maxTokens: 2000),
      TaskRoute(task: AiTask.repetitionCheck, temperature: 0.2, maxTokens: 1500),
      TaskRoute(task: AiTask.readerSim, temperature: 0.8, maxTokens: 1500),
      TaskRoute(task: AiTask.radar, temperature: 0.2, maxTokens: 1200),
      TaskRoute(task: AiTask.stylePolish, temperature: 0.6, maxTokens: 1500),
      TaskRoute(task: AiTask.titleSummary, temperature: 0.6, maxTokens: 600),
      TaskRoute(task: AiTask.materialFit, temperature: 0.4, maxTokens: 500),
      TaskRoute(task: AiTask.suggestRevise, temperature: 0.6, maxTokens: 3000),
      TaskRoute(task: AiTask.chat, temperature: 0.7, maxTokens: 1500),
    ]
        .map((r) => TaskRoute(
              task: r.task,
              temperature: r.temperature,
              topP: r.topP,
              maxTokens: r.maxTokens,
              stream: true,
            ))
        .toList();

List<String> gradeOptions() => ['小学', '初一', '初二', '初三', '高一', '高二', '高三'];

List<String> genreOptions() => [
      '记叙文',
      '议论文',
      '读后感',
      '演讲稿',
      '考试作文',
      '说明文',
      '散文',
    ];

// ---------------------------------------------------------------------------
// 句式库 / 词汇替换
// ---------------------------------------------------------------------------

class PhrasePair {
  final String from;
  final List<String> alternatives;

  const PhrasePair(this.from, this.alternatives);
}

class PhraseGroup {
  final String title;
  final String description;
  final List<PhrasePair> pairs;

  const PhraseGroup({
    required this.title,
    this.description = '',
    required this.pairs,
  });
}

List<PhraseGroup> phraseBank() => const [
      PhraseGroup(
        title: '开头点题',
        description: '把开头从“交代背景”改成“直接进入画面或提出问题”。',
        pairs: [
          PhrasePair('今天我要写的是', ['那是去年深秋的一个傍晚', '记忆里，那天的风带着桂花香', '有些画面，隔了很久依然清晰']),
          PhrasePair('在我的记忆里', ['记忆像一只旧抽屉，一拉开就掉出许多细碎的光', '有些事像院子里的老槐树，一直在那里', '时间走了很远，那件事却像昨天才发生']),
          PhrasePair('每个人都有自己的', ['每个人心里都藏着一个小小的角落', '每个人的成长路上，总有一两件事格外清晰']),
          PhrasePair('随着时间流逝', ['日子一天天过去', '窗外的树叶绿了又黄', '很多事都被时间冲淡了，唯独这件事越擦越亮']),
          PhrasePair('时间过得真快', ['一转眼，几年就过去了', '日子像指缝里的沙，不知不觉漏完了', '仿佛昨天还发生的事，今天已经隔了很远']),
        ],
      ),
      PhraseGroup(
        title: '过渡衔接',
        description: '段落之间、情节转折处不再只会用“然后”。',
        pairs: [
          PhrasePair('然后', ['紧接着', '没过多久', '就在这时候', '等我回过神']),
          PhrasePair('后来', ['再后来', '不知过了多久', '等我再抬头时', '从那以后']),
          PhrasePair('所以', ['正因如此', '也正因为这样', '于是', '想到这里']),
          PhrasePair('但是', ['可', '然而', '话虽如此', '偏偏在这时']),
          PhrasePair('最后', ['终于', '直到那一刻', '到了最后', '当夕阳落下去的时候']),
        ],
      ),
      PhraseGroup(
        title: '细节描写',
        description: '把“很感动/很高兴/很紧张”换成看得见的动作和神态。',
        pairs: [
          PhrasePair('我很感动', ['鼻子忽然一酸', '眼眶热了一下，赶紧低下头', '心里像被什么东西轻轻撞了一下']),
          PhrasePair('我很紧张', ['手心全是汗', '心怦怦直跳，连呼吸都放轻了', '脚像钉在地上，怎么也迈不出去']),
          PhrasePair('我很高兴', ['嘴角忍不住往上扬', '心里像揣了只小兔子，蹦个不停', '一路走一路哼着歌']),
          PhrasePair('他很生气', ['脸一下子沉了下来', '眉头拧成了一个结', '把手中的书重重合上']),
          PhrasePair('天气很好', ['阳光斜斜地洒在窗台上', '风里带着淡淡的桂花香', '天蓝得像刚洗过一样']),
        ],
      ),
      PhraseGroup(
        title: '结尾升华',
        description: '结尾不喊口号，从具体细节里长出一句感悟。',
        pairs: [
          PhrasePair('这让我明白了', ['那一刻我忽然懂了', '后来我才慢慢明白', '直到现在，我还常常想起那句话']),
          PhrasePair('我永远忘不了这一天', ['这天的风、这天的光，我都记得', '很多年后再想起，依然觉得温暖', '那一刻像一颗小石子，落进心里，漾开一圈圈涟漪']),
          PhrasePair('我要向她学习', ['我想，我也该成为那样的人', '她没说什么大道理，却让我记住了很久', '往后的日子，我也试着像她那样，认真对待每一件小事']),
          PhrasePair('让我们一起努力', ['路还长，但脚下的每一步都算数', '愿我们都能带着这份认真，慢慢长大', '把今天的小事做好，也许就是成长的样子']),
          PhrasePair('这是一次难忘的经历', ['那次经历像一粒种子，落进心里慢慢发了芽', '很多事都会忘，但那个画面一直留在心里', '我把它写下来，是怕将来的自己忘了']),
        ],
      ),
      PhraseGroup(
        title: '词汇替换',
        description: '把平淡的词换成更准确的表达，注意不要堆砌。',
        pairs: [
          PhrasePair('高兴', ['欣喜', '雀跃', '心里乐开了花']),
          PhrasePair('伤心', ['难过', '心里发闷', '喉咙像堵了一团棉花']),
          PhrasePair('漂亮', ['好看', '清秀', '让人眼前一亮']),
          PhrasePair('认真', ['专注', '一丝不苟', '屏着气，一笔一画']),
          PhrasePair('很累', ['筋疲力尽', '腿像灌了铅', '连抬手的力气都没有']),
          PhrasePair('很快', ['一眨眼', '转瞬之间', '话音还没落']),
          PhrasePair('安静', ['鸦雀无声', '静得能听见自己的心跳', '连风吹过树叶的声音都清晰可闻']),
        ],
      ),
    ];

// ---------------------------------------------------------------------------
// 范文片段（原创示例：结构骨架 + 可替换素材，不直接灌正文）
// ---------------------------------------------------------------------------

class ModelEssay {
  final String id;
  final String genre;
  final String title;
  final String skeleton;
  final String excerpt;
  final List<String> replaceable;

  const ModelEssay({
    required this.id,
    required this.genre,
    required this.title,
    required this.skeleton,
    required this.excerpt,
    this.replaceable = const [],
  });
}

List<ModelEssay> modelEssays() => const [
      ModelEssay(
        id: 'essay-narrative',
        genre: '记叙文',
        title: '《那盏灯》结构骨架',
        skeleton: '开头：深夜回家，远远看见厨房的灯还亮着。\n经过：外婆在灯下择菜，动作缓慢却认真；我本想催她睡，话到嘴边却咽了回去。\n转折：我坐下帮她一起择，第一次注意到她手上的裂口。\n结尾：那盏灯一直亮在我记忆里，照着后来每一个想放弃的夜晚。',
        excerpt: '厨房的灯是暖黄色的。我推门进去时，外婆正低着头择菜，银白的头发在灯下像落了一层霜。她听见动静，抬头笑笑：“回来啦，锅里给你留着汤。”我“嗯”了一声，却发现她捏菜叶的手指裂开了细细的口子，指甲缝里还嵌着洗不净的泥。',
        replaceable: ['把“厨房的灯”换成你家真实的一盏灯或一个角落', '把“择菜”换成你长辈真实在做的家务', '加入一个你记得的具体细节（手上的裂口、围裙的颜色）'],
      ),
      ModelEssay(
        id: 'essay-argument',
        genre: '议论文',
        title: '《把小事做好》结构骨架',
        skeleton: '开头：由“一屋不扫何以扫天下”引出观点——认真对待小事，才能做成大事。\n分论点一：小事里藏着态度（例：一次值日、一次作业订正）。\n分论点二：把小事做好，才攒得出信任与能力（例：工匠打磨零件）。\n结尾：回到自身，从今天的一件小事做起。',
        excerpt: '有人说，要做就做惊天动地的大事。可我想起教室后面那把扫帚——每次值日，总有人草草划两下就走，只有小林会把桌底、墙角的灰一点点扫出来。一个学期过去，我们班的卫生流动红旗再没丢过。认真做好一件小事，本身就是一种能力。',
        replaceable: ['把“值日”换成你班里真实的日常小事', '分论点二的例子可换成你熟悉的工匠、运动员或科学家', '结尾可换成你自己的一个具体计划'],
      ),
      ModelEssay(
        id: 'essay-reading',
        genre: '读后感',
        title: '《读〈朝花夕拾〉》结构骨架',
        skeleton: '开头：用一句原文或一个细节引入阅读感受。\n概括：用两三句话交代内容，不流水账。\n感受最深的一点：抓住一个人物或一个场景展开。\n联系自己：写一件自己类似的经历。\n结尾：回扣“朝花夕拾”的意味。',
        excerpt: '鲁迅写长妈妈，起初是嫌弃的：睡觉摆成“大”字，规矩又多。可当她费力买来那本别人都不肯找的《山海经》时，我忽然读懂了那些唠叨背后的郑重。原来很多爱，都藏在笨拙的细节里。',
        replaceable: ['换成你真正读过的一篇文章或一本书', '“长妈妈”可换成书中其他人物', '联系自己的部分要写真实经历'],
      ),
      ModelEssay(
        id: 'essay-speech',
        genre: '演讲稿',
        title: '《让阅读成为一种习惯》结构骨架',
        skeleton: '开头：问候 + 一个与阅读有关的小场景或设问。\n观点：阅读不是为了应付考试，而是为了遇见更大的世界。\n论据：一个真实事例 + 一句名言。\n呼吁：每天留出 20 分钟，从一本书开始。\n结尾：致谢，短句收束。',
        excerpt: '老师、同学们，大家好。你有没有过这样的时刻：合上书，窗外还是那扇窗，可你心里好像多了一条路？我曾经也不爱读整本书，直到一个雨天，我翻开一本旧书，跟着主人公走过半座城。那一刻我才明白，书里的世界，真的能借给我们一双眼睛。',
        replaceable: ['换成你自己的阅读经历', '名言可换成你积累过的一句', '呼吁可结合班级实际（如每天午读十分钟）'],
      ),
      ModelEssay(
        id: 'essay-exam',
        genre: '考试作文',
        title: '《我依然记得》结构骨架',
        skeleton: '开头：点题，用一句话定格画面。\n铺垫：事情发生前的情境（略写）。\n高潮：事件中最打动人的一个瞬间（详写，动作/神态/心理）。\n转折：事情之后我的变化。\n结尾：回扣“依然记得”，写出感悟。',
        excerpt: '那是我第一次在全校面前发言。稿子背了很多遍，可一站上讲台，我脑子里还是“嗡”的一声。台下黑压压一片，我的目光乱撞，忽然落在第三排——班主任正冲我轻轻点头，手里的笔朝我竖了一下。我深吸一口气，听见自己的声音慢慢稳了下来。',
        replaceable: ['换成你真实经历过的“第一次”', '把“班主任”换成当时真正帮助过你的人', '高潮部分补一个属于你的细节动作'],
      ),
    ];
