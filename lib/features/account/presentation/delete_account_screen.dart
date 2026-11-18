import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../collection/providers/collection_providers.dart'
    show ownerStatusProvider;
import '../../profile/presentation/widgets/profile_state_views.dart';
import '../data/account_deletion_service.dart';

/// "Delete account": the Google Play requirement, done honestly.
///
/// Three screens in one route:
///   1. what will be removed, and what will not;
///   2. re-authentication (Firebase requires a recent sign-in to delete);
///   3. the result, naming anything that failed.
///
/// The OWNER is refused here. That is deliberate: this app has a single
/// operator and no way to appoint another, so the owner removes their own test
/// data with an operator script instead. The Firestore rules enforce the same
/// thing, so this screen is the friendly half of a hard rule.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  bool _busy = false;
  bool _working = false;
  bool _confirmed = false;
  DeletionReport? _report;

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(ownerStatusProvider);

    return Scaffold(
      backgroundColor: Color(0xFFF7F7FB),
      appBar: ProfileAppBar(title: 'Delete account'),
      body: _report != null
          ? _buildResult(context)
          : ListView(
              padding: EdgeInsets.all(16),
              children: [
                if (isOwner)
                  _buildOwnerNotice(context)
                else ...[
                  _buildWhatIsRemoved(context),
                  SizedBox(height: 16),
                  _buildWhatIsKept(context),
                  SizedBox(height: 16),
                  _buildConfirm(context),
                  SizedBox(height: 20),
                  _buildActions(context),
                ],
              ],
            ),
    );
  }

  // -------------------------------------------------------------------------
  // Pieces
  // -------------------------------------------------------------------------

  Widget _buildOwnerNotice(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This is the developer account',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 8),
            Text(
              'It cannot be deleted from inside the app, because this service '
              'has one developer account and no way to hand it over.\n\n'
              'If you want test data removed, email us and we will remove it '
              'for you.',
              style: TextStyle(fontSize: 14, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWhatIsRemoved(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'What will be deleted',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 4),
            Text(
              'Permanently. This cannot be undone.',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 12),
            for (final item in kAccountDeletionRemoves) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.close,
                      size: 16,
                      color: Color(0xFFE5484D),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWhatIsKept(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'What is kept, and why',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 4),
            Text(
              'We are telling you this now, not after you ask.',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 12),
            for (final item in kAccountDeletionKeeps) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildConfirm(BuildContext context) {
    return Card(
      child: CheckboxListTile(
        value: _confirmed,
        onChanged: _busy
            ? null
            : (v) => setState(() => _confirmed = v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        title: Text(
          'I understand the items listed above will be removed as described',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildActions(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: (!_confirmed || _busy) ? null : _confirmAndDelete,
            style: FilledButton.styleFrom(
              backgroundColor: Color(0xFFE5484D),
              padding: EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: _working
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(Icons.delete_forever_outlined),
            label: Text(
              _working ? 'Deleting…' : 'Delete my account',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        SizedBox(height: 10),
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel'),
        ),
      ],
    );
  }

  Widget _buildResult(BuildContext context) {
    final report = _report!;
    final failed = report.steps.where((s) => !s.ok).toList();

    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      report.fatalError == null && failed.isEmpty
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      color: report.fatalError == null && failed.isEmpty
                          ? Color(0xFF16A34A)
                          : Color(0xFFE5484D),
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        report.summary,
                        style: TextStyle(fontSize: 14, height: 1.45),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16),
                Divider(height: 1),
                SizedBox(height: 12),
                Text(
                  'What was removed',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 8),
                for (final step in report.steps)
                  Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          step.ok ? Icons.check : Icons.close,
                          size: 15,
                          color: step.ok
                              ? Color(0xFF16A34A)
                              : Color(0xFFE5484D),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            step.count > 0
                                ? '${step.label} (${step.count})'
                                : '${step.label} — nothing to remove',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                SizedBox(height: 12),
                Text(
                  'You can close the app now. It will sign you out.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Flow
  // -------------------------------------------------------------------------

  Future<void> _confirmAndDelete() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    // Final, explicit confirmation. The checkbox above is a checkbox; this is
    // the "last chance" that a permanent action deserves.
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete permanently?'),
        content: Text(
          'Your account cannot be restored, and signing in again will create a '
          'completely new, empty one.\n\n'
          'The items listed on the previous screen will be removed as described. '
          'This cannot be undone.',
          style: TextStyle(height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Keep my account'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: Color(0xFFE5484D)),
            child: Text('Delete account'),
          ),
        ],
      ),
    );
    if (sure != true) return;

    setState(() {
      _busy = true;
      _working = true;
    });

    try {
      final service = ref.read(accountDeletionServiceProvider);

      // Step 1: prove it is you. Firebase requires a recent sign-in.
      final ok = await service.reauthenticate();
      if (!ok) {
        if (mounted) {
          setState(() {
            _busy = false;
            _working = false;
          });
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Could not confirm it is you. Nothing was deleted.',
              ),
            ),
          );
        }
        return;
      }

      // Step 2: delete. The user is still authenticated throughout.
      final report = await service.deleteEverything();

      if (!mounted) return;
      setState(() {
        _report = report;
        _busy = false;
        _working = false;
      });
    } on AccountDeletionException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _working = false;
      });
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _working = false;
      });
      messenger.showSnackBar(
        SnackBar(content: Text('Something went wrong. Please try again.')),
      );
    }

    // The router's auth listener redirects to /login once the Auth user is
    // gone; popping first keeps that transition clean.
    if (mounted && _report?.firebaseUserDeleted == true) {
      navigator.pop();
    }
  }
}
