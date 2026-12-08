import 'dart:async';

import 'package:flutter/material.dart';

import 'dictation_service.dart';

/// A text field that previews speech and commits it when dictation finishes.
class DictationTextField extends StatefulWidget {
  const DictationTextField({
    super.key,
    required this.controller,
    required this.decoration,
    this.focusNode,
    this.style,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.minLines,
    this.maxLines = 1,
    this.autofocus = false,
    this.enabled = true,
    this.active = true,
    this.dictationLabel = 'Dictate',
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final FocusNode? focusNode;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final int? minLines;
  final int maxLines;
  final bool autofocus;
  final bool enabled;

  /// False for a hidden tab whose widget remains mounted.
  final bool active;
  final String dictationLabel;

  @override
  State<DictationTextField> createState() => _DictationTextFieldState();
}

class _DictationTextFieldState extends State<DictationTextField>
    with WidgetsBindingObserver {
  final _service = DictationService.instance;
  final _preview = TextEditingController();
  final _localFocus = FocusNode();
  TextEditingValue? _startingValue;
  var _phase = DictationPhase.idle;
  String? _message;
  bool _committed = false;

  FocusNode get _focus => widget.focusNode ?? _localFocus;
  bool get _dictating => _phase != DictationPhase.idle;
  bool get _canAcceptSpeech => mounted && _startingValue != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _cancelDictation();
  }

  @override
  void didUpdateWidget(DictationTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        !widget.enabled ||
        oldWidget.controller != widget.controller) {
      _cancelDictation();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_dictating &&
        const {
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.detached,
        }.contains(state)) {
      setState(_cancelDictation);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelDictation();
    _preview.dispose();
    _localFocus.dispose();
    super.dispose();
  }

  void _cancelDictation() {
    if (_startingValue == null) return;
    _startingValue = null;
    _phase = DictationPhase.idle;
    _message = null;
    unawaited(_service.cancel(this));
  }

  Future<void> _toggleDictation() async {
    if (_phase == DictationPhase.starting) {
      setState(_cancelDictation);
      return;
    }
    if (!_dictating) {
      _startingValue = widget.controller.value;
      _preview.value = _startingValue!.copyWith(composing: TextRange.empty);
      _committed = false;
      _focus.unfocus();
    }
    await _service.toggle(
      owner: this,
      autoPunctuation: widget.textInputAction != TextInputAction.search,
      onStatus: (phase, message) {
        if (!_canAcceptSpeech) return;
        setState(() {
          _phase = phase;
          _message = _committed && message == 'Dictation added.'
              ? null
              : message;
          if (phase == DictationPhase.idle) _startingValue = null;
        });
      },
      onPreview: (words) {
        if (_canAcceptSpeech) _preview.value = _withDictation(words);
      },
      onText: (words) async {
        if (!_canAcceptSpeech) return;
        if (widget.controller.text != _startingValue!.text) {
          throw StateError('The field changed during dictation.');
        }
        final value = _withDictation(words);
        _committed = true;
        widget.controller.value = value;
        widget.onChanged?.call(value.text);
      },
    );
  }

  TextEditingValue _withDictation(String words) {
    final initial = _startingValue!;
    final text = initial.text;
    final selection = initial.selection;
    final inBounds = selection.isValid && selection.end <= text.length;
    final start = inBounds ? selection.start : text.length;
    final end = inBounds ? selection.end : text.length;
    final before = text.substring(0, start);
    final after = text.substring(end);
    final trimmed = words.trim();
    var insertion = widget.maxLines == 1
        ? trimmed.replaceAll(RegExp(r'\s+'), ' ')
        : trimmed;
    if (before.isNotEmpty &&
        !RegExp(r'[\s(]$').hasMatch(before) &&
        !RegExp(r'^[.,;:!?)]').hasMatch(insertion)) {
      insertion = ' $insertion';
    }
    if (after.isNotEmpty && !RegExp(r'^[\s.,;:!?)]').hasMatch(after)) {
      insertion = '$insertion ';
    }
    return TextEditingValue(
      text: '$before$insertion$after',
      selection: TextSelection.collapsed(
        offset: before.length + insertion.length,
      ),
    );
  }

  void _handleTypedChange(String value) {
    if (_message != null) setState(() => _message = null);
    widget.onChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final decoration = widget.decoration;
    final suffix = decoration.suffixIcon;
    final showMicrophone = widget.active && DictationService.supported;
    return TextField(
      controller: _dictating ? _preview : widget.controller,
      focusNode: _focus,
      style: widget.style,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      readOnly: _dictating,
      enableInteractiveSelection: !_dictating,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      textInputAction: widget.textInputAction,
      onChanged: _handleTypedChange,
      onSubmitted: _dictating ? null : widget.onSubmitted,
      decoration: showMicrophone
          ? decoration.copyWith(
              helper: _message == null
                  ? decoration.helper
                  : Semantics(liveRegion: true, child: Text(_message!)),
              helperMaxLines: 3,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: switch (_phase) {
                      DictationPhase.idle => widget.dictationLabel,
                      DictationPhase.starting => 'Cancel dictation',
                      DictationPhase.listening => 'Stop dictation',
                      DictationPhase.finishing => 'Finishing dictation',
                    },
                    onPressed:
                        widget.enabled && _phase != DictationPhase.finishing
                        ? _toggleDictation
                        : null,
                    icon: Icon(
                      _dictating ? Icons.stop_circle_outlined : Icons.mic_none,
                      color: _dictating
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                  ),
                  if (suffix != null)
                    ExcludeFocus(
                      excluding: _dictating,
                      child: IgnorePointer(ignoring: _dictating, child: suffix),
                    ),
                ],
              ),
            )
          : decoration,
    );
  }
}
