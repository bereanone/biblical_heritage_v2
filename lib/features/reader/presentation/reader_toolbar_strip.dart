import 'dart:async';

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Scrolls just the reader controls. A single tap jumps to the opposite end.
class ReaderToolbarStrip extends StatefulWidget {
  const ReaderToolbarStrip({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.keyPrefix,
    this.scrollViewKey,
    this.preferredEndKey,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final String? keyPrefix;
  final Key? scrollViewKey;
  final String? preferredEndKey;

  @override
  State<ReaderToolbarStrip> createState() => _ReaderToolbarStripState();
}

class _ReaderToolbarStripState extends State<ReaderToolbarStrip> {
  final _controller = ScrollController();
  bool _overflows = false;
  bool _showBack = false;
  bool _movedManually = false;
  Timer? _edgeTapGuard;

  @override
  void initState() {
    super.initState();
    final key = widget.preferredEndKey;
    if (key != null) unawaited(_restoreEnd(key));
  }

  Future<void> _restoreEnd(String key) async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted || preferences.getBool(key) != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_movedManually && _controller.hasClients) {
        _controller.jumpTo(_controller.position.maxScrollExtent);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _edgeTapGuard?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _rememberEnd(String key, bool atEnd) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(key, atEnd);
  }

  void _jumpToOtherEnd() {
    final position = _controller.position;
    final toEnd = !_showBack;
    _movedManually = true;
    _edgeTapGuard?.cancel();
    setState(() {
      // A second tap at the old arrow position should not open the control
      // that just moved underneath it.
      _edgeTapGuard = Timer(const Duration(milliseconds: 350), () {
        setState(() => _edgeTapGuard = null);
      });
    });
    _controller.jumpTo(toEnd ? position.maxScrollExtent : 0);
    final key = widget.preferredEndKey;
    if (key != null) unawaited(_rememberEnd(key, toEnd));
  }

  @override
  Widget build(BuildContext context) {
    final prefix = widget.keyPrefix;
    final arrow = IconButton(
      key: prefix == null
          ? null
          : ValueKey('$prefix-${_showBack ? "left" : "right"}'),
      tooltip: _showBack
          ? 'Show first toolbar controls'
          : 'Show more toolbar controls',
      onPressed: _jumpToOtherEnd,
      icon: ExcludeSemantics(child: Text(_showBack ? '<' : '>')),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        return Row(
          crossAxisAlignment: constraints.hasTightHeight
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          children: [
            if (_overflows && _showBack) arrow,
            Expanded(
              key: const ValueKey('reader-toolbar-viewport'),
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (notification) {
                  if (notification.depth != 0) return false;
                  final metrics = notification.metrics;
                  // The padded row must be wider than the *whole* bar. Using
                  // the reduced viewport here would keep a redundant arrow
                  // after rotating or widening a window.
                  final width =
                      metrics.viewportDimension +
                      metrics.maxScrollExtent -
                      metrics.minScrollExtent;
                  final overflows =
                      width > constraints.maxWidth + precisionErrorTolerance;
                  final back =
                      overflows &&
                      metrics.pixels > 0 &&
                      metrics.pixels >= metrics.maxScrollExtent / 2;
                  if (_overflows != overflows || _showBack != back) {
                    setState(() {
                      _overflows = overflows;
                      _showBack = back;
                    });
                  }
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification.depth != 0) return false;
                    if (notification is ScrollStartNotification &&
                        notification.dragDetails != null) {
                      _movedManually = true;
                    }
                    final metrics = notification.metrics;
                    final back =
                        _overflows &&
                        metrics.pixels > 0 &&
                        metrics.pixels >= metrics.maxScrollExtent / 2;
                    if (_showBack != back) setState(() => _showBack = back);
                    return false;
                  },
                  child: SingleChildScrollView(
                    key: widget.scrollViewKey,
                    controller: _controller,
                    scrollDirection: Axis.horizontal,
                    padding: widget.padding,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < widget.children.length; i++)
                          if (i == 0 || i == widget.children.length - 1)
                            AbsorbPointer(
                              absorbing: _edgeTapGuard != null,
                              child: widget.children[i],
                            )
                          else
                            widget.children[i],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_overflows && !_showBack) arrow,
          ],
        );
      },
    );
  }
}
