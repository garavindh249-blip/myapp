import 'package:flutter/material.dart';


/// Search box for the owner inbox. Matches student name, college, title and
/// description.
class RequestSearchField extends StatefulWidget {
  final String initialValue;
  final ValueChanged<String> onChanged;

  RequestSearchField({
    super.key,
    required this.initialValue,
    required this.onChanged,
  });

  @override
  State<RequestSearchField> createState() => _RequestSearchFieldState();
}

class _RequestSearchFieldState extends State<RequestSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: TextField(
        controller: _controller,
        onChanged: widget.onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search by name, college or title',
          prefixIcon: Icon(Icons.search, color: Theme.of(context).colorScheme.onSurfaceVariant),
          // A clear button, so the owner is never stuck in a filtered view.
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.close, size: 18),
                  tooltip: 'Clear',
                  onPressed: () {
                    _controller.clear();
                    widget.onChanged('');
                    setState(() {});
                  },
                ),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}
