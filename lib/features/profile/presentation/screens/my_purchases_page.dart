import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../collection/models/project_image.dart';
import '../../../collection/presentation/widgets/category_gradient.dart';
import '../../../collection/presentation/widgets/price_text.dart';
import '../../../collection/presentation/widgets/project_image_widget.dart';
import '../../../payments/models/purchase.dart';
import '../../../payments/presentation/project_download_action.dart';
import '../../../payments/providers/purchases_providers.dart';
import '../widgets/profile_state_views.dart';

/// The seller label shown on a purchase.
///
/// The purchase record stores only `sellerUid`, and a student cannot read
/// another user's profile document (the `users/{uid}` rule is self-only), so a
/// per-purchase name cannot be resolved on the client. This app has a single
/// seller, displayed with the same label the chat uses for the app owner.
String kPurchaseSellerLabel = 'Admin';

/// Every project the signed-in student has successfully purchased, newest
/// first.
///
/// SCOPE IS THE AUTHENTICATED STUDENT. The list comes from
/// [myPurchasesProvider], which queries `purchases` filtered to the signed-in
/// uid, and every row is a purchase the backend already marked `verified`.
/// Nothing here can confirm a payment on its own, and nothing here can reach
/// another student's records.
class MyPurchasesPage extends ConsumerWidget {
  /// When true the page is embedded in a hub, so its own app bar is hidden and
  /// the hub supplies the title and top safe area.
  final bool embedded;

  const MyPurchasesPage({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final purchasesAsync = ref.watch(myPurchasesProvider);

    final content = RefreshIndicator(
      onRefresh: () async => ref.invalidate(myPurchasesProvider),
      child: purchasesAsync.when(
        loading: () => const _PurchasesSkeleton(),
        error: (error, _) => ProfileErrorView(
          message: 'Could not load your purchases',
          onRetry: () => ref.invalidate(myPurchasesProvider),
        ),
        data: (items) {
          if (items.isEmpty) return const _EmptyState();
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 24),
            physics: AlwaysScrollableScrollPhysics(),
            itemCount: items.length,
            separatorBuilder: (_, _) => SizedBox(height: 12),
            itemBuilder: (context, index) => _PurchaseCard(item: items[index]),
          );
        },
      ),
    );

    return Scaffold(
      appBar: embedded ? null : ProfileAppBar(title: 'My Purchases'),
      body: embedded ? SafeArea(child: content) : content,
    );
  }
}

/// Nothing bought yet. The wording is fixed by the brief.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return ProfileEmptyView(
      icon: Icons.shopping_bag_outlined,
      title: 'No Purchases Yet',
      subtitle: 'Projects you purchase will appear here.',
      action: OutlinedButton.icon(
        onPressed: () => context.go('/collection'),
        icon: Icon(Icons.storefront_outlined, size: 18),
        label: Text('Explore Projects'),
        style: OutlinedButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.primary,
          side: BorderSide(color: Theme.of(context).colorScheme.primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

/// One purchased project.
class _PurchaseCard extends StatelessWidget {
  final PurchasedProject item;

  const _PurchaseCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final purchase = item.purchase;
    final project = item.project;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Thumbnail(
                  cover: project?.coverImage,
                  category: project?.category ?? 'Other',
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Sold by $kPurchaseSellerLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      SizedBox(height: 8),
                      _MetaLine(purchase: purchase),
                    ],
                  ),
                ),
              ],
            ),
            if (!item.canViewProject) ...[
              SizedBox(height: 12),
              const _UnavailableNote(),
            ],
            SizedBox(height: 14),
            if (purchase.hasArchive)
              ProjectDownloadAction(
                projectId: purchase.projectId,
                projectTitle: item.title,
              )
            else
              const _NoArchiveNote(),
            if (item.canViewProject) ...[
              SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.push(
                    '/project/${purchase.projectId}',
                    extra: item.project,
                  ),
                  icon: Icon(Icons.open_in_new, size: 18),
                  label: Text('View Project'),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Paid  •  ₹499  •  12 May 2026".
///
/// A [Wrap] so a long amount plus a long date wraps instead of overflowing on a
/// narrow screen.
class _MetaLine extends StatelessWidget {
  final Purchase purchase;

  const _MetaLine({required this.purchase});

  @override
  Widget build(BuildContext context) {
    final at = purchase.verifiedAt ?? purchase.createdAt ?? purchase.updatedAt;
    final date = at == null ? null : DateFormat('d MMM yyyy').format(at);

    final secondary = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const _StatusChip(label: 'Paid'),
        RupeePriceText(
          price: purchase.amountRupees,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        if (date != null) Text(date, style: secondary),
      ],
    );
  }
}

/// A compact, colour-coded status pill.
///
/// Only `verified` purchases ever reach a row, so this always reads "Paid"
/// today; it is a widget rather than inline text so the status the backend
/// reported stays a first-class part of the row.
class _StatusChip extends StatelessWidget {
  final String label;

  const _StatusChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.successOf(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified, size: 13, color: color),
          SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The project document is gone or hidden, but the purchase is still real.
class _UnavailableNote extends StatelessWidget {
  const _UnavailableNote();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.info_outline,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        SizedBox(width: 6),
        Expanded(
          child: Text(
            'This project is no longer listed, but your purchase is saved.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// The purchase is verified but the backend has no archive for it, so there is
/// nothing to download. Explains the absence instead of offering a button that
/// would fail.
class _NoArchiveNote extends StatelessWidget {
  const _NoArchiveNote();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.folder_off_outlined,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        SizedBox(width: 6),
        Expanded(
          child: Text(
            'No downloadable file is attached to this purchase yet.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// The project's cover thumbnail, or its category gradient when there is none.
class _Thumbnail extends StatelessWidget {
  final ProjectImage? cover;
  final String category;

  const _Thumbnail({required this.cover, required this.category});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 64,
        height: 64,
        child: cover != null
            ? ProjectImageWidget(
                image: cover!,
                isThumbnail: true,
                category: category,
              )
            : _gradient(),
      ),
    );
  }

  Widget _gradient() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: CategoryGradient.toList(
            CategoryGradient.forCategory(category),
          ),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(
        Icons.folder_zip_outlined,
        color: AppTheme.onMediaMuted,
        size: 26,
      ),
    );
  }
}

/// Card-shaped placeholders while the query is in flight.
class _PurchasesSkeleton extends StatelessWidget {
  const _PurchasesSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 24),
      physics: AlwaysScrollableScrollPhysics(),
      itemCount: 3,
      separatorBuilder: (_, _) => SizedBox(height: 12),
      itemBuilder: (context, _) => Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bar(context, width: 180, height: 14),
                    SizedBox(height: 8),
                    _bar(context, width: 110, height: 11),
                    SizedBox(height: 8),
                    _bar(context, width: 150, height: 11),
                    SizedBox(height: 16),
                    _bar(context, width: double.infinity, height: 40),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context, {
    required double width,
    required double height,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}
