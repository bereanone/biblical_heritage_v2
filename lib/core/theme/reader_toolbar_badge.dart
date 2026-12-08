import 'package:flutter/material.dart';

/// The compact rounded face used by the Mac reader's shortcut buttons.
class ReaderToolbarBadge extends StatelessWidget {
  const ReaderToolbarBadge({
    super.key,
    required this.child,
    this.active = false,
    this.enabled = true,
    this.width = 30,
    this.height = 30,
    this.outlineOnly = false,
    this.outlineSurface,
  });

  final Widget child;
  final bool active;
  final bool enabled;
  final double width;
  final double height;
  final bool outlineOnly;
  final Color? outlineSurface;

  static const gold = Color(0xFFF2CC75);
  static const radius = BorderRadius.all(Radius.circular(8));

  static const fill = Color(0xFF25221D);
  static const _activeFill = Color(0xFF75501E);

  static RoundedRectangleBorder outline(
    BuildContext context, {
    bool enabled = true,
    Color? surface,
  }) {
    final background = surface ?? Theme.of(context).colorScheme.surface;
    final edge = switch (background.computeLuminance()) {
      >= .30 => const Color(0xFF70410F),
      <= .14 => const Color(0xFFE6BD61),
      _ => Colors.black,
    };
    return RoundedRectangleBorder(
      borderRadius: radius,
      side: BorderSide(color: edge.withValues(alpha: enabled ? 1 : .65)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = outlineOnly
        ? null
        : active
        ? _activeFill
        : fill;
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: background,
        shape: outline(
          context,
          enabled: enabled,
          surface: outlineSurface ?? background,
        ),
      ),
      child: outlineOnly
          ? child
          : IconTheme.merge(
              data: IconThemeData(
                color: gold.withValues(alpha: enabled ? 1 : .655),
                size: 21,
              ),
              child: DefaultTextStyle.merge(
                style: const TextStyle(
                  color: gold,
                  fontSize: 23,
                  height: 1,
                  fontFamily: 'Georgia',
                  fontWeight: FontWeight.bold,
                ),
                child: child,
              ),
            ),
    );
  }
}
