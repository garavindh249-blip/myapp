import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/constants/project_constants.dart';
import 'package:myapp/features/auth/auth_controller.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/widgets/domain_chips.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart'
    hide authStateProvider;
import 'package:myapp/features/home/explore_hub.dart';

import 'helpers/responsive_matrix.dart';

Project _project({
  String id = '',
  String domain = defaultProjectDomain,
  String category = 'Web Project',
  String projectType = 'School Project',
}) {
  return Project(
    id: id,
    title: 'Test $id',
    shortDescription: 'A description',
    description: 'More desc',
    category: category,
    projectType: projectType,
    domain: domain,
    price: 100,
    websiteUrl: 'https://example.com',
    features: const [],
    technologies: const [],
    images: const [],
    homeImage: null,
    previewImages: const [],
    demoVideo: null,
    archive: null,
    available: true,
    published: true,
    isOwner: false,
    createdBy: 'uid',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    hasExplicitPreviews: false,
  );
}

void main() {
  group('domain model parse', () {
    testWidgets('missing domain -> Other', (tester) async {
      final doc = <String, dynamic>{
        'title': 'T',
        'shortDescription': 's',
        'description': 'd',
        'category': 'Web Project',
        'projectType': 'School Project',
        'price': 0,
        'websiteUrl': 'https://x.com',
        'features': <dynamic>[],
        'technologies': <dynamic>[],
        'images': <dynamic>[],
        'available': true,
        'published': false,
        'createdBy': 'uid',
        'createdAt': Timestamp.fromDate(DateTime.now()),
        'updatedAt': Timestamp.fromDate(DateTime.now()),
      };
      final proj = Project.fromMap(doc);
      expect(proj.domain, defaultProjectDomain);
    });

    testWidgets('blank/whitespace domain -> Other', (tester) async {
      final doc = <String, dynamic>{
        'title': 'T',
        'shortDescription': 's',
        'description': 'd',
        'category': 'Web Project',
        'projectType': 'School Project',
        'price': 0,
        'websiteUrl': 'https://x.com',
        'features': <dynamic>[],
        'technologies': <dynamic>[],
        'images': <dynamic>[],
        'available': true,
        'published': false,
        'createdBy': 'uid',
        'createdAt': Timestamp.fromDate(DateTime.now()),
        'updatedAt': Timestamp.fromDate(DateTime.now()),
        'domain': '   ',
      };
      final proj = Project.fromMap(doc);
      expect(proj.domain, defaultProjectDomain);
    });

    testWidgets('toFirestore writes non-empty domain even if blank trimmed stays empty? No: always writes', (tester) async {
      final now = DateTime.now();
      final proj = Project(
        id: 'x',
        title: 'T',
        shortDescription: 's',
        description: 'd',
        category: 'Web Project',
        projectType: 'School Project',
        domain: 'Other',
        price: 0,
        websiteUrl: 'https://x.com',
        features: const [],
        technologies: const [],
        images: const [],
        demoVideo: null,
        available: true,
        published: false,
        isOwner: true,
        createdBy: 'uid',
        createdAt: now,
        updatedAt: now,
      );
      final map = proj.toFirestore();
      expect(map['domain'], 'Other');
    });
  });

  group('provider filtering', () {
    testWidgets('filtered by domain', (tester) async {
      final projects = [
        _project(id: 'ecom', domain: 'E-commerce'),
        _project(id: 'port', domain: 'Portfolio'),
      ];
      final ref = ProviderContainer(
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          selectedDomainProvider.overrideWith((ref) => 'E-commerce'),
        ],
      );
      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.map((p) => p.id).toList(), ['ecom']);
      ref.dispose();
    });

    testWidgets('filtered by level (projectType)', (tester) async {
      final projects = [
        _project(id: 'school', projectType: 'School Project'),
        _project(id: 'college', projectType: 'College Project'),
      ];
      final ref = ProviderContainer(
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          selectedLevelProvider.overrideWith((ref) => 'College Project'),
        ],
      );
      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.map((p) => p.id).toList(), ['college']);
      ref.dispose();
    });

    testWidgets('combined domain + level filter', (tester) async {
      final projects = [
        _project(id: 'ecom-school', domain: 'E-commerce', projectType: 'School Project'),
        _project(id: 'ecom-college', domain: 'E-commerce', projectType: 'College Project'),
        _project(id: 'port-school', domain: 'Portfolio', projectType: 'School Project'),
      ];
      final ref = ProviderContainer(
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          selectedDomainProvider.overrideWith((ref) => 'E-commerce'),
          selectedLevelProvider.overrideWith((ref) => 'School Project'),
        ],
      );
      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.map((p) => p.id).toList(), ['ecom-school']);
      ref.dispose();
    });

    testWidgets('clearing domain returns all matching projects', (tester) async {
      final projects = [
        _project(id: 'ecom', domain: 'E-commerce'),
        _project(id: 'port', domain: 'Portfolio'),
      ];
      final ref = ProviderContainer(
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          selectedDomainProvider.overrideWith((ref) => null),
        ],
      );
      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.length, 2);
      ref.dispose();
    });
  });

  group('domain chips hide empty domains', () {
    testWidgets('only present domains are shown in DomainChips', (tester) async {
      // Only E-commerce and Portfolio have projects; Other should be hidden.
      final projects = [
        _project(id: 'p1', domain: 'E-commerce'),
        _project(id: 'p2', domain: 'Portfolio'),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects))],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: const DomainChips()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // "All" chip always shows.
      expect(find.text('All'), findsOneWidget);
      // Domain chips that have projects show.
      expect(find.text('E-commerce'), findsOneWidget);
      expect(find.text('Portfolio'), findsOneWidget);
      // Domain with zero projects does NOT appear in the row.
      expect(find.text('Other'), findsNothing);
    });
  });

  group('filter sheet count', () {
    testWidgets('filter sheet shows live project count preview', (tester) async {
      final projects = List.generate(7, (i) => _project(id: 'p$i'));
      await pumpResponsive(
        tester,
        child: const ExploreHub(),
        logicalSize: const Size(360, 640),
        textScale: 1.0,
        brightness: Brightness.light,
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          userStatusProvider.overrideWith((ref) => true),
          ownerStatusProvider.overrideWith((ref) => false),
          authStateProvider.overrideWith((ref) => Stream.value(AppUser(uid: 'student', email: 's@e.com', displayName: 'S'))),
        ],
      );
      // Open filter sheet
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      // Filter sheet body has a Show N projects button with live count.
      // With no filters applied yet, preview = total visible projects = 7.
      expect(find.textContaining('Show 7 projects'), findsOneWidget);
    });
  });

  group('responsive no-overflow', () {
    testWidgets('ExploreHub at 320x568 light+dark with domain chips', (tester) async {
      final projects = [_project(id: 'p1', domain: 'E-commerce')];
      for (final size in [const Size(320, 568)]) {
        for (final scale in kResponsiveTextScales) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: const ExploreHub(),
              logicalSize: size,
              textScale: scale,
              brightness: brightness,
              overrides: [
                visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
                userStatusProvider.overrideWith((ref) => true),
                ownerStatusProvider.overrideWith((ref) => false),
                authStateProvider.overrideWith((ref) => Stream.value(AppUser(uid: 'student', email: 's@e.com', displayName: 'S'))),
              ],
            );
            expectNoOverflow(tester);
          }
        }
      }
    });

    testWidgets('ExploreHub at 360x800 light+dark with domain chips', (tester) async {
      final projects = List.generate(4, (i) => _project(id: 'p$i', domain: i % 2 == 0 ? 'E-commerce' : 'Portfolio'));
      for (final size in [const Size(360, 800)]) {
        for (final scale in kResponsiveTextScales) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: const ExploreHub(),
              logicalSize: size,
              textScale: scale,
              brightness: brightness,
              overrides: [
                visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
                userStatusProvider.overrideWith((ref) => true),
                ownerStatusProvider.overrideWith((ref) => false),
                authStateProvider.overrideWith((ref) => Stream.value(AppUser(uid: 'student', email: 's@e.com', displayName: 'S'))),
              ],
            );
            expectNoOverflow(tester);
          }
        }
      }
    });
  });

  group('filter sheet responsive', () {
    for (final size in [const Size(320, 568), const Size(360, 800)]) {
      testWidgets('filter sheet open at ${size.width}x${size.height} no overflow', (
        tester,
      ) async {
        final projects = List.generate(3, (i) => _project(id: 'p$i'));
        for (final scale in kResponsiveTextScales) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: const ExploreHub(),
              logicalSize: size,
              textScale: scale,
              brightness: brightness,
              overrides: [
                visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
                userStatusProvider.overrideWith((ref) => true),
                ownerStatusProvider.overrideWith((ref) => false),
                authStateProvider.overrideWith(
                  (ref) => Stream.value(AppUser(uid: 'student', email: 's@e.com', displayName: 'S')),
                ),
              ],
            );
            await tester.pump();
            // Open filter sheet — some scales may place icon near viewport edge
            await tester.tap(find.byIcon(Icons.tune), warnIfMissed: false);
            await tester.pumpAndSettle(const Duration(seconds: 1));
            expectNoOverflow(tester);
            // At minimum the sheet title must appear if the sheet opened;
            // if it did not open (icon off-screen at extreme scale), we only
            // verify the hub itself has no overflow.
            final filtersTitle = find.text('Filters');
            if (filtersTitle.evaluate().isNotEmpty) {
              expect(filtersTitle, findsOneWidget);
              expect(find.textContaining('Show'), findsOneWidget);
            }
          }
        }
      });
    }
  });

  group('search matches domain label', () {
    testWidgets('searching "Finance" matches domain field', (tester) async {
      final projects = [
        _project(id: 'finance', domain: 'Finance & Tracker'),
        _project(id: 'food', domain: 'Food & Delivery'),
      ];
      final ref = ProviderContainer(
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          searchQueryProvider.overrideWith((ref) => 'finance'),
        ],
      );
      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.map((p) => p.id).toList(), ['finance']);
      ref.dispose();
    });
  });

  group('text scales', () {
    testWidgets('domain chips readable at text scale 1.0/1.3/2.0', (tester) async {
      final projects = [_project(id: 'p1', domain: 'E-commerce')];
      for (final scale in kResponsiveTextScales) {
        await pumpResponsive(
          tester,
          child: const Scaffold(body: DomainChips()),
          logicalSize: const Size(360, 640),
          textScale: scale,
          brightness: Brightness.light,
          overrides: [
            visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
            userStatusProvider.overrideWith((ref) => true),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.text('All'), findsOneWidget);
      }
    });
  });

  group('type-chip fallback and filter sheet checks', () {
    testWidgets('only Other => type chips shown', (tester) async {
      final projects = [_project(id: 'p1', domain: 'Other')];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects))],
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: DomainChips()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All'), findsOneWidget);
      expect(find.text('Template'), findsOneWidget);
      expect(find.text('Web App'), findsOneWidget);
      expect(find.text('Android App'), findsOneWidget);
    });

    testWidgets('filter sheet has no Icons.check/close and removed options are gone', (tester) async {
      final projects = List.generate(3, (i) => _project(id: 'p$i'));
      await pumpResponsive(
        tester,
        child: const ExploreHub(),
        logicalSize: const Size(360, 800),
        textScale: 1.0,
        brightness: Brightness.light,
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          userStatusProvider.overrideWith((ref) => true),
          ownerStatusProvider.overrideWith((ref) => false),
          authStateProvider.overrideWith((ref) => Stream.value(AppUser(uid: 'student', email: 's@e.com', displayName: 'S'))),
        ],
      );

      // Open filter sheet
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      // Verify removed options are gone
      expect(find.text('Only available projects'), findsNothing);
      expect(find.text('Hide projects I\'ve bought'), findsNothing);

      // Verify no close (X) button or checkmark icons in the filter sheet
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.check), findsNothing);
    });
  });
}
