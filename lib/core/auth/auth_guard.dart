import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/auth_controller.dart';

/// The operations that need a real account.
///
/// Guests can browse every screen; only these final actions are gated. The
/// enum is used for the prompt copy and for resuming the action after login.
enum ProtectedActionType {
  saveProject,
  messageOwner,
  requestProject,
  reportProject,
  /// Confirming a purchase / starting checkout.
  purchaseProject,
  /// Sending a typed chat message.
  sendMessage,
  /// Submitting the "Request a project" form.
  submitRequest,

  /// A plain "log in to use this" entry point, used by guest empty states.
  signIn,
}

class PendingAction {
  final ProtectedActionType type;
  final String? entityId;

  /// Action-specific payload kept across the login round trip.
  ///
  /// Only plain values are stored (strings, numbers, bools) so the pending
  /// action survives a rebuild and is safe to inspect in tests.
  final Map<String, dynamic>? extra;

  const PendingAction({
    required this.type,
    this.entityId,
    this.extra,
  });
}

final pendingActionProvider = StateProvider<PendingAction?>((ref) => null);

/// Atomically reads and clears the pending action when it matches [type] and,
/// optionally, [entityId].
///
/// The clear happens synchronously, before the action runs, which is what makes
/// post-login resumption happen **exactly once** even if several widgets react
/// to the same auth change.
PendingAction? takePendingAction(
  WidgetRef ref, {
  required ProtectedActionType type,
  String? entityId,
}) {
  final pending = ref.read(pendingActionProvider);
  if (pending == null || pending.type != type) return null;
  if (entityId != null && pending.entityId != entityId) return null;
  ref.read(pendingActionProvider.notifier).state = null;
  return pending;
}

/// Validates that a route string is a safe internal application route.
/// Prevents protocol-relative URLs (`//example.com`) and external redirects.
bool isValidInternalRoute(String? route) {
  if (route == null || route.isEmpty) return false;
  if (!route.startsWith('/')) return false;
  if (route.startsWith('//')) return false;
  if (route == '/login' || route == '/setup') return false;
  return true;
}

/// Runs [onAuthenticated] immediately for a signed-in user.
///
/// For a guest it shows a contextual bottom sheet explaining why that specific
/// action needs an account. The guest stays on the current screen unless they
/// choose to log in; choosing "Maybe later" changes nothing and leaves the
/// screen (and any typed text) intact.
Future<void> executeWithAuth({
  required WidgetRef ref,
  required BuildContext context,
  required ProtectedActionType type,
  String? entityId,
  Map<String, dynamic>? extra,
  required VoidCallback onAuthenticated,
}) async {
  final authState = ref.read(authStateProvider);
  final user = authState.valueOrNull;

  if (user != null) {
    onAuthenticated();
    return;
  }

  final choice = await showAuthPrompt(context: context, type: type);
  if (choice == null || choice == AuthPromptChoice.maybeLater) return;

  // Queue the action only once the guest has actually chosen to authenticate.
  // A dismissed prompt must never leave a queued write behind.
  final queued = PendingAction(
    type: type,
    entityId: entityId,
    extra: extra,
  );
  ref.read(pendingActionProvider.notifier).state = queued;

  if (!context.mounted) return;
  final currentRoute = GoRouterState.of(context).uri.toString();
  final safeFrom = isValidInternalRoute(currentRoute) ? currentRoute : '/home';
  final buffer = StringBuffer('/login?from=${Uri.encodeComponent(safeFrom)}');
  if (choice == AuthPromptChoice.createAccount) {
    buffer.write('&intent=create');
  }

  // Push, rather than go: a guest who backs out of the login screen returns to
  // the exact page and state they left, never to a fresh copy of it.
  await context.push(buffer.toString());

  // The login route closed. If the guest is STILL signed out they backed out of
  // it, and the queued action must be dropped: "Maybe later" / closing login
  // means nothing happens. The identity check makes sure a newer action queued
  // on another screen is never cleared by this one.
  if (!context.mounted) return;
  if (ref.read(authStateProvider).valueOrNull == null &&
      identical(ref.read(pendingActionProvider), queued)) {
    ref.read(pendingActionProvider.notifier).state = null;
  }
}

enum AuthPromptChoice { logIn, createAccount, maybeLater }

class _AuthPromptCopy {
  const _AuthPromptCopy(this.title, this.body, this.icon);

  final String title;
  final String body;
  final IconData icon;
}

_AuthPromptCopy _copyFor(ProtectedActionType type) {
  switch (type) {
    case ProtectedActionType.saveProject:
      return const _AuthPromptCopy(
        'Save this project?',
        'Log in to keep your own saved list and find this project again '
            'later. You can keep browsing as a guest.',
        Icons.bookmark_add_outlined,
      );
    case ProtectedActionType.purchaseProject:
      return const _AuthPromptCopy(
        'Log in to purchase',
        'Your selected project and price are kept. Log in to continue to '
            'secure checkout — no payment starts before you sign in.',
        Icons.shopping_bag_outlined,
      );
    case ProtectedActionType.sendMessage:
      return const _AuthPromptCopy(
        'Log in to send your message',
        'Your message is ready to send. Log in so the project owner can reply '
            'to your account.',
        Icons.chat_bubble_outline,
      );
    case ProtectedActionType.submitRequest:
      return const _AuthPromptCopy(
        'Log in to submit your request',
        'Your form details are kept. Log in to submit the request and track '
            'its status.',
        Icons.assignment_outlined,
      );
    case ProtectedActionType.messageOwner:
      return const _AuthPromptCopy(
        'Log in to message the owner',
        'Log in to start a conversation about this project.',
        Icons.chat_bubble_outline,
      );
    case ProtectedActionType.requestProject:
      return const _AuthPromptCopy(
        'Log in to continue',
        'This action needs your account so the owner can respond to you.',
        Icons.person_outline,
      );
    case ProtectedActionType.reportProject:
      return const _AuthPromptCopy(
        'Log in to report this project',
        'Reports are linked to an account so the team can follow up safely.',
        Icons.flag_outlined,
      );
    case ProtectedActionType.signIn:
      return const _AuthPromptCopy(
        'Log in to continue',
        'Create an account or log in to use this feature. You can keep '
            'browsing as a guest.',
        Icons.person_outline,
      );
  }
}

/// Polished contextual login prompt shared by every protected action.
Future<AuthPromptChoice?> showAuthPrompt({
  required BuildContext context,
  required ProtectedActionType type,
}) {
  final copy = _copyFor(type);
  final scheme = Theme.of(context).colorScheme;

  return showModalBottomSheet<AuthPromptChoice>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    // Short screens (and large text scales) must be able to scroll the
    // explanation and all three choices rather than clipping them.
    isScrollControlled: true,
    builder: (sheetContext) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: Icon(copy.icon, color: scheme.primary, size: 30),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              copy.title,
              textAlign: TextAlign.center,
              style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              copy.body,
              textAlign: TextAlign.center,
              style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () =>
                  Navigator.of(sheetContext).pop(AuthPromptChoice.logIn),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: const Text('Log in'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(sheetContext).pop(AuthPromptChoice.createAccount),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                foregroundColor: scheme.primary,
                side: BorderSide(color: scheme.primary),
              ),
              child: const Text('Create Account'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () =>
                  Navigator.of(sheetContext).pop(AuthPromptChoice.maybeLater),
              child: Text(
                'Maybe later',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    },
  );
}
