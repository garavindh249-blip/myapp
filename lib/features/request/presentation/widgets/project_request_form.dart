import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../features/auth/auth_controller.dart';
import '../../../notifications/presentation/widgets/notification_bell.dart';
import '../../providers/request_providers.dart';
import 'request_success_screen.dart';

class ProjectRequestForm extends ConsumerStatefulWidget {
  /// When true the form is embedded in the Request hub, so the hub supplies
  /// the title and notification bell.
  final bool embedded;

  ProjectRequestForm({super.key, this.embedded = false});

  @override
  ConsumerState<ProjectRequestForm> createState() => _ProjectRequestFormState();
}

class _ProjectRequestFormState extends ConsumerState<ProjectRequestForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _collegeController = TextEditingController();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _dateController = TextEditingController();

  DateTime? _selectedDate;
  bool _submitting = false;
  int _descriptionLength = 0;

  @override
  void initState() {
    super.initState();
    _descriptionController.addListener(_onDescriptionChanged);
    _prefillFromProfile();
  }

  void _prefillFromProfile() {
    final profile = ref.read(userProfileProvider).valueOrNull;
    if (profile != null) {
      if (_nameController.text.isEmpty) {
        _nameController.text = profile.name;
      }
      if (_collegeController.text.isEmpty) {
        _collegeController.text = profile.college;
      }
    }
  }

  void _onDescriptionChanged() {
    setState(() {
      _descriptionLength = _descriptionController.text.length;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _collegeController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _dateController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
      builder: (context, child) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              primary: theme.colorScheme.primary,
              onPrimary: theme.colorScheme.onPrimary,
              surface: theme.colorScheme.surface,
              onSurface: theme.colorScheme.onSurface,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
        _dateController.text = _formatDate(picked);
      });
    }
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  String? _validateName(String? value) {
    if (value == null || value.trim().isEmpty) return 'Please enter your name';
    return null;
  }

  String? _validateCollege(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your college or university';
    }
    return null;
  }

  String? _validateTitle(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter a project title';
    }
    return null;
  }

  String? _validateDescription(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please describe your project';
    }
    if (value.trim().length < 10) {
      return 'Description must be at least 10 characters';
    }
    if (value.trim().length > 500) {
      return 'Description cannot exceed 500 characters';
    }
    return null;
  }

  String? _validateDate(String? value) {
    if (_selectedDate == null) return 'Please select a deadline';
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedDate == null) return;

    final totalStopwatch = Stopwatch()..start();
    // RELEASED (Step 9): kDebugMode, not debugPrint — `debugPrint` survives in
    // release builds, and the catch below interpolated the raw exception, which
    // can contain Firestore document paths (request ids, uids).
    if (kDebugMode) debugPrint('[ProjectRequestForm] _submit START');

    setState(() => _submitting = true);

    try {
      await ref.read(
        createRequestProvider(
          CreateRequestParams(
            title: _titleController.text.trim(),
            description: _descriptionController.text.trim(),
            finalSubmissionDate: _selectedDate!,
          ),
        ).future,
      );

      if (kDebugMode) {
        debugPrint(
          '[ProjectRequestForm] createRequestProvider completed in '
          '${totalStopwatch.elapsedMilliseconds}ms',
        );
      }

      if (!mounted) return;

      _clearFormExceptPrefilled();
      _showSuccessScreen();
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[ProjectRequestForm] ERROR after '
          '${totalStopwatch.elapsedMilliseconds}ms: $e',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          // The user gets the friendly provider message; the raw exception is
          // never shown, and never logged in release.
          content: Text('Could not submit your request. Please try again.'),
          action: SnackBarAction(label: 'Retry', onPressed: _submit),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
    if (kDebugMode) {
      debugPrint(
        '[ProjectRequestForm] _submit TOTAL took '
        '${totalStopwatch.elapsedMilliseconds}ms',
      );
    }
  }

  void _clearFormExceptPrefilled() {
    _titleController.clear();
    _descriptionController.clear();
    _dateController.clear();
    setState(() {
      _selectedDate = null;
      _descriptionLength = 0;
    });
  }

  void _showSuccessScreen() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => RequestSuccessScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userProfileProvider, (previous, next) {
      final profile = next.valueOrNull;
      if (profile != null) {
        if (_nameController.text.isEmpty) {
          _nameController.text = profile.name;
        }
        if (_collegeController.text.isEmpty) {
          _collegeController.text = profile.college;
        }
      }
    });

    final isPhone = MediaQuery.sizeOf(context).width < 600;

    final formFields = <Widget>[
      // This form has no app bar, so the bell for the
      // student's Home screen lives inside the card header.
      // When embedded in the Request hub, the hub owns that
      // header instead.
      if (!widget.embedded) ...[
        NotificationBellBar(
          title: 'Project Request',
          subtitle: 'Ask the owner about a project',
        ),
        SizedBox(height: 12),
      ],
      Text(
        'Tell us what you need. We\'ll help you find the right project or create a custom one.',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      SizedBox(height: 32),
      _buildFieldWithIcon(
        controller: _nameController,
        icon: Icons.person_outline,
        label: 'Name',
        hint: 'e.g. Rahul Kumar',
        validator: _validateName,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: 16),
      _buildFieldWithIcon(
        controller: _collegeController,
        icon: Icons.school_outlined,
        label: 'College / University',
        hint: 'e.g. ABC College',
        validator: _validateCollege,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: 16),
      _buildFieldWithIcon(
        controller: _titleController,
        icon: Icons.edit_note_outlined,
        label: 'Project Title',
        hint: 'e.g. Blood Donation Website',
        validator: _validateTitle,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: 16),
      _buildFieldWithIcon(
        controller: _descriptionController,
        icon: Icons.description_outlined,
        label: 'Project Description',
        hint: 'Describe your project requirements...',
        validator: _validateDescription,
        textInputAction: TextInputAction.newline,
        maxLines: 5,
        minLines: 3,
        showCounter: true,
      ),
      SizedBox(height: 16),
      _buildDateField(),
      SizedBox(height: 32),
      AppButton(
        onPressed: _submitting ? null : _submit,
        loading: _submitting,
        child: Text('Submit Request'),
      ),
    ];

    final form = Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: formFields,
      ),
    );

    final body = SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.all(16),
      child: isPhone
          ? form
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 560),
                child: Card(
                  child: Padding(padding: EdgeInsets.all(24), child: form),
                ),
              ),
            ),
    );

    if (widget.embedded) {
      return SafeArea(top: false, child: body);
    }

    return Scaffold(body: SafeArea(child: body));
  }

  Widget _buildFieldWithIcon({
    required TextEditingController controller,
    required IconData icon,
    required String label,
    required String hint,
    required String? Function(String?) validator,
    TextInputAction? textInputAction,
    TextCapitalization? textCapitalization,
    int maxLines = 1,
    int minLines = 1,
    bool showCounter = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        SizedBox(height: 8),
        TextFormField(
          controller: controller,
          validator: validator,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization ?? TextCapitalization.none,
          maxLines: maxLines,
          minLines: minLines,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: Icon(
              icon,
              color: Theme.of(context).colorScheme.primary,
              size: 22,
            ),
            prefixIconConstraints: BoxConstraints(minWidth: 48),
            counterText: showCounter ? '$_descriptionLength/500' : null,
          ),
        ),
      ],
    );
  }

  Widget _buildDateField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Deadline',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        SizedBox(height: 8),
        TextFormField(
          controller: _dateController,
          validator: _validateDate,
          readOnly: true,
          onTap: _pickDate,
          decoration: InputDecoration(
            hintText: 'Select date',
            prefixIcon: Icon(
              Icons.calendar_today_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 22,
            ),
            prefixIconConstraints: BoxConstraints(minWidth: 48),
            suffixIcon: _selectedDate != null
                ? IconButton(
                    icon: Icon(
                      Icons.clear,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () {
                      setState(() {
                        _selectedDate = null;
                        _dateController.clear();
                      });
                    },
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
