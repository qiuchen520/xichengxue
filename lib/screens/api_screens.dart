import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/templates.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

String protoLabel(String p) => switch (p) {
      'openai' => 'OpenAI 兼容',
      'anthropic' => 'Anthropic',
      'gemini' => 'Gemini',
      'ollama' => 'Ollama',
      _ => p,
    };

String sourceLabel(String s) => switch (s) {
      'preset' => '预设',
      'fetched' => '拉取',
      'manual' => '手动',
      _ => s,
    };

// ===========================================================================
// API 设置
// ===========================================================================

class ApiSettingsScreen extends StatefulWidget {
  const ApiSettingsScreen({super.key});

  @override
  State<ApiSettingsScreen> createState() => _ApiSettingsScreenState();
}

class _ApiSettingsScreenState extends State<ApiSettingsScreen> {
  bool _busy = false;
  String? _busyId;

  Future<void> _add() async {
    final presetId = await showAppSheet<String>(
      context,
      title: '选择厂商预设',
      heightFactor: 0.9,
      builder: (ctx) => _ProviderPicker(),
    );
    if (presetId == null || !mounted) return;
    final preset = providerPresets().firstWhere(
      (p) => p.id == presetId,
      orElse: () => providerPresets().last,
    );
    final ok = await showAppSheet<bool>(
      context,
      title: '添加厂商 · ${preset.name}',
      heightFactor: 0.92,
      builder: (ctx) => _ProviderForm(preset: preset),
    );
    if (ok == true && mounted) {
      showSnack(context, '已保存「${preset.name}」，建议先测试连接，再拉取模型');
    }
  }

  Future<void> _edit(ProviderConfig cfg) async {
    final ok = await showAppSheet<bool>(
      context,
      title: '编辑厂商 · ${cfg.name}',
      heightFactor: 0.92,
      builder: (ctx) => _ProviderForm(existing: cfg),
    );
    if (ok == true && mounted) showSnack(context, '已保存配置');
  }

