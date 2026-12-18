import 'package:flutter_test/flutter_test.dart';
import 'package:xichengxue/services/json_schema.dart';

void main() {
  const schema = {
    'type': 'object',
    'required': ['title', 'items'],
    'properties': {
      'title': {'type': 'string'},
      'confidence': {'type': 'number', 'minimum': 0, 'maximum': 1},
      'items': {
        'type': 'array',
        'minItems': 1,
        'items': {
          'type': 'object',
          'required': ['id', 'text'],
          'properties': {
            'id': {'type': 'string'},
            'text': {'type': 'string'},
          },
        },
      },
    },
  };

  test('合法 JSON 通过校验', () {
    expect(
      validateJsonSchema({
        'title': '改写',
        'confidence': 0.8,
        'items': [
          {'id': 'a', 'text': '内容'}
        ],
      }, schema),
      isNull,
    );
  });

  test('缺 required / 类型错误 / 越界都返回中文错误', () {
    expect(validateJsonSchema({'title': 'x'}, schema), contains('items'));
    expect(
      validateJsonSchema({'title': 3, 'items': []}, schema),
      contains('title'),
    );
    expect(
      validateJsonSchema({
        'title': 'x',
        'confidence': 2,
        'items': [
          {'id': 'a', 'text': 'b'}
        ],
      }, schema),
      contains('confidence'),
    );
    expect(
      validateJsonSchema({
        'title': 'x',
        'items': [
          {'id': 'a'}
        ],
      }, schema),
      contains('text'),
    );
  });

  test('extractJson 支持代码围栏与前后说明文字', () {
    expect(extractJson('```json\n{"a": 1}\n```'), {'a': 1});
    expect(
      extractJson('好的，结果如下：{"a": [1, 2], "b": "x}y"} 希望有帮助'),
      {
        'a': [1, 2],
        'b': 'x}y',
      },
    );
    expect(extractJson('["a", "b"]'), ['a', 'b']);
    expect(() => extractJson('没有 JSON'), throwsFormatException);
    expect(() => extractJson(''), throwsFormatException);
  });
}
