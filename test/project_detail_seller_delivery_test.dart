import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/screens/project_detail_screen.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart';

Project _testProject({
  String id = 'proj-1',
  String title = 'E-Commerce App',
  int price = 299,
  String createdBy = 'user-123',
  ProjectArchive? archive,
}) {
  return Project(
    id: id,
    title: title,
    shortDescription: 'A complete e-commerce solution.',
    description: 'Detailed description of the e-commerce app with all features.',
    category: 'Web Project',
    projectType: 'School Project',
    domain: 'E-commerce',
    price: price,
    websiteUrl: 'https://example.com',
    features: const ['Auth', 'Cart', 'Checkout'],
    technologies: const ['Flutter', 'Firebase'],
    images: const [],
    homeImage: null,
    previewImages: const [],
    demoVideo: null,
    archive: archive,
    available: true,
    published: true,
    isOwner: false,
    createdBy: createdBy,
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    hasExplicitPreviews: false,
  );
}

void main() {
  group('ProjectDetailScreen - Seller & Delivery Information', () {
    testWidgets('renders seller information and valid ZIP archive metadata for paid project',
        (tester) async {
      final archive = ProjectArchive(
        fileId: 'file-999',
        fileName: 'index.zip',
        size: 2 * 1024 * 1024, // 2.0 MB
        mime: 'application/zip',
      );
      final project = _testProject(price: 499, archive: archive);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectDetailProvider(project.id).overrideWith((ref) => Stream.value(project)),
          ],
          child: MaterialApp(
            home: ProjectDetailScreen(projectId: project.id, initialProject: project),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify project title and price
      expect(find.text('E-Commerce App'), findsOneWidget);

      // Verify Seller Information section uses neutral label
      expect(find.text('Project Creator'), findsOneWidget);
      expect(find.text('Community Author'), findsOneWidget);

      // Verify Deliverable & Delivery section with ZIP metadata & neutral wording
      expect(find.text('Deliverable & Delivery'), findsOneWidget);
      expect(find.text('Archive: index.zip (2.0 MB)'), findsOneWidget);
      expect(
        find.textContaining('Download available after successful purchase verification.'),
        findsOneWidget,
      );
    });

    testWidgets('renders paid project with missing or invalid archive gracefully',
        (tester) async {
      final project = _testProject(price: 499, archive: null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectDetailProvider(project.id).overrideWith((ref) => Stream.value(project)),
          ],
          child: MaterialApp(
            home: ProjectDetailScreen(projectId: project.id, initialProject: project),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('E-Commerce App'), findsOneWidget);
      expect(find.text('Deliverable & Delivery'), findsOneWidget);
      expect(
        find.text('Paid project deliverable managed via direct verification and secure download.'),
        findsOneWidget,
      );
    });

    testWidgets('renders free project delivery without archive gracefully',
        (tester) async {
      final project = _testProject(price: 0, archive: null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectDetailProvider(project.id).overrideWith((ref) => Stream.value(project)),
          ],
          child: MaterialApp(
            home: ProjectDetailScreen(projectId: project.id, initialProject: project),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify project title
      expect(find.text('E-Commerce App'), findsOneWidget);

      // Verify Seller Information section
      expect(find.text('Project Creator'), findsOneWidget);

      // Verify Deliverable & Delivery section for free project without archive
      expect(find.text('Deliverable & Delivery'), findsOneWidget);
      expect(
        find.text('Free project access and run guide instructions provided.'),
        findsOneWidget,
      );
    });
  });
}
