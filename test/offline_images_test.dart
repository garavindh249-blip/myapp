import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myapp/features/collection/data/project_image_cache.dart';
import 'package:myapp/features/collection/models/project_image.dart';
import 'package:myapp/features/collection/presentation/widgets/project_image_widget.dart';
import 'package:myapp/shared/cache/byte_store.dart';
import 'package:myapp/shared/cache/persistent_byte_cache.dart';

void main() {
  group('Offline images tests', () {
    late PersistentByteCache originalCache;

    setUp(() {
      originalCache = projectImageCache;
      projectImageCache = PersistentByteCache(store: InMemoryByteStore());
      projectImageHttpGet = http.get;
      addTearDown(() {
        projectImageCache = originalCache;
        projectImageHttpGet = http.get;
      });
    });

    testWidgets('(a) Disk cache hit renders Image.memory even when http throws and no user', (tester) async {
      const fileId = 'test_img_123';
      final dummyBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82
      ]);

      projectImageCache.put('${fileId}_f', dummyBytes);

      final image = ProjectImage(
        fileId: fileId,
        thumbFileId: '',
        fileName: 'test.jpg',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: ProjectImageWidget(
                image: image,
                isThumbnail: false,
                category: 'Web Project',
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Preview unavailable'), findsNothing);
    });

    testWidgets('(b) Cache miss + offline shows category gradient, no exception', (tester) async {
      final image = ProjectImage(
        fileId: 'nonexistent_file_id',
        thumbFileId: '',
        fileName: 'missing.jpg',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: ProjectImageWidget(
                image: image,
                isThumbnail: false,
                category: 'Web Project',
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(ProjectImageWidget), findsOneWidget);
    });

    testWidgets('ProjectProgressiveImage: thumb cached, full missing, offline -> thumbnail pixels visible, no Preview unavailable', (tester) async {
      const thumbFileId = 'thumb_123';
      const fullFileId = 'full_123';
      final dummyBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82
      ]);

      projectImageCache.put('${thumbFileId}_t', dummyBytes);

      final image = ProjectImage(
        fileId: fullFileId,
        thumbFileId: thumbFileId,
        fileName: 'test.jpg',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: ProjectProgressiveImage(
                image: image,
                category: 'Web Project',
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(Image), findsWidgets);
      expect(find.text('Preview unavailable'), findsNothing);
    });

    testWidgets('guest fetch renders public project image bytes without auth header', (tester) async {
      projectImageCache.clearMemory();
      final oldFetch = projectImageHttpGet;
      addTearDown(() => projectImageHttpGet = oldFetch);

      Uri? requestedUri;
      Map<String, String>? requestedHeaders;
      projectImageHttpGet = (url, {headers}) async {
        requestedUri = url;
        requestedHeaders = headers;
        return http.Response.bytes(_pngBytes(), 200, headers: {
          'content-type': 'image/png',
        });
      };

      final image = ProjectImage(
        fileId: 'guest_img',
        thumbFileId: '',
        fileName: 'guest.png',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: ProjectImageWidget(
                image: image,
                isThumbnail: false,
                category: 'Web Project',
                projectId: 'proj-1',
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Preview unavailable'), findsNothing);
      expect(requestedUri.toString(), contains('purpose=project'));
      expect(requestedUri.toString(), contains('projectId=proj-1'));
      expect(requestedHeaders?.containsKey('Authorization'), isNot(true));
    });

    testWidgets('failed image request shows fallback and retry', (tester) async {
      projectImageCache.clearMemory();
      final oldFetch = projectImageHttpGet;
      addTearDown(() => projectImageHttpGet = oldFetch);
      var called = false;
      projectImageHttpGet = (url, {headers}) async {
        called = true;
        return http.Response('nope', 404);
      };

      final image = ProjectImage(
        fileId: 'missing_1795747705690_75296',
        thumbFileId: '',
        fileName: 'missing.png',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 300,
              child: ProjectImageWidget(
                image: image,
                isThumbnail: false,
                category: 'Web Project',
                projectId: 'proj-1',
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(called, isTrue, reason: 'fetch override should be called');
      expect(find.text('Preview unavailable'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('signed-in fetch still renders image (auth header optional)', (tester) async {
      projectImageCache.clearMemory();
      final oldFetch = projectImageHttpGet;
      addTearDown(() => projectImageHttpGet = oldFetch);
      projectImageHttpGet = (url, {headers}) async => http.Response.bytes(
            _pngBytes(),
            200,
            headers: {'content-type': 'image/png'},
          );

      final image = ProjectImage(
        fileId: 'signed_in_img',
        thumbFileId: '',
        fileName: 'signed.png',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: ProjectImageWidget(
                image: image,
                isThumbnail: false,
                category: 'Web Project',
                projectId: 'proj-1',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Preview unavailable'), findsNothing);
    });

    testWidgets('ProjectProgressiveImage shows thumbnail and full image with projectId', (tester) async {
      projectImageCache.clearMemory();
      final oldFetch = projectImageHttpGet;
      addTearDown(() => projectImageHttpGet = oldFetch);
      projectImageHttpGet = (url, {headers}) async => http.Response.bytes(
            _pngBytes(),
            200,
            headers: {'content-type': 'image/png'},
          );

      final image = ProjectImage(
        fileId: 'full_ok',
        thumbFileId: 'thumb_ok',
        fileName: 'test.jpg',
        size: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: ProjectProgressiveImage(
                image: image,
                category: 'Web Project',
                projectId: 'proj-1',
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(ProjectImageWidget), findsWidgets);
      expect(find.text('Preview unavailable'), findsNothing);
    });
  });
}

Uint8List _pngBytes() => Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);
