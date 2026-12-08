part of 'viewer_bottom_bar.dart';

class _LibraryButton extends StatelessWidget {
  const _LibraryButton({
    required this.compact,
    required this.onPressed,
    this.roundedBadge = false,
  });

  final bool compact;
  final bool roundedBadge;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const iconColor = Color(0xFF2E6FD6);
    if (roundedBadge) {
      return Tooltip(
        message: 'eLibrary',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 66,
              height: 44,
              child: Center(
                child: ReaderToolbarBadge(
                  width: 58,
                  height: 38,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.local_library,
                        color: iconColor,
                        size: 22,
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'eLibrary',
                          maxLines: 1,
                          softWrap: false,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: iconColor,
                                fontWeight: FontWeight.w700,
                                fontSize: 10,
                                height: 1,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    // Show the text label only on wide screens (iPad / macOS).
    final showLabel = !compact && MediaQuery.sizeOf(context).width >= 700;

    return Tooltip(
      message: 'eLibrary',
      child: Semantics(
        button: true,
        label: 'eLibrary',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: compact ? 38 : (showLabel ? 58 : 44),
              height: compact ? 38 : (showLabel ? 50 : 44),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.local_library,
                    color: iconColor,
                    size: compact ? 20 : 22,
                  ),
                  if (showLabel) ...[
                    const SizedBox(height: 1),
                    Text(
                      'eLibrary',
                      style: TextStyle(
                        color: iconColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 10,
                        height: 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeToggleButton extends StatelessWidget {
  const _ThemeToggleButton({
    required this.themeMode,
    required this.compact,
    this.outlineSurface,
    required this.onToggleThemeMode,
  });

  final AppThemeMode themeMode;
  final bool compact;
  final Color? outlineSurface;
  final VoidCallback onToggleThemeMode;

  @override
  Widget build(BuildContext context) {
    final isNight = themeMode == AppThemeMode.night;
    final label = isNight ? 'Sepia' : 'Night';
    final icon = isNight ? Icons.wb_sunny_outlined : Icons.nightlight_round;
    // Show the text label only on wide screens (iPad / macOS).
    final showLabel = !compact && MediaQuery.sizeOf(context).width >= 700;

    return Tooltip(
      message: 'Switch to $label mode',
      child: Semantics(
        button: true,
        label: 'Switch to $label mode',
        child: Material(
          color: const Color(0xFF8A5A2C),
          shape: outlineSurface != null
              ? ReaderToolbarBadge.outline(context, surface: outlineSurface)
              : null,
          borderRadius: outlineSurface != null
              ? null
              : BorderRadius.circular(999),
          child: InkWell(
            onTap: onToggleThemeMode,
            borderRadius: outlineSurface != null
                ? ReaderToolbarBadge.radius
                : BorderRadius.circular(999),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 12,
                vertical: compact ? 6 : 7,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: compact ? 15 : 18, color: Colors.white),
                  if (showLabel) ...[
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InterlinearToggleButton extends StatelessWidget {
  const _InterlinearToggleButton({
    required this.bookNumber,
    required this.label,
    required this.interlinearEnabled,
    required this.compact,
    this.outlineSurface,
    required this.baseColor,
    required this.onToggleInterlinear,
  });

  final int bookNumber;
  final String label;
  final bool interlinearEnabled;
  final bool compact;
  final Color baseColor;
  final Color? outlineSurface;
  final VoidCallback onToggleInterlinear;

  @override
  Widget build(BuildContext context) {
    final isOldTestament = bookNumber >= 1 && bookNumber <= 39;
    final glyph = isOldTestament ? 'א' : 'α';
    final glyphColor = interlinearEnabled ? const Color(0xFFD00000) : baseColor;

    final icon = Text(
      glyph,
      style: TextStyle(
        color: glyphColor,
        fontWeight: FontWeight.w800,
        fontSize: compact ? 26.0 : 30.0,
        height: 1,
      ),
    );

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onToggleInterlinear,
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: compact ? 38 : 44,
              height: compact ? 38 : 44,
              child: Center(
                child: outlineSurface != null
                    ? ReaderToolbarBadge(
                        outlineOnly: true,
                        outlineSurface: outlineSurface,
                        width: 34,
                        height: 34,
                        child: icon,
                      )
                    : icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomIconButton extends StatelessWidget {
  const _BottomIconButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.compact,
    this.outlineSurface,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final bool compact;
  final Color? outlineSurface;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon, color: color, size: compact ? 20 : 24);
    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: 44, height: 44),
        icon: outlineSurface != null
            ? ReaderToolbarBadge(
                outlineOnly: true,
                outlineSurface: outlineSurface,
                child: glyph,
              )
            : glyph,
      ),
    );
  }
}

class _FontScaleButton extends StatelessWidget {
  const _FontScaleButton({
    required this.onPressed,
    required this.color,
    required this.baseSize,
    required this.sign,
    required this.signSize,
    required this.compact,
  });

  final VoidCallback? onPressed;
  final Color color;
  final double baseSize;
  final String sign;
  final double signSize;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(
        width: compact ? 36 : 44,
        height: compact ? 36 : 44,
      ),
      icon: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: sign.substring(0, 1),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: baseSize,
                height: 1,
              ),
            ),
            TextSpan(
              text: sign.substring(1),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: signSize,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemoryButton extends StatelessWidget {
  const _MemoryButton({
    required this.color,
    required this.onPressed,
    this.outlineSurface,
  });

  final Color color;
  final Color? outlineSurface;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final glyph = Text(
      'M',
      style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w700),
    );
    return IconButton(
      tooltip: 'Bible Memory',
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 44),
      icon: outlineSurface != null
          ? ReaderToolbarBadge(
              outlineOnly: true,
              outlineSurface: outlineSurface,
              child: glyph,
            )
          : glyph,
    );
  }
}

class _ReaderFontScaleControl extends StatefulWidget {
  const _ReaderFontScaleControl({
    required this.decrease,
    required this.increase,
  });

  final VoidCallback? decrease;
  final VoidCallback? increase;

  @override
  State<_ReaderFontScaleControl> createState() =>
      _ReaderFontScaleControlState();
}

class _ReaderFontScaleControlState extends State<_ReaderFontScaleControl> {
  bool _expanded = false;
  Timer? _collapseTimer;

  void _interact([VoidCallback? adjustment]) {
    if (!_expanded) setState(() => _expanded = true);
    _collapseTimer?.cancel();
    _collapseTimer = Timer(const Duration(seconds: 6), () {
      setState(() => _expanded = false);
    });
    adjustment?.call();
  }

  @override
  void dispose() {
    _collapseTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    alignment: Alignment.centerLeft,
    duration: const Duration(milliseconds: 160),
    curve: Curves.easeInOut,
    child: _expanded
        ? DecoratedBox(
            decoration: ShapeDecoration(
              color: ReaderToolbarBadge.fill,
              shape: ReaderToolbarBadge.outline(
                context,
                surface: ReaderToolbarBadge.fill,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _adjust(Icons.remove, 'Decrease font size', widget.decrease),
                const SizedBox(width: 8),
                const ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        'A',
                        style: TextStyle(
                          fontSize: 15,
                          color: ReaderToolbarBadge.gold,
                        ),
                      ),
                      Text(
                        'A',
                        style: TextStyle(
                          fontSize: 22,
                          color: ReaderToolbarBadge.gold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _adjust(Icons.add, 'Increase font size', widget.increase),
              ],
            ),
          )
        : IconButton(
            tooltip: 'Font size',
            onPressed: _interact,
            icon: const ReaderToolbarBadge(
              child: Text('+/-', style: TextStyle(fontSize: 15)),
            ),
          ),
  );

  Widget _adjust(IconData icon, String label, VoidCallback? action) =>
      IconButton(
        tooltip: label,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        color: ReaderToolbarBadge.gold,
        onPressed: action == null ? null : () => _interact(action),
        icon: ReaderToolbarBadge(
          outlineOnly: true,
          enabled: action != null,
          outlineSurface: ReaderToolbarBadge.fill,
          child: Icon(icon),
        ),
      );
}
