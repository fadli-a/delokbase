import 'dart:ui' as ui;
import 'dart:convert';

import 'package:delokbase_app/app/app.dart';
import 'package:delokbase_app/app/services.dart';
import 'package:delokbase_app/core/design/design.dart';
import 'package:delokbase_app/data/ai/hybrid_ai_engine.dart';

import 'support/test_ai.dart';
import 'support/test_backend.dart';
import 'support/test_catalog.dart';

import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/services.dart';
import 'package:delokbase_app/features/capture/new_inspection_screen.dart';
import 'package:delokbase_app/features/capture/processing_screen.dart';
import 'package:delokbase_app/features/capture/summary_dialog.dart';
import 'package:delokbase_app/features/inspection/edit_damage_screen.dart';
import 'package:delokbase_app/features/inspection/inspection_screen.dart';
import 'package:delokbase_app/features/inspection/photo_crop.dart';
import 'package:delokbase_app/features/inspection/pipeline.dart';
import 'package:delokbase_app/features/review/approve_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppServices testServices({bool withRates = true}) {
  final cards = testCards();
  return AppServices(
    backend: TestBackend(rateCards: cards, latency: Duration.zero),
    ai: TestAi(),
    guidance: TestGuidance(),
    rateCards: withRates ? cards : [],
  );
}

