import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'http_factory.dart';
import 'json_schema.dart';

/// 请求取消令牌：取消后正在进行的 HTTP 连接会被关闭。
class CancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final l in copy) {
      try {
        l();
      } catch (_) {}
    }
  }

  void addListener(void Function() l) {
    if (_cancelled) {
      l();
    } else {
      _listeners.add(l);
    }
  }

  void removeListener(void Function() l) {
    _listeners.remove(l);
  }
}

class AiError implements Exception {
  final AiErrorKind kind;
  final String message;
  final int httpStatus;
  final String code;

  AiError(this.kind, this.message, {this.httpStatus = 0, this.code = ''});

  bool get retryable => kind.retryable;

  @override
  String toString() => message.isEmpty ? kind.label : message;
}

/// 一次 AI 请求的结果与用量。
class AiResult {
  final String text;
  final String providerId;
  final String modelId;
  final String modelKey;
  final int promptTokens;
  final int completionTokens;
  final double costUsd;
  final int durationMs;
  final bool usedFallback;
  final int attempts;
  final AiTask task;

  /// 服务商返回的思考过程（reasoning_content / thinking / thought parts），没有则为空。
  final String reasoning;

  const AiResult({
    required this.text,
    required this.providerId,
    required this.modelId,
    required this.modelKey,
    required this.promptTokens,
    required this.completionTokens,
    required this.costUsd,
    required this.durationMs,
    required this.usedFallback,
    required this.attempts,
    required this.task,
    this.reasoning = '',
  });

  int get totalTokens => promptTokens + completionTokens;
}

class AiJsonResult {
  final dynamic data;
  final AiResult result;

  const AiJsonResult({required this.data, required this.result});
}

class RawModel {
  final String id;
  final String displayName;
  final List<String> capabilities;
  final int contextWindow;

  const RawModel({
    required this.id,
    required this.displayName,
    this.capabilities = const [],
    this.contextWindow = 0,
  });
}

class RawFetchResult {
  final bool ok;
  final List<RawModel> models;
  final AiErrorKind errorKind;
  final int httpStatus;
  final String message;

  const RawFetchResult({
    required this.ok,
    this.models = const [],
    this.errorKind = AiErrorKind.none,
    this.httpStatus = 0,
    this.message = '',
  });
}

class ConnResult {
  final bool ok;
  final String message;
  final int httpStatus;
  final int latencyMs;
  final int modelCount;

  const ConnResult({
    required this.ok,
    required this.message,
    this.httpStatus = 0,
    this.latencyMs = 0,
    this.modelCount = 0,
  });
}

// ---------------------------------------------------------------------------
// 费用估算（按模型名关键词粗略估算，仅供预算提醒参考）
// ---------------------------------------------------------------------------

({double input, double output}) pricePerMillion(String modelId) {
  final id = modelId.toLowerCase();
  if (id.contains('deepseek-reasoner') || id.contains('deepseek-r1')) {
    return (input: 0.55, output: 2.19);
  }
  if (id.contains('deepseek')) return (input: 0.27, output: 1.10);
  if (id.contains('4o-mini') || id.contains('gpt-4o-mini')) {
    return (input: 0.15, output: 0.60);
  }
  if (id.contains('gpt-4.1-mini')) return (input: 0.40, output: 1.60);
  if (id.contains('gpt-4.1') || id.contains('gpt-5')) {
    return (input: 2.0, output: 8.0);
  }
  if (id.contains('gpt-4o')) return (input: 2.50, output: 10.0);
  if (id.contains('o3-mini') || id.contains('o4-mini')) {
    return (input: 1.10, output: 4.40);
  }
  if (id.contains('o3') || id.contains('o1')) return (input: 10.0, output: 40.0);
  if (id.contains('claude') && id.contains('haiku')) return (input: 0.80, output: 4.0);
  if (id.contains('claude') && id.contains('opus')) return (input: 15.0, output: 75.0);
  if (id.contains('claude')) return (input: 3.0, output: 15.0);
  if (id.contains('gemini') && (id.contains('flash') || id.contains('lite'))) {
    return (input: 0.15, output: 0.60);
  }
  if (id.contains('gemini')) return (input: 1.25, output: 10.0);
  if (id.contains('qwen') && (id.contains('turbo') || id.contains('flash'))) {
    return (input: 0.05, output: 0.20);
  }
  if (id.contains('qwen') ||
      id.contains('glm') ||
      id.contains('moonshot') ||
      id.contains('kimi') ||
      id.contains('ernie') ||
      id.contains('spark') ||
      id.contains('minimax')) {
    return (input: 0.50, output: 1.50);
  }
  if (id.contains('llama') || id.contains('mistral') || id.contains('gemma')) {
    return (input: 0.20, output: 0.60);
  }
  return (input: 0.50, output: 1.50);
}

double estimateCostUsd(String modelId, int promptTokens, int completionTokens) {
  final p = pricePerMillion(modelId);
  final cost = (promptTokens * p.input + completionTokens * p.output) / 1000000.0;
  return double.parse(cost.toStringAsFixed(6));
}

/// 无 usage 字段时的粗略 token 估算。
int estimateTokens(String text) {
  if (text.isEmpty) return 0;
  var cjk = 0;
  var other = 0;
  for (final r in text.runes) {
    final isCjk = (r >= 0x4E00 && r <= 0x9FFF) ||
        (r >= 0x3400 && r <= 0x4DBF) ||
        (r >= 0xF900 && r <= 0xFAFF) ||
        (r >= 0x3000 && r <= 0x303F) ||
        (r >= 0xFF00 && r <= 0xFFEF);
    if (isCjk) {
      cjk++;
    } else {
      other++;
    }
  }
  return cjk + (other / 3.5).ceil();
}

/// 根据模型名推断能力标签（拉取/种子模型统一用）。
List<String> inferCapabilities(String modelId, {String protocol = 'openai'}) {
  final id = modelId.toLowerCase();
  final caps = <String>{'chat', 'stream', 'json'};
  if (RegExp(r'reason|r1|o1|o3|o4|thinking|qwq').hasMatch(id)) {
    caps.add('reasoning');
  }
  if (RegExp(
          r'128k|200k|1m|long|32k|64k|pro|max|reasoner|sonnet|opus|4o|4\.1|gemini|qwen|deepseek|claude|kimi|glm')
      .hasMatch(id)) {
    caps.add('longContext');
  }
  if (RegExp(r'vision|vl|gpt-4o|gemini|claude|pixtral|llava|qwen-vl|4o|o4|omni')
      .hasMatch(id)) {
    caps.add('vision');
  }
  if (RegExp(
          r'gpt|claude|gemini|qwen|glm|deepseek|moonshot|kimi|minimax|llama|mistral|ernie|spark|command')
      .hasMatch(id)) {
    caps.add('tools');
  }
  if (protocol == 'anthropic' || protocol == 'gemini') caps.add('tools');
  return allCapabilities.where(caps.contains).toList();
}

