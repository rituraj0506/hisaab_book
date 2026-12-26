import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';

/// A popup with an icon, a title, some content, and Cancel next to one action.
class PopupCard extends StatelessWidget {
  const PopupCard({
    super.key,
    required this.icon,
    required this.title,
    required this.action,
    required this.onAction,
    this.color = AppColors.primary,
    this.message,
    this.children = const [],
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? message;
  final List<Widget> children;
  final String action;
  final VoidCallback onAction;

  /// Asks before doing something. True: go on.
  static Future<bool> confirm(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String action,
    Color color = AppColors.primary,
    String? message,
    List<Widget> children = const [],
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => PopupCard(
          icon: icon,
          color: color,
          title: title,
          message: message,
          action: action,
          onAction: () => Navigator.pop(ctx, true),
          children: children,
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.white,
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.12),
                ),
                child: Icon(icon, size: 32, color: color),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 16),
            ...children,
            if (children.isNotEmpty) const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      foregroundColor: AppColors.textSecondary,
                      side: const BorderSide(color: AppColors.border),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      backgroundColor: color,
                    ),
                    onPressed: onAction,
                    child: Text(action),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// What will happen, one short line each, in a soft box.
class PopupPoints extends StatelessWidget {
  const PopupPoints(this.points, {super.key});

  final List<(IconData, String)> points;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFFF8F9FC),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE6E8F0)),
    ),
    child: Column(
      children: [
        for (final (icon, text) in points)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 20, color: AppColors.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: const TextStyle(fontSize: 13.5, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Round avatar with the initials; grey when [active] is false.
class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar({
    super.key,
    required this.name,
    this.size = 52,
    this.active = true,
  });

  final String name;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: active
            ? const [Color(0xFF6366F1), AppColors.primary]
            : const [Color(0xFF94A3B8), AppColors.textMuted],
      ),
    ),
    child: Text(
      AppTheme.initials(name),
      style: TextStyle(
        fontSize: size * 0.36,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    ),
  );
}