/// Smallest valid PNG, so Image.memory can decode it.
final _png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  setUpAll(() {
    DsText.useGoogleFonts = false;
    DsText.reset();
  });

  testWidgets('home shows the empty state and the capture actions', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(DelokApp(services: testServices()));
    await tester.pump();
    expect(find.text('No inspections yet'), findsOneWidget);
    for (final title in ['Inspections', 'In progress', 'Completed', 'Failed', 'Damage found', 'Estimated cost']) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    expect(find.text('No estimates yet'), findsOneWidget);
  });

  testWidgets('detected inspection shows findings, then asks for approval', (tester) async {
    // Tall viewport so every lazily-built section is laid out.
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    late String id;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      id = await p.beginAndUpload(
        requestId: 'r1',
        objectName: 'Test Object',
        location: 'Km 3',
        photos: [_png1x1, _png1x1],
        currency: 'IDR',
      );
      await p.detect(id);
    });

    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(
          theme: DsTheme.light(),
          home: InspectionScreen(inspectionId: id),
        ),
      ),
    );
    await tester.pump();
    // Photos load after the first frame (post-frame callback), then rebuild.
    await tester.pump();
    await tester.pump();
    expect(find.text('Test Object'), findsOneWidget);
    expect(find.text('Ready for review'), findsOneWidget);
    expect(find.text('test-engine'), findsWidgets);
    // Two photos: gallery strip, and findings say which photo they came from.
    expect(find.text('Photo 1 of 2'), findsOneWidget);
    // The detected damage is drawn on the photo, with a toggle.
    expect(find.text('Damage 1'), findsOneWidget);
    await tester.tap(find.text('Damage 1'));
    await tester.pump();
    expect(find.text('Overlay off'), findsOneWidget);
    expect(find.textContaining('Photo 2 · '), findsWidgets);

    // The report waits for the inspector: approve, then the AI plan.
    expect(find.text('Approve & estimate'), findsOneWidget);
    expect(find.text('Approve damages'), findsOneWidget);
    expect(find.text('Repair & prevention'), findsOneWidget);
    expect(find.text('Edit damage areas'), findsOneWidget);
  });

  testWidgets('new inspection: currency select lists rate-card currencies and switches', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ServicesScope(
        services: testServices(),
        child: MaterialApp(theme: DsTheme.light(), home: const NewInspectionScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Currency'), findsOneWidget);
    expect(find.text('Indonesian rupiah'), findsOneWidget, reason: 'IDR is the default');

    await tester.tap(find.text('Indonesian rupiah'));
    await tester.pumpAndSettle();
    expect(find.text('US dollar'), findsOneWidget);
    expect(find.text('Singapore dollar'), findsOneWidget);
    await tester.tap(find.text('US dollar'));
    await tester.pumpAndSettle();
    expect(find.text('US dollar'), findsOneWidget);
    expect(find.text('Indonesian rupiah'), findsNothing);
  });

  testWidgets('macOS capture offers file selection', (tester) async {
    await tester.pumpWidget(
      ServicesScope(
        services: testServices(),
        child: MaterialApp(
          theme: DsTheme.light().copyWith(platform: TargetPlatform.macOS),
          home: const NewInspectionScreen(),
        ),
      ),
    );
    expect(find.text('Choose photos'), findsOneWidget);
    expect(find.text('Camera'), findsNothing);
  });

  testWidgets('capture explains why pricing needs a real rate card', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ServicesScope(
        services: testServices(withRates: false),
        child: MaterialApp(theme: DsTheme.light(), home: const NewInspectionScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Create rate card'), findsOneWidget);
    expect(find.text('Indonesian rupiah'), findsNothing);
    // It opens the rate card editor, where the inspector picks the currency.
    await tester.tap(find.text('Create rate card'));
    await tester.pumpAndSettle();
    expect(find.text('New rate card'), findsOneWidget);
  });

  testWidgets('stat cards count inspections and findings', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(
        requestId: 'r-journey',
        objectName: 'Tank T-01',
        location: '',
        photos: [_png1x1],
        currency: 'IDR',
      );
      await p.detect(id);
    });
    await tester.pumpWidget(DelokApp(services: s));
    await tester.pump();
    // One inspection, waiting for review: counted as started and in progress,
    // singular nouns, nothing completed or failed yet.
    expect(find.text('1 inspection'), findsNWidgets(2), reason: 'Inspections + In progress');
    expect(find.text('0 reports'), findsOneWidget);
    expect(find.text('0 inspections'), findsOneWidget, reason: 'Failed');
    expect(find.textContaining(RegExp(r'^[1-9]\d* findings?$')), findsOneWidget);
  });

  testWidgets('processing screen walks the stepper and opens the report', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final draft = InspectionDraft(
      title: 'Pump P-3',
      location: 'Plant 2',
      inspectorName: 'Rina',
      weather: Weather.sunny,
      inspectedAt: DateTime(2026, 11, 28, 9),
      currency: 'IDR',
      additionalCosts: const {},
      photos: [_png1x1, _png1x1],
    );
    await tester.pumpWidget(
      ServicesScope(
        services: testServices(),
        child: MaterialApp(
          theme: DsTheme.light(),
          home: ProcessingScreen(draft: draft),
        ),
      ),
    );
    await tester.pump();
    for (final label in ['Submitted', 'Uploading photos', 'Queued for detection', 'Detecting damage', 'Completed']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // Wait for the queued inspection and summary dialog.
    // Real time too: zoom refine decodes and crops the photos.
    for (var i = 0; i < 40 && find.text('Total images').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Total images'), findsOneWidget);
    expect(find.text('Damage found'), findsOneWidget);
    expect(find.textContaining('measure the damage'), findsOneWidget);
    // Counters finish counting up.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('2'), findsWidgets, reason: 'two photos');
    expect(find.textContaining('Rp'), findsNothing);

    await tester.tap(find.text('View report'));
    await tester.pump();
    // Let the route transition finish so only the report remains.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(InspectionScreen), findsOneWidget);
    expect(find.byType(ProcessingScreen), findsNothing);
    expect(find.text('Pump P-3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('report chat answers from the open report', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    late String id;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      id = await p.beginAndUpload(
        requestId: 'chat',
        objectName: 'Tank T-01',
        location: 'Plant 2',
        inspectorName: 'Rina',
        photos: [_png1x1],
        currency: 'IDR',
      );
      await p.detect(id);
    });
    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(
          theme: DsTheme.light(),
          home: InspectionScreen(inspectionId: id),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Ask about this report'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Report assistant'), findsOneWidget);

    // No estimate yet: the answer says so instead of inventing a price.
    await tester.tap(find.text('How much will the repair cost?'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('No approved estimate yet.'), findsOneWidget);

    // Deterministic local follow-ups appear right after each answer (no extra AI call).
    expect(find.text('Ask next'), findsOneWidget);
    expect(find.text('What damage was found?'), findsOneWidget);
    await tester.tap(find.text('What damage was found?'));
    await tester.pump(const Duration(seconds: 1));
    for (var k = 0; k < 5; k++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('What should be fixed first?'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Who inspected it?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Inspector: Rina'), findsOneWidget);
  });

  testWidgets('report chat enforces 300-char limit and shows friendly cloud quota message', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cards = testCards();
    final backend = TestBackend(rateCards: cards, chatDailyLimit: 1, latency: Duration.zero);
    final quota = ValueNotifier<ChatQuota?>(null);
    final s = AppServices(
      backend: backend,
      ai: HybridAiEngine(
        onDevice: null,
        cloud: TestAi(),
        beforeCloudChat: () async {
          quota.value = await backend.consumeChatQuota();
        },
      ),
      guidance: TestGuidance(),
      rateCards: cards,
      chatQuota: quota,
    );
    late String id;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      id = await p.beginAndUpload(
        requestId: 'chat-quota',
        objectName: 'Tank T-02',
        location: 'Plant 2',
        inspectorName: 'Rina',
        photos: [_png1x1],
        currency: 'IDR',
      );
      await p.detect(id);
    });
    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(
          theme: DsTheme.light(),
          home: InspectionScreen(inspectionId: id),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Ask about this report'));
    await tester.pump(const Duration(milliseconds: 500));

    // Composer truncates input to 300 characters.
    await tester.enterText(find.byType(TextField).last, 'a' * 350);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text.length, 300);

    // First cloud turn succeeds and displays remaining quota.
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('0 of 1 cloud messages left today'), findsOneWidget);

    // Second cloud turn is blocked by quota with a friendly explanation.
    await tester.enterText(find.byType(TextField).last, 'What damage was found?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Daily cloud chat limit reached.'), findsOneWidget);
  });

  Future<void> openSummary(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: DsTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showInspectionSummary(context, title: 'T', photos: 1, findings: 0),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('summary is a bottom sheet on phones', (tester) async {
    await openSummary(tester, const Size(390, 844));
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('summary is a centred dialog on wide screens', (tester) async {
    await openSummary(tester, const Size(1200, 900));
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('inspector removes a wrong finding and saves the corrected areas', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    late Inspection detected;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(
        requestId: 'edit',
        objectName: 'Edit Object',
        location: 'Km 4',
        photos: [_png1x1],
        currency: 'IDR',
      );
      await p.detect(id);
      detected = await s.backend.watchInspection(id).first;
    });
    expect(detected.detection!.findings, hasLength(1));

    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(
          theme: DsTheme.light(),
          home: EditDamageScreen(inspection: detected, photos: [_png1x1]),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Findings on photo 1'), findsOneWidget);
    // Zoom refine replaced the first-pass outline with the traced one.
    expect(find.textContaining('4 points'), findsOneWidget);
    expect(find.textContaining('traced by ai on a close-up'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove finding'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('No findings on this photo.'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Save changes'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    final after = await tester.runAsync(() => s.backend.watchInspection(detected.id).first);
    expect(after!.detection!.findings, isEmpty);
    expect(after.detection!.editedAt, isNotNull);
  });

  test('findings can only be revised during review', () async {
    final s = testServices();
    final p = InspectionPipeline(s);
    final id = await p.beginAndUpload(
      requestId: 'locked',
      objectName: 'Locked',
      location: '',
      photos: [_png1x1],
      currency: 'IDR',
    );
    // Still queued: no detection yet.
    await expectLater(s.backend.reviseFindings(id, const []), throwsStateError);
  });

  testWidgets('annotated photos burn the damage area into a new PNG', (tester) async {
    final s = testServices();
    late Inspection detected;
    late List<Uint8List> out;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(
        requestId: 'burn',
        objectName: 'Burn',
        location: '',
        photos: [_png1x1, _png1x1],
        currency: 'IDR',
      );
      await p.detect(id);
      detected = await s.backend.watchInspection(id).first;
      out = await annotatedPhotos(detected, [_png1x1, _png1x1]);
    });
    // Both photos have a located finding in the test detection.
    expect(out, hasLength(2));
    expect(out.first, isNot(equals(_png1x1)));
    expect(out.first.sublist(1, 4), utf8.encode('PNG'));
  });

  testWidgets('zoom refine crops around the box and maps the trace back to the photo', (tester) async {
    // 200 x 100 photo; the finding's box is the left-middle region.
    late Uint8List photo;
    late List<PhotoCrop?> crops;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 200, 100), Paint()..color = const Color(0xFF888888));
      final image = await recorder.endRecording().toImage(200, 100);
      photo = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      crops = await cropRegions(photo, [const Rect.fromLTRB(.2, .2, .4, .6)], margin: .25);
    });
    final crop = crops.single!;
    // 25% of the box (0.05 wide, 0.1 tall) on each side, rounded to whole pixels.
    expect(crop.region.left, closeTo(.15, .006));
    expect(crop.region.right, closeTo(.45, .006));
    expect(crop.region.top, closeTo(.1, .011));
    expect(crop.region.bottom, closeTo(.7, .011));
    expect(crop.toPhoto(const Offset(.5, .5)), crop.region.center);

    // Through the pipeline: the test engine traces a diamond in crop space.
    final s = testServices();
    late Inspection done;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(
        requestId: 'zoom',
        objectName: 'Zoom',
        location: '',
        photos: [photo],
        currency: 'IDR',
      );
      await p.detect(id);
      done = await s.backend.watchInspection(id).first;
    });
    final f = done.detection!.findings.single;
    expect(f.outline, hasLength(4));
    // The diamond's top point sits on the crop's top edge, centred.
    final topPoint = f.outline.first;
    expect(f.box!.top, closeTo(topPoint.dy, 1e-9));
    expect(topPoint.dx, closeTo(f.box!.center.dx, 1e-9));
    // The crop was grown around the first-pass box (0.1..0.6 x 0.2..0.7).
    expect(f.box!.left, lessThan(.1));
    expect(f.box!.bottom, greaterThan(.7));
  });

  /// 400 x 400 photo: a disk of rough, honeycombed texture (centre 140,180,
  /// radius 70) on a smooth wall of similar grey.
  Future<Uint8List> texturedPhoto({bool flat = false}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var y = 0; y < 400; y += 2) {
      for (var x = 0; x < 400; x += 2) {
        final inDisk = !flat && (x - 140) * (x - 140) + (y - 180) * (y - 180) < 70 * 70;
        final h = ((x * 73856093) ^ (y * 19349663)) & 0xff;
        final v = inDisk ? 60 + (h * 170 ~/ 255) : 148 + (h % 9);
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 2, 2), Paint()..color = Color.fromARGB(255, v, v, v));
      }
    }
    final image = await recorder.endRecording().toImage(400, 400);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  Future<DamageFinding> detectWith(TestAi ai, Uint8List photo, String request) async {
    final cards = testCards();
    final s = AppServices(
      backend: TestBackend(rateCards: cards, latency: Duration.zero),
      ai: ai,
      guidance: TestGuidance(),
      rateCards: cards,
    );
    final p = InspectionPipeline(s);
    final id = await p.beginAndUpload(requestId: request, objectName: 'Wall', location: '', photos: [photo], currency: 'IDR');
    await p.detect(id);
    return (await s.backend.watchInspection(id).first).detection!.findings.single;
  }

  // A square mask over the middle of the close-up (crop-relative).
  final squareMask = TestAi(
    type: DamageType.spalling,
    masks: const [
      SegmentMask(
        box: Rect.fromLTRB(.3, .3, .7, .7),
        polygon: [Offset(.3, .3), Offset(.7, .3), Offset(.7, .7), Offset(.3, .7)],
      ),
    ],
  );

  testWidgets('a Gemini mask is kept as is when the pixels cannot refine it', (tester) async {
    late DamageFinding f;
    await tester.runAsync(() async {
      f = await detectWith(squareMask, await texturedPhoto(flat: true), 'mask');
    });
    expect(f.outlineSource, OutlineSource.mask);
    // The crop is the first-pass box (0.1..0.6 x 0.2..0.7) grown by 25% on
    // each side and clamped to the photo: 0..0.725 x 0.075..0.825. The
    // middle 40% of it is 0.2175..0.5075 x 0.3..0.6 of the photo.
    expect(f.box!.left, closeTo(.2175, .01));
    expect(f.box!.right, closeTo(.5075, .01));
    expect(f.box!.top, closeTo(.3, .01));
    expect(f.box!.bottom, closeTo(.6, .01));
  });

  testWidgets('a Gemini mask seeds refinement to the damaged pixels', (tester) async {
    late DamageFinding f;
    await tester.runAsync(() async {
      f = await detectWith(squareMask, await texturedPhoto(), 'mask-refine');
    });
    expect(f.outlineSource, OutlineSource.refined);
    final truth = Rect.fromCircle(center: const Offset(140 / 400, 180 / 400), radius: 70 / 400);
    expect(f.box!.left, closeTo(truth.left, .03));
    expect(f.box!.right, closeTo(truth.right, .03));
    expect(f.box!.top, closeTo(truth.top, .03));
    expect(f.box!.bottom, closeTo(truth.bottom, .03));
  });

  testWidgets('without a mask, areas are refined to the actual pixels on the device', (tester) async {
    late DamageFinding f;
    await tester.runAsync(() async {
      f = await detectWith(TestAi(type: DamageType.spalling), await texturedPhoto(), 'refine');
    });
    expect(f.outlineSource, OutlineSource.refined);
    // The rough diamond trace grew to the textured disk.
    final truth = Rect.fromCircle(center: const Offset(140 / 400, 180 / 400), radius: 70 / 400);
    expect(f.box!.left, closeTo(truth.left, .03));
    expect(f.box!.right, closeTo(truth.right, .03));
    expect(f.box!.top, closeTo(truth.top, .03));
    expect(f.box!.bottom, closeTo(truth.bottom, .03));
  });

  testWidgets('approve screen measures from the field and returns every included damage', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    late Inspection detected;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(requestId: 'approve', objectName: 'Wall', location: '', photos: [_png1x1], currency: 'IDR');
      await p.detect(id);
      detected = await s.backend.watchInspection(id).first;
    });
    Review? result;
    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(
          theme: DsTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await Navigator.of(context).push<Review>(
                  MaterialPageRoute(builder: (_) => ApproveScreen(inspection: detected, photos: [_png1x1])),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Approve damages'), findsOneWidget);
    // A crack is priced per metre; without a photo scale it needs a field measurement.
    expect(find.textContaining('Set the scale on photo 1'), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.widgetWithText(DsTextField, 'Field measurement'), matching: find.byType(TextField)),
      '2.5',
    );
    await tester.pump();
    await tester.tap(find.text('Approve 1 damage'));
    await tester.pumpAndSettle();
    expect(result!.items.single.quantity, 2.5);
    expect(result!.items.single.unit, 'm');
    expect(result!.items.single.method, MeasureMethod.field);
    expect(result!.items.single.findingIndex, 0);
  });

  testWidgets('the estimate fits a phone-width screen', (tester) async {
    // iPhone width; tall so every lazily-built section is laid out.
    tester.view.physicalSize = const Size(393, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A saved personal card's version, as Firestore writes it: long enough
    // to overflow a Row beside the total.
    final cards = [for (final c in testCards()) c.withVersion('personal-1764400000000000-AbCdEfGhIjKlMnOpQrSt')];
    final s = AppServices(
      backend: TestBackend(rateCards: cards, latency: Duration.zero),
      ai: TestAi(),
      guidance: TestGuidance(),
      rateCards: cards,
    );
    late String id;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      id = await p.beginAndUpload(requestId: 'phone', objectName: 'Column C2', location: 'Block A', photos: [_png1x1], currency: 'IDR');
      await p.detect(id);
      final i = await s.backend.watchInspection(id).first;
      await p.estimate(
        i,
        const Review(
          items: [
            ApprovedItem(
              type: DamageType.crack,
              label: 'Crack',
              component: 'Beam',
              material: ObjectMaterial.concrete,
              severity: Severity.moderate,
              photoIndex: 0,
              quantity: 3,
              unit: 'm',
              method: MeasureMethod.field,
              findingIndex: 0,
            ),
          ],
        ),
      );
    });

    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(theme: DsTheme.light(), home: InspectionScreen(inspectionId: id)),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Estimated total'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('approval prices every damage, the AI writes the plan, and the PDF follows', (tester) async {
    final s = testServices();
    final ai = s.ai as TestAi;
    late Inspection done;
    late Uint8List pdf;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(requestId: 'plan', objectName: 'Column C2', location: 'Block A', photos: [_png1x1], currency: 'IDR');
      await p.detect(id);
      var i = await s.backend.watchInspection(id).first;
      final review = Review(
        items: [
          ApprovedItem(
            type: DamageType.spalling,
            label: 'Honeycomb',
            component: 'Column',
            material: ObjectMaterial.concrete,
            severity: Severity.severe,
            photoIndex: 0,
            quantity: 1.5,
            unit: 'm2',
            method: MeasureMethod.photo,
            outline: const [Offset(.1, .1), Offset(.5, .1), Offset(.5, .5)],
          ),
          const ApprovedItem(
            type: DamageType.crack,
            label: 'Crack',
            component: 'Beam',
            material: ObjectMaterial.concrete,
            severity: Severity.moderate,
            photoIndex: 0,
            quantity: 3,
            unit: 'm',
            method: MeasureMethod.field,
            findingIndex: 0,
          ),
        ],
      );
      final estimate = await p.estimate(i, review);
      expect(estimate.lines, hasLength(2));
      i = await s.backend.watchInspection(id).first;
      expect(i.status, InspectionStatus.reportPending);
      final plan = await p.plan(i);
      expect(plan.items, hasLength(2));
      // References are cited by name, not by the prompt's ids.
      expect(ai.lastPlanPrompt, contains('[S1] Test manual - Test passage'));
      i = await s.backend.watchInspection(id).first;
      expect(i.plan!.items.first.priority, RepairPriority.immediate);
      pdf = await p.report(i, photos: [_png1x1]);
      done = await s.backend.watchInspection(id).first;
    });
    expect(utf8.decode(pdf.sublist(0, 4)), '%PDF');
    expect(done.status, InspectionStatus.reported);
    expect(done.review!.items.map((it) => it.label), ['Honeycomb', 'Crack']);
  });

  testWidgets('inspector adds a missed damage and gives another its own name', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    late Inspection detected;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(requestId: 'add', objectName: 'Wall', location: '', photos: [_png1x1], currency: 'IDR');
      await p.detect(id);
      detected = await s.backend.watchInspection(id).first;
    });
    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(theme: DsTheme.light(), home: EditDamageScreen(inspection: detected, photos: [_png1x1])),
      ),
    );
    await tester.pump();

    // Rename the detected crack with an own name (saved to the catalog when one is connected).
    await tester.tap(find.byTooltip('Change damage type'));
    await tester.pumpAndSettle();
    expect(find.text('What is this damage?'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.widgetWithText(DsTextField, 'Damage name'), matching: find.byType(TextField)), 'Hairline crack');
    await tester.tap(find.text('Save & use'));
    await tester.pumpAndSettle();
    expect(find.text('Hairline crack'), findsOneWidget);

    // Add a spall the model missed, then draw it with three taps.
    await tester.tap(find.text('Add damage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spalling / chipping'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no area drawn'), findsOneWidget);
    final photo = tester.getRect(find.byType(AspectRatio).first);
    for (final at in [const Offset(.2, .2), const Offset(.6, .2), const Offset(.4, .6)]) {
      await tester.tapAt(photo.topLeft + Offset(photo.width * at.dx, photo.height * at.dy));
      await tester.pump();
    }
    expect(find.textContaining('3 points'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Save changes'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    final saved = (await tester.runAsync(() => s.backend.watchInspection(detected.id).first))!.detection!.findings;
    expect(saved, hasLength(2));
    expect(saved.first.label, 'Hairline crack');
    expect(saved.first.type, DamageType.other, reason: 'basic type picked for the own name');
    expect(saved.last.type, DamageType.spalling);
    expect(saved.last.outline, hasLength(3));
    expect(saved.last.outlineSource, OutlineSource.edited);
    expect(saved.last.description, 'Added by the inspector');
  });

  testWidgets('a custom rate set while approving is saved for reuse and priced', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    late Inspection detected;
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(requestId: 'rate', objectName: 'Wall', location: '', photos: [_png1x1], currency: 'IDR');
      await p.detect(id);
      detected = await s.backend.watchInspection(id).first;
    });
    await tester.pumpWidget(
      ServicesScope(
        services: s,
        child: MaterialApp(theme: DsTheme.light(), home: ApproveScreen(inspection: detected, photos: [_png1x1])),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Rate card: Seal'), findsOneWidget);
    await tester.tap(find.text('Set custom rate'));
    await tester.pumpAndSettle();
    TextField field(String label) => tester.widget<TextField>(
      find.descendant(of: find.widgetWithText(DsTextField, label), matching: find.byType(TextField)),
    );
    expect(field('Unit rate').controller!.text, '450,000');
    await tester.enterText(find.descendant(of: find.widgetWithText(DsTextField, 'Unit rate'), matching: find.byType(TextField)), '300000');
    await tester.enterText(find.descendant(of: find.widgetWithText(DsTextField, 'Price source'), matching: find.byType(TextField)), 'Quote from CV Maju');
    await tester.tap(find.text('Save rate'));
    await tester.pumpAndSettle();
    expect(s.rateOverrides.single.unitRate, 300000);
    expect(s.rateOverrides.single.element, 'Wall', reason: 'all cracks on this element by default');
    expect(find.textContaining('Your rate'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.widgetWithText(DsTextField, 'Field measurement'), matching: find.byType(TextField)), '2');
    await tester.pump();
    // 2 m x 300,000 + 10% overhead + 11% VAT on top of mobilization 2,500,000.
    expect(find.textContaining('Estimated total'), findsOneWidget);
  });
}
