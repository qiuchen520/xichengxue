import 'dart:convert';

/// 轻量 JSON Schema 校验器：只覆盖本项目 AI 结构化输出用到的关键字。
/// 返回 null 表示通过，否则返回带路径的中文错误信息。
String? validateJsonSchema(dynamic value, Map<String, dynamic> schema,
    {String path = r'$'}) {
  final type = schema['type'];
  if (type != null) {
    final allowed = type is List ? type.map((e) => '$e').toList() : ['$type'];
    final ok = allowed.any((t) => _matchesType(value, t));
    if (!ok) {
      return '$path 类型应为 ${allowed.join('/')}，实际为 ${_typeName(value)}';
    }
  }
  if (value == null) return null;
  if (schema['nullable'] == true) return null;

  final en = schema['enum'];
  if (en is List && !en.any((e) => e == value)) {
    return '$path 必须是 ${en.join('/')} 之一';
  }

  if (value is num) {
    final min = schema['minimum'];
    final max = schema['maximum'];
    if (min is num && value < min) return '$path 不能小于 $min';
    if (max is num && value > max) return '$path 不能大于 $max';
  }
  if (value is String) {
    final minL = schema['minLength'];
    final maxL = schema['maxLength'];
    if (minL is num && value.length < minL) return '$path 长度不能小于 $minL';
    if (maxL is num && value.length > maxL) return '$path 长度不能大于 $maxL';
  }
  if (value is List) {
    final minI = schema['minItems'];
    final maxI = schema['maxItems'];
    if (minI is num && value.length < minI) return '$path 至少需要 $minI 项';
    if (maxI is num && value.length > maxI) return '$path 最多允许 $maxI 项';
    final items = schema['items'];
    if (items is Map) {
      for (var i = 0; i < value.length; i++) {
        final err = validateJsonSchema(
            value[i], Map<String, dynamic>.from(items),
            path: '$path[$i]');
        if (err != null) return err;
      }
    }
  }
  if (value is Map) {
    final required = schema['required'];
    if (required is List) {
      for (final key in required) {
        if (!value.containsKey(key)) return '$path 缺少必填字段 $key';
      }
    }
    final props = schema['properties'];
    final propMap = props is Map ? Map<String, dynamic>.from(props) : null;
    if (propMap != null) {
      for (final entry in propMap.entries) {
        if (value.containsKey(entry.key) && entry.value is Map) {
          final err = validateJsonSchema(
              value[entry.key], Map<String, dynamic>.from(entry.value as Map),
              path: '$path.${entry.key}');
          if (err != null) return err;
        }
      }
    }
    if (schema['additionalProperties'] == false && propMap != null) {
      for (final key in value.keys) {
        if (!propMap.containsKey(key)) return '$path 包含多余字段 $key';
      }
    }
  }
  return null;
}

bool _matchesType(dynamic value, String type) {
  switch (type) {
    case 'object':
      return value is Map;
    case 'array':
      return value is List;
    case 'string':
      return value is String;
    case 'number':
      return value is num;
    case 'integer':
      return value is int ||
          (value is double && value == value.roundToDouble());
    case 'boolean':
      return value is bool;
    case 'null':
      return value == null;
    default:
      return true;
  }
}

String _typeName(dynamic value) {
  if (value == null) return 'null';
  if (value is Map) return 'object';
  if (value is List) return 'array';
  if (value is String) return 'string';
  if (value is bool) return 'boolean';
  if (value is int) return 'integer';
  if (value is num) return 'number';
  return value.runtimeType.toString();
}

/// 从 AI 文本中提取 JSON：去掉代码围栏，必要时截取第一个平衡的 { } / [ ]。
/// 失败抛 FormatException。
dynamic extractJson(String text) {
  var t = text.trim();
  if (t.isEmpty) throw const FormatException('模型返回为空');
  // 去掉 ```json ... ``` 围栏
  final fence = RegExp(r'```(?:json|JSON)?\s*([\s\S]*?)```');
  final m = fence.firstMatch(t);
  if (m != null) {
    t = (m.group(1) ?? '').trim();
  }
  if (t.isEmpty) throw const FormatException('模型返回为空');

  try {
    return jsonDecode(t);
  } catch (_) {
    // 尝试截取平衡括号片段
  }

  var start = -1;
  for (var i = 0; i < t.length; i++) {
    if (t[i] == '{' || t[i] == '[') {
      start = i;
      break;
    }
  }
  if (start == -1) throw const FormatException('返回内容中没有 JSON 对象');
  final open = t[start];
  final close = open == '{' ? '}' : ']';
  var depth = 0;
  var inString = false;
  var escaped = false;
  var end = -1;
  for (var i = start; i < t.length; i++) {
    final ch = t[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == '\\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == open) {
      depth++;
    } else if (ch == close) {
      depth--;
      if (depth == 0) {
        end = i;
        break;
      }
    }
  }
  if (end == -1) throw const FormatException('JSON 括号不匹配');
  final candidate = t.substring(start, end + 1);
  try {
    return jsonDecode(candidate);
  } catch (e) {
    throw FormatException('JSON 解析失败：$e');
  }
}