  Future<void> _test(ProviderConfig cfg) async {
    final state = context.read<AppState>();
    setState(() {
      _busy = true;
      _busyId = cfg.id;
    });
    final r = await state.testProvider(cfg.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyId = null;
    });
    showSnack(
      context,
      r.ok
          ? '「${cfg.name}」连接成功：${r.message}（${r.latencyMs}ms）'
          : '「${cfg.name}」连接失败：${r.message}',
    );
  }

  Future<void> _export() async {
    final state = context.read<AppState>();
    final text = state.exportConfigJson();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      showSnack(context, '已复制脱敏配置 JSON（不含 API Key）到剪贴板');
    }
  }

  Future<void> _import() async {
    final state = context.read<AppState>();
    final text = await promptContentDialog(
      context,
      title: '导入配置 JSON',
      hint: '粘贴之前导出的脱敏配置 JSON（API Key 需重新填写）',
      minLines: 5,
      maxLines: 12,
    );
    if (text == null || text.trim().isEmpty) return;
    state.importConfigJson(text.trim());
  }

  Future<void> _delete(ProviderConfig cfg) async {
    final state = context.read<AppState>();
    final count = state.modelsForProvider(cfg.id).length;
    final ok = await confirmDialog(
      context,
      title: '删除厂商「${cfg.name}」？',
      message:
          '会同时移除它的 $count 个模型与本地 API Key（不会删除历史用量与请求日志，日志里只有模型名、耗时、token、错误码）。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok) return;
    state.deleteProvider(cfg.id);
    if (mounted) showSnack(context, '已删除厂商配置');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    return Scaffold(
      appBar: AppBar(
        title: const Text('API 设置'),
        actions: [
          IconButton(
            tooltip: '导出脱敏配置',
            onPressed: _export,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: '导入配置',
            onPressed: _import,
            icon: const Icon(Icons.file_download_outlined),
          ),
        ],
      ),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.accentSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, size: 17, color: pal.accentDeep),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'API Key 只保存在本机系统安全存储里，不写入日志、不随配置导出；请求日志只保留模型、耗时、token 与错误码。厂商预设只是模板：Base URL、协议、种子模型都可改，模型以「拉取模型 / 手动添加」的结果为准。',
                    style: TextStyle(
                        fontSize: 12, color: pal.accentDeep, height: 1.55),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('已配置 ${state.data.providers.length} 个厂商',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: pal.text)),
              const Spacer(),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加厂商'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (state.data.providers.isEmpty)
            EmptyHint(
              icon: Icons.key_off_outlined,
              title: '还没有配置 API',
              subtitle: '支持 OpenAI、Anthropic、Gemini、DeepSeek、通义千问、智谱、Kimi、MiniMax、千帆、星火、OpenRouter、SiliconFlow、Together、Groq、Fireworks、Ollama、LM Studio、vLLM 与自定义 OpenAI 兼容接口。\n不配置也能离线编辑、检查、快照与导出。',
              action: FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加第一个厂商'),
              ),
            )
          else
            for (final cfg in state.data.providers)
              _providerCard(context, state, cfg),
        ],
      )),
    );
  }

  Widget _providerCard(BuildContext context, AppState state, ProviderConfig cfg) {
    final pal = context.pal;
    final hasKey = state.hasApiKey(cfg.id);
    final models = state.modelsForProvider(cfg.id);
    final enabledCount = models.where((m) => m.enabled && !m.hidden).length;
    final conn = state.connResults[cfg.id];
    final busy = _busy && _busyId == cfg.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: cfg.isDefault ? pal.accent.withValues(alpha: .5) : pal.line,
          width: cfg.isDefault ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: pal.cardAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  cfg.name.isEmpty ? '?' : cfg.name.characters.first.toUpperCase(),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: pal.ink),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            cfg.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: pal.text),
                          ),
                        ),
                        const SizedBox(width: 5),
                        if (cfg.isDefault) Pill('默认', color: pal.accentDeep),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${protoLabel(cfg.protocol)} · ${cfg.baseUrl.isEmpty ? '未填 Base URL' : cfg.baseUrl}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: pal.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Pill(
                hasKey ? '已填 Key' : (cfg.protocol == 'ollama' ? '免 Key' : '未填 Key'),
                color: hasKey || cfg.protocol == 'ollama' ? pal.good : pal.warn,
                icon: hasKey ? Icons.key_rounded : Icons.key_off_outlined,
              ),
              Pill('启用模型 $enabledCount / ${models.length}',
                  color: pal.ink),
              Pill('超时 ${cfg.timeoutSec}s · 重试 ${cfg.retries}',
                  color: pal.muted),
            ],
          ),
          if (conn != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  conn.ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                  size: 15,
                  color: conn.ok ? pal.good : pal.bad,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    conn.ok
                        ? '${conn.message}${conn.latencyMs > 0 ? ' · ${conn.latencyMs}ms' : ''}'
                        : '${conn.message}${conn.httpStatus > 0 ? '（HTTP ${conn.httpStatus}）' : ''}',
                    style: TextStyle(
                        fontSize: 11.5,
                        color: conn.ok ? pal.good : pal.bad,
                        height: 1.45),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 9),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              _btn(
                context,
                busy ? '测试中…' : '测试连接',
                Icons.wifi_tethering_rounded,
                busy ? null : () => _test(cfg),
                primary: true,
              ),
              _btn(context, '拉取模型 / 管理模型', Icons.cloud_download_outlined, () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ModelManagementScreen(initialProviderId: cfg.id),
                ));
              }),
              _btn(context, '编辑', Icons.edit_outlined, () => _edit(cfg)),
              if (!cfg.isDefault)
                _btn(context, '设为默认', Icons.star_outline_rounded, () {
                  state.setDefaultProvider(cfg.id);
                  showSnack(context, '已设为默认厂商');
                }),
              _btn(context, '删除', Icons.delete_outline_rounded,
                  () => _delete(cfg),
                  danger: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _btn(BuildContext context, String label, IconData icon,
      VoidCallback? onTap, {bool danger = false, bool primary = false}) {
    final pal = context.pal;
    final c = danger ? pal.bad : (primary ? pal.accentDeep : pal.ink);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: primary
              ? pal.accentSoft
              : (danger ? pal.bad.withValues(alpha: .07) : pal.bg),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
              color: danger
                  ? pal.bad.withValues(alpha: .3)
                  : (primary ? pal.accent.withValues(alpha: .4) : pal.line)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: c),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 12, color: c, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _ProviderPicker extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final presets = providerPresets();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
      itemCount: presets.length,
      itemBuilder: (ctx, i) {
        final p = presets[i];
        return InkWell(
          onTap: () => Navigator.pop(ctx, p.id),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: pal.bg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: pal.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: pal.cardAlt,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    p.name.characters.first,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: pal.ink),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(p.name,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: pal.text)),
                          const SizedBox(width: 6),
                          Pill(protoLabel(p.protocol), color: pal.muted),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${p.description}${p.baseUrl.isEmpty ? '' : ' · ${p.baseUrl}'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5, color: pal.muted, height: 1.4),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: pal.muted),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ProviderForm extends StatefulWidget {
  final ProviderPreset? preset;
  final ProviderConfig? existing;

  const _ProviderForm({this.preset, this.existing});

  @override
  State<_ProviderForm> createState() => _ProviderFormState();
}

