import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import 'popup_card.dart' show EmployeeAvatar;

/// Soft shadow of the white cards on the employee pages.
const panelShadow = [
  BoxShadow(color: Color(0x0F0F172A), blurRadius: 16, offset: Offset(0, 5)),
];

/// Colour of a days-late section: the later, the darker, amber to deep red.
Color lateTone(String key) => switch (key) {
  '1-30' => const Color(0xFFB45309),
  '31-60' => const Color(0xFFC2410C),
  '61-90' => const Color(0xFFDC2626),
  '91-180' => const Color(0xFFB91C1C),
  _ => const Color(0xFF7F1D1D),
};

/// Navy top of a page, like the Add borrower form: back, title, and a white
/// card ([child]) that hangs over its lower edge.
class PanelHeader extends StatelessWidget {
  const PanelHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.child,
  });

  final String title;
  final String subtitle;
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Stack(
      children: [
        Positioned.fill(
          bottom: child == null ? 0 : 40,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.navy, AppColors.primaryDark],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.paddingOf(context).top + 6,
            16,
            child == null ? 20 : 0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Transform.translate(
                    offset: const Offset(-8, 0),
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.onNavyMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (child != null) ...[
                const SizedBox(height: 16),
                PanelCard(padding: const EdgeInsets.all(16), child: child!),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// White rounded card; [accent] draws a coloured edge on the left.
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.accent,
    this.border,
    this.color = Colors.white,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? accent;
  final Color? border;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: panelShadow),
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: border == null
              ? BorderSide.none
              : BorderSide(color: border!, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              if (accent != null)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 5,
                  child: ColoredBox(color: accent!),
                ),
              Padding(padding: padding, child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small rounded label, e.g. "Active" or "Not assigned 5".
class PanelChip extends StatelessWidget {
  const PanelChip({
    super.key,
    required this.text,
    required this.color,
    required this.back,
    this.leading,
  });

  /// Who has a borrower: the employee with their initials, or nobody.
  /// Without [count] it is about one borrower: "Assigned to Bina".
  factory PanelChip.holder({String? name, bool active = true, int? count}) {
    final n = count == null ? '' : ' $count';
    final to = count == null ? 'Assigned to ' : '';
    if (name == null) {
      return PanelChip(
        text: 'Not assigned$n',
        color: AppColors.byaj,
        back: AppColors.byajSoft,
        leading: const Icon(
          Icons.person_off_rounded,
          size: 14,
          color: AppColors.byaj,
        ),
      );
    }
    return PanelChip(
      text: '$to$name${active ? '' : ' (login off)'}$n',
      color: active ? AppColors.primary : AppColors.danger,
      back: active ? AppColors.primarySoft : AppColors.dangerSoft,
      leading: EmployeeAvatar(name: name, size: 18, active: active),
    );
  }

  final String text;
  final Color color;
  final Color back;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(leading == null ? 10 : 5, 4, 10, 4),
    decoration: BoxDecoration(
      color: back,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A bar in parts, each as wide as its share; parts of 0 are left out.
class PanelBar extends StatelessWidget {
  const PanelBar(this.parts, {super.key, this.height = 8});

  final List<(int, Color)> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final shown = parts.where((p) => p.$1 > 0).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: shown.isEmpty
            ? const ColoredBox(
                color: AppColors.surfaceMuted,
                child: SizedBox.expand(),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (n, color)) in shown.indexed) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: n,
                      child: ColoredBox(color: color),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// A borrower to tick: the whole card is the checkbox.
class PickCard extends StatelessWidget {
  const PickCard({
    super.key,
    required this.name,
    required this.line,
    required this.picked,
    required this.onChanged,
    this.trailing,
    this.chips = const [],
  });

  final String name;
  final String line;
  final bool picked;

  /// Null: cannot be changed now (saving).
  final ValueChanged<bool>? onChanged;
  final Widget? trailing;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      checked: picked,
      child: PanelCard(
        onTap: onChanged == null ? null : () => onChanged!(!picked),
        color: picked ? const Color(0xFFFAFAFF) : Colors.white,
        border: picked ? AppColors.primary : const Color(0xFFEDEFF5),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              picked
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: picked ? AppColors.primary : const Color(0xFFCBD5E1),
              size: 26,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                  if (chips.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// The one button of a page, always in sight on a white bar.
class PanelButtonBar extends StatelessWidget {
  const PanelButtonBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.saving = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool saving;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      boxShadow: [
        BoxShadow(
          color: Color(0x140F172A),
          blurRadius: 16,
          offset: Offset(0, -4),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: SizedBox(
        height: 54,
        child: FilledButton(
          onPressed: saving ? null : onPressed,
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: saving
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : Text(
                  label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    ),
  );
}
