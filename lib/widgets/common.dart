import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme.dart';

String fmtTime(DateTime t, {bool withYear = false}) {
  String two(int v) => v.toString().padLeft(2, '0');
  final base = '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  return withYear ? '${t.year}-$base' : base;
}

String fmtRelative(DateTime t) {
  final now = DateTime.now();
  final diff = now.difference(t);
  if (diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  return fmtTime(t, withYear: true);
}

String excerpt(String text, [int n = 30]) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length <= n ? t : '${t.substring(0, n)}…';
}

String fmtUsd(double v) {
  if (v <= 0) return r'$0';
  if (v < 0.001) return '\$${v.toStringAsFixed(6)}';
  return '\$${v.toStringAsFixed(4)}';
}

void showSnack(
  BuildContext context,
  String msg, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(msg),
    duration: const Duration(seconds: 4),
    action: actionLabel == null
        ? null
        : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
  ));
}

/// 删除后 5 秒内可撤销的 Snackbar。
void showUndoSnack(
  BuildContext context,
  AppState state,
  String msg, {
  List<String> trashIds = const [],
}) {
  if (trashIds.isEmpty) {
    showSnack(context, msg);
    return;
  }
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(msg),
    duration: const Duration(seconds: 5),
    action: SnackBarAction(
      label: '撤销',
      onPressed: () {
        state.restoreTrashBatch(trashIds);
      },
    ),
  ));
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String message = '',
  String confirmText = '确定',
  String cancelText = '取消',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final pal = ctx.pal;
      return AlertDialog(
        title: Text(title),
        content: message.isEmpty ? null : Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancelText, style: TextStyle(color: pal.muted)),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: pal.bad)
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmText),
          ),
        ],
      );
    },
  );
  return r ?? false;
}

Future<String?> promptDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  int maxLines = 1,
  String confirmText = '确定',
  bool allowEmpty = false,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final pal = ctx.pal;
      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLines: maxLines,
            minLines: maxLines > 1 ? 3 : 1,
            decoration: InputDecoration(hintText: hint),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('取消', style: TextStyle(color: pal.muted)),
          ),
          FilledButton(
            onPressed: () {
              final t = controller.text.trim();
              if (!allowEmpty && t.isEmpty) return;
              Navigator.pop(ctx, t);
            },
            child: Text(confirmText),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}

/// 统一的底部面板。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext ctx) builder,
  List<Widget> actions = const [],
  double heightFactor = 0.86,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    // 平板/宽屏时限制面板宽度并居中，避免横向被拉得过扁。
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (ctx) {
      final pal = ctx.pal;
      return Container(
        height: MediaQuery.of(ctx).size.height * heightFactor,
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: pal.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 6, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: pal.text,
                      ),
                    ),
                  ),
                  ...actions,
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: pal.muted),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Expanded(child: builder(ctx)),
          ],
        ),
      );
    },
  );
}

/// 平板 / 桌面宽屏适配：内容超过 maxWidth 时居中并限制宽度，避免单列被拉得过扁。
class PageFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const PageFrame({super.key, required this.child, this.maxWidth = 900});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w <= maxWidth + 40) return child;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// 判断当前是否为平板 / 宽屏布局。
bool isWideScreen(BuildContext context, [double breakpoint = 760]) =>
    MediaQuery.sizeOf(context).width >= breakpoint;

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.color,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? pal.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: pal.line),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionTitle(
    this.text, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(2, 16, 2, 8),
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Container(
            width: 4,
            height: 15,
            decoration: BoxDecoration(
              color: pal.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: pal.text,
                letterSpacing: .2,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color? color;
  final IconData? icon;
  final bool filled;

  const Pill(
    this.text, {
    super.key,
    this.color,
    this.icon,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final c = color ?? pal.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? c.withValues(alpha: .14) : c.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: .25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: c),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              color: c,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  const EmptyHint({
    super.key,
    this.icon = Icons.auto_stories_outlined,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: pal.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: pal.accentDeep),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: pal.text,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: pal.muted, height: 1.55),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 小型统计胶囊，用于页面顶部信息条。
class StatPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const StatPill({
    super.key,
    required this.icon,
    required this.label,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final c = color ?? pal.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 12, color: c)),
      ],
    );
  }
}

/// 带标题的小输入弹窗（多行）。返回 null 表示取消。
Future<String?> promptContentDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  int minLines = 4,
  int maxLines = 10,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final pal = ctx.pal;
      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: controller,
            autofocus: true,
            minLines: minLines,
            maxLines: maxLines,
            decoration: InputDecoration(hintText: hint),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('取消', style: TextStyle(color: pal.muted)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}


/// 换配色面板（首页 / 设置共用）。
Future<void> showPaletteSheet(BuildContext context) {
  return showAppSheet<void>(
    context,
    title: '换配色',
    heightFactor: 0.78,
    builder: (ctx) {
      final state = ctx.watch<AppState>();
      final pal = ctx.pal;
      final cur = state.data.settings.paletteId;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
        children: [
          Text(
            '配色会同时影响首页、编辑器、AI 优化与所有面板；深色 / 高对比模式会自动匹配。选一个喜欢的试试。',
            style: TextStyle(fontSize: 12.5, color: pal.muted, height: 1.5),
          ),
          const SizedBox(height: 10),
          for (final spec in palettePresets)
            InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: () {
                final ns = state.data.settings.copy()..paletteId = spec.id;
                state.updateSettings(ns);
                Navigator.pop(ctx);
                showSnack(context, '已切换配色：${spec.name}');
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: cur == spec.id ? spec.accentSoft : pal.bg,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: cur == spec.id
                        ? spec.accent.withValues(alpha: .65)
                        : pal.line,
                    width: cur == spec.id ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    _paletteSwatch(spec),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(spec.name,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: pal.text)),
                          const SizedBox(height: 2),
                          Text(spec.description,
                              style: TextStyle(
                                  fontSize: 11.5, color: pal.muted)),
                        ],
                      ),
                    ),
                    if (cur == spec.id)
                      Icon(Icons.check_circle_rounded,
                          size: 20, color: spec.accentDeep)
                    else
                      Icon(Icons.circle_outlined, size: 18, color: pal.muted),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

Widget _paletteSwatch(PaletteSpec spec) {
  Widget dot(Color c, {bool outline = false}) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: outline ? Border.all(color: const Color(0x33000000)) : null,
        ),
      );
  return SizedBox(
    width: 52,
    height: 34,
    child: Stack(
      children: [
        Positioned(left: 0, top: 6, child: dot(spec.bg, outline: true)),
        Positioned(left: 15, top: 0, child: dot(spec.ink)),
        Positioned(left: 30, top: 6, child: dot(spec.accent)),
      ],
    ),
  );
}
