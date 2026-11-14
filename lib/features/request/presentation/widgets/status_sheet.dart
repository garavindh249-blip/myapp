import 'package:flutter/material.dart';

import '../../constants/request_status.dart';
import '../../models/project_request.dart';

/// Bottom sheet listing the six statuses.
///
/// The current status is shown ticked and disabled, so the sheet never offers
/// a no-op choice. Any transition is allowed, including back to "New".
Future<String?> showStatusSheet(BuildContext context, String current) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Change status',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
          for (final status in RequestStatus.all)
            ListTile(
              leading: Icon(
                status == current ? Icons.check_circle : Icons.circle_outlined,
                color: RequestStatus.colorFor(status),
                size: 22,
              ),
              title: Text(
                status,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: status == current
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: status == current
                      ? RequestStatus.colorFor(status)
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
              enabled: status != current,
              onTap: () => Navigator.of(sheetContext).pop(status),
            ),
          SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// What the price dialog decided.
///
/// An explicit result type, because "cancelled" (null), "cleared" and "set to
/// N" are three different outcomes and a bare `int?` cannot tell them apart.
class PriceDialogResult {
  /// true when the owner chose Clear.
  final bool cleared;

  /// The new price, valid only when [cleared] is false.
  final int? value;

  PriceDialogResult.save(int this.value) : cleared = false;
  PriceDialogResult.clear() : cleared = true, value = null;
}

/// Dialog for the quoted price: whole rupees, clearable.
///
/// Save writes an int; Clear writes an explicit null, which is different from
/// the key being absent. Returns null when dismissed.
Future<PriceDialogResult?> showPriceDialog(
  BuildContext context, {
  int? current,
}) {
  return showDialog<PriceDialogResult>(
    context: context,
    builder: (dialogContext) => _PriceDialog(current: current),
  );
}

class _PriceDialog extends StatefulWidget {
  final int? current;

  const _PriceDialog({this.current});

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final raw = _controller.text.trim().replaceAll(',', '');
    if (raw.isEmpty) {
      setState(() => _error = 'Enter a price, or use Clear to remove it.');
      return;
    }
    final value = int.tryParse(raw);
    if (value == null) {
      setState(() => _error = 'Enter a whole number of rupees.');
      return;
    }
    if (value < 0) {
      setState(() => _error = 'Price cannot be negative.');
      return;
    }
    if (value > 10000000) {
      setState(() => _error = 'That price is too large.');
      return;
    }
    Navigator.of(context).pop(PriceDialogResult.save(value));
  }

  @override
  Widget build(BuildContext context) {
    final hasValue = _controller.text.trim().isNotEmpty;

    return AlertDialog(
      title: Text('Quoted price'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The student will see this on their My Requests page.',
            style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Price',
              prefixText: '₹ ',
              errorText: _error,
              helperText: 'Whole rupees only',
            ),
          ),
        ],
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(PriceDialogResult.clear()),
            style: TextButton.styleFrom(
              foregroundColor: Color(0xFFE5484D),
            ),
            child: Text('Clear'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel'),
        ),
        FilledButton(
          onPressed: hasValue ? _save : null,
          child: Text('Save'),
        ),
      ],
    );
  }
}

/// Plain-text summary copied to the clipboard by "Copy details".
String requestSummaryText(ProjectRequest request) {
  final buffer = StringBuffer()
    ..writeln(request.title)
    ..writeln('Student: ${request.studentName}')
    ..writeln('College: ${request.college}')
    ..writeln('Department: ${request.department}')
    ..writeln('Email: ${request.email}')
    ..writeln(
      'Due: ${request.finalSubmissionDate.toDate().toIso8601String().split('T').first}',
    )
    ..writeln('Status: ${request.status}');
  if (request.quotedPrice != null) {
    buffer.writeln('Quoted price: ₹${request.quotedPrice}');
  }
  buffer
    ..writeln()
    ..writeln(request.description);
  return buffer.toString();
}
