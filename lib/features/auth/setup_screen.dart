import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_guard.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/loading_view.dart';
import 'auth_controller.dart';

class SetupScreen extends ConsumerStatefulWidget {
  SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _collegeController = TextEditingController();
  final _departmentController = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController.text =
        ref.read(authStateProvider).valueOrNull?.displayName ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _collegeController.dispose();
    _departmentController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(authControllerProvider)
          .saveProfile(
            name: _nameController.text,
            college: _collegeController.text,
            department: _departmentController.text,
          );

      if (!mounted) return;

      // A protected action that was waiting behind a brand-new account resumes
      // now that the profile exists. The action itself is consumed by its own
      // screen, so this only decides where to land.
      final pending = ref.read(pendingActionProvider);
      if (pending?.type == ProtectedActionType.sendMessage) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          ref.read(homeTabIndexProvider.notifier).state = 2;
        }
      }
      if (pending?.type == ProtectedActionType.submitRequest) {
        ref.read(homeTabIndexProvider.notifier).state = 1;
      }
      context.go('/home');
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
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
    final authAsync = ref.watch(authStateProvider);
    if (authAsync.isLoading || !authAsync.hasValue) {
      return Scaffold(body: LoadingView());
    }
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          "Let's set up your profile",
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Your name, college and department are shared with '
                          'the person you chat with, so they know who they '
                          'are talking to.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        SizedBox(height: 24),
                        AppTextField(
                          controller: _nameController,
                          label: 'Full name',
                          hint: 'e.g. Aarav Sharma',
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.words,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Please enter your full name'
                              : null,
                        ),
                        SizedBox(height: 16),
                        AppTextField(
                          controller: _collegeController,
                          label: 'College / University',
                          hint: 'e.g. Mumbai University',
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.words,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Please enter your college'
                              : null,
                        ),
                        SizedBox(height: 16),
                        AppTextField(
                          controller: _departmentController,
                          label: 'Department',
                          hint: 'e.g. CSE',
                          textInputAction: TextInputAction.done,
                          textCapitalization: TextCapitalization.words,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Please enter your department'
                              : null,
                        ),
                        SizedBox(height: 24),
                        AppButton(
                          onPressed: _save,
                          loading: _saving,
                          child: Text(
                            'Save profile',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(height: 20),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'By continuing you agree to our ',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            InkWell(
                              onTap: () => context.push('/terms'),
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                                child: Text(
                                  'Terms of Use',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: Theme.of(context).colorScheme.primary,
                                    decoration: TextDecoration.underline,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              ' and ',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            InkWell(
                              onTap: () => context.push('/privacy'),
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                                child: Text(
                                  'Privacy Policy',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: Theme.of(context).colorScheme.primary,
                                    decoration: TextDecoration.underline,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              '.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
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
