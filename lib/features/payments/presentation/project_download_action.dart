import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/download_store.dart';
import '../data/payment_api.dart';
import '../data/project_download_service.dart';
import '../providers/payment_providers.dart';
import 'purchase_success_dialog.dart';

/// The "Download Project" / "Share + Open" action for a project the student
/// owns.
///
/// Extracted from `PayToClaimButton` so that the Chat payment card AND the My
/// Purchases screen share ONE implementation of the authorised download: the
/// same server-verified `project-download` call, the same local [DownloadStore]
/// bookkeeping, the same Share/Open behaviour. A second copy would be a second
/// place for the entitlement check to drift.
///
/// Two sub-states:
///   * not yet saved on this device -> "Download Project"
///   * already saved                -> "Share" + "Open"
///
/// Which one is decided by the local [DownloadStore] (UI state only) AND by the
/// file actually still existing, so a stale record cannot offer to share a file
/// that was deleted.
///
/// The local record is NEVER proof of purchase. The bytes only arrive if the
/// backend (`project-download`) confirms `purchases/{uid}__{projectId}` is
/// `verified`, so a tampered local record could at most make a button appear.
class ProjectDownloadAction extends ConsumerStatefulWidget {
  final String projectId;
  final String projectTitle;
  final VoidCallback? onDownloaded;

  ProjectDownloadAction({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.onDownloaded,
  });

  @override
  ConsumerState<ProjectDownloadAction> createState() =>
      _ProjectDownloadActionState();
}

class _ProjectDownloadActionState extends ConsumerState<ProjectDownloadAction> {
  bool _busy = false;

  /// True until we know whether this device already has the archive.
  bool _checking = true;

  /// The saved archive, when one exists on this device.
  DownloadRecord? _record;

  @override
  void initState() {
    super.initState();
    _loadExistingRecord();
  }

  Future<void> _loadExistingRecord() async {
    final uid = ref.read(downloadUserIdProvider);
    if (uid == null || uid.isEmpty) {
      if (mounted) setState(() => _checking = false);
      return;
    }
    final record = await ref
        .read(downloadStoreProvider)
        .read(uid: uid, projectId: widget.projectId);
    // A record only counts if the file is still there.
    final valid =
        record != null && await ref.read(projectFileExistsProvider)(record.path)
        ? record
        : null;
    if (!mounted) return;
    setState(() {
      _record = valid;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return SizedBox(
        width: double.infinity,
        height: 48,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_record != null) {
      return _SavedActions(record: _record!, onShare: _share, onOpen: _open);
    }

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: _busy ? null : _download,
            icon: _busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Theme.of(context).brightness == Brightness.dark
                            ? AppTheme.moneyActionOnDark
                            : Colors.white,
                      ),
                    ),
                  )
                : Icon(Icons.download, size: 20),
            label: Text(_busy ? 'Downloading...' : 'Download Project'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.successOf(context),
              foregroundColor: Theme.of(context).brightness == Brightness.dark
                  ? AppTheme.moneyActionOnDark
                  : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.verified,
              size: 16,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'Payment verified. This project is yours.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final result = await downloadProject(
        projectId: widget.projectId,
        projectTitle: widget.projectTitle,
      );

      // null => the student dismissed the save-location picker. Not an error.
      if (result == null) {
        if (!mounted) return;
        _showSnack(messenger, 'Download cancelled.');
        return;
      }

      // Remember the download locally so the card offers Share/Open from now on
      // (this session and after a restart). UI state only.
      DownloadRecord? record;
      final uid = ref.read(downloadUserIdProvider);
      if (result.isLocalFile && uid != null && uid.isNotEmpty) {
        record = DownloadRecord(
          projectId: widget.projectId,
          path: result.path,
          fileName: result.fileName,
          sizeBytes: result.sizeBytes,
          downloadedAt: result.downloadedAt,
        );
        await ref.read(downloadStoreProvider).write(uid: uid, record: record);
      }

      if (!mounted) return;
      widget.onDownloaded?.call();
      _showSavedSnack(messenger, result);
      setState(() => _record = record);
    } on PaymentException catch (error) {
      if (!mounted) return;
      _showSnack(messenger, error.message);
    } on FileActionException catch (error) {
      if (!mounted) return;
      _showSnack(messenger, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The five-second confirmation, with a working Share action.
  ///
  /// Any previous snackbar is cleared first so repeated downloads cannot stack
  /// confirmations on top of one another. The snack bar auto-dismisses because
  /// [buildDownloadSavedSnackBar] sets `persist: false`; without that, this SDK
  /// keeps action-bearing snack bars up forever.
  void _showSavedSnack(
    ScaffoldMessengerState messenger,
    DownloadedProject result,
  ) {
    final text = result.isLocalFile
        ? 'Saved as ${result.fileName} (${formatBytes(result.sizeBytes)})'
        : 'Downloaded ${result.fileName} (${formatBytes(result.sizeBytes)})';

    messenger.clearSnackBars();
    messenger.showSnackBar(
      result.isLocalFile
          // The action stays usable for the whole display period.
          ? buildDownloadSavedSnackBar(
              message: text,
              onShare: () => _sharePath(messenger, result.path),
            )
          : SnackBar(
              content: Text(text),
              duration: kDownloadConfirmationDuration,
            ),
    );
  }

  Future<void> _share() async {
    final record = _record;
    if (record == null) return;
    await _sharePath(ScaffoldMessenger.of(context), record.path);
  }

  Future<void> _sharePath(ScaffoldMessengerState messenger, String path) async {
    try {
      await shareDownloadedProject(path);
    } on FileActionException catch (error) {
      messenger.clearSnackBars();
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _open() async {
    final record = _record;
    if (record == null) return;
    try {
      await openDownloadedProject(record.path);
    } on FileActionException catch (error) {
      // Opening a folder directly is not something Android guarantees, so offer
      // a fallback that still lets the student find the file.
      if (!mounted) return;
      await _showLocationFallback(record, error.message);
    }
  }

  Future<void> _showLocationFallback(
    DownloadRecord record,
    String reason,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Saved project',
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  reason,
                  style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 16),
                Row(
                  children: [
                    Icon(
                      Icons.folder_zip_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${record.fileName} '
                        '(${formatBytes(record.sizeBytes)})',
                        style: Theme.of(sheetContext).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                Text(
                  record.path,
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _share();
                    },
                    icon: Icon(Icons.share, size: 20),
                    label: Text('Share'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSnack(ScaffoldMessengerState messenger, String message) {
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The Share + Open row shown after a successful save.
class _SavedActions extends StatelessWidget {
  final DownloadRecord record;
  final VoidCallback onShare;
  final VoidCallback onOpen;

  const _SavedActions({
    required this.record,
    required this.onShare,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: onShare,
                  icon: Icon(Icons.share, size: 20),
                  label: Text('Share'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: onOpen,
                  icon: Icon(Icons.folder_open, size: 20),
                  label: Text('Open'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle,
              size: 16,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'Saved as ${record.fileName}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
