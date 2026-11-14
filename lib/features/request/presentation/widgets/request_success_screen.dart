import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../chat/providers/chat_providers.dart';
import 'my_requests_page.dart';

class RequestSuccessScreen extends ConsumerWidget {
  RequestSuccessScreen({super.key});

  void _goToMyRequests(BuildContext context) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => MyRequestsPage()),
    );
  }

  /// The request already posted a summary card into the student's chat, so
  /// this just opens that chat.
  void _openChat(BuildContext context, String chatId) {
    openChat(context, chatId);
  }

  void _sendAnother(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(currentUidProvider);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Icon(
                          Icons.check_circle,
                          size: 48,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      SizedBox(height: 24),
                      Text(
                        'Request Sent!',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'I will contact you soon to discuss your project.',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 32),
                      if (uid != null) ...[
                        AppButton(
                          onPressed: () => _openChat(context, uid),
                          child: Text('Open chat'),
                        ),
                        SizedBox(height: 12),
                      ],
                      AppButton(
                        onPressed: () => _goToMyRequests(context),
                        child: Text('View my requests'),
                      ),
                      SizedBox(height: 12),
                      _SecondaryAppButton(
                        onPressed: () => _sendAnother(context),
                        child: Text('Send another'),
                      ),
                    ],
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

class _SecondaryAppButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;

  const _SecondaryAppButton({required this.onPressed, required this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.primary,
          side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.5),
          disabledForegroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6),
          disabledBackgroundColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        child: child,
      ),
    );
  }
}