// ---------------------------------------------------------------------------
// 内部类型
// ---------------------------------------------------------------------------

class _Target {
  final ProviderConfig provider;
  final ModelInfo model;

  const _Target(this.provider, this.model);
}

class _RawReply {
  final String text;
  final int promptTokens;
  final int completionTokens;
  final String reasoning;

  const _RawReply(this.text, this.promptTokens, this.completionTokens,
      {this.reasoning = ''});
}

class _StreamOutcome {
  final String text;
  final int promptTokens;
  final int completionTokens;
  final String reasoning;

  const _StreamOutcome(this.text, this.promptTokens, this.completionTokens,
      {this.reasoning = ''});
}

// ---------------------------------------------------------------------------
// AI 客户端
// ---------------------------------------------------------------------------

class AiClient {
  final AppData Function() getData;
  final String? Function(String providerId) getApiKey;
  final void Function(UsageRecord) onUsage;
  final void Function(RequestLog) onLog;

  AiClient({
    required this.getData,
    required this.getApiKey,
    required this.onUsage,
    required this.onLog,
  });

  static const String _jsonSuffix =
      '\n\n输出要求：只输出一个严格的 JSON，不要输出解释、Markdown 代码块或多余文字。';

  // ------------------------------ 路由解析 ------------------------------

  TaskRoute _routeFor(AiTask task) {
    final data = getData();
    for (final r in data.routes) {
      if (r.task == task) return r;
    }
    return TaskRoute(task: task);
  }

  bool _isLocalHost(String url) =>
      url.contains('localhost') ||
      url.contains('127.0.0.1') ||
      url.contains('0.0.0.0') ||
      url.contains('192.168.') ||
      url.contains('10.') ||
      url.contains('172.16.');

  bool _keyUsable(ProviderConfig p) {
    if (p.protocol == 'ollama') return true;
    if (_isLocalHost(p.baseUrl)) return true;
    final k = getApiKey(p.id) ?? '';
    return k.trim().isNotEmpty;
  }

  List<_Target> _resolveTargets(AiTask task,
      {String? modelKeyOverride, bool preferReasoning = false}) {
    final data = getData();
    final route = _routeFor(task);
    final targets = <_Target>[];
    final seen = <String>{};

    void addKey(String key) {
      if (key.isEmpty) return;
      final idx = key.indexOf('::');
      if (idx <= 0) return;
      final pid = key.substring(0, idx);
      final mid = key.substring(idx + 2);
      ProviderConfig? provider;
      for (final p in data.providers) {
        if (p.id == pid) {
          provider = p;
          break;
        }
      }
      if (provider == null) return;
      ModelInfo? model;
      for (final m in data.models) {
        if (m.providerId == pid && m.id == mid) {
          model = m;
          break;
        }
      }
      model ??= ModelInfo(
        id: mid,
        displayName: mid,
        providerId: pid,
        source: 'manual',
      );
      if (seen.add(model.key)) targets.add(_Target(provider, model));
    }

    addKey(modelKeyOverride ?? '');
    addKey(route.modelKey);
    addKey(route.fallbackKey);

    // 自动路由候选
    final preferStrong = switch (data.settings.routingMode) {
      'quality' => true,
      'cost' => false,
      _ => task.prefersStrong,
    };
    final auto = <_Target>[];
    for (final m in data.models) {
      if (!m.enabled || m.hidden) continue;
      ProviderConfig? provider;
      for (final p in data.providers) {
        if (p.id == m.providerId) {
          provider = p;
          break;
        }
      }
      if (provider == null || !_keyUsable(provider)) continue;
      auto.add(_Target(provider, m));
    }

    int strongScore(ModelInfo m) {
      final id = m.id.toLowerCase();
      var s = 0;
      if (RegExp(r'pro|max|opus|sonnet|reasoner|r1|o1|o3|o4|70b|72b|large|ultra|plus|thinking|4o|4\.1|claude|gemini-2\.5')
          .hasMatch(id)) {
        s += 2;
      }
      if (m.capabilities.contains('reasoning')) s += 2;
      if (m.capabilities.contains('longContext')) s += 1;
      return s;
    }

    int cheapScore(ModelInfo m) {
      final id = m.id.toLowerCase();
      var s = 0;
      if (RegExp(r'mini|flash|haiku|turbo|small|8b|7b|lite|air|instant|tiny|3b')
          .hasMatch(id)) {
        s += 2;
      }
      if (m.capabilities.contains('reasoning')) s -= 1;
      return s;
    }

    bool isReasoningModel(ModelInfo m) =>
        m.capabilities.contains('reasoning') ||
        RegExp(r'reasoner|r1|o1|o3|o4|gpt-5|qwq|thinking')
            .hasMatch(m.id.toLowerCase());

    auto.sort((a, b) {
      if (preferReasoning) {
        final r = (isReasoningModel(b.model) ? 1 : 0)
            .compareTo(isReasoningModel(a.model) ? 1 : 0);
        if (r != 0) return r;
      }
      final defA = a.provider.isDefault ? 1 : 0;
      final defB = b.provider.isDefault ? 1 : 0;
      if (preferStrong) {
        final s = strongScore(b.model).compareTo(strongScore(a.model));
        if (s != 0) return s;
        final c = cheapScore(a.model).compareTo(cheapScore(b.model));
        if (c != 0) return c;
      } else {
        final c = cheapScore(b.model).compareTo(cheapScore(a.model));
        if (c != 0) return c;
        final s = strongScore(a.model).compareTo(strongScore(b.model));
        if (s != 0) return s;
      }
      if (defA != defB) return defB.compareTo(defA);
      return a.model.key.compareTo(b.model.key);
    });

    for (final t in auto) {
      if (targets.length >= 5) break;
      if (seen.add(t.model.key)) targets.add(t);
    }
    return targets;
  }

