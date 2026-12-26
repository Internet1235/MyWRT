import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/button.dart';
import 'package:prism_ui/common_button.dart';
import 'package:prism_ui/focus.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/l10n.dart';
import 'package:prism_ui/shape.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/text_field.dart';
import 'package:prism_ui/theme_data.dart';
import 'package:prism_ui/typography.dart';

/// Below this many items a sheet is short enough to scan without a search.
const sheetSearchMinItemCount = 10;

const _maxLength = 256;

// As iOS 27 sets its field: the glyph's center 22 dp in, the clear button's 24.5.
const double _glyphInset = 12;
const double _textInset = 41;
const double _clearReach = 49;
const double _clearSize = 24;

/// A search field as iOS 27 draws one, on [fill] or on what stands behind it.
class SearchField extends StatefulWidget {
  final ValueChanged<String>? onChanged;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final double? height;
  final Color? fill;
  final Glyph glyph;
  final String? hintText;
  final VoidCallback? onSubmitted;
  final Widget? trailing;
  final bool autocorrect;
  final bool enableIMEPersonalizedLearning;
  final bool nativeUIKit;

  const SearchField({
    super.key,
    this.onChanged,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.height,
    this.fill,
    this.glyph = Glyphs.search,
    this.hintText,
    this.onSubmitted,
    this.trailing,
    this.autocorrect = true,
    this.enableIMEPersonalizedLearning = true,
    this.nativeUIKit = false,
  });

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  TextEditingController? _ownedController;
  FocusNode? _ownedFocus;
  FocusNode? _motionFocus;
  int _nativeRevision = 0;
  int _generation = 0;
  TextEditingController? _observedController;
  String _observedText = '';
  bool _applyingNativeEdit = false;

  FocusNode get _nativeFocus =>
      widget.focusNode ?? (_ownedFocus ??= FocusNode());

  TextEditingController get _controller =>
      widget.controller ?? (_ownedController ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    _observeNativeController();
  }