class _ProviderFormState extends State<_ProviderForm> {
  late final TextEditingController _name;
  late final TextEditingController _baseUrl;
  late final TextEditingController _key;
  late final TextEditingController _org;
  late final TextEditingController _headers;
  late final TextEditingController _proxy;
  late final TextEditingController _timeout;
  late final TextEditingController _retries;
  late String _protocol;
  bool _showKey = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final p = widget.preset;
    _name = TextEditingController(text: e?.name ?? p?.name ?? '');
    _baseUrl = TextEditingController(text: e?.baseUrl ?? p?.baseUrl ?? '');
    _key = TextEditingController();
    _org = TextEditingController(text: e?.orgId ?? '');
    _headers = TextEditingController(
      text: e == null
          ? ''
          : e.customHeaders.entries.map((x) => '${x.key}: ${x.value}').join('\n'),
    );
    _proxy = TextEditingController(text: e?.proxy ?? '');
    _timeout = TextEditingController(text: '${e?.timeoutSec ?? 90}');
    _retries = TextEditingController(text: '${e?.retries ?? 1}');
    _protocol = e?.protocol ?? p?.protocol ?? 'openai';
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _key.dispose();
    _org.dispose();
    _headers.dispose();
    _proxy.dispose();
    _timeout.dispose();
    _retries.dispose();
    super.dispose();
  }

  Map<String, String> _parseHeaders() {
    final map = <String, String>{};
    for (final line in _headers.text.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      final idx = t.indexOf(':');
      if (idx <= 0) continue;
      final k = t.substring(0, idx).trim();
      final v = t.substring(idx + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) map[k] = v;
    }
    return map;
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    final name = _name.text.trim();
    final baseUrl = _baseUrl.text.trim();
    if (name.isEmpty) {
      showSnack(context, '请填写厂商名称');
      return;
    }
    if (baseUrl.isEmpty) {
      showSnack(context, '请填写 Base URL');
      return;
    }
    if (!baseUrl.startsWith('http://') && !baseUrl.startsWith('https://')) {
      showSnack(context, 'Base URL 需以 http:// 或 https:// 开头');
      return;
    }
    final timeout = int.tryParse(_timeout.text.trim()) ?? 90;
    final retries = int.tryParse(_retries.text.trim()) ?? 1;
    final key = _key.text.trim();
    final headers = _parseHeaders();
    if (_isEdit) {
      final e = widget.existing!;
      final cfg = e.copy()
        ..name = name
        ..protocol = _protocol
        ..baseUrl = baseUrl
        ..orgId = _org.text.trim()
        ..customHeaders = headers
        ..proxy = _proxy.text.trim()
        ..timeoutSec = timeout.clamp(5, 600)
        ..retries = retries.clamp(0, 5);
      state.updateProvider(cfg);
      if (key.isNotEmpty) await state.setApiKey(cfg.id, key);
    } else {
      final p = widget.preset;
      final created = state.addProvider(
        name: name,
        protocol: _protocol,
        baseUrl: baseUrl,
        presetId: p?.id ?? 'custom',
        apiKey: key,
        orgId: _org.text.trim(),
        customHeaders: headers,
        proxy: _proxy.text.trim(),
        timeoutSec: timeout.clamp(5, 600),
        retries: retries.clamp(0, 5),
        seedModels: p?.seedModels ?? const [],
      );
      if (key.isNotEmpty) await state.setApiKey(created.id, key);
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final p = widget.preset;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
            children: [
              if (p != null) ...[
                Text(p.description,
                    style: TextStyle(
                        fontSize: 12.5, color: pal.muted, height: 1.55)),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: '配置名称'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _protocol,
                      decoration: const InputDecoration(labelText: '协议类型'),
                      items: const [
                        DropdownMenuItem(
                            value: 'openai', child: Text('OpenAI 兼容')),
                        DropdownMenuItem(
                            value: 'anthropic', child: Text('Anthropic')),
                        DropdownMenuItem(value: 'gemini', child: Text('Gemini')),
                        DropdownMenuItem(value: 'ollama', child: Text('Ollama')),
                      ],
                      onChanged: (v) =>
                          setState(() => _protocol = v ?? _protocol),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _baseUrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: '如 https://api.deepseek.com/v1',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _key,
                obscureText: !_showKey,
                decoration: InputDecoration(
                  labelText: _isEdit ? 'API Key（留空表示不修改）' : 'API Key',
                  hintText: _isEdit
                      ? '已保存的 Key 不会回显；输入新 Key 可覆盖'
                      : (p?.authHint ?? '只保存在本机安全存储'),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _showKey
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                      color: pal.muted,
                    ),
                    onPressed: () => setState(() => _showKey = !_showKey),
                  ),
                ),
              ),
              if (_isEdit && _key.text.trim().isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5, left: 2),
                  child: Row(
                    children: [
                      Text('需要清除已保存的 Key？',
                          style: TextStyle(fontSize: 11.5, color: pal.muted)),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () async {
                          final ok = await confirmDialog(
                            context,
                            title: '清除 API Key？',
                            message: '将删除系统安全存储里这个厂商的 Key。',
                            confirmText: '清除',
                            danger: true,
                          );
                          if (ok && context.mounted) {
                            await context
                                .read<AppState>()
                                .setApiKey(widget.existing!.id, '');
                            if (context.mounted) showSnack(context, '已清除 API Key');
                          }
                        },
                        child: const Text('清除 Key',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _org,
                decoration: const InputDecoration(
                  labelText: '组织 ID（可选，OpenAI-Organization）',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _headers,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '自定义 Header（可选）',
                  hintText: '每行一个，如：X-Gateway-Key: xxx',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _proxy,
                      decoration: const InputDecoration(
                        labelText: '代理（可选，host:port）',
                        hintText: '如 127.0.0.1:7890（网页版由浏览器代理）',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _timeout,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '超时（秒）',
                        suffixText: '秒',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _retries,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '失败重试次数',
                        suffixText: '次',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '说明：厂商预设只作为模板；协议与 Base URL 可改。保存后可点「测试连接」和「拉取模型」，模型列表以拉取/手动添加为准，不写死下拉选项。',
                style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          decoration: BoxDecoration(
            color: pal.card,
            border: Border(top: BorderSide(color: pal.line)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(_isEdit ? '保存修改' : '保存配置'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// 模型管理
// ===========================================================================

class ModelManagementScreen extends StatefulWidget {
  final String? initialProviderId;

  const ModelManagementScreen({super.key, this.initialProviderId});

  @override
  State<ModelManagementScreen> createState() => _ModelManagementScreenState();
}

class _ModelManagementScreenState extends State<ModelManagementScreen> {
  String? _providerId;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _source = 'all';
  String _cap = '';
  bool _onlyNew = false;
  bool _loading = false;
  FetchOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    _providerId = widget.initialProviderId;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _fetch(String providerId) async {
    final state = context.read<AppState>();
    setState(() {
      _loading = true;
      _outcome = null;
    });
    final r = await state.fetchModels(providerId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _outcome = r;
    });
    if (r.ok) {
      showSnack(
          context, '拉取成功：共 ${r.fetchedCount} 个模型，新增 ${r.newCount} 个');
    } else {
      showSnack(context, '拉取失败：${r.errorKind.label}${r.httpStatus > 0 ? '（HTTP ${r.httpStatus}）' : ''}');
    }
  }

  Future<void> _addManual(String providerId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ManualModelDialog(providerId: providerId),
    );
    if (ok == true && mounted) showSnack(context, '已手动添加模型');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final providers = state.data.providers;
    if (providers.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('模型管理')),
        body: EmptyHint(
          icon: Icons.key_off_outlined,
          title: '先添加一个厂商配置',
          subtitle: '模型管理依赖厂商配置：Base URL、协议与 API Key。',
          action: FilledButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const ApiSettingsScreen(),
            )),
            icon: const Icon(Icons.key_rounded, size: 18),
            label: const Text('去 API 设置'),
          ),
        ),
      );
    }
    String? selected = _providerId;
    if (selected == null || !providers.any((p) => p.id == selected)) {
      selected = providers.first.id;
      _providerId = selected;
    }
    final String providerId = selected;
    final cfg = providers.firstWhere((p) => p.id == providerId);
    final all = state.modelsForProvider(providerId);
    final newKeys = state.newModelKeysByProvider[providerId] ?? <String>{};
    final q = _query.trim().toLowerCase();
    final filtered = all.where((m) {
      if (_source != 'all' && m.source != _source) return false;
      if (_cap.isNotEmpty && !m.capabilities.contains(_cap)) return false;
      if (_onlyNew && !newKeys.contains(m.key)) return false;
      if (q.isNotEmpty &&
          !m.id.toLowerCase().contains(q) &&
          !m.displayName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        if (a.hidden != b.hidden) return a.hidden ? 1 : -1;
        if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
        return a.id.compareTo(b.id);
      });
    final lastFetch = state.lastFetchedAt(providerId);
    final enabledCount = all.where((m) => m.enabled && !m.hidden).length;
    final manualCount = all.where((m) => m.source == 'manual').length;
    final outcome = _outcome;
    final enabledModels = state.data.models
        .where((m) => m.providerId == providerId && m.enabled && !m.hidden)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('模型管理'),
        actions: [
          IconButton(
            tooltip: 'API 设置',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const ApiSettingsScreen(),
            )),
            icon: const Icon(Icons.key_outlined),
          ),
        ],
      ),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 26),
        children: [
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in providers)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(p.name),
                      selected: p.id == providerId,
                      onSelected: (_) => setState(() {
                        _providerId = p.id;
                        _outcome = null;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _loading ? null : () => _fetch(providerId),
                  icon: _loading
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.cloud_download_outlined, size: 18),
                  label: Text(_loading ? '拉取中…' : '拉取模型'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addManual(providerId),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('手动添加模型'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${cfg.name} · 共 ${all.length} 个模型（启用 $enabledCount 个，手动添加 $manualCount 个）\n最后拉取：${lastFetch == null ? '尚未拉取' : fmtTime(lastFetch, withYear: true)}',
            style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
          ),
          if (outcome != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: outcome.ok
                    ? pal.good.withValues(alpha: .10)
                    : pal.bad.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: (outcome.ok ? pal.good : pal.bad)
                        .withValues(alpha: .35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    outcome.ok
                        ? Icons.check_circle_rounded
                        : Icons.error_outline_rounded,
                    size: 16,
                    color: outcome.ok ? pal.good : pal.bad,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      outcome.ok
                          ? '拉取成功：返回 ${outcome.fetchedCount} 个，新增 ${outcome.newCount} 个；已与本地合并去重，未覆盖手动添加与启用状态。'
                          : '拉取失败：${outcome.errorKind.label}${outcome.httpStatus > 0 ? ' · HTTP ${outcome.httpStatus}' : ''} · ${outcome.message}\n${outcome.usedCache ? '已使用本地缓存（${outcome.cachedCount} 个预设/拉取模型、${outcome.manualCount} 个手动模型），可继续启用缓存模型，或手动添加模型 ID。' : '本地暂无缓存模型，可手动添加模型 ID。'}',
                      style: TextStyle(
                          fontSize: 12,
                          color: outcome.ok ? pal.good : pal.bad,
                          height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: '搜索模型 ID / 名称…',
              prefixIcon: Icon(Icons.search_rounded, size: 19, color: pal.muted),
              isDense: true,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.close_rounded, size: 17, color: pal.muted),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final s in const [
                ('all', '全部来源'),
                ('preset', '预设'),
                ('fetched', '拉取'),
                ('manual', '手动'),
              ])
                ChoiceChip(
                  label: Text(s.$2),
                  selected: _source == s.$1,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _source = s.$1),
                ),
              FilterChip(
                label: Text('只看新模型${newKeys.isEmpty ? '' : ' (${newKeys.length})'}'),
                selected: _onlyNew,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => setState(() => _onlyNew = v),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('全部能力'),
                    selected: _cap.isEmpty,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _cap = ''),
                  ),
                ),
                for (final c in allCapabilities)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(capabilityLabel(c)),
                      selected: _cap == c,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _cap = c),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('筛选出 ${filtered.length} 个',
                  style: TextStyle(fontSize: 12, color: pal.muted)),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: filtered.isEmpty
                    ? null
                    : () {
                        for (final m in filtered) {
                          state.setModelEnabled(m.key, true);
                        }
                        showSnack(context, '已启用 ${filtered.length} 个模型');
                      },
                child: const Text('全选启用', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: filtered.isEmpty
                    ? null
                    : () {
                        for (final m in filtered) {
                          state.setModelEnabled(m.key, false);
                        }
                        showSnack(context, '已停用 ${filtered.length} 个模型');
                      },
                child: const Text('全选停用', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (filtered.isEmpty)
            EmptyHint(
              icon: Icons.cloud_off_outlined,
              title: all.isEmpty ? '这个厂商还没有模型' : '没有匹配的模型',
              subtitle: all.isEmpty
                  ? '点「拉取模型」从厂商接口获取；如果接口不支持 /models，或你已知模型 ID，可点「手动添加模型」。'
                  : '换个关键词或筛选条件；也可以手动添加模型 ID。',
            )
          else
            for (final m in filtered)
              Container(
                margin: const EdgeInsets.only(bottom: 7),
                decoration: BoxDecoration(
                  color: m.enabled && !m.hidden
                      ? pal.card
                      : pal.cardAlt.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: m.enabled && !m.hidden
                        ? pal.line
                        : pal.line.withValues(alpha: .6),
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: () => state.toggleModelEnabled(m.key),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 7, 8, 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Checkbox(
                          value: m.enabled && !m.hidden,
                          onChanged: (v) =>
                              state.setModelEnabled(m.key, v ?? false),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      m.displayName.isEmpty
                                          ? m.id
                                          : m.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: m.hidden
                                            ? pal.muted
                                            : pal.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Pill(
                                    sourceLabel(m.source),
                                    color: m.source == 'manual'
                                        ? pal.accentDeep
                                        : (m.source == 'fetched'
                                            ? pal.ink
                                            : pal.muted),
                                  ),
                                  if (newKeys.contains(m.key)) ...[
                                    const SizedBox(width: 4),
                                    Pill('新', color: pal.good, filled: true),
                                  ],
                                  if (m.hidden) ...[
                                    const SizedBox(width: 4),
                                    Pill('旧模型 · 已隐藏', color: pal.warn),
                                  ],
                                ],
                              ),
                              if (m.displayName.isNotEmpty &&
                                  m.displayName != m.id)
                                Text(m.id,
                                    style: TextStyle(
                                        fontSize: 11, color: pal.muted)),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 4,
                                runSpacing: 3,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final c in m.capabilities)
                                    Pill(capabilityLabel(c), color: pal.muted),
                                  if (m.contextWindow > 0)
                                    Text(
                                      '上下文 ${m.contextWindow}',
                                      style: TextStyle(
                                          fontSize: 10.5, color: pal.muted),
                                    ),
                                  if (m.lastFetchedAt != null)
                                    Text(
                                      '拉取于 ${fmtTime(m.lastFetchedAt!)}',
                                      style: TextStyle(
                                          fontSize: 10.5, color: pal.muted),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (m.hidden)
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                            ),
                            onPressed: () => state.setModelHidden(m.key, false),
                            child: const Text('恢复显示',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          if (enabledModels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '已启用模型会出现在「任务路由」的主模型 / 备用模型下拉框里；也用于自动路由（质量优先选推理/长上下文/Pro 类模型，成本优先选 mini/flash/turbo 类模型）。',
              style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
            ),
          ],
        ],
      )),
    );
  }
}

