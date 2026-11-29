/// Pixel-level geometry for damage outlines, in pure Dart so it runs the
/// same on web, Android, iOS and desktop:
///
/// * mask → outline: pick the damaged region in a binary mask, fill its
///   holes, trace its boundary (always in order, never self-intersecting)
///   and simplify it to a bounded number of points;
/// * crack snapping: move a rough crack line onto the darkest ridge nearby
///   with dynamic programming, so it follows the actual crack pixels.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

/// Binary image, row-major, 1 = foreground.
class BinaryMask {
  BinaryMask(this.width, this.height, [Uint8List? bits]) : bits = bits ?? Uint8List(width * height) {
    assert(this.bits.length == width * height);
  }

  /// Foreground where [values] (0..255) is above [threshold].
  factory BinaryMask.threshold(Uint8List values, int width, int height, {int threshold = 127}) {
    final bits = Uint8List(width * height);
    for (var i = 0; i < bits.length; i++) {
      if (values[i] > threshold) bits[i] = 1;
    }
    return BinaryMask(width, height, bits);
  }

  final int width, height;
  final Uint8List bits;

  bool at(int x, int y) => x >= 0 && y >= 0 && x < width && y < height && bits[y * width + x] == 1;

  int get area {
    var n = 0;
    for (final b in bits) {
      n += b;
    }
    return n;
  }
}

const _dx8 = [-1, -1, 0, 1, 1, 1, 0, -1];
const _dy8 = [0, -1, -1, -1, 0, 1, 1, 1];

/// The 8-connected component that best matches the seed (most pixels in
/// [seedMask], or inside [seed]), or the largest one without a seed.
/// Components smaller than [minArea] pixels are ignored. Null when nothing
/// qualifies.
BinaryMask? selectComponent(BinaryMask mask, {Rect? seed, BinaryMask? seedMask, int minArea = 1}) {
  final w = mask.width, h = mask.height;
  final labels = Int32List(w * h);
  final queue = Int32List(w * h);
  var best = 0, bestScore = -1, bestArea = 0;
  var label = 0;
  for (var start = 0; start < w * h; start++) {
    if (mask.bits[start] == 0 || labels[start] != 0) continue;
    label++;
    var head = 0, tail = 0, area = 0, inSeed = 0;
    queue[tail++] = start;
    labels[start] = label;
    while (head < tail) {
      final i = queue[head++];
      final x = i % w, y = i ~/ w;
      area++;
      if (seedMask != null) {
        inSeed += seedMask.bits[i];
      } else if (seed != null && seed.contains(Offset(x + .5, y + .5))) {
        inSeed++;
      }
      for (var k = 0; k < 8; k++) {
        final nx = x + _dx8[k], ny = y + _dy8[k];
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final j = ny * w + nx;
        if (mask.bits[j] == 1 && labels[j] == 0) {
          labels[j] = label;
          queue[tail++] = j;
        }
      }
    }
    if (area < minArea) continue;
    final score = seed == null && seedMask == null ? area : inSeed;
    if (score > bestScore || (score == bestScore && area > bestArea)) {
      best = label;
      bestScore = score;
      bestArea = area;
    }
  }
  if (best == 0) return null;
  // With a seed, a region that does not touch it is not the damage.
  if ((seed != null || seedMask != null) && bestScore <= 0) return null;
  final out = Uint8List(w * h);
  for (var i = 0; i < out.length; i++) {
    if (labels[i] == best) out[i] = 1;
  }
  return BinaryMask(w, h, out);
}