  // ------------------------------ 对话请求 ------------------------------

  Future<AiResult> chat({
    required AiTask task,
    required String system,
    required String user,
    String projectId = '',
    double? temperature,
    int? maxTokens,
    bool json = false,
    bool deepThink = false,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
    CancelToken? cancel,
    String? modelKeyOverride,
  }) async {
    if (cancel?.isCancelled ?? false) {
      throw AiError(AiErrorKind.cancelled, '已取消');
    }
    final route = _routeFor(task);
    final targets = _resolveTargets(task,
        modelKeyOverride: modelKeyOverride, preferReasoning: deepThink);
    if (targets.isEmpty) {
      final err = AiError(
        AiErrorKind.noProvider,
        '还没有可用的模型：请先到「我的 → API 设置」添加厂商并填写 API Key，再到「模型管理」启用或拉取模型。',
      );
      onLog(RequestLog(
        id: newId('log'),
        task: task.name,
        success: false,
        errorKind: err.kind.name,
        errorCode: 'no_provider',
      ));
      throw err;
    }
    var sys = json && !system.contains('JSON') ? '$system$_jsonSuffix' : system;
    if (deepThink) {
      sys = '$sys\n\n【深度思考模式】请先在内部深入分析、列出要点、权衡多个角度与写法，再给出最终结果；'
          '最终输出仍需严格遵守上面的格式与长度要求，不要把思考过程当作最终答案输出。';
    }
    AiError? lastError;
    for (var i = 0; i < targets.length; i++) {
      final target = targets[i];
      final sw = Stopwatch()..start();
      try {
        final useStream = route.stream;
        final reply = await _callWithRetry(
          target,
          system: sys,
          user: user,
          temperature: temperature ?? route.temperature,
          topP: route.topP,
          maxTokens: maxTokens ?? route.maxTokens,
          stream: useStream,
          deepThink: deepThink,
          onTextDelta: onTextDelta,
          onReasoningDelta: onReasoningDelta,
          cancel: cancel,
        );
        if (!useStream) {
          // 非流式：一次性把结果作为“增量”交给调用方，保证界面一致。
          if (reply.text.isNotEmpty) onTextDelta?.call(reply.text);
          if (reply.reasoning.isNotEmpty) onReasoningDelta?.call(reply.reasoning);
        }
        sw.stop();
        final cost = estimateCostUsd(
            target.model.id, reply.promptTokens, reply.completionTokens);
        final result = AiResult(
          text: reply.text,
          providerId: target.provider.id,
          modelId: target.model.id,
          modelKey: target.model.key,
          promptTokens: reply.promptTokens,
          completionTokens: reply.completionTokens,
          costUsd: cost,
          durationMs: sw.elapsedMilliseconds,
          usedFallback: i > 0,
          attempts: 1,
          task: task,
          reasoning: reply.reasoning,
        );
        onUsage(UsageRecord(
          id: newId('use'),
          projectId: projectId,
          task: task,
          providerId: target.provider.id,
          modelId: target.model.id,
          promptTokens: result.promptTokens,
          completionTokens: result.completionTokens,
          costUsd: result.costUsd,
          durationMs: result.durationMs,
          success: true,
        ));
        onLog(RequestLog(
          id: newId('log'),
          task: task.name,
          providerId: target.provider.id,
          modelId: target.model.id,
          durationMs: result.durationMs,
          promptTokens: result.promptTokens,
          completionTokens: result.completionTokens,
          success: true,
        ));
        return result;
      } on AiError catch (e) {
        sw.stop();
        lastError = e;
        onLog(RequestLog(
          id: newId('log'),
          task: task.name,
          providerId: target.provider.id,
          modelId: target.model.id,
          durationMs: sw.elapsedMilliseconds,
          success: false,
          errorCode: e.httpStatus > 0 ? '${e.httpStatus}' : e.kind.name,
          errorKind: e.kind.name,
        ));
        if (e.kind == AiErrorKind.cancelled) rethrow;
        continue;
      }
    }
    throw lastError ?? AiError(AiErrorKind.unknown, '请求失败');
  }

  Future<AiJsonResult> chatJson({
    required AiTask task,
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    String projectId = '',
    double? temperature,
    int? maxTokens,
    bool deepThink = false,
    String? modelKeyOverride,
    CancelToken? cancel,
  }) async {
    dynamic data;
    AiResult? total;
    String? lastErr;
    for (var attempt = 0; attempt < 2; attempt++) {
      final prompt = attempt == 0
          ? user
          : '$user\n\n上一次输出未通过格式校验（$lastErr）。请重新只输出严格符合要求的 JSON，不要输出任何解释或 Markdown 代码块。';
      final res = await chat(
        task: task,
        system: system,
        user: prompt,
        projectId: projectId,
        temperature: temperature,
        maxTokens: maxTokens,
        json: true,
        deepThink: deepThink,
        modelKeyOverride: modelKeyOverride,
        cancel: cancel,
      );
      total = total == null ? res : _sumResults(total, res);
      try {
        final parsed = extractJson(res.text);
        final err = validateJsonSchema(parsed, schema);
        if (err != null) {
          lastErr = err;
          continue;
        }
        data = parsed;
        return AiJsonResult(data: data, result: total);
      } on FormatException catch (e) {
        lastErr = e.message;
      }
    }
    throw AiError(
      AiErrorKind.invalidOutput,
      'AI 输出未通过 JSON Schema 校验：${lastErr ?? '未知错误'}',
    );
  }

  AiResult _sumResults(AiResult a, AiResult b) => AiResult(
        text: b.text,
        providerId: b.providerId,
        modelId: b.modelId,
        modelKey: b.modelKey,
        promptTokens: a.promptTokens + b.promptTokens,
        completionTokens: a.completionTokens + b.completionTokens,
        costUsd: double.parse((a.costUsd + b.costUsd).toStringAsFixed(6)),
        durationMs: a.durationMs + b.durationMs,
        usedFallback: a.usedFallback || b.usedFallback,
        attempts: a.attempts + b.attempts,
        task: b.task,
        reasoning: b.reasoning,
      );

