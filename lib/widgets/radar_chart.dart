import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// 五维评分雷达（自定义绘制，无第三方依赖）。
class RadarChart extends StatelessWidget {
  final Map<String, double> values;
  final double size;
  final Color? color;

  const RadarChart({
    super.key,
    required this.values,
    this.size = 220,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RadarPainter(
          values: values,
          color: color ?? pal.accent,
          grid: pal.line,
          labelColor: pal.muted,
          textColor: pal.text,
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final Map<String, double> values;
  final Color color;
  final Color grid;
  final Color labelColor;
  final Color textColor;

  _RadarPainter({
    required this.values,
    required this.color,
    required this.grid,
    required this.labelColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final entries = values.entries.toList();
    final n = entries.length;
    if (n < 3) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 34;

    Offset pointAt(int i, double ratio) {
      final angle = -math.pi / 2 + 2 * math.pi * i / n;
      return Offset(
        center.dx + math.cos(angle) * radius * ratio,
        center.dy + math.sin(angle) * radius * ratio,
      );
    }

    // 网格
    final gridPaint = Paint()
      ..color = grid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final ratio in [0.25, 0.5, 0.75, 1.0]) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final p = pointAt(i, ratio);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, gridPaint);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(center, pointAt(i, 1), gridPaint);
    }

    // 数据多边形
    final dataPath = Path();
    for (var i = 0; i < n; i++) {
      final ratio = (entries[i].value.clamp(0, 100)) / 100.0;
      final p = pointAt(i, ratio);
      if (i == 0) {
        dataPath.moveTo(p.dx, p.dy);
      } else {
        dataPath.lineTo(p.dx, p.dy);
      }
    }
    dataPath.close();
    canvas.drawPath(
      dataPath,
      Paint()
        ..color = color.withValues(alpha: .22)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      dataPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // 顶点 + 标签
    for (var i = 0; i < n; i++) {
      final ratio = (entries[i].value.clamp(0, 100)) / 100.0;
      final p = pointAt(i, ratio);
      canvas.drawCircle(p, 3, Paint()..color = color);

      final labelPoint = pointAt(i, 1.22);
      final tp = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(
              text: entries[i].key,
              style: TextStyle(
                color: textColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: '\n${entries[i].value.round()}',
              style: TextStyle(
                color: labelColor,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          textAlign: TextAlign.center,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(labelPoint.dx - tp.width / 2, labelPoint.dy - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.color != color ||
      oldDelegate.grid != grid;
}
