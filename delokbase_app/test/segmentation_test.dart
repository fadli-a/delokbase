import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:delokbase_app/data/ai/prompts.dart';
import 'package:delokbase_app/features/inspection/segmentation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic pseudo-noise in -1..1.
double _noise(int x, int y) {
  var h = x * 374761393 + y * 668265263;
  h = (h ^ (h >> 13)) * 1274126177;
  return ((h ^ (h >> 16)) & 0xffff) / 32767.5 - 1;
}

BinaryMask _rect(int w, int h, int x0, int y0, int x1, int y1) {
  final m = BinaryMask(w, h);
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      m.bits[y * w + x] = 1;
    }
  }
  return m;
}

double _iou(BinaryMask a, BinaryMask b) {
  var inter = 0, union = 0;
  for (var i = 0; i < a.bits.length; i++) {
    if (a.bits[i] == 1 && b.bits[i] == 1) inter++;
    if (a.bits[i] == 1 || b.bits[i] == 1) union++;
  }
  return union == 0 ? 0 : inter / union;
}

double _shoelace(List<Offset> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    s += a.dx * b.dy - b.dx * a.dy;
  }
  return s.abs() / 2;
}

/// RGBA image where [inside] pixels look like damage and the rest like a
/// smooth sound surface.
Uint8List _image(int w, int h, bool Function(int x, int y) inside, List<int> Function(int x, int y, bool damage) colour) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = colour(x, y, inside(x, y));
      final j = (y * w + x) * 4;
      out[j] = c[0].clamp(0, 255);
      out[j + 1] = c[1].clamp(0, 255);
      out[j + 2] = c[2].clamp(0, 255);
      out[j + 3] = 255;
    }
  }
  return out;
}