/// Fills background regions not connected to the image border.
BinaryMask fillHoles(BinaryMask mask) {
  final w = mask.width, h = mask.height;
  final outside = Uint8List(w * h);
  final queue = Int32List(w * h);
  var tail = 0;
  void seed(int x, int y) {
    final i = y * w + x;
    if (mask.bits[i] == 0 && outside[i] == 0) {
      outside[i] = 1;
      queue[tail++] = i;
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x, 0);
    seed(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    seed(0, y);
    seed(w - 1, y);
  }
  var head = 0;
  while (head < tail) {
    final i = queue[head++];
    final x = i % w, y = i ~/ w;
    if (x > 0) seed(x - 1, y);
    if (x < w - 1) seed(x + 1, y);
    if (y > 0) seed(x, y - 1);
    if (y < h - 1) seed(x, y + 1);
  }
  final out = Uint8List(w * h);
  for (var i = 0; i < out.length; i++) {
    out[i] = outside[i] == 1 ? 0 : 1;
  }
  return BinaryMask(w, h, out);
}

/// Outer boundary of the (single) component in [mask], as pixel centres in
/// order (Moore-neighbour tracing, clockwise on screen). Empty for an empty
/// mask; one point for a single pixel.
List<Offset> outerContour(BinaryMask mask) {
  final w = mask.width, h = mask.height;
  var start = -1;
  for (var i = 0; i < w * h; i++) {
    if (mask.bits[i] == 1) {
      start = i;
      break;
    }
  }
  if (start < 0) return const [];
  final sx = start % w, sy = start ~/ w;
  // Entered from the west: the pixel to the left is background (row-major scan).
  var px = sx, py = sy, back = 0;
  final contour = <Offset>[Offset(sx + .5, sy + .5)];
  int? firstMove;
  final limit = 4 * w * h + 8;
  for (var steps = 0; steps < limit; steps++) {
    var found = -1;
    for (var k = 1; k <= 8; k++) {
      final d = (back + k) % 8;
      if (mask.at(px + _dx8[d], py + _dy8[d])) {
        found = d;
        break;
      }
    }
    if (found < 0) return contour; // isolated pixel
    if (px == sx && py == sy) {
      if (firstMove == null) {
        firstMove = found;
      } else if (found == firstMove) {
        break; // back at the start, leaving the same way: closed
      }
    }
    px += _dx8[found];
    py += _dy8[found];
    // Next search starts from the neighbour just before the move, seen from the new pixel.
    back = (found + 5) % 8;
    if (!(px == sx && py == sy)) contour.add(Offset(px + .5, py + .5));
  }
  return contour;
}

/// Douglas–Peucker simplification. For a [closed] ring the two farthest
/// points anchor the split, so the result keeps the overall shape.
List<Offset> simplify(List<Offset> points, double epsilon, {bool closed = false}) {
  if (points.length < 3) return [...points];
  if (!closed) return _dp(points, 0, points.length - 1, epsilon);
  var far = 0;
  var farDist = -1.0;
  for (var i = 1; i < points.length; i++) {
    final d = (points[i] - points[0]).distanceSquared;
    if (d > farDist) {
      farDist = d;
      far = i;
    }
  }
  final a = _dp(points, 0, far, epsilon);
  final ring = [...points.sublist(far), points[0]];
  final b = _dp(ring, 0, ring.length - 1, epsilon);
  return [...a, ...b.sublist(1, b.length - 1)];
}

List<Offset> _dp(List<Offset> pts, int first, int last, double eps) {
  final keep = List<bool>.filled(pts.length, false);
  keep[first] = true;
  keep[last] = true;
  final stack = <(int, int)>[(first, last)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    var index = -1;
    var maxDist = eps;
    for (var i = a + 1; i < b; i++) {
      final d = _segmentDistance(pts[i], pts[a], pts[b]);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }
    if (index >= 0) {
      keep[index] = true;
      stack
        ..add((a, index))
        ..add((index, b));
    }
  }
  return [
    for (var i = first; i <= last; i++)
      if (keep[i]) pts[i],
  ];
}

double _segmentDistance(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.distanceSquared;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// Simplifies until at most [maxPoints] remain, starting from [epsilon].
List<Offset> simplifyTo(List<Offset> points, int maxPoints, {bool closed = false, double epsilon = .75}) {
  var eps = epsilon;
  var out = simplify(points, eps, closed: closed);
  while (out.length > maxPoints) {
    eps *= 1.35;
    out = simplify(points, eps, closed: closed);
  }
  return out;
}

/// The damaged region in [mask] as an outline in mask pixel coordinates:
/// the component that best matches [seed], holes filled, boundary traced
/// and simplified to [maxPoints]. Null when no region of at least
/// [minAreaFraction] of the mask exists, or when the region covers more
/// than [maxAreaFraction] (the model marked everything, not the damage).
List<Offset>? maskOutline(
  BinaryMask mask, {
  Rect? seed,
  int maxPoints = 160,
  double minAreaFraction = .002,
  double maxAreaFraction = .97,
}) {
  final total = mask.width * mask.height;
  final region = selectComponent(mask, seed: seed, minArea: math.max(1, (total * minAreaFraction).round()));
  if (region == null) return null;
  final filled = fillHoles(region);
  if (filled.area > total * maxAreaFraction) return null;
  final contour = outerContour(filled);
  if (contour.length < 3) return null;
  return simplifyTo(contour, maxPoints, closed: true);
}

/// Moves a rough crack line onto the crack: the darkest ridge (relative to
/// its surroundings) within [radius] pixels of it, kept smooth by dynamic
/// programming. [gray] is row-major 0..255; [line] is in pixel coordinates.
/// Returns null when there is no ridge clearly darker than its
/// surroundings near the line, so the caller keeps the original.
List<Offset>? snapCrackLine(
  Uint8List gray,
  int width,
  int height,
  List<Offset> line, {
  int? radius,
  int maxPoints = 160,
  double minContrast = 6,
}) {
  if (line.length < 2 || width < 3 || height < 3) return null;
  final diag = math.sqrt(width * width + height * height);
  // Model traces can be off by several percent of the crop.
  final r = radius ?? (diag * .05).round().clamp(6, 40);
  final contrast = _darkRidge(gray, width, height, math.max(4, (diag * .02).round()));

  // Resample the line evenly.
  final step = math.max(2.0, diag / 400);
  final samples = <Offset>[line.first];
  var carry = 0.0;
  for (var i = 1; i < line.length; i++) {
    final a = line[i - 1], b = line[i];
    final seg = (b - a).distance;
    if (seg == 0) continue;
    var t = step - carry;
    while (t <= seg) {
      samples.add(a + (b - a) * (t / seg));
      t += step;
    }
    carry = seg - (t - step);
  }
  if ((samples.last - line.last).distance > step / 2) samples.add(line.last);
  final n = samples.length;
  if (n < 2) return null;

  // Unit normals from neighbouring samples.
  final normals = List<Offset>.generate(n, (i) {
    final a = samples[math.max(0, i - 1)], b = samples[math.min(n - 1, i + 1)];
    final t = b - a;
    final len = t.distance;
    return len == 0 ? const Offset(0, 1) : Offset(-t.dy / len, t.dx / len);
  });

  final states = 2 * r + 1;
  const maxJump = 2;
  const smooth = 3.0;
  double unary(int i, int o) {
    final p = samples[i] + normals[i] * (o - r).toDouble();
    return _bilinear(contrast, width, height, p.dx, p.dy) ?? 64;
  }

  var cost = Float64List(states);
  for (var o = 0; o < states; o++) {
    cost[o] = unary(0, o) + .2 * (o - r).abs();
  }
  final from = List.generate(n, (_) => Int16List(states));
  for (var i = 1; i < n; i++) {
    final next = Float64List(states);
    for (var o = 0; o < states; o++) {
      var best = double.infinity;
      var arg = o;
      for (var d = -maxJump; d <= maxJump; d++) {
        final q = o + d;
        if (q < 0 || q >= states) continue;
        final c = cost[q] + smooth * d.abs();
        if (c < best) {
          best = c;
          arg = q;
        }
      }
      next[o] = best + unary(i, o) + .2 * (o - r).abs();
      from[i][o] = arg;
    }
    cost = next;
  }
  var o = 0;
  for (var k = 1; k < states; k++) {
    if (cost[k] < cost[o]) o = k;
  }
  final path = List<Offset>.filled(n, Offset.zero);
  var along = 0.0, before = 0.0;
  for (var i = n - 1; i >= 0; i--) {
    path[i] = samples[i] + normals[i] * (o - r).toDouble();
    along += unary(i, o);
    before += unary(i, r);
    if (i > 0) o = from[i][o];
  }
  along /= n;
  before /= n;
  // The snapped path must run along something clearly darker than its
  // surroundings, and darker than where the rough line was.
  if (along > -minContrast || along > before) return null;
  return simplifyTo(path, maxPoints, epsilon: .5);
}

/// Pixel darkness relative to the local mean (negative = darker), after a
/// light blur: high response on thin dark lines such as cracks.
Float32List _darkRidge(Uint8List gray, int w, int h, int meanRadius) {
  final blurred = _boxBlur(_boxBlur(Float32List.fromList([for (final v in gray) v.toDouble()]), w, h, 1), w, h, 1);
  final mean = _boxBlur(blurred, w, h, meanRadius);
  final out = Float32List(w * h);
  for (var i = 0; i < out.length; i++) {
    out[i] = blurred[i] - mean[i];
  }
  return out;
}

/// Separable box blur of the given radius, clamped at the edges.
Float32List _boxBlur(Float32List src, int w, int h, int radius) {
  final tmp = Float32List(w * h);
  final out = Float32List(w * h);
  final span = 2 * radius + 1;
  for (var y = 0; y < h; y++) {
    var sum = 0.0;
    for (var k = -radius; k <= radius; k++) {
      sum += src[y * w + k.clamp(0, w - 1)];
    }
    for (var x = 0; x < w; x++) {
      tmp[y * w + x] = sum / span;
      sum += src[y * w + (x + radius + 1).clamp(0, w - 1)] - src[y * w + (x - radius).clamp(0, w - 1)];
    }
  }
  for (var x = 0; x < w; x++) {
    var sum = 0.0;
    for (var k = -radius; k <= radius; k++) {
      sum += tmp[k.clamp(0, h - 1) * w + x];
    }
    for (var y = 0; y < h; y++) {
      out[y * w + x] = sum / span;
      sum += tmp[(y + radius + 1).clamp(0, h - 1) * w + x] - tmp[(y - radius).clamp(0, h - 1) * w + x];
    }
  }
  return out;
}

double? _bilinear(Float32List img, int w, int h, double x, double y) {
  // Pixel centres are at +0.5.
  final fx = x - .5, fy = y - .5;
  if (fx < 0 || fy < 0 || fx > w - 1 || fy > h - 1) return null;
  final x0 = fx.floor(), y0 = fy.floor();
  final x1 = math.min(x0 + 1, w - 1), y1 = math.min(y0 + 1, h - 1);
  final tx = fx - x0, ty = fy - y0;
  final a = img[y0 * w + x0], b = img[y0 * w + x1], c = img[y1 * w + x0], d = img[y1 * w + x1];
  return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty;
}

/// Fills [polygon] (pixel coordinates; even-odd rule) into a mask.
BinaryMask polygonMask(List<Offset> polygon, int width, int height) {
  final bits = Uint8List(width * height);
  if (polygon.length < 3) return BinaryMask(width, height, bits);
  final xs = <double>[];
  for (var y = 0; y < height; y++) {
    final cy = y + .5;
    xs.clear();
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i], b = polygon[(i + 1) % polygon.length];
      if ((a.dy <= cy && b.dy > cy) || (b.dy <= cy && a.dy > cy)) {
        xs.add(a.dx + (cy - a.dy) / (b.dy - a.dy) * (b.dx - a.dx));
      }
    }
    xs.sort();
    for (var k = 0; k + 1 < xs.length; k += 2) {
      final x0 = math.max(0, (xs[k] - .5).ceil()), x1 = math.min(width - 1, (xs[k + 1] - .5).floor());
      for (var x = x0; x <= x1; x++) {
        bits[y * width + x] = 1;
      }
    }
  }
  return BinaryMask(width, height, bits);
}

