import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Draws a synthetic concrete surface with a crack and a spall, so demo mode
/// can be tried on machines without a camera or test photos. PNG-encoded.
Future<Uint8List> renderSamplePhoto({int width = 1200, int height = 900, int seed = 7}) async {
  final rand = Random(seed);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final size = ui.Size(width.toDouble(), height.toDouble());

  canvas.drawRect(ui.Offset.zero & size, ui.Paint()..color = const ui.Color(0xFFB9B4AA));
  // Aggregate speckle.
  final speck = ui.Paint();
  for (var i = 0; i < 9000; i++) {
    final shade = 140 + rand.nextInt(70);
    speck.color = ui.Color.fromARGB(90, shade, shade - 4, shade - 10);
    canvas.drawCircle(ui.Offset(rand.nextDouble() * width, rand.nextDouble() * height), rand.nextDouble() * 2.2, speck);
  }
  // Formwork joint.
  canvas.drawLine(
    ui.Offset(0, height * .72),
    ui.Offset(width.toDouble(), height * .7),
    ui.Paint()
      ..color = const ui.Color(0x55000000)
      ..strokeWidth = 3,
  );
  // Spall with exposed rebar.
  final spall = ui.Path()
    ..moveTo(width * .58, height * .42)
    ..cubicTo(width * .68, height * .36, width * .8, height * .44, width * .78, height * .55)
    ..cubicTo(width * .76, height * .66, width * .62, height * .66, width * .57, height * .58)
    ..close();
  canvas.drawPath(spall, ui.Paint()..color = const ui.Color(0xFF8E877B));
  canvas.drawPath(
    spall,
    ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const ui.Color(0x66000000),
  );
  final rebar = ui.Paint()
    ..color = const ui.Color(0xFF7A4A2A)
    ..strokeWidth = 10
    ..strokeCap = ui.StrokeCap.round;
  canvas.drawLine(ui.Offset(width * .6, height * .5), ui.Offset(width * .76, height * .52), rebar);
  // Crack.
  final crack = ui.Path()..moveTo(width * .08, height * .2);
  var p = ui.Offset(width * .08, height * .2);
  for (var i = 0; i < 26; i++) {
    p = p.translate(width * .018 + rand.nextDouble() * width * .01, (rand.nextDouble() - .35) * height * .03);
    crack.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(
    crack,
    ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeJoin = ui.StrokeJoin.round
      ..color = const ui.Color(0xCC1E1B17),
  );
  // 1 m reference tape so the scale tool has something to snap to.
  final tape = ui.Paint()..color = const ui.Color(0xFFFFC53D);
  canvas.drawRect(ui.Rect.fromLTWH(width * .1, height * .85, width * .3, 18), tape);
  final tick = ui.Paint()
    ..color = const ui.Color(0xFF171717)
    ..strokeWidth = 2;
  for (var i = 0; i <= 10; i++) {
    final x = width * .1 + i * width * .03;
    canvas.drawLine(ui.Offset(x, height * .85), ui.Offset(x, height * .85 + (i % 5 == 0 ? 18 : 9)), tick);
  }

  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
