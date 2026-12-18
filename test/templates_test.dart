import 'package:flutter_test/flutter_test.dart';
import 'package:xichengxue/models/models.dart';
import 'package:xichengxue/services/templates.dart';

void main() {
  test('厂商预设覆盖 19 个厂商且字段完整', () {
    final presets = providerPresets();
    expect(presets.length, greaterThanOrEqualTo(19));
    const required = [
      'openai',
      'anthropic',
      'gemini',
      'deepseek',
      'qwen',
      'zhipu',
      'moonshot',
      'minimax',
      'qianfan',
      'spark',
      'openrouter',
      'siliconflow',
      'together',
      'groq',
      'fireworks',
      'ollama',
      'lmstudio',
      'vllm',
      'custom',
    ];
    final ids = presets.map((p) => p.id).toSet();
    for (final id in required) {
      expect(ids.contains(id), isTrue, reason: '缺少厂商预设 $id');
    }
    for (final p in presets) {
      expect(['openai', 'anthropic', 'gemini', 'ollama'].contains(p.protocol), isTrue,
          reason: '${p.id} 协议非法');
      expect(p.name.isNotEmpty, isTrue);
      expect(p.description.isNotEmpty, isTrue);
      if (p.id != 'custom') {
        expect(p.baseUrl.startsWith('http'), isTrue, reason: '${p.id} 缺 Base URL');
        expect(p.seedModels.isNotEmpty, isTrue, reason: '${p.id} 缺种子模型');
      }
    }
    final openai = presets.firstWhere((p) => p.id == 'openai');
    expect(openai.protocol, 'openai');
    final anthropic = presets.firstWhere((p) => p.id == 'anthropic');
    expect(anthropic.protocol, 'anthropic');
    final ollama = presets.firstWhere((p) => p.id == 'ollama');
    expect(ollama.protocol, 'ollama');
  });

  test('Skill 与组合引用一致', () {
    final skills = builtinSkills();
    final presets = builtinSkillPresets();
    expect(skills.length, greaterThanOrEqualTo(18));
    final ids = skills.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length, reason: 'Skill id 重复');
    final idSet = ids.toSet();
    expect(presets.length, greaterThanOrEqualTo(5));
    for (final p in presets) {
      for (final sid in p.skillIds) {
        expect(idSet.contains(sid), isTrue, reason: '组合 ${p.name} 引用了不存在的 $sid');
      }
    }
    for (final s in skills) {
      expect(s.builtIn, isTrue);
      expect(s.description.isNotEmpty, isTrue);
      expect(['clarify', 'outline', 'body', 'review', 'any'].contains(s.stage), isTrue);
      expect(['suggest', 'proposal', 'writeMaterial'].contains(s.permission), isTrue);
      expect(s.producesProposal, s.permission != 'suggest');
    }
  });

  test('任务默认路由覆盖全部 AiTask 且参数合理', () {
    final routes = defaultTaskRoutes();
    expect(routes.length, AiTask.values.length);
    expect(routes.map((r) => r.task).toSet().length, AiTask.values.length);
    for (final r in routes) {
      expect(r.modelKey, isEmpty);
      expect(r.temperature, inInclusiveRange(0, 1.5));
      expect(r.maxTokens, greaterThan(0));
      expect(r.stream, isFalse);
    }
  });

  test('写作要求模板 / 风格 / 句式库 / 范文数据可用', () {
    final templates = builtinRequirementTemplates();
    expect(templates.length, greaterThanOrEqualTo(6));
    for (final t in templates) {
      expect(t.name.isNotEmpty, isTrue);
      expect(t.requirement.wordCount, greaterThan(0));
      expect(t.requirement.requirements.isNotEmpty, isTrue);
      expect(gradeOptions().contains(t.requirement.grade), isTrue);
      expect(genreOptions().contains(t.requirement.genre), isTrue);
    }
    final styles = builtinStyleProfiles();
    expect(styles, isNotEmpty);
    expect(styles.first.features, isNotEmpty);
    expect(styles.first.sample.length, greaterThan(30));
    final bank = phraseBank();
    expect(bank.length, greaterThanOrEqualTo(5));
    for (final g in bank) {
      expect(g.pairs.length, greaterThanOrEqualTo(5));
      for (final p in g.pairs) {
        expect(p.alternatives.length, greaterThanOrEqualTo(2));
      }
    }
    final essays = modelEssays();
    expect(essays.length, greaterThanOrEqualTo(5));
    final genres = essays.map((e) => e.genre).toSet();
    expect(genres.length, greaterThanOrEqualTo(4));
    for (final e in essays) {
      expect(e.skeleton.isNotEmpty, isTrue);
      expect(e.excerpt.length, greaterThan(40));
      expect(e.replaceable, isNotEmpty);
    }
  });
}