/// Square dilation (r > 0) or erosion (r < 0) by |r| pixels; outside the
/// image counts as background.
BinaryMask morph(BinaryMask m, int r) {
  if (r == 0) return m;
  final w = m.width, h = m.height, k = r.abs(), grow = r > 0;
  final tmp = Uint8List(w * h), out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var v = grow ? 0 : 1;
      for (var d = -k; d <= k; d++) {
        final xx = x + d;
        final b = xx < 0 || xx >= w ? 0 : m.bits[y * w + xx];
        if (grow ? b == 1 : b == 0) {
          v = grow ? 1 : 0;
          break;
        }
      }
      tmp[y * w + x] = v;
    }
  }
  for (var x = 0; x < w; x++) {
    for (var y = 0; y < h; y++) {
      var v = grow ? 0 : 1;
      for (var d = -k; d <= k; d++) {
        final yy = y + d;
        final b = yy < 0 || yy >= h ? 0 : tmp[yy * w + x];
        if (grow ? b == 1 : b == 0) {
          v = grow ? 1 : 0;
          break;
        }
      }
      out[y * w + x] = v;
    }
  }
  return BinaryMask(w, h, out);
}

/// Approximate distance (chamfer 1 / 1.4) from every pixel to [m]'s pixels.
Float32List distanceFrom(BinaryMask m) {
  final w = m.width, h = m.height;
  const big = 1e9;
  final d = Float32List(w * h);
  for (var i = 0; i < d.length; i++) {
    d[i] = m.bits[i] == 1 ? 0 : big;
  }
  double at(int x, int y) => x < 0 || y < 0 || x >= w || y >= h ? big : d[y * w + x];
  double low(double a, double b) => a < b ? a : b;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      var v = d[i];
      v = low(v, at(x - 1, y) + 1);
      v = low(v, at(x, y - 1) + 1);
      v = low(v, at(x - 1, y - 1) + 1.4);
      v = low(v, at(x + 1, y - 1) + 1.4);
      d[i] = v;
    }
  }
  for (var y = h - 1; y >= 0; y--) {
    for (var x = w - 1; x >= 0; x--) {
      final i = y * w + x;
      var v = d[i];
      v = low(v, at(x + 1, y) + 1);
      v = low(v, at(x, y + 1) + 1);
      v = low(v, at(x + 1, y + 1) + 1.4);
      v = low(v, at(x - 1, y + 1) + 1.4);
      d[i] = v;
    }
  }
  return d;
}