  @override
  void didUpdateWidget(SearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller ||
        widget.nativeUIKit != oldWidget.nativeUIKit) {
      _generation++;
      _nativeRevision = 0;
      _observeNativeController();
    }
  }

  void _observeNativeController() {
    _observedController?.removeListener(_controllerChanged);
    _observedController = widget.nativeUIKit && IOSControl.enabled
        ? _controller
        : null;
    _observedText = _observedController?.text ?? '';
    _observedController?.addListener(_controllerChanged);
  }

  void _controllerChanged() {
    final next = _observedController!.text;
    if (_observedText == next) return;
    _observedText = next;
    if (!_applyingNativeEdit) {
      // An explicit controller edit (for example closing/clearing the search
      // or a programmatic filter) outranks queued edits from the old field.
      _generation++;
      _nativeRevision = 0;
    }
  }

  @override
  void dispose() {
    _observedController?.removeListener(_controllerChanged);
    _ownedFocus?.dispose();
    _motionFocus?.dispose();
    _ownedController?.dispose();
    super.dispose();
  }

  void _handleClear() {
    _controller.clear();
    widget.onChanged?.call('');
  }

  @override
  Widget build(BuildContext context) {
    // Leave custom glyphs, trailing widgets and privacy-sensitive editors in
    // the original implementation. The native field is opt-in per surface.
    if (widget.nativeUIKit &&
        IOSControl.enabled &&
        widget.trailing == null &&
        widget.glyph == Glyphs.search &&
        widget.enableIMEPersonalizedLearning) {
      return _buildNative(context);
    }
    return _buildFlutter(context, widget.focusNode, widget.autofocus);
  }

  void _nativeEvent(String event, Object? data) {
    switch (event) {
      case 'focus':
        if (data == true && !_nativeFocus.hasFocus) _nativeFocus.requestFocus();
        if (data == false && _nativeFocus.hasFocus) _nativeFocus.unfocus();
      case 'submit':
        widget.onSubmitted?.call();
      case 'edit':
        if (data is! Map ||
            data['text'] is! String ||
            data['revision'] is! int ||
            data['generation'] != _generation) {
          return;
        }
        final revision = data['revision'] as int;
        if (revision < _nativeRevision) return;
        _nativeRevision = revision;
        final text = data['text'] as String;
        int offset(String key, int fallback) =>
            (data[key] is int ? data[key] as int : fallback).clamp(
              0,
              text.length,
            );
        final selection = TextSelection(
          baseOffset: offset('start', text.length),
          extentOffset: offset('end', text.length),
        );
        final composing = data['markedStart'] is int && data['markedEnd'] is int
            ? TextRange(
                start: offset('markedStart', 0),
                end: offset('markedEnd', 0),
              )
            : TextRange.empty;
        final changed = _controller.text != text;
        _applyingNativeEdit = true;
        try {
          _controller.value = TextEditingValue(
            text: text,
            selection: selection,
            composing: composing,
          );
        } finally {
          _applyingNativeEdit = false;
        }
        if (changed) widget.onChanged?.call(text);
    }
  }

  Widget _buildNative(BuildContext context) {
    final focus = _nativeFocus;
    return Focus(
      focusNode: focus,
      autofocus: widget.autofocus,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          _controller,
          focus,
          FocusMovedByKey.instance,
        ]),
        builder: (context, _) {
          final colors = Theme.of(context).colorScheme;
          return SizedBox(
            height: widget.height ?? TonalButtonSize.bar.button,
            child: IOSRouteControl(
              hideWhileCovered: true,
              native: (context) {
                final visible = IOSControlVisibility.isVisibleOf(context);
                final motion = IOSControlMotion.isActiveOf(context);
                final hint =
                    widget.hintText ?? UiLocalizations.of(context).search;
                final ringed =
                    RemoteFocusAdapter.isEnabledOf(context) ||
                    FocusMovedByKey.instance.value;
                return DecoratedBox(
                  decoration: ShapeDecoration(
                    color: widget.fill,
                    shape: AppShape.input.copyWith(
                      borderRadius: AppRadius.full,
                      borderSide: ringed && focus.hasFocus
                          ? focusRingSide(colors)
                          : BorderSide.none,
                    ),
                  ),
                  child: IOSGlyphs(
                    icons: const [(Glyphs.search, 20)],
                    builder: (icons) => IOSControl(
                      'searchField',
                      {
                        'hint': hint,
                        'label': hint,
                        'text': _controller.text,
                        'ack': _nativeRevision,
                        'generation': _generation,
                        'focus': focus.hasFocus && visible && !motion,
                        'font': MediaQuery.textScalerOf(
                          context,
                        ).scale(AppTextStyle.body.size),
                        'maxLength': _maxLength,
                        'autocorrect': widget.autocorrect,
                        'ink': colors.onSurface.toARGB32(),
                        'hintInk': colors.onSurfaceVariant.toARGB32(),
                        'tint':
                            (DefaultSelectionStyle.of(context).cursorColor ??
                                    colors.primary)
                                .toARGB32(),
                        'icon': icons.single,
                      },
                      key: ObjectKey(_controller),
                      onEvent: _nativeEvent,
                    ),
                  ),
                );
              },
              inPage: (context) => _buildFlutter(
                context,
                _motionFocus ??= FocusNode(
                  canRequestFocus: false,
                  skipTraversal: true,
                ),
                false,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFlutter(
    BuildContext context,
    FocusNode? focusNode,
    bool autofocus,
  ) {
    final localizations = UiLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final remote = RemoteFocusAdapter.isEnabledOf(context);
    final pill = AppShape.input.copyWith(borderRadius: AppRadius.full);
    final trailing = widget.trailing;
    return ListenableBuilder(
      listenable: Listenable.merge([_controller, FocusMovedByKey.instance]),
      builder: (_, _) {
        final empty = _controller.text.isEmpty;
        final ringed = remote || FocusMovedByKey.instance.value;
        return TextField(
          controller: _controller,
          focusNode: focusNode,
          autofocus: autofocus,
          autocorrect: widget.autocorrect,
          enableIMEPersonalizedLearning: widget.enableIMEPersonalizedLearning,
          maxLines: 1,
          textAlignVertical: TextAlignVertical.center,
          textInputAction: TextInputAction.search,
          style: AppTextStyle.body.of(context),
          inputFormatters: [LengthLimitingTextInputFormatter(_maxLength)],
          onChanged: widget.onChanged,
          onSubmitted: (_) => widget.onSubmitted?.call(),
          // Not dense: a dense decorator fits its fill to the text and ignores
          // the minimum height.
          decoration: InputDecoration(
            constraints: BoxConstraints.tightFor(
              height: widget.height ?? TonalButtonSize.bar.button,
            ),
            filled: widget.fill != null,
            fillColor: widget.fill,
            hintText: widget.hintText ?? localizations.search,
            border: pill.copyWith(borderSide: BorderSide.none),
            enabledBorder: pill.copyWith(borderSide: BorderSide.none),
            focusedBorder: pill.copyWith(
              borderSide: ringed ? focusRingSide(colorScheme) : BorderSide.none,
            ),
            contentPadding: EdgeInsetsDirectional.only(
              end: empty && trailing == null ? 12 : 0,
            ),
            prefixIcon: Padding(
              padding: const EdgeInsetsDirectional.only(start: _glyphInset),
              child: GlyphIcon(widget.glyph, size: 20),
            ),
            prefixIconConstraints: const BoxConstraints.tightFor(
              width: _textInset,
            ),
            suffixIcon: empty && trailing == null
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ?trailing,
                      if (!empty)
                        SizedBox(
                          width: _clearReach,
                          child: IconButton(
                            tooltip: localizations.clearSearch,
                            onPressed: _handleClear,
                            style: ButtonStyle.from(
                              foregroundColor: colorScheme.onSurface,
                            ),
                            icon: const GlyphIcon(
                              Glyphs.clearField,
                              size: _clearSize,
                              fill: 1,
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: 8),
                    ],
                  ),
            suffixIconConstraints: const BoxConstraints(),
          ),
        );
      },
    );
  }
}