void main() {
  group('mask to outline', () {
    test('a rectangle traces to its four corners, in order', () {
      final outline = maskOutline(_rect(40, 30, 5, 4, 24, 19))!;
      expect(outline, hasLength(4));
      // Pixel centres of the corner pixels: 19 x 15 between them.
      expect(_shoelace(outline), closeTo(19 * 15, 1));
      expect(outline.map((p) => p.dx).reduce(math.min), 5.5);
      expect(outline.map((p) => p.dy).reduce(math.max), 19.5);
    });

    test('holes are filled', () {
      final ring = _rect(30, 30, 5, 5, 24, 24);
      for (var y = 10; y <= 19; y++) {
        for (var x = 10; x <= 19; x++) {
          ring.bits[y * 30 + x] = 0;
        }
      }
      final filled = fillHoles(ring);
      expect(filled.area, 20 * 20);
      expect(_shoelace(maskOutline(ring)!), closeTo(19 * 19, 1));
    });

    test('the seed picks its own region, and no overlap means no region', () {
      final two = _rect(60, 20, 2, 2, 12, 12);
      for (var y = 4; y <= 15; y++) {
        for (var x = 40; x <= 57; x++) {
          two.bits[y * 60 + x] = 1;
        }
      }
      final left = maskOutline(two, seed: const Rect.fromLTRB(0, 0, 14, 14))!;
      expect(left.every((p) => p.dx < 14), isTrue);
      final big = maskOutline(two)!;
      expect(big.every((p) => p.dx > 39), isTrue, reason: 'largest without a seed');
      expect(maskOutline(two, seed: const Rect.fromLTRB(20, 0, 30, 20)), isNull);
    });

    test('a mask covering everything is rejected', () {
      expect(maskOutline(_rect(20, 20, 0, 0, 19, 19)), isNull);
    });

    test('polygons rasterize to their area', () {
      final m = polygonMask(const [Offset(10, 10), Offset(90, 10), Offset(10, 70)], 100, 100);
      expect(m.area, closeTo(80 * 60 / 2, 80));
    });
  });

  group('crack snapping', () {
    const w = 240, h = 160;
    double crackY(double x) => 80 + 12 * math.sin(x / 25);

    test('a rough straight line moves onto the curved crack', () {
      final gray = Uint8List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final onCrack = (y + .5 - crackY(x + .5)).abs() < 1.3;
          gray[y * w + x] = (onCrack ? 70 : 170 + 6 * _noise(x, y)).round().clamp(0, 255);
        }
      }
      final rough = [const Offset(12, 80), const Offset(120, 76), const Offset(228, 82)];
      final snapped = snapCrackLine(gray, w, h, rough)!;
      final interior = snapped.where((p) => p.dx > 25 && p.dx < 215).toList();
      expect(interior, isNotEmpty);
      for (final p in interior) {
        expect((p.dy - crackY(p.dx)).abs(), lessThan(2.0), reason: 'at x=${p.dx.toStringAsFixed(1)}');
      }
    });

    test('no crack nearby keeps the original line', () {
      final flat = Uint8List(w * h)..fillRange(0, w * h, 170);
      expect(snapCrackLine(flat, w, h, const [Offset(10, 80), Offset(230, 80)]), isNull);
    });
  });

  group('region refinement on the device', () {
    const w = 200, h = 200;
    bool disk(int x, int y) => math.pow(x + .5 - 100, 2) + math.pow(y + .5 - 100, 2) < 50 * 50;
    final truth = BinaryMask(w, h, Uint8List.fromList([for (var y = 0; y < h; y++) for (var x = 0; x < w; x++) disk(x, y) ? 1 : 0]));
    // Too small and off-centre, like a rough model outline.
    final seed = polygonMask(const [Offset(72, 62), Offset(128, 62), Offset(128, 118), Offset(72, 118)], w, h);

    BinaryMask refined(Uint8List rgba, {RefineCue cue = RefineCue.texture}) {
      final outline = refineRegionOutline(rgba, w, h, seed, cue: cue);
      expect(outline, isNotNull);
      return polygonMask(outline!, w, h);
    }

    test('rough honeycombed concrete on a smooth wall of the same grey', () {
      final rgba = _image(w, h, disk, (x, y, damage) {
        final v = damage ? 140 + 85 * _noise(x, y) : 150 + 4 * _noise(x, y);
        return [v.round(), v.round(), v.round()];
      });
      expect(_iou(refined(rgba), truth), greaterThan(.85));
    });

    test('rust on grey steel', () {
      final rgba = _image(w, h, disk, (x, y, damage) {
        final n = 8 * _noise(x, y);
        return damage ? [(185 + n).round(), (100 + n).round(), (45 + n).round()] : [(150 + n).round(), (152 + n).round(), (155 + n).round()];
      });
      expect(_iou(refined(rgba, cue: RefineCue.rust), truth), greaterThan(.9));
    });

    test('nothing to tell apart keeps the seed', () {
      final rgba = _image(w, h, disk, (x, y, _) => [150, 150, 150]);
      expect(refineRegionOutline(rgba, w, h, seed), isNull);
    });
  });

  group('segmentation replies', () {
    // Smallest valid PNG.
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    test('PNG masks with a data: prefix, in a list', () {
      final masks = AiPrompts.parseMasks(
        '```json\n[{"box_2d":[100,200,500,600],"mask":"data:image/png;base64,$png","label":"spalling"}]\n```',
      );
      expect(masks, hasLength(1));
      expect(masks.single.box, const Rect.fromLTRB(.2, .1, .6, .5));
      expect(masks.single.png, base64Decode(png));
    });

    test('polygon masks under "boxes", and junk skipped', () {
      final masks = AiPrompts.parseMasks(
        '{"boxes":[{"box_2d":[0,0,1000,1000],"mask":[[100,200],[900,200],[500,800]],"label":"rust"},'
        '{"box_2d":[1,2],"mask":"x"},{"box_2d":[0,0,10,10],"mask":"bm90IGEgcG5n"}]}',
      );
      expect(masks, hasLength(1));
      expect(masks.single.polygon, const [Offset(.1, .2), Offset(.9, .2), Offset(.5, .8)]);
    });

    test('no JSON at all gives no masks', () {
      expect(AiPrompts.parseMasks('I cannot segment this.'), isEmpty);
    });
  });
}