/// What makes a damaged area stand out from the sound surface around it,
/// chosen from the damage type the model reported.
enum RefineCue {
  /// Rough, broken surface (spalling, honeycombing, breakage): local texture.
  texture,

  /// Orange-brown corrosion: a rust colour index.
  rust,

  /// Water stains and damp patches: darker than the surface around them.
  stain,

  /// Peeling or blistered coating: colour unlike the sound surface, or rough.
  contrast,
}

/// On-device pixel refinement of a rough damage region. Builds a per-pixel
/// damage score for the [cue] (texture, rust colour, darkness or contrast),
/// splits it with Otsu's threshold for this photo, breaks thin bridges
/// (rebar, wires) with a morphological opening, and keeps the region that
/// overlaps the rough [seed], grown no further than a quarter of the crop.
///
/// The seed only chooses and bounds the region; the damage's appearance is
/// not learned from it, so a sloppy seed that includes sound surface does
/// not leak into the result.
///
/// [rgba] is the crop, row-major RGBA. Returns the outline in crop pixel
/// coordinates, or null when the score does not separate damage from sound
/// surface clearly, or the result does not match the seed (the caller then
/// keeps the seed).
List<Offset>? refineRegionOutline(
  Uint8List rgba,
  int width,
  int height,
  BinaryMask seed, {
  RefineCue cue = RefineCue.texture,
  int maxPoints = 160,
}) {
  if (width < 16 || height < 16 || seed.area < 16) return null;
  final f = math.max(1, (math.max(width, height) / 300).ceil());
  final w = (width / f).ceil(), h = (height / f).ceil(), n = w * h;

  // Block-averaged colour and the seed at working resolution.
  final red = Float32List(n), green = Float32List(n), blue = Float32List(n), lum = Float32List(n);
  final seedBits = Uint8List(n);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var r = 0.0, g = 0.0, b = 0.0;
      var count = 0, inSeed = 0;
      for (var yy = y * f; yy < math.min(height, (y + 1) * f); yy++) {
        for (var xx = x * f; xx < math.min(width, (x + 1) * f); xx++) {
          final j = (yy * width + xx) * 4;
          r += rgba[j];
          g += rgba[j + 1];
          b += rgba[j + 2];
          inSeed += seed.bits[yy * width + xx];
          count++;
        }
      }
      final i = y * w + x;
      red[i] = r / count;
      green[i] = g / count;
      blue[i] = b / count;
      lum[i] = .299 * red[i] + .587 * green[i] + .114 * blue[i];
      seedBits[i] = inSeed * 2 >= count ? 1 : 0;
    }
  }
  final seedLow = BinaryMask(w, h, seedBits);
  final seedArea = seedLow.area;
  if (seedArea < 12) return null;

  Float32List roughness() {
    final mean = _boxBlur(lum, w, h, 2);
    final sq = _boxBlur(Float32List.fromList([for (final v in lum) v * v]), w, h, 2);
    final sd = Float32List(n);
    for (var i = 0; i < n; i++) {
      sd[i] = math.sqrt(math.max(0.0, sq[i] - mean[i] * mean[i]));
    }
    return _boxBlur(sd, w, h, 3);
  }

  final score = switch (cue) {
    RefineCue.texture => roughness(),
    RefineCue.rust => _boxBlur(
      Float32List.fromList([
        for (var i = 0; i < n; i++)
          math.max(0.0, red[i] - green[i]) + math.max(0.0, (red[i] + green[i]) / 2 - blue[i]),
      ]),
      w,
      h,
      2,
    ),
    RefineCue.stain => () {
      final surround = _boxBlur(lum, w, h, math.max(6, (math.max(w, h) * .06).round()));
      return _boxBlur(Float32List.fromList([for (var i = 0; i < n; i++) math.max(0.0, surround[i] - lum[i])]), w, h, 3);
    }(),
    RefineCue.contrast => () {
      // Sound surface colour: well outside the seed.
      final outside = morph(seedLow, 3);
      var r = 0.0, g = 0.0, b = 0.0;
      var count = 0;
      for (var i = 0; i < n; i++) {
        if (outside.bits[i] == 1) continue;
        r += red[i];
        g += green[i];
        b += blue[i];
        count++;
      }
      if (count == 0) return roughness();
      r /= count;
      g /= count;
      b /= count;
      final rough = roughness();
      return _boxBlur(
        Float32List.fromList([
          for (var i = 0; i < n; i++)
            math.sqrt(math.pow(red[i] - r, 2) + math.pow(green[i] - g, 2) + math.pow(blue[i] - b, 2)) + rough[i],
        ]),
        w,
        h,
        2,
      );
    }(),
  };

  final (threshold, separation) = _otsu(score);
  if (separation < .35) return null; // Damage and surface do not differ enough here.
  final above = Uint8List(n);
  for (var i = 0; i < n; i++) {
    if (score[i] > threshold) above[i] = 1;
  }
  // Opening breaks thin bridges (rebar, wires, joints) to other rough areas.
  final opened = morph(morph(BinaryMask(w, h, above), -2), 2);
  final region = selectComponent(opened, seedMask: seedLow, minArea: 8);
  if (region == null) return null;
  var overlap = 0;
  for (var i = 0; i < n; i++) {
    overlap += region.bits[i] & seedBits[i];
  }
  if (overlap < .15 * seedArea) return null;

  // Close small gaps, fill holes, and stay within reach of the seed.
  final closed = fillHoles(morph(morph(region, 2), -2));
  final reach = distanceFrom(seedLow);
  final limit = .25 * math.max(w, h);
  final bounded = Uint8List(n);
  for (var i = 0; i < n; i++) {
    if (closed.bits[i] == 1 && reach[i] <= limit) bounded[i] = 1;
  }
  final result = selectComponent(BinaryMask(w, h, bounded), seedMask: seedLow, minArea: 8);
  if (result == null) return null;
  final area = result.area;
  if (area < .3 * seedArea || area > 4 * seedArea || area > .95 * n) return null;

  final contour = outerContour(fillHoles(result));
  if (contour.length < 3) return null;
  return simplifyTo([for (final p in contour) p * f.toDouble()], maxPoints, closed: true, epsilon: .75 * f);
}