class _ManualModelDialog extends StatefulWidget {
  final String providerId;

  const _ManualModelDialog({required this.providerId});

  @override
  State<_ManualModelDialog> createState() => _ManualModelDialogState();
}

class _ManualModelDialogState extends State<_ManualModelDialog> {
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _ctx = TextEditingController();
  final Set<String> _caps = {'chat', 'stream', 'json'};

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _ctx.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AlertDialog(
      title: const Text('手动添加模型'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '适用于接口不支持拉取、或你已知准确模型 ID 的情况。手动添加的模型不会被后续拉取覆盖或删除。',
                style: TextStyle(fontSize: 12, color: pal.muted, height: 1.5),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _id,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '模型 ID（必填）',
                  hintText: '如 deepseek-chat、gpt-4o-mini、Qwen/Qwen2.5-72B-Instruct',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '显示名称（可选）',
                  hintText: '留空则显示模型 ID',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ctx,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '上下文窗口（可选）',
                  hintText: '如 128000',
                  suffixText: 'tokens',
                ),
              ),
              const SizedBox(height: 10),
              Text('能力标签（可多选）',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: pal.text)),
              const SizedBox(height: 5),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in allCapabilities)
                    FilterChip(
                      label: Text(capabilityLabel(c)),
                      selected: _caps.contains(c),
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => setState(() {
                        if (v) {
                          _caps.add(c);
                        } else {
                          _caps.remove(c);
                        }
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('取消', style: TextStyle(color: pal.muted)),
        ),
        FilledButton(
          onPressed: () {
            final id = _id.text.trim();
            if (id.isEmpty) {
              showSnack(context, '请填写模型 ID');
              return;
            }
            final caps = allCapabilities.where(_caps.contains).toList();
            context.read<AppState>().addManualModel(
                  widget.providerId,
                  modelId: id,
                  displayName: _name.text.trim(),
                  capabilities: caps.isEmpty ? ['chat'] : caps,
                  contextWindow: int.tryParse(_ctx.text.trim()) ?? 0,
                );
            Navigator.pop(context, true);
          },
          child: const Text('添加'),
        ),
      ],
    );
  }
}

