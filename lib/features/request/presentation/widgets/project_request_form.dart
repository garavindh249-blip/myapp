import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../core/auth/auth_guard.dart';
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

  /// Set when a submitted-while-guest form is restored after login. The actual
  /// submit runs once, after the first frame, so validation can run again.
  bool _resumeSubmitOnce = false;

  /// Prevents scheduling the same post-login restore on every rebuild.
  bool _resumeCheckScheduled = false;

  @override
  void initState() {
    super.initState();
    _descriptionController.addListener(_onDescriptionChanged);
    _prefillFromProfile();
    // Reading/clearing the pending action inside initState would modify a
    // provider during the build phase, so restore on the first frame instead.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restorePendingSubmission();
    });
  }

  /// Restores every value the guest typed before login and schedules a single
  /// revalidated submit. `takePendingAction` clears the action synchronously, so
  /// a rebuild cannot submit the same request twice.
  void _restorePendingSubmission() {
    final pending = takePendingAction(
      ref,
      type: ProtectedActionType.submitRequest,
    );
    final extra = pending?.extra;
    if (extra == null) return;

    setState(() {
      _nameController.text = extra['name'] as String? ?? _nameController.text;
      _collegeController.text =
          extra['college'] as String? ?? _collegeController.text;
      _titleController.text = extra['title'] as String? ?? '';
      _descriptionController.text = extra['description'] as String? ?? '';
      _descriptionLength = _descriptionController.text.length;

      final isoDate = extra['date'] as String?;
      final date = isoDate == null ? null : DateTime.tryParse(isoDate);
      if (date != null) {
        _selectedDate = date;
        _dateController.text = _formatDate(date);
      }
      _resumeSubmitOnce = _selectedDate != null;
    });

    if (_resumeSubmitOnce) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _resumeSubmitOnce = false;
        _submit();
      });
    }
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
    if (value == null || value.trim().length < 2) {
      return 'Name must be at least 2 characters';
    }
    return null;
  }

  String? _validateCollege(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your college or university';
    }
    return null;
  }

  String? _validateTitle(String? value) {
    if (value == null || value.trim().length < 4) {
      return 'Title must be at least 4 characters';
    }
    return null;
  }

  String? _validateDescription(String? value) {
    if (value == null || value.trim().length < 20) {
      return 'Description must be at least 20 characters';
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

    // Submitting is the protected action. Guests fill and validate the form,
    // then land here: the values are queued in the pending action and restored
    // by a fresh form after login, which revalidates and submits once.
    final extra = <String, dynamic>{
      'name': _nameController.text.trim(),
      'college': _collegeController.text.trim(),
      'title': _titleController.text.trim(),
      'description': _descriptionController.text.trim(),
      'date': _selectedDate!.toIso8601String(),
    };

    await executeWithAuth(
      ref: ref,
      context: context,
      type: ProtectedActionType.submitRequest,
      extra: extra,
      onAuthenticated: _performSubmit,
    );
  }

  Future<void> _performSubmit() async {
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
    // If the form stayed mounted behind the pushed login screen, its initState
    // has already run. As soon as an account is present and a submission is
    // waiting, restore and revalidate it here; `takePendingAction` guarantees
    // the submit happens at most once even if both paths race.
    final signedIn = ref.watch(authStateProvider).valueOrNull != null;
    final pending = ref.watch(pendingActionProvider);
    if (signedIn &&
        pending?.type == ProtectedActionType.submitRequest &&
        !_resumeCheckScheduled) {
      _resumeCheckScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _resumeCheckScheduled = false;
        _restorePendingSubmission();
      });
    }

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