/// Otsu's threshold over [values], and how well it separates them: the
/// between-class share of the total variance (0 = not at all, 1 = fully).
(double, double) _otsu(Float32List values) {
  var lo = double.infinity, hi = double.negativeInfinity;
  for (final v in values) {
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  if (!(hi > lo)) return (hi, 0);
  const bins = 256;
  final hist = List<int>.filled(bins, 0);
  final scale = (bins - 1) / (hi - lo);
  for (final v in values) {
    hist[((v - lo) * scale).floor().clamp(0, bins - 1)]++;
  }
  final total = values.length;
  var sum = 0.0, sumSq = 0.0;
  for (var i = 0; i < bins; i++) {
    sum += i * hist[i];
    sumSq += i * i * hist[i];
  }
  final mean = sum / total;
  final variance = sumSq / total - mean * mean;
  if (variance <= 0) return (hi, 0);
  var sumB = 0.0, weightB = 0, best = 0.0, at = 0;
  for (var t = 0; t < bins; t++) {
    weightB += hist[t];
    if (weightB == 0) continue;
    final weightF = total - weightB;
    if (weightF == 0) break;
    sumB += t * hist[t];
    final mB = sumB / weightB, mF = (sum - sumB) / weightF;
    final between = weightB * weightF * (mB - mF) * (mB - mF) / (total * total.toDouble());
    if (between > best) {
      best = between;
      at = t;
    }
  }
  return (lo + (at + .5) / scale, best / variance);
}
