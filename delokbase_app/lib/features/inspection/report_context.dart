import '../../core/util/format.dart';
import '../../domain/models.dart';

/// Plain-text snapshot of one inspection for the report chat. The model sees
/// only this, so every answer stays grounded in the open report.
String reportContext(Inspection i) {
  final b = StringBuffer()
    ..writeln('## Details')
    ..writeln('Title: ${i.objectName}')
    ..writeln('Status: ${i.status.label}')
    ..writeln('Location: ${i.location.isEmpty ? 'not recorded' : i.location}')
    ..writeln('Inspected at: ${Fmt.date(i.inspectedAt ?? i.createdAt)}')
    ..writeln('Inspector: ${i.inspectorName.isEmpty ? 'not recorded' : i.inspectorName}')
    ..writeln('Weather: ${i.weather?.label ?? 'not recorded'}')
    ..writeln('Photos: ${i.photoCount}')
    ..writeln('Currency: ${i.currency}');
  if (i.additionalCosts.isNotEmpty) {
    b.writeln(
      'Additional costs: ${i.additionalCosts.entries.map((e) => '${e.key.label} ${Fmt.num(e.value)}%').join(', ')}',
    );
  }

  b.writeln('\n## Findings');
  final findings = i.detection?.findings ?? const <DamageFinding>[];
  if (i.detection == null) {
    b.writeln('Detection has not run yet.');
  } else if (findings.isEmpty) {
    b.writeln('No visible damage was detected.');
  } else {
    for (final f in findings) {
      b.writeln(
        '- Photo ${f.photoIndex + 1}: ${f.type.label}, ${f.severity.label.toLowerCase()} severity'
        '${f.material == null ? '' : ', ${f.material!.label.toLowerCase()}'}'
        '${f.component == null ? '' : ', ${f.component}'}'
        ' (${Fmt.percent(f.confidence)} confidence). ${f.description}',
      );
    }
  }

  b.writeln('\n## Approved damages');
  final r = i.review;
  if (r == null) {
    b.writeln('Not approved yet.');
  } else {
    for (final (k, it) in r.items.indexed) {
      b.writeln(
        '${k + 1}. ${it.label} (${it.type.label}) on ${it.component}, ${it.material.label.toLowerCase()}, '
        '${it.severity.label.toLowerCase()} severity: ${Fmt.qty(it.quantity, it.unit)} '
        '(${it.method == MeasureMethod.photo ? 'measured on photo ${it.photoIndex + 1}' : 'field measurement'})',
      );
    }
    if (r.notes.isNotEmpty) b.writeln('Notes: ${r.notes}');
  }

  b.writeln('\n## Estimate');
  final e = i.estimate;
  if (e == null) {
    b.writeln('No approved estimate yet.');
  } else {
    for (final l in e.lines) {
      b.writeln(
        '- ${l.label}: ${Fmt.qty(l.quantity, l.unit)} × ${Fmt.money(l.unitRate, e.currency)} = ${Fmt.money(l.amount, e.currency)}',
      );
    }
    for (final f in e.fees.entries) {
      b.writeln('- ${f.key}: ${Fmt.money(f.value, e.currency)}');
    }
    b.writeln('Total: ${Fmt.money(e.total, e.currency)} (rate card ${e.rateVersion})');
  }

  b.writeln('\n## Repair and prevention plan');
  final plan = i.plan;
  if (plan == null || r == null) {
    b.writeln('No plan yet.');
  } else {
    if (plan.summary.isNotEmpty) b.writeln(plan.summary);
    for (final p in plan.items) {
      if (p.item >= r.items.length) continue;
      b
        ..writeln('${p.item + 1}. ${r.items[p.item].label}: priority ${p.priority.label.toLowerCase()}')
        ..writeln('Repair: ${p.repair.join(' ')}')
        ..writeln('Prevention: ${p.prevention.join(' ')}');
      if (p.sources.isNotEmpty) b.writeln('Sources: ${p.sources.join('; ')}');
    }
  }

  b.writeln('\n## Report');
  b.writeln(i.status == InspectionStatus.reported ? 'The PDF report is saved.' : 'The PDF report is not saved yet.');
  return b.toString();
}
