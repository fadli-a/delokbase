import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/design/logo.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';

/// Block 09: builds the report on the device from what the inspector
/// approved: annotated photos, the approved damages with their quantities,
/// the server's estimate, and the AI repair and prevention plan.
Future<Uint8List> buildInspectionPdf(Inspection i, {List<Uint8List> photos = const []}) async {
  pw.ThemeData theme;
  try {
    theme = pw.ThemeData.withFont(
      base: await PdfGoogleFonts.interRegular(),
      bold: await PdfGoogleFonts.interSemiBold(),
    );
  } catch (_) {
    // Offline: built-in Helvetica. Keep text to Latin-1 below.
    theme = pw.ThemeData.base();
  }

  pw.MemoryImage? logo;
  try {
    final data = await rootBundle.load(DsLogoMark.asset);
    logo = pw.MemoryImage(data.buffer.asUint8List());
  } catch (_) {
    // Tests without asset bundle fall back to the accent mark below.
  }

  const ink = PdfColor.fromInt(0xFF121212);
  const muted = PdfColor.fromInt(0xFF8A8884);
  const line = PdfColor.fromInt(0xFFE7E4DD);
  const surface = PdfColor.fromInt(0xFFF6F4EF);
  const accent = PdfColor.fromInt(0xFF4AA3FF);

  // Section headings: plain sentence case, like the app's labels.
  pw.Widget tag(String t) => pw.Text(
    t,
    style: pw.TextStyle(fontSize: 10, color: ink, fontWeight: pw.FontWeight.bold),
  );

  pw.Widget kv(String k, String v) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 5),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: line)),
    ),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(k, style: const pw.TextStyle(fontSize: 9, color: muted)),
        ),
        pw.Text(
          v,
          style: pw.TextStyle(fontSize: 9, color: ink, fontWeight: pw.FontWeight.bold),
        ),
      ],
    ),
  );

  final firstPhoto = i.review?.items.firstOrNull?.photoIndex ?? 0;
  final lead = firstPhoto < photos.length ? firstPhoto : 0;

  final doc = pw.Document(title: 'Inspection report ${i.objectName}', author: 'Delokbase', creator: 'Delokbase');
  final r = i.review;
  final e = i.estimate;

  doc.addPage(
    pw.MultiPage(
      theme: theme,
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      header: (ctx) => pw.Row(
        children: [
          if (logo != null)
            pw.Image(logo, width: 16, height: 16)
          else
            pw.Container(
              width: 14,
              height: 14,
              decoration: pw.BoxDecoration(color: accent, borderRadius: pw.BorderRadius.circular(4)),
            ),
          pw.SizedBox(width: 6),
          pw.Text(
            'Delokbase',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: ink),
          ),
          pw.Spacer(),
          pw.Text('Inspection ${i.id}', style: const pw.TextStyle(fontSize: 8, color: muted)),
        ],
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: muted),
        ),
      ),
      build: (ctx) => [
        pw.SizedBox(height: 16),
        tag('Inspection report'),
        pw.SizedBox(height: 4),
        pw.Text(
          i.objectName,
          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: ink),
        ),
        pw.Text(
          [if (i.location.isNotEmpty) i.location, Fmt.date(i.inspectedAt ?? i.createdAt)].join(' | '),
          style: const pw.TextStyle(fontSize: 10, color: muted),
        ),
        if (i.inspectorName.isNotEmpty || i.weather != null)
          pw.Text(
            [
              if (i.inspectorName.isNotEmpty) 'Inspector: ${i.inspectorName}',
              if (i.weather != null) 'Weather: ${i.weather!.label}',
            ].join(' | '),
            style: const pw.TextStyle(fontSize: 10, color: muted),
          ),
        pw.SizedBox(height: 14),
        // The measured photo leads; the rest follow in a captioned grid.
        if (photos.isNotEmpty)
          pw.ClipRRect(
            horizontalRadius: 10,
            verticalRadius: 10,
            child: pw.Image(pw.MemoryImage(photos[lead]), height: 260, fit: pw.BoxFit.cover),
          ),
        if (photos.length > 1) ...[
          pw.SizedBox(height: 4),
          pw.Text('Photo ${lead + 1} of ${photos.length}', style: const pw.TextStyle(fontSize: 7, color: muted)),
          pw.SizedBox(height: 8),
          pw.Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var n = 0; n < photos.length; n++)
                if (n != lead)
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.ClipRRect(
                        horizontalRadius: 6,
                        verticalRadius: 6,
                        child: pw.Image(pw.MemoryImage(photos[n]), width: 160, height: 110, fit: pw.BoxFit.cover),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text('Photo ${n + 1}', style: const pw.TextStyle(fontSize: 7, color: muted)),
                    ],
                  ),
            ],
          ),
        ],
        pw.SizedBox(height: 18),

        tag('Detected findings'),
        pw.SizedBox(height: 6),
        if (i.detection == null || i.detection!.findings.isEmpty)
          pw.Text('No automated findings.', style: const pw.TextStyle(fontSize: 10))
        else
          pw.TableHelper.fromTextArray(
            headers: ['Photo', 'Type', 'Material', 'Element', 'Severity', 'Confidence', 'Description'],
            data: [
              for (final f in i.detection!.findings)
                [
                  '${f.photoIndex + 1}',
                  f.type.label,
                  f.material?.label ?? '-',
                  f.component ?? '-',
                  f.severity.label,
                  Fmt.percent(f.confidence),
                  f.description,
                ],
            ],
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: ink),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerDecoration: const pw.BoxDecoration(color: surface),
            border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: line)),
            columnWidths: {0: const pw.FixedColumnWidth(30), 6: const pw.FlexColumnWidth(3)},
          ),
        if (i.detection != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text('Model: ${i.detection!.engine}', style: const pw.TextStyle(fontSize: 7, color: muted)),
          ),
        pw.SizedBox(height: 18),

        if (r == null && e != null && e.lines.isEmpty && i.detection?.findings.isEmpty == true)
          pw.Text('Inspector confirmed no visible damage.', style: const pw.TextStyle(fontSize: 10)),
        if (r != null) ...[
          tag('Approved damages'),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Damage', 'Element', 'Material', 'Severity', 'Quantity', 'Measured'],
            data: [
              for (final (k, it) in r.items.indexed)
                [
                  '${k + 1}',
                  it.label == it.type.label ? it.label : '${it.label} (${it.type.label})',
                  it.component,
                  it.material.label,
                  it.severity.label,
                  Fmt.qty(it.quantity, it.unit),
                  it.method == MeasureMethod.photo ? 'Photo ${it.photoIndex + 1}' : 'Field',
                ],
            ],
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: ink),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerDecoration: const pw.BoxDecoration(color: surface),
            border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: line)),
            columnWidths: {0: const pw.FixedColumnWidth(18), 1: const pw.FlexColumnWidth(2.4)},
          ),
          if (r.scales.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Text(
                'Photo scales: ${r.scales.map((s) => 'photo ${s.photoIndex + 1}, ${Fmt.num(s.lengthM)} m reference').join('; ')}',
                style: const pw.TextStyle(fontSize: 7, color: muted),
              ),
            ),
          if (r.notes.isNotEmpty) ...[pw.SizedBox(height: 6), kv('Notes', r.notes)],
          pw.SizedBox(height: 18),
        ],

        if (e != null) ...[
          tag(e.lines.isEmpty ? 'Repair cost' : 'Cost estimate in ${e.currency} (rate card ${e.rateVersion})'),
          pw.SizedBox(height: 6),
          for (final l in e.lines)
            kv(
              l.label,
              '${Fmt.qty(l.quantity, l.unit)} x ${Fmt.money(l.unitRate, e.currency, code: true)} = ${Fmt.money(l.amount, e.currency, code: true)}',
            ),
          kv('Subtotal', Fmt.money(e.subtotal, e.currency, code: true)),
          for (final f in e.fees.entries) kv(f.key, Fmt.money(f.value, e.currency, code: true)),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(color: surface, borderRadius: pw.BorderRadius.circular(10)),
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text('Estimated total', style: const pw.TextStyle(fontSize: 10, color: muted)),
                ),
                pw.Text(
                  Fmt.money(e.total, e.currency, code: true),
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: ink),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 18),
        ],

        if (r != null && i.plan != null) ...[
          tag('Repair and prevention plan'),
          pw.SizedBox(height: 6),
          if (i.plan!.summary.isNotEmpty) ...[
            pw.Text(i.plan!.summary, style: const pw.TextStyle(fontSize: 9, lineSpacing: 2)),
            pw.SizedBox(height: 8),
          ],
          for (final p in i.plan!.items)
            if (p.item < r.items.length)
              pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 8),
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(color: surface, borderRadius: pw.BorderRadius.circular(8)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            '${p.item + 1}. ${r.items[p.item].label} | ${r.items[p.item].component}',
                            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: ink),
                          ),
                        ),
                        pw.Text('Priority: ${p.priority.label}', style: const pw.TextStyle(fontSize: 8, color: muted)),
                      ],
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text('Repair', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: ink)),
                    for (final (n, step) in p.repair.indexed)
                      pw.Text('${n + 1}. $step', style: const pw.TextStyle(fontSize: 8, lineSpacing: 1.5)),
                    if (p.prevention.isNotEmpty) ...[
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Prevention',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: ink),
                      ),
                      for (final step in p.prevention)
                        pw.Text('- $step', style: const pw.TextStyle(fontSize: 8, lineSpacing: 1.5)),
                    ],
                    if (p.sources.isNotEmpty) ...[
                      pw.SizedBox(height: 4),
                      pw.Text('Sources: ${p.sources.join('; ')}', style: const pw.TextStyle(fontSize: 7, color: muted)),
                    ],
                  ],
                ),
              ),
          pw.Text(
            'Plan written by ${i.plan!.engine}. AI-written advice; a qualified engineer must check it before work starts.',
            style: const pw.TextStyle(fontSize: 7, color: muted),
          ),
        ],
        pw.SizedBox(height: 24),
        pw.Text(
          'Automated detection and estimates must be verified by an authorized inspector.',
          style: const pw.TextStyle(fontSize: 7, color: muted),
        ),
      ],
    ),
  );
  return doc.save();
}