// ===========================================================================
// 任务路由
// ===========================================================================

class TaskRoutesScreen extends StatelessWidget {
  const TaskRoutesScreen({super.key});

  TaskRoute _copy(TaskRoute r,
      {String? modelKey,
      String? fallbackKey,
      double? temperature,
      double? topP,
      int? maxTokens,
      bool? stream}) {
    return TaskRoute(
      task: r.task,
      modelKey: modelKey ?? r.modelKey,
      fallbackKey: fallbackKey ?? r.fallbackKey,
      temperature: temperature ?? r.temperature,
      topP: topP ?? r.topP,
      maxTokens: maxTokens ?? r.maxTokens,
      stream: stream ?? r.stream,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final models = state.data.models
        .where((m) => m.enabled && !m.hidden)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    Widget modelDropdown(String label, String value, ValueChanged<String> onChanged, {bool allowEmpty = true}) {
      final known = models.any((m) => m.key == value);
      final items = <DropdownMenuItem<String>>[
        if (allowEmpty)
          const DropdownMenuItem(
            value: '',
            child: Text('自动选择（按路由模式）', overflow: TextOverflow.ellipsis),
          ),
        for (final m in models)
          DropdownMenuItem(
            value: m.key,
            child: Text(
              '${state.providerById(m.providerId)?.name ?? m.providerId} / ${m.id}${m.source == 'manual' ? '（手动）' : ''}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (value.isNotEmpty && !known)
          DropdownMenuItem(
            value: value,
            child: Text('$value（当前不可用）', overflow: TextOverflow.ellipsis),
          ),
      ];
      return DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: items,
        onChanged: (v) => onChanged(v ?? ''),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('任务路由'),
        actions: [
          TextButton(
            onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: '恢复默认路由参数？',
                message: '所有任务改回「自动选择」，温度 / top_p / max_tokens / 流式恢复默认值。',
                confirmText: '恢复默认',
              );
              if (ok) state.resetRoutes();
            },
            child: const Text('恢复默认'),
          ),
        ],
      ),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('自动路由模式',
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: pal.text)),
                const SizedBox(height: 3),
                Text(
                  '未指定主模型时按此模式从已启用模型里挑选：质量优先偏推理 / 长上下文 / Pro 类模型；成本优先偏 mini / flash / turbo 类；「自动」按任务类型决定（大纲、精修、评价用强模型，错别字/改写类用便宜模型）。主模型失败会自动尝试备用模型与其它可用模型。',
                  style: TextStyle(fontSize: 11.5, color: pal.muted, height: 1.5),
                ),
                const SizedBox(height: 9),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'auto', label: Text('自动（按任务）')),
                    ButtonSegment(value: 'cost', label: Text('成本优先')),
                    ButtonSegment(value: 'quality', label: Text('质量优先')),
                  ],
                  selected: {state.data.settings.routingMode},
                  onSelectionChanged: (v) => state.setRoutingMode(v.first),
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle:
                        WidgetStateProperty.all(const TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (models.isEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: pal.warn.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '还没有启用的模型：先到「模型管理」启用或拉取模型，再回来按任务指定主备模型。未指定时全部走自动选择。',
                style: TextStyle(fontSize: 12, color: pal.warn, height: 1.5),
              ),
            ),
          for (final task in AiTask.values)
            _routeCard(context, state, task, models, modelDropdown),
        ],
      )),
    );
  }

  Widget _routeCard(
      BuildContext context,
      AppState state,
      AiTask task,
      List<ModelInfo> models,
      Widget Function(String label, String value, ValueChanged<String> onChanged,
              {bool allowEmpty})
          modelDropdown) {
    final pal = context.pal;
    final r = state.routeFor(task);
    final primary = r.modelKey.isEmpty
        ? '自动'
        : (state.modelByKey(r.modelKey)?.id ?? r.modelKey);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: pal.line),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          title: Row(
            children: [
              Expanded(
                child: Text(task.label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: pal.text)),
              ),
              Text(
                '${r.modelKey.isEmpty ? '自动' : primary}${r.fallbackKey.isEmpty ? '' : ' ↦ ${state.modelByKey(r.fallbackKey)?.id ?? r.fallbackKey}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: pal.muted),
              ),
            ],
          ),
          children: [
            modelDropdown('主模型', r.modelKey, (v) {
              state.updateRoute(_copy(r, modelKey: v));
            }),
            const SizedBox(height: 8),
            modelDropdown(
              '备用模型（主模型失败时）',
              r.fallbackKey,
              (v) {
                state.updateRoute(_copy(r, fallbackKey: v));
              },
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text('温度 ${r.temperature.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 12, color: pal.text)),
                Expanded(
                  child: Slider(
                    value: r.temperature.clamp(0, 1.5),
                    min: 0,
                    max: 1.5,
                    divisions: 15,
                    onChanged: (v) => state.updateRoute(_copy(r, temperature: v)),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Text('top_p ${r.topP.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 12, color: pal.text)),
                Expanded(
                  child: Slider(
                    value: r.topP.clamp(0, 1),
                    min: 0,
                    max: 1,
                    divisions: 10,
                    onChanged: (v) => state.updateRoute(_copy(r, topP: v)),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('${task.name}-maxtokens'),
                    initialValue: '${r.maxTokens}',
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'max_tokens',
                      isDense: true,
                    ),
                    onFieldSubmitted: (v) {
                      final n = int.tryParse(v.trim());
                      if (n != null && n > 0) {
                        state.updateRoute(_copy(r, maxTokens: n));
                      }
                    },
                    onTapOutside: (e) {
                      FocusManager.instance.primaryFocus?.unfocus();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('流式输出',
                        style: TextStyle(fontSize: 12.5, color: pal.text)),
                    subtitle: Text('OpenAI 兼容 / Ollama 生效',
                        style: TextStyle(fontSize: 10.5, color: pal.muted)),
                    value: r.stream,
                    onChanged: (v) => state.updateRoute(_copy(r, stream: v)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 成本统计
// ===========================================================================

class CostStatsScreen extends StatelessWidget {
  const CostStatsScreen({super.key});

  Future<void> _editBudget(BuildContext context, AppState state) async {
    final input = await promptDialog(
      context,
      title: '月度预算（美元，0 表示不提醒）',
      initial: state.data.settings.monthlyBudgetUsd.toStringAsFixed(2),
      hint: '如 5 或 10',
    );
    if (input == null) return;
    final v = double.tryParse(input.trim());
    if (v == null || v < 0) {
      if (context.mounted) showSnack(context, '请输入不小于 0 的数字');
      return;
    }
    final s = state.data.settings.copy()..monthlyBudgetUsd = v;
    state.updateSettings(s);
    if (context.mounted) showSnack(context, '月度预算已更新为 ${fmtUsd(v)}');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pal = context.pal;
    final s = state.data.settings;
    final spend = state.monthSpend;
    final ratio = s.monthlyBudgetUsd <= 0
        ? 0.0
        : (spend / s.monthlyBudgetUsd).clamp(0.0, 1.0);
    final byTask = state.spendByTask.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final byProject = state.spendByProject.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final usage = state.data.usage.reversed.take(50).toList();
    final logs = state.data.logs.take(40).toList();
    final monthCount = state.data.usage
        .where((u) {
          final n = DateTime.now();
          return u.createdAt.year == n.year && u.createdAt.month == n.month;
        })
        .length;

    return Scaffold(
      appBar: AppBar(title: const Text('成本与预算')),
      body: PageFrame(maxWidth: 900, child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: pal.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('本月估算花费',
                        style: TextStyle(fontSize: 12.5, color: pal.muted)),
                    const Spacer(),
                    Text(
                      fmtUsd(spend),
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        color: state.overBudget ? pal.bad : pal.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: ratio.toDouble(),
                    minHeight: 7,
                    backgroundColor: pal.line,
                    valueColor:
                        AlwaysStoppedAnimation(state.overBudget ? pal.bad : pal.accent),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      '预算 ${fmtUsd(s.monthlyBudgetUsd)}${s.monthlyBudgetUsd > 0 && spend > s.monthlyBudgetUsd ? ' · 已超支' : ''}',
                      style: TextStyle(
                          fontSize: 12,
                          color: state.overBudget ? pal.bad : pal.muted,
                          fontWeight:
                              state.overBudget ? FontWeight.w700 : FontWeight.w400),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _editBudget(context, state),
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text('调整预算',
                          style: TextStyle(fontSize: 12)),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _miniStat(context, '本月请求', '$monthCount 次'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _miniStat(context, '本月 tokens', '${state.monthTokens}'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _miniStat(
                          context, '累计花费', fmtUsd(state.data.usage.fold<double>(0, (a, b) => a + b.costUsd))),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '费用按模型名关键词粗略估算（如 deepseek 约 \$0.27/\$1.10 每百万 token），仅供预算提醒参考；实际以厂商账单为准。',
                  style: TextStyle(fontSize: 11, color: pal.muted, height: 1.45),
                ),
              ],
            ),
          ),
          if (byTask.isNotEmpty) ...[
            const SectionTitle('按任务'),
            AppCard(
              child: Column(
                children: [
                  for (final e in byTask)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(e.key,
                                style: TextStyle(fontSize: 12.5, color: pal.text)),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: spend <= 0 ? 0 : e.value / spend,
                                minHeight: 6,
                                backgroundColor: pal.line,
                                valueColor: AlwaysStoppedAnimation(pal.accent),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: Text(fmtUsd(e.value),
                                textAlign: TextAlign.right,
                                style:
                                    TextStyle(fontSize: 11.5, color: pal.muted)),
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
                  for (final e in byProject)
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
                              style: TextStyle(fontSize: 12.5, color: pal.text),
                            ),
                          ),
                          Text(fmtUsd(e.value),
                              style: TextStyle(fontSize: 12, color: pal.muted)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SectionTitle('用量记录（最近 50 条）'),
          if (usage.isEmpty)
            AppCard(
              child: Text('还没有用量记录。',
                  style: TextStyle(fontSize: 12.5, color: pal.muted)),
            )
          else
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: [
                  for (final u in usage)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            u.success
                                ? Icons.check_circle_outline_rounded
                                : Icons.error_outline_rounded,
                            size: 14,
                            color: u.success ? pal.good : pal.bad,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${u.task.label} · ${u.modelId}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12.5, color: pal.text)),
                                Text(
                                  '${fmtTime(u.createdAt)} · ${u.totalTokens} tokens（入 ${u.promptTokens} / 出 ${u.completionTokens}）· ${u.durationMs}ms',
                                  style:
                                      TextStyle(fontSize: 10.5, color: pal.muted),
                                ),
                              ],
                            ),
                          ),
                          Text(fmtUsd(u.costUsd),
                              style: TextStyle(fontSize: 11.5, color: pal.muted)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const SectionTitle('请求日志（最近 40 条）'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '只记录模型、耗时、token、错误码，不记录提示词与密钥。',
                  style: TextStyle(fontSize: 11, color: pal.muted),
                ),
                const SizedBox(height: 6),
                if (logs.isEmpty)
                  Text('暂无请求日志。',
                      style: TextStyle(fontSize: 12.5, color: pal.muted))
                else
                  for (final l in logs)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            l.success
                                ? Icons.check_circle_outline_rounded
                                : Icons.error_outline_rounded,
                            size: 13,
                            color: l.success ? pal.good : pal.bad,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              '${fmtTime(l.createdAt)} · ${l.task.isEmpty ? '-' : l.task} · ${l.modelId.isEmpty ? '-' : l.modelId} · ${l.durationMs}ms · ${l.promptTokens}+${l.completionTokens} tok${l.success ? '' : ' · ${l.errorKind.isEmpty ? '错误' : l.errorKind}${l.errorCode.isEmpty ? '' : ':${l.errorCode}'}'}',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: l.success ? pal.muted : pal.bad,
                                  height: 1.45),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      )),
    );
  }

  Widget _miniStat(BuildContext context, String label, String value) {
    final pal = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: pal.text)),
          const SizedBox(height: 1),
          Text(label, style: TextStyle(fontSize: 10.5, color: pal.muted)),
        ],
      ),
    );
  }
}