  Future<_RawReply> _callWithRetry(
    _Target target, {
    required String system,
    required String user,
    required double temperature,
    required double topP,
    required int maxTokens,
    required bool stream,
    bool deepThink = false,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
    required CancelToken? cancel,
    int additionalRetries = 0,
  }) async {
    final provider = target.provider;
    final tries = 1 + provider.retries.clamp(0, 3) + additionalRetries.clamp(0, 2);
    AiError? last;
    for (var attempt = 0; attempt < tries; attempt++) {
      if (cancel?.isCancelled ?? false) {
        throw AiError(AiErrorKind.cancelled, '已取消');
      }
      try {
        final raw = await _requestOnce(
          target,
          system: system,
          user: user,
          temperature: temperature,
          topP: topP,
          maxTokens: maxTokens,
          stream: stream,
          deepThink: deepThink,
          onTextDelta: onTextDelta,
          onReasoningDelta: onReasoningDelta,
          cancel: cancel,
        ).timeout(Duration(seconds: provider.timeoutSec <= 0 ? 90 : provider.timeoutSec));
        if (raw.text.trim().isEmpty) {
          throw AiError(AiErrorKind.invalidOutput, '模型返回了空内容');
        }
        return raw;
      } on AiError catch (e) {
        last = e;
        if (e.kind == AiErrorKind.cancelled || !e.retryable) rethrow;
      } on TimeoutException {
        last = AiError(
          AiErrorKind.timeout,
          '请求超时（${provider.timeoutSec} 秒），可在厂商设置里调大超时时间',
        );
      } catch (e) {
        if (cancel?.isCancelled ?? false) {
          throw AiError(AiErrorKind.cancelled, '已取消');
        }
        if (isNetworkException(e)) {
          last = AiError(AiErrorKind.network, '网络连接失败：${_short(e.toString())}');
        } else {
          last = AiError(AiErrorKind.unknown, '请求异常：${_short(e.toString())}');
          throw last;
        }
      }
      if (attempt < tries - 1) {
        await Future<void>.delayed(Duration(
            milliseconds: last.kind == AiErrorKind.rateLimit ? 1500 : 600));
      }
    }
    throw last ?? AiError(AiErrorKind.unknown, '请求失败');
  }

  String _short(String s) {
    final t = s.replaceAll('\n', ' ').trim();
    return t.length <= 160 ? t : '${t.substring(0, 160)}…';
  }

  // ------------------------------ 协议适配 ------------------------------

