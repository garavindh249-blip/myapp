// Widget tests for the preview thumbnail strip and the full-screen viewer.
//
// The gallery now shows a main preview (PageView) and a synchronised horizontal
// thumbnail strip. Tapping a thumbnail changes the selected page; tapping the
// main preview opens the viewer at the current index.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project_image.dart';
import 'package:myapp/features/collection/presentation/screens/project_image_viewer_screen.dart';
import 'package:myapp/features/collection/presentation/widgets/project_image_gallery.dart';
import 'package:myapp/features/collection/presentation/widgets/project_image_widget.dart';

/// Empty id -> the widget renders its gradient placeholder offline.
ProjectImage _offline(String name) =>
    ProjectImage(fileId: '', thumbFileId: '', fileName: name, size: 0);

Future<void> _pumpGallery(
  WidgetTester tester,
  List<ProjectImage> images, {
  void Function(int)? onOpen,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ProjectImageGallery(images: images, onOpen: onOpen ?? (_) {}),
        ),
      ),
    ),
  );
}

void main() {
  group('ProjectImageGallery', () {
    testWidgets('renders nothing at all when there are no previews', (
      tester,
    ) async {
      await _pumpGallery(tester, const []);

      // Not an empty box with a message: genuinely nothing.
      expect(find.byType(ProjectImageGallery), findsOneWidget);
      expect(find.text('Preview Images'), findsNothing);
      expect(find.text('0 photos'), findsNothing);
      expect(find.byType(ProjectImageWidget), findsNothing);
    });

    testWidgets('renders one thumbnail per preview', (tester) async {
      await _pumpGallery(tester, [
        _offline('a.jpg'),
        _offline('b.jpg'),
        _offline('c.jpg'),
      ]);

      expect(find.text('Preview Images'), findsOneWidget);
      // 1 main preview + 3 thumbnails.
      expect(find.byType(ProjectImageWidget), findsNWidgets(4));
      expect(find.byKey(const ValueKey('gallery_thumb_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('gallery_thumb_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('gallery_thumb_2')), findsOneWidget);
    });

    testWidgets('shows a singular count for one preview', (tester) async {
      await _pumpGallery(tester, [_offline('a.jpg')]);
      expect(find.text('1 photo'), findsOneWidget);
    });

    testWidgets('shows a plural count for several', (tester) async {
      await _pumpGallery(tester, [_offline('a.jpg'), _offline('b.jpg')]);
      expect(find.text('2 photos'), findsOneWidget);
    });

    testWidgets('tapping the second thumbnail updates the main preview', (
      tester,
    ) async {
      final opened = <int>[];
      await _pumpGallery(tester, [
        _offline('a.jpg'),
        _offline('b.jpg'),
        _offline('c.jpg'),
      ], onOpen: opened.add);

      // Tap thumb 1.
      await tester.tap(find.byKey(const ValueKey('gallery_thumb_1')));
      await tester.pumpAndSettle();

      // Thumbnail tap no longer calls onOpen; it changes the page.
      expect(opened, isEmpty);

      // Tap the main preview page to open at current index.
      await tester.tap(find.byKey(const ValueKey('gallery_page_1')));
      await tester.pumpAndSettle();

      expect(opened, [1]);
    });

    testWidgets('tapping the first thumbnail updates the main preview', (
      tester,
    ) async {
      final opened = <int>[];
      await _pumpGallery(tester, [
        _offline('a.jpg'),
        _offline('b.jpg'),
      ], onOpen: opened.add);

      await tester.tap(find.byKey(const ValueKey('gallery_thumb_0')));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);

      await tester.tap(find.byKey(const ValueKey('gallery_page_0')));
      await tester.pumpAndSettle();
      expect(opened, [0]);
    });

    testWidgets('main preview opens the viewer at the selected index', (
      tester,
    ) async {
      final opened = <int>[];
      await _pumpGallery(tester, [
        _offline('a.jpg'),
        _offline('b.jpg'),
        _offline('c.jpg'),
      ], onOpen: opened.add);

      await tester.tap(find.byKey(const ValueKey('gallery_thumb_2')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('gallery_page_2')));
      await tester.pumpAndSettle();
      expect(opened, [2]);
    });
  });
  // Viewer tests remain identical to the original implementation.
  group('ProjectImageViewerScreen', () {
    Future<void> pumpViewer(
      WidgetTester tester, {
      ProjectImage? image,
      int? position,
      int? total,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ProjectImageViewerScreen(
                        image: image ?? _offline('preview.jpg'),
                        category: 'Web App (Dart)',
                        title: 'Solar Panel System',
                        position: position,
                        total: total,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('opens and shows the close control and title', (tester) async {
      await pumpViewer(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(ProjectImageViewerScreen), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.text('Solar Panel System'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
    });

    testWidgets('uses a 1x-4x zoom range, matching the chat viewer', (
      tester,
    ) async {
      await pumpViewer(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      expect(viewer.minScale, 1);
      expect(viewer.maxScale, 4);
    });

    testWidgets('renders the image with BoxFit.contain, never cover', (
      tester,
    ) async {
      await pumpViewer(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final image = tester.widget<ProjectImageWidget>(
        find.byType(ProjectImageWidget),
      );
      expect(image.fit, BoxFit.contain);
    });

    testWidgets('starts unzoomed and returns to 1x after a double tap', (
      tester,
    ) async {
      await pumpViewer(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      double scale() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value
          .getMaxScaleOnAxis();

      expect(scale(), 1.0);

      await tester.tapAt(tester.getCenter(find.byType(ProjectImageWidget)));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(tester.getCenter(find.byType(ProjectImageWidget)));
      await tester.pumpAndSettle();

      expect(scale(), greaterThan(1.5));

      await tester.tapAt(tester.getCenter(find.byType(ProjectImageWidget)));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(tester.getCenter(find.byType(ProjectImageWidget)));
      await tester.pumpAndSettle();

      expect(scale(), closeTo(1.0, 0.001));
    });

    testWidgets('shows the position counter only with several images', (
      tester,
    ) async {
      await pumpViewer(tester, position: 1, total: 5);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('2 / 5'), findsOneWidget);
    });

    testWidgets('hides the counter for a single image', (tester) async {
      await pumpViewer(tester, position: 0, total: 1);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('1 / 1'), findsNothing);
    });

    testWidgets('the close button pops back to the opener', (tester) async {
      await pumpViewer(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(ProjectImageViewerScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      expect(find.byType(ProjectImageViewerScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('the system back gesture pops the viewer too', (tester) async {
      await pumpViewer(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final state = tester.state<NavigatorState>(find.byType(Navigator).first);
      state.maybePop();
      await tester.pumpAndSettle();

      expect(find.byType(ProjectImageViewerScreen), findsNothing);
    });

    testWidgets('a broken image falls back instead of crashing', (
      tester,
    ) async {
      await pumpViewer(tester, image: _offline('broken.jpg'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ProjectImageViewerScreen), findsOneWidget);
    });

    testWidgets('re-opening resets the zoom', (tester) async {
      await pumpViewer(tester);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      double scale() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value
          .getMaxScaleOnAxis();

      await tester.tapAt(tester.getCenter(find.byType(ProjectImageWidget)));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(tester.getCenter(find.byType(ProjectImageWidget)));
      await tester.pumpAndSettle();
      expect(scale(), greaterThan(1.5));

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(scale(), 1.0, reason: 'a fresh route starts fitted');
    });
  });
}
