import 'package:flutter/material.dart';

import '../services/diff.dart';
import '../theme.dart';

/// 行内差异视图：删除段（删除线 + 红底）、插入段（下划线 + 绿底）。
class InlineDiffView extends StatelessWidget {
  final String original;
  final String revised;
  final double fontSize;
  final bool showLegend;

  const InlineDiffView({
    super.key,
    required this.original,
    required this.revised,
    this.fontSize = 15,
    this.showLegend = true,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final segs = diffSegments(original, revised);
    final base = TextStyle(
      fontSize: fontSize,
      height: 1.75,
      color: pal.text,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.cardAlt.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showLegend)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _legend(context, '新增', pal.good, underline: true),
                  _legend(context, '删除', pal.bad, lineThrough: true),
                ],
              ),
            ),
          SelectableText.rich(
            TextSpan(
              style: base,
              children: [
                for (final s in segs)
                  TextSpan(
                    text: s.text,
                    style: s.deleted
                        ? TextStyle(
                            color: pal.bad,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: pal.bad,
                            backgroundColor: pal.bad.withValues(alpha: .10),
                          )
                        : s.inserted
                            ? TextStyle(
                                color: pal.good,
                                decoration: TextDecoration.underline,
                                decorationColor: pal.good,
                                backgroundColor:
                                    pal.good.withValues(alpha: .12),
                              )
                            : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(BuildContext context,
      String label, Color color,
      {bool underline = false, bool lineThrough = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 14,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: color.withValues(alpha: .5)),
          ),
          alignment: Alignment.center,
          child: Container(
            height: 1.5,
            width: 10,
            color: color,
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11.5, color: color)),
      ],
    );
  }
}

/// 一小段变更的对比块（用于 hunk 级列表）。
class HunkPreview extends StatelessWidget {
  final String original;
  final String revised;
  final bool selected;
  final VoidCallback? onTap;

  const HunkPreview({
    super.key,
    required this.original,
    required this.revised,
    this.selected = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected ? pal.card : pal.cardAlt.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? pal.accent.withValues(alpha: .55) : pal.line,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (original.isNotEmpty)
              Text(
                original,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: pal.bad,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: pal.bad.withValues(alpha: .6),
                  backgroundColor: pal.bad.withValues(alpha: .08),
                ),
              ),
            if (original.isNotEmpty && revised.isNotEmpty)
              const SizedBox(height: 5),
            if (revised.isNotEmpty)
              Text(
                revised,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: pal.good,
                  backgroundColor: pal.good.withValues(alpha: .10),
                ),
              ),
            if (original.isEmpty)
              Text(
                '（纯插入）',
                style: TextStyle(fontSize: 11, color: pal.muted),
              ),
            if (revised.isEmpty)
              Text(
                '（纯删除）',
                style: TextStyle(fontSize: 11, color: pal.muted),
              ),
          ],
        ),
      ),
    );
  }
}
