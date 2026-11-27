import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/widgets/project_card.dart';
import 'package:myapp/features/collection/presentation/widgets/price_text.dart';

void main() {
  group('Project Cards Comparison Signals & Price Tests', () {
    testWidgets('RupeePriceText renders Free when price is 0', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RupeePriceText(price: 0),
          ),
        ),
      );

      expect(find.text('Free'), findsOneWidget);
    });

    testWidgets('RupeePriceText renders formatted currency when price > 0', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RupeePriceText(price: 1500),
          ),
        ),
      );

      expect(find.text('₹1,500'), findsOneWidget);
    });

    testWidgets('ProjectCard displays domain and level badges along with title and price', (tester) async {
      final project = Project(
        id: 'test-1',
        title: 'E-Commerce Flutter Platform',
        shortDescription: 'Short desc',
        description: 'Full desc',
        category: 'Web Project',
        projectType: 'Final Year Project',
        domain: 'E-commerce',
        price: 0,
        websiteUrl: 'https://example.com',
        features: const ['Cart'],
        technologies: const ['Flutter'],
        images: const [],
        homeImage: null,
        previewImages: const [],
        demoVideo: null,
        archive: null,
        available: true,
        published: true,
        isOwner: false,
        createdBy: 'user-1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        hasExplicitPreviews: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 400,
                child: ProjectCard(project: project),
              ),
            ),
          ),
        ),
      );

      expect(find.text('E-Commerce Flutter Platform'), findsOneWidget);
      expect(find.text('E-commerce'), findsOneWidget);
      expect(find.text('Final Year Project'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
    });
  });
}
