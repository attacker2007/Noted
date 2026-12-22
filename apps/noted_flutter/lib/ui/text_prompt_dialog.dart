import 'package:flutter/material.dart';

/// Safe reusable text prompt dialog that owns its [TextEditingController]
/// inside [State] so it is disposed only after the exit animation unmounts.
///
/// Prevents the `TextEditingController used after being disposed` crash that
/// occurs when disposing a controller inside a `finally` block right after
/// `showDialog` resolves.
class TextPromptDialog extends StatefulWidget {
  const TextPromptDialog({
    super.key,
    required this.title,
    required this.label,
    required this.initialValue,
    required this.confirmLabel,
    required this.cancelLabel,
    this.hintText,
  });

  final String title;
  final String label;
  final String initialValue;
  final String confirmLabel;
  final String cancelLabel;
  final String? hintText;

  @override
  State<TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<TextPromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hintText,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

Future<String?> showTextPromptDialog({
  required BuildContext context,
  required String title,
  required String label,
  required String initialValue,
  required String confirmLabel,
  required String cancelLabel,
  String? hintText,
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext _) {
      return TextPromptDialog(
        title: title,
        label: label,
        initialValue: initialValue,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        hintText: hintText,
      );
    },
  );
}