  String _trim(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  String _openaiBase(String base) {
    var b = _trim(base);
    if (b.endsWith('/chat/completions')) {
      b = b.substring(0, b.length - '/chat/completions'.length);
    }
    return b;
  }

  String _anthropicBase(String base) {
    final b = _trim(base);
    if (b.endsWith('/v1')) return b;
    return '$b/v1';
  }

  String _geminiBase(String base) {
    final b = _trim(base);
    if (RegExp(r'/v1(beta)?$').hasMatch(b)) return b;
    return '$b/v1beta';
  }

  String _ollamaBase(String base) {
    final b = _trim(base);
    if (b.endsWith('/api')) return b.substring(0, b.length - 4);
    return b;
  }

  String _stripModelsPrefix(String id) {
    var s = id.trim();
    if (s.startsWith('models/')) s = s.substring('models/'.length);
    return s;
  }

  Map<String, String> _headers(ProviderConfig cfg, {bool includeAuth = true}) {
    final key = (getApiKey(cfg.id) ?? '').trim();
    final h = <String, String>{'Content-Type': 'application/json'};
    if (includeAuth && key.isNotEmpty) {
      switch (cfg.protocol) {
        case 'anthropic':
          h['x-api-key'] = key;
          h['anthropic-version'] = '2023-06-01';
          break;
        case 'gemini':
          h['x-goog-api-key'] = key;
          break;
        case 'ollama':
          h['Authorization'] = 'Bearer $key';
          break;
        default:
          h['Authorization'] = 'Bearer $key';
          if (cfg.orgId.trim().isNotEmpty) {
            h['OpenAI-Organization'] = cfg.orgId.trim();
          }
      }
    }
    if (cfg.protocol == 'anthropic') {
      h.putIfAbsent('anthropic-version', () => '2023-06-01');
    }
    h.addAll(cfg.customHeaders);
    return h;
  }

  Future<_RawReply> _requestOnce(
    _Target target, {
    required String system,
    required String user,
    required double temperature,
    required double topP,
    required int maxTokens,
    required bool stream,
    bool deepThink = false,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
    required CancelToken? cancel,
  }) async {
    final cfg = target.provider;
    final model = target.model.id;
    final client = createHttpClient(cfg.proxy);
    void closeClient() {
      try {
        client.close();
      } catch (_) {}
    }

    if (cancel != null) cancel.addListener(closeClient);
    try {
      switch (cfg.protocol) {
        case 'anthropic':
          return await _requestAnthropic(client, cfg, model, system, user,
              temperature, topP, maxTokens, stream, cancel, onTextDelta,
              onReasoningDelta);
        case 'gemini':
          return await _requestGemini(client, cfg, model, system, user,
              temperature, topP, maxTokens, stream, cancel, onTextDelta,
              onReasoningDelta);
        case 'ollama':
          return await _requestOllama(client, cfg, model, system, user,
              temperature, topP, maxTokens, stream, cancel, onTextDelta,
              onReasoningDelta);
        default:
          return await _requestOpenAi(client, cfg, model, system, user,
              temperature, topP, maxTokens, stream, deepThink, cancel,
              onTextDelta, onReasoningDelta);
      }
    } finally {
      if (cancel != null) cancel.removeListener(closeClient);
      closeClient();
    }
  }

  Future<String> _readBody(http.StreamedResponse resp) async =>
      utf8.decode(await resp.stream.toBytes(), allowMalformed: true);

  Future<_RawReply> _requestOpenAi(
    http.Client client,
    ProviderConfig cfg,
    String model,
    String system,
    String user,
    double temperature,
    double topP,
    int maxTokens,
    bool stream,
    bool deepThink,
    CancelToken? cancel,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
  ) async {
    final url =
        '${_openaiBase(cfg.baseUrl)}/chat/completions';
    final headers = _headers(cfg);
    final body = <String, dynamic>{
      'model': model,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      'temperature': temperature,
      'top_p': topP,
      'max_tokens': maxTokens,
      'stream': stream,
    };
    if (deepThink) {
      final id = model.toLowerCase();
      if (RegExp(r'^(o1|o3|o4|gpt-5)').hasMatch(id)) {
        body['reasoning_effort'] = 'high';
      }
      if (cfg.presetId == 'openrouter') {
        body['reasoning'] = {'effort': 'high'};
      }
    }
    if (!stream) {
      final resp = await client.post(Uri.parse(url),
          headers: headers, body: jsonEncode(body));
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
      final map = _decodeJsonMap(text);
      var out = '';
      var reasoning = '';
      final choices = map['choices'];
      if (choices is List && choices.isNotEmpty) {
        final msg = jMap(jMap(choices[0])['message']);
        out = _contentText(msg['content']);
        reasoning = _reasoningText(msg);
      }
      final usage = jMap(map['usage']);
      final pt = jInt(usage['prompt_tokens']);
      final ct = jInt(usage['completion_tokens']);
      return _RawReply(
        out,
        pt > 0 ? pt : estimateTokens(system + user),
        ct > 0 ? ct : estimateTokens(out),
        reasoning: reasoning,
      );
    }

    final req = http.Request('POST', Uri.parse(url))
      ..headers.addAll(headers)
      ..body = jsonEncode(body);
    final resp = await client.send(req);
    if (resp.statusCode >= 400) {
      throw _httpError(resp.statusCode, await _readBody(resp));
    }
    final buf = StringBuffer();
    final rbuf = StringBuffer();
    var pt = 0;
    var ct = 0;
    await for (final line in resp.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (cancel?.isCancelled ?? false) {
        throw AiError(AiErrorKind.cancelled, '已取消');
      }
      final s = line.trim();
      if (!s.startsWith('data:')) continue;
      final payload = s.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      try {
        final map = jMap(jsonDecode(payload));
        final choices = map['choices'];
        if (choices is List && choices.isNotEmpty) {
          final delta = jMap(jMap(choices[0])['delta']);
          final piece = delta['content'];
          if (piece is String) {
            if (piece.isNotEmpty) {
              buf.write(piece);
              onTextDelta?.call(piece);
            }
          } else if (piece is List) {
            final t = _contentText(piece);
            if (t.isNotEmpty) {
              buf.write(t);
              onTextDelta?.call(t);
            }
          }
          final rp = delta['reasoning_content'] ?? delta['reasoning'];
          if (rp is String && rp.isNotEmpty) {
            rbuf.write(rp);
            onReasoningDelta?.call(rp);
          }
        }
        final usage = jMap(map['usage']);
        if (usage.isNotEmpty) {
          final p = jInt(usage['prompt_tokens']);
          final c = jInt(usage['completion_tokens']);
          if (p > 0) pt = p;
          if (c > 0) ct = c;
        }
      } catch (_) {
        // 忽略无法解析的 SSE 行
      }
    }
    final out = buf.toString();
    return _RawReply(
      out,
      pt > 0 ? pt : estimateTokens(system + user),
      ct > 0 ? ct : estimateTokens(out),
      reasoning: rbuf.toString().trim(),
    );
  }

  Future<_RawReply> _requestAnthropic(
    http.Client client,
    ProviderConfig cfg,
    String model,
    String system,
    String user,
    double temperature,
    double topP,
    int maxTokens,
    bool stream,
    CancelToken? cancel,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
  ) async {
    final url = '${_anthropicBase(cfg.baseUrl)}/messages';
    final body = <String, dynamic>{
      'model': model,
      'max_tokens': maxTokens,
      'system': system,
      'messages': [
        {'role': 'user', 'content': user},
      ],
      'temperature': temperature,
      'top_p': topP,
    };
    if (!stream) {
      final resp = await client.post(Uri.parse(url),
          headers: _headers(cfg), body: jsonEncode(body));
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
      final map = _decodeJsonMap(text);
      final content = map['content'];
      final buf = StringBuffer();
      final rbuf = StringBuffer();
      if (content is List) {
        for (final c in content) {
          final m = jMap(c);
          if (jStr(m['type']) == 'thinking') {
            rbuf.write(jStr(m['thinking'], jStr(m['text'])));
          } else if (jStr(m['type'], 'text') == 'text' || m['text'] != null) {
            buf.write(jStr(m['text']));
          }
        }
      }
      final out = buf.toString();
      final usage = jMap(map['usage']);
      final pt = jInt(usage['input_tokens']);
      final ct = jInt(usage['output_tokens']);
      return _RawReply(
        out,
        pt > 0 ? pt : estimateTokens(system + user),
        ct > 0 ? ct : estimateTokens(out),
        reasoning: rbuf.toString().trim(),
      );
    }
    body['stream'] = true;
    final req = http.Request('POST', Uri.parse(url))
      ..headers.addAll(_headers(cfg))
      ..body = jsonEncode(body);
    final resp = await client.send(req);
    if (resp.statusCode >= 400) {
      throw _httpError(resp.statusCode, await _readBody(resp));
    }
    final buf = StringBuffer();
    final rbuf = StringBuffer();
    var pt = 0;
    var ct = 0;
    await for (final line in resp.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (cancel?.isCancelled ?? false) {
        throw AiError(AiErrorKind.cancelled, '已取消');
      }
      final s = line.trim();
      if (!s.startsWith('data:')) continue;
      final payload = s.substring(5).trim();
      if (payload.isEmpty) continue;
      try {
        final map = jMap(jsonDecode(payload));
        final type = jStr(map['type']);
        if (type == 'message_start') {
          final usage = jMap(jMap(map['message'])['usage']);
          final p = jInt(usage['input_tokens']);
          if (p > 0) pt = p;
        } else if (type == 'content_block_delta') {
          final delta = jMap(map['delta']);
          final dtype = jStr(delta['type']);
          if (dtype == 'text_delta') {
            final piece = jStr(delta['text']);
            if (piece.isNotEmpty) {
              buf.write(piece);
              onTextDelta?.call(piece);
            }
          } else if (dtype == 'thinking_delta') {
            final piece = jStr(delta['thinking']);
            if (piece.isNotEmpty) {
              rbuf.write(piece);
              onReasoningDelta?.call(piece);
            }
          }
        } else if (type == 'message_delta') {
          final usage = jMap(map['usage']);
          final c = jInt(usage['output_tokens']);
          if (c > 0) ct = c;
        } else if (type == 'error') {
          throw AiError(
              AiErrorKind.server,
              jStr(jMap(map['error'])['message'],
                  jStr(map['message'])));
        }
      } catch (e) {
        if (e is AiError) rethrow;
      }
    }
    final out = buf.toString();
    return _RawReply(
      out,
      pt > 0 ? pt : estimateTokens(system + user),
      ct > 0 ? ct : estimateTokens(out),
      reasoning: rbuf.toString().trim(),
    );
  }

  Future<_RawReply> _requestGemini(
    http.Client client,
    ProviderConfig cfg,
    String model,
    String system,
    String user,
    double temperature,
    double topP,
    int maxTokens,
    bool stream,
    CancelToken? cancel,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
  ) async {
    final mid = _stripModelsPrefix(model);
    final base = _geminiBase(cfg.baseUrl);
    final body = <String, dynamic>{
      'systemInstruction': {
        'parts': [
          {'text': system}
        ]
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': user}
          ]
        }
      ],
      'generationConfig': {
        'temperature': temperature,
        'topP': topP,
        'maxOutputTokens': maxTokens,
      },
    };
    if (!stream) {
      final url = '$base/models/${Uri.encodeComponent(mid)}:generateContent';
      final resp = await client.post(Uri.parse(url),
          headers: _headers(cfg), body: jsonEncode(body));
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
      final map = _decodeJsonMap(text);
      final buf = StringBuffer();
      final rbuf = StringBuffer();
      final candidates = map['candidates'];
      if (candidates is List && candidates.isNotEmpty) {
        final content = jMap(jMap(candidates[0])['content']);
        final parts = content['parts'];
        if (parts is List) {
          for (final p in parts) {
            final m = jMap(p);
            if (m['text'] != null) {
              if (m['thought'] == true) {
                rbuf.write(jStr(m['text']));
              } else {
                buf.write(jStr(m['text']));
              }
            }
          }
        }
      }
      final out = buf.toString();
      final usage = jMap(map['usageMetadata']);
      final pt = jInt(usage['promptTokenCount']);
      final ct = jInt(usage['candidatesTokenCount']);
      return _RawReply(
        out,
        pt > 0 ? pt : estimateTokens(system + user),
        ct > 0 ? ct : estimateTokens(out),
        reasoning: rbuf.toString().trim(),
      );
    }
    final url =
        '$base/models/${Uri.encodeComponent(mid)}:streamGenerateContent?alt=sse';
    final req = http.Request('POST', Uri.parse(url))
      ..headers.addAll(_headers(cfg))
      ..body = jsonEncode(body);
    final resp = await client.send(req);
    if (resp.statusCode >= 400) {
      throw _httpError(resp.statusCode, await _readBody(resp));
    }
    final buf = StringBuffer();
    final rbuf = StringBuffer();
    var pt = 0;
    var ct = 0;
    await for (final line in resp.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (cancel?.isCancelled ?? false) {
        throw AiError(AiErrorKind.cancelled, '已取消');
      }
      final s = line.trim();
      if (!s.startsWith('data:')) continue;
      final payload = s.substring(5).trim();
      if (payload.isEmpty) continue;
      try {
        final map = jMap(jsonDecode(payload));
        final candidates = map['candidates'];
        if (candidates is List && candidates.isNotEmpty) {
          final content = jMap(jMap(candidates[0])['content']);
          final parts = content['parts'];
          if (parts is List) {
            for (final p in parts) {
              final m = jMap(p);
              if (m['text'] == null) continue;
              final piece = jStr(m['text']);
              if (piece.isEmpty) continue;
              if (m['thought'] == true) {
                rbuf.write(piece);
                onReasoningDelta?.call(piece);
              } else {
                buf.write(piece);
                onTextDelta?.call(piece);
              }
            }
          }
        }
        final usage = jMap(map['usageMetadata']);
        if (usage.isNotEmpty) {
          final p = jInt(usage['promptTokenCount']);
          final c = jInt(usage['candidatesTokenCount']);
          if (p > 0) pt = p;
          if (c > 0) ct = c;
        }
      } catch (e) {
        if (e is AiError) rethrow;
      }
    }
    final out = buf.toString();
    return _RawReply(
      out,
      pt > 0 ? pt : estimateTokens(system + user),
      ct > 0 ? ct : estimateTokens(out),
      reasoning: rbuf.toString().trim(),
    );
  }

  Future<_RawReply> _requestOllama(
    http.Client client,
    ProviderConfig cfg,
    String model,
    String system,
    String user,
    double temperature,
    double topP,
    int maxTokens,
    bool stream,
    CancelToken? cancel,
    void Function(String delta)? onTextDelta,
    void Function(String delta)? onReasoningDelta,
  ) async {
    final url = '${_ollamaBase(cfg.baseUrl)}/api/chat';
    final body = <String, dynamic>{
      'model': model,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      'stream': stream,
      'options': {
        'temperature': temperature,
        'top_p': topP,
        'num_predict': maxTokens,
      },
    };
    if (!stream) {
      final resp = await client.post(Uri.parse(url),
          headers: _headers(cfg), body: jsonEncode(body));
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
      final map = _decodeJsonMap(text);
      final msg = jMap(map['message']);
      final out = _contentText(msg['content']);
      final pt = jInt(map['prompt_eval_count']);
      final ct = jInt(map['eval_count']);
      return _RawReply(
        out,
        pt > 0 ? pt : estimateTokens(system + user),
        ct > 0 ? ct : estimateTokens(out),
        reasoning: jStr(msg['thinking']).trim(),
      );
    }
    final req = http.Request('POST', Uri.parse(url))
      ..headers.addAll(_headers(cfg))
      ..body = jsonEncode(body);
    final resp = await client.send(req);
    if (resp.statusCode >= 400) {
      throw _httpError(resp.statusCode, await _readBody(resp));
    }
    final outcome = await _readOllamaStream(
        resp, cancel, onTextDelta, onReasoningDelta);
    return _RawReply(
      outcome.text,
      outcome.promptTokens > 0
          ? outcome.promptTokens
          : estimateTokens(system + user),
      outcome.completionTokens > 0
          ? outcome.completionTokens
          : estimateTokens(outcome.text),
      reasoning: outcome.reasoning,
    );
  }

  Future<_StreamOutcome> _readOllamaStream(
      http.StreamedResponse resp,
      CancelToken? cancel,
      void Function(String delta)? onTextDelta,
      void Function(String delta)? onReasoningDelta) async {
    final buf = StringBuffer();
    final rbuf = StringBuffer();
    var pt = 0;
    var ct = 0;
    await for (final line in resp.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (cancel?.isCancelled ?? false) {
        throw AiError(AiErrorKind.cancelled, '已取消');
      }
      final s = line.trim();
      if (s.isEmpty) continue;
      try {
        final map = jMap(jsonDecode(s));
        if (map['error'] != null) {
          throw AiError(AiErrorKind.server, jStr(map['error']));
        }
        final msg = jMap(map['message']);
        final piece = _contentText(msg['content']);
        if (piece.isNotEmpty) {
          buf.write(piece);
          onTextDelta?.call(piece);
        }
        final th = msg['thinking'];
        if (th is String && th.isNotEmpty) {
          rbuf.write(th);
          onReasoningDelta?.call(th);
        }
        final p = jInt(map['prompt_eval_count']);
        final c = jInt(map['eval_count']);
        if (p > 0) pt = p;
        if (c > 0) ct = c;
      } catch (e) {
        if (e is AiError) rethrow;
      }
    }
    return _StreamOutcome(buf.toString(), pt, ct,
        reasoning: rbuf.toString().trim());
  }

  Map<String, dynamic> _decodeJsonMap(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    throw AiError(AiErrorKind.invalidOutput, '接口返回了无法解析的响应');
  }

  String _reasoningText(Map<String, dynamic> msg) {
    final r = msg['reasoning_content'] ?? msg['reasoning'] ?? msg['thinking'];
    if (r is String) return r.trim();
    if (r is Map) {
      final t = r['content'] ?? r['text'] ?? r['summary'];
      if (t is String) return t.trim();
      if (t is List) return _contentText(t).trim();
    }
    return '';
  }

  String _contentText(dynamic c) {
    if (c is String) return c;
    if (c is List) {
      final buf = StringBuffer();
      for (final item in c) {
        if (item is String) {
          buf.write(item);
        } else if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          if (m['text'] is String) {
            buf.write(m['text']);
          } else if (m['text'] is Map) {
            buf.write(jStr(jMap(m['text'])['value']));
          }
        }
      }
      return buf.toString();
    }
    return '';
  }

  AiError _httpError(int status, String body) {
    var msg = '';
    try {
      final m = jMap(jsonDecode(body));
      final e = m['error'];
      if (e is Map) {
        msg = jStr(jMap(e)['message']);
      } else if (e is String) {
        msg = e;
      }
      if (msg.isEmpty) msg = jStr(m['message']);
      if (msg.isEmpty) msg = jStr(m['msg']);
    } catch (_) {}
    if (msg.isEmpty) msg = body.replaceAll('\n', ' ').trim();
    if (msg.length > 240) msg = '${msg.substring(0, 240)}…';
    final low = body.toLowerCase();
    AiErrorKind kind;
    if (status == 401 || status == 403) {
      kind = AiErrorKind.auth;
    } else if (status == 404) {
      kind = AiErrorKind.modelNotFound;
    } else if (status == 402) {
      kind = AiErrorKind.insufficientQuota;
    } else if (status == 429) {
      kind = (low.contains('quota') ||
              low.contains('insufficient') ||
              low.contains('balance') ||
              low.contains('余额') ||
              low.contains('credit') ||
              low.contains('billing'))
          ? AiErrorKind.insufficientQuota
          : AiErrorKind.rateLimit;
    } else if (status >= 500) {
      kind = AiErrorKind.server;
    } else if (low.contains('quota') ||
        low.contains('insufficient') ||
        low.contains('余额')) {
      kind = AiErrorKind.insufficientQuota;
    } else if (low.contains('model') &&
        (low.contains('not found') ||
            low.contains('not exist') ||
            low.contains('does not exist') ||
            low.contains('unknown'))) {
      kind = AiErrorKind.modelNotFound;
    } else {
      kind = AiErrorKind.unknown;
    }
    return AiError(kind, msg.isEmpty ? 'HTTP $status' : msg,
        httpStatus: status, code: '$status');
  }

  // ------------------------------ 拉取模型 ------------------------------

  Future<RawFetchResult> fetchModels(ProviderConfig cfg,
      {CancelToken? cancel}) async {
    if (cancel?.isCancelled ?? false) {
      return const RawFetchResult(ok: false, errorKind: AiErrorKind.cancelled, message: '已取消');
    }
    if (cfg.baseUrl.trim().isEmpty) {
      return const RawFetchResult(
          ok: false, errorKind: AiErrorKind.unknown, message: '请先填写 Base URL');
    }
    final client = createHttpClient(cfg.proxy);
    void closeClient() {
      try {
        client.close();
      } catch (_) {}
    }

    if (cancel != null) cancel.addListener(closeClient);
    try {
      final timeout = Duration(seconds: cfg.timeoutSec <= 0 ? 30 : cfg.timeoutSec);
      switch (cfg.protocol) {
        case 'ollama':
          return await _fetchOllama(client, cfg, timeout);
        case 'anthropic':
          return await _fetchAnthropic(client, cfg, timeout);
        case 'gemini':
          return await _fetchGemini(client, cfg, timeout);
        default:
          return await _fetchOpenAi(client, cfg, timeout);
      }
    } catch (e) {
      if (cancel?.isCancelled ?? false) {
        return const RawFetchResult(
            ok: false, errorKind: AiErrorKind.cancelled, message: '已取消');
      }
      if (e is AiError) {
        return RawFetchResult(
            ok: false,
            errorKind: e.kind,
            httpStatus: e.httpStatus,
            message: e.message);
      }
      if (e is TimeoutException) {
        return RawFetchResult(
            ok: false, errorKind: AiErrorKind.timeout, message: '拉取模型超时');
      }
      return RawFetchResult(
        ok: false,
        errorKind: isNetworkException(e) ? AiErrorKind.network : AiErrorKind.unknown,
        message: isNetworkException(e) ? '网络连接失败：${_short(e.toString())}' : _short(e.toString()),
      );
    } finally {
      if (cancel != null) cancel.removeListener(closeClient);
      closeClient();
    }
  }

  Future<RawFetchResult> _fetchOpenAi(
      http.Client client, ProviderConfig cfg, Duration timeout) async {
    var base = _openaiBase(cfg.baseUrl);
    final resp = await client
        .get(Uri.parse('$base/models'), headers: _headers(cfg))
        .timeout(timeout);
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
    final map = _decodeJsonMap(text);
    final raw = map['data'] is List ? map['data'] : map['models'];
    final models = <RawModel>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is String) {
          final id = _stripModelsPrefix(item);
          if (id.isEmpty) continue;
          models.add(RawModel(
            id: id,
            displayName: id,
            capabilities: inferCapabilities(id, protocol: cfg.protocol),
          ));
          continue;
        }
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final id = _stripModelsPrefix(jStr(m['id'], jStr(m['name'])));
        if (id.isEmpty) continue;
        var ctx = jInt(m['context_length'],
            jInt(m['context_window'], jInt(m['max_context_length'])));
        final top = jMap(m['top_provider']);
        if (ctx == 0 && top.isNotEmpty) {
          ctx = jInt(top['context_length']);
        }
        models.add(RawModel(
          id: id,
          displayName: jStr(m['display_name'], jStr(m['name'], id)),
          capabilities: inferCapabilities(id, protocol: cfg.protocol),
          contextWindow: ctx,
        ));
      }
    }
    return RawFetchResult(ok: true, models: models, httpStatus: resp.statusCode);
  }

  Future<RawFetchResult> _fetchAnthropic(
      http.Client client, ProviderConfig cfg, Duration timeout) async {
    final base = _anthropicBase(cfg.baseUrl);
    final resp = await client
        .get(Uri.parse('$base/models?limit=1000'), headers: _headers(cfg))
        .timeout(timeout);
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
    final map = _decodeJsonMap(text);
    final raw = map['data'];
    final models = <RawModel>[];
    if (raw is List) {
      for (final item in raw) {
        final m = jMap(item);
        final id = _stripModelsPrefix(jStr(m['id']));
        if (id.isEmpty) continue;
        models.add(RawModel(
          id: id,
          displayName: jStr(m['display_name'], id),
          capabilities: inferCapabilities(id, protocol: 'anthropic'),
        ));
      }
    }
    return RawFetchResult(ok: true, models: models, httpStatus: resp.statusCode);
  }

  Future<RawFetchResult> _fetchGemini(
      http.Client client, ProviderConfig cfg, Duration timeout) async {
    final base = _geminiBase(cfg.baseUrl);
    final resp = await client
        .get(Uri.parse('$base/models?pageSize=1000'), headers: _headers(cfg))
        .timeout(timeout);
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
    final map = _decodeJsonMap(text);
    final raw = map['models'];
    final models = <RawModel>[];
    if (raw is List) {
      for (final item in raw) {
        final m = jMap(item);
        final id = _stripModelsPrefix(jStr(m['name'], jStr(m['id'])));
        if (id.isEmpty) continue;
        final methods = jStrs(m['supportedGenerationMethods']);
        if (methods.isNotEmpty &&
            !methods.contains('generateContent') &&
            !methods.contains('streamGenerateContent')) {
          continue;
        }
        models.add(RawModel(
          id: id,
          displayName: jStr(m['displayName'], id),
          capabilities: inferCapabilities(id, protocol: 'gemini'),
          contextWindow: jInt(m['inputTokenLimit']),
        ));
      }
    }
    return RawFetchResult(ok: true, models: models, httpStatus: resp.statusCode);
  }

  Future<RawFetchResult> _fetchOllama(
      http.Client client, ProviderConfig cfg, Duration timeout) async {
    final base = _ollamaBase(cfg.baseUrl);
    final resp = await client
        .get(Uri.parse('$base/api/tags'), headers: _headers(cfg))
        .timeout(timeout);
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode >= 400) throw _httpError(resp.statusCode, text);
    final map = _decodeJsonMap(text);
    final raw = map['models'];
    final models = <RawModel>[];
    if (raw is List) {
      for (final item in raw) {
        final m = jMap(item);
        final id = jStr(m['name'], jStr(m['model']));
        if (id.isEmpty) continue;
        models.add(RawModel(
          id: id,
          displayName: id,
          capabilities: inferCapabilities(id, protocol: 'ollama'),
        ));
      }
    }
    return RawFetchResult(ok: true, models: models, httpStatus: resp.statusCode);
  }

  // ------------------------------ 测试连接 ------------------------------

  Future<ConnResult> testConnection(ProviderConfig cfg) async {
    final sw = Stopwatch()..start();
    final fetched = await fetchModels(cfg);
    sw.stop();
    if (fetched.ok) {
      return ConnResult(
        ok: true,
        message: fetched.models.isEmpty
            ? '连接成功，但 /models 未返回模型（可手动添加模型 ID）'
            : '连接成功，拉取到 ${fetched.models.length} 个模型',
        httpStatus: fetched.httpStatus,
        latencyMs: sw.elapsedMilliseconds,
        modelCount: fetched.models.length,
      );
    }
    // 某些兼容网关没有 /models：退化为一次最小对话请求
    final fallbackModel = cfg.seedModels.isNotEmpty ? cfg.seedModels.first : 'gpt-4o-mini';
    final target = _Target(
      cfg,
      ModelInfo(
        id: fallbackModel,
        displayName: fallbackModel,
        providerId: cfg.id,
        source: 'preset',
        capabilities: inferCapabilities(fallbackModel, protocol: cfg.protocol),
      ),
    );
    final sw2 = Stopwatch()..start();
    try {
      final reply = await _callWithRetry(
        target,
        system: 'You are a connection test. Reply with: pong',
        user: 'ping',
        temperature: 0,
        topP: 1,
        maxTokens: 8,
        stream: false,
        cancel: null,
        additionalRetries: 0,
      );
      sw2.stop();
      return ConnResult(
        ok: true,
        message: '连接成功（最小对话请求，模型 $fallbackModel，返回「${_short(reply.text)}」）',
        httpStatus: 200,
        latencyMs: sw.elapsedMilliseconds + sw2.elapsedMilliseconds,
        modelCount: 0,
      );
    } on AiError catch (e) {
      sw2.stop();
      return ConnResult(
        ok: false,
        message: '${fetched.errorKind.label}：${fetched.message.isEmpty ? e.message : fetched.message}',
        httpStatus: fetched.httpStatus > 0 ? fetched.httpStatus : e.httpStatus,
        latencyMs: sw.elapsedMilliseconds + sw2.elapsedMilliseconds,
      );
    }
  }
}
