import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../../auth/auth_controller.dart';

/// Edit Profile: the same three fields and the same validation as first-time
/// setup.
///
/// Saving writes `users/{uid}` and, when the student already has a chat
/// document, the same display fields on `chats/{uid}` in one batch — so the
/// owner inbox and the chat banner never show stale details. The photo stays
/// whatever Google provides; there is no upload in this step.
class EditProfileScreen extends ConsumerStatefulWidget {
  EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _collegeController = TextEditingController();
  final _departmentController = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // The provider is already loaded by the router before this route opens.
    final profile = ref.read(userProfileProvider).valueOrNull;
    _nameController.text = profile?.name ?? '';
    _collegeController.text = profile?.college ?? '';
    _departmentController.text = profile?.department ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _collegeController.dispose();
    _departmentController.dispose();
    super.dispose();
  }

  /// Exactly the validators used by SetupScreen.
  static String? _required(String? value, String message) =>
      (value == null || value.trim().isEmpty) ? message : null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      await ref
          .read(authControllerProvider)
          .updateProfile(
            name: _nameController.text,
            college: _collegeController.text,
            department: _departmentController.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Profile updated')));
      Navigator.of(context).pop();
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Could not save your profile. Please try again.'),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Edit Profile',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Your details',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'These are shown to the owner when you message.',
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        SizedBox(height: 20),
                        AppTextField(
                          controller: _nameController,
                          label: 'Full name',
                          hint: 'e.g. Aarav Sharma',
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.words,
                          enabled: !_saving,
                          validator: (v) =>
                              _required(v, 'Please enter your full name'),
                        ),
                        SizedBox(height: 16),
                        AppTextField(
                          controller: _collegeController,
                          label: 'College / University',
                          hint: 'e.g. Mumbai University',
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.words,
                          enabled: !_saving,
                          validator: (v) =>
                              _required(v, 'Please enter your college'),
                        ),
                        SizedBox(height: 16),
                        AppTextField(
                          controller: _departmentController,
                          label: 'Department',
                          hint: 'e.g. CSE',
                          textInputAction: TextInputAction.done,
                          textCapitalization: TextCapitalization.words,
                          enabled: !_saving,
                          validator: (v) =>
                              _required(v, 'Please enter your department'),
                        ),
                        SizedBox(height: 24),
                        AppButton(
                          onPressed: _saving ? null : _save,
                          loading: _saving,
                          child: Text(
                            'Save changes',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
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
        ),
      ),
    );
  }
}
