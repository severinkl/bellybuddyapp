import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import 'bb_labeled_field.dart';
import 'tap_target.dart';

/// AppBar title that flips between a tappable label and an inline TextField.
///
/// Owns its own controller, focus node, and edit-mode flag. [onChanged] fires
/// on commit (submit / blur) with a trimmed string. [onTextChanged] is
/// optional and fires per keystroke with the raw value — useful for callers
/// that need the value before commit (e.g. enabling a save button live).
/// At least one of the two must be provided.
///
/// With [placeholderIsTitle] the [placeholder] is itself the page's title
/// (not a prompt): while empty it shows in the normal title colour and
/// without the pencil; tapping it still edits.
class EditableAppBarTitle extends StatefulWidget {
  final String initialTitle;
  final String placeholder;
  final bool autofocusOnMount;
  final bool placeholderIsTitle;

  /// Lines the shown title wraps to before the ellipsis.
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onTextChanged;

  const EditableAppBarTitle({
    super.key,
    required this.initialTitle,
    required this.placeholder,
    this.onChanged,
    this.autofocusOnMount = false,
    this.placeholderIsTitle = false,
    this.maxLines = 1,
    this.onTextChanged,
  }) : assert(
         onChanged != null || onTextChanged != null,
         'Provide onChanged, onTextChanged, or both.',
       );

  @override
  State<EditableAppBarTitle> createState() => _EditableAppBarTitleState();
}

class _EditableAppBarTitleState extends State<EditableAppBarTitle> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late bool _isEditing;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
    _focusNode = FocusNode();
    _isEditing = widget.autofocusOnMount;

    _focusNode.addListener(_onFocusChange);

    if (widget.autofocusOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusNode.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(covariant EditableAppBarTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    // External writes (e.g. recipe edit-mode prefill that happens after first
    // build) should reflect in the displayed text without disturbing the
    // user mid-edit.
    if (!_isEditing && widget.initialTitle != oldWidget.initialTitle) {
      _controller.text = widget.initialTitle;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus && _isEditing) {
      _commit();
    }
  }

  void _commit() {
    final value = _controller.text.trim();
    widget.onChanged?.call(value);
    if (mounted) setState(() => _isEditing = false);
  }

  void _enterEdit() {
    setState(() => _isEditing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isEditing) {
      return BbLabeledField(
        label: 'Titel',
        child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          autofocus: true,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeTitle,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
            hintText: widget.placeholder,
          ),
          onChanged: widget.onTextChanged,
          onSubmitted: (_) => _commit(),
        ),
      );
    }

    final text = _controller.text.trim();
    final isEmpty = text.isEmpty;
    // A placeholder that is the title itself reads as one: normal colour,
    // no pencil.
    final asTitle = isEmpty && widget.placeholderIsTitle;
    // The shown title names the app bar heading (and the route) it merges
    // into; the edit button is its own node, named for what it does.
    return Semantics(
      label: isEmpty ? widget.placeholder : text,
      child: Semantics(
        container: true,
        button: true,
        label: 'Titel bearbeiten',
        onTap: _enterEdit,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: _enterEdit,
          behavior: HitTestBehavior.opaque,
          // 48 high within the app bar's toolbar: nothing moves.
          child: TapTarget(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    isEmpty ? widget.placeholder : text,
                    maxLines: widget.maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontSizeTitle,
                      fontWeight: FontWeight.w600,
                      color: isEmpty && !asTitle
                          ? AppTheme.mutedForeground
                          : null,
                    ),
                  ),
                ),
                if (!asTitle) ...[
                  const SizedBox(width: AppConstants.spacingXs),
                  const Icon(Icons.edit, size: AppConstants.iconSizeXs),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
