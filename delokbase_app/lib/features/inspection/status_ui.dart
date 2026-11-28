import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../domain/models.dart';

extension InspectionStatusUi on InspectionStatus {
  DsTone get tone => switch (this) {
    InspectionStatus.awaitingUpload || InspectionStatus.queued => DsTone.warning,
    InspectionStatus.detecting || InspectionStatus.reportPending => DsTone.info,
    InspectionStatus.reviewReady => DsTone.info,
    InspectionStatus.reported => DsTone.success,
    InspectionStatus.failed => DsTone.danger,
  };

  /// Still moving without the inspector's input.
  bool get live =>
      this == InspectionStatus.awaitingUpload || this == InspectionStatus.queued || this == InspectionStatus.detecting;

  Widget badge() => DsBadge(label, tone: tone, dot: live || this == InspectionStatus.reviewReady);
}

extension SeverityUi on Severity {
  DsTone get tone => switch (this) {
    Severity.minor => DsTone.neutral,
    Severity.moderate => DsTone.warning,
    Severity.severe || Severity.critical => DsTone.danger,
  };

  Widget badge() => DsBadge(label, tone: tone);
}

extension DamageTypeUi on DamageType {
  Color get color => switch (this) {
    DamageType.crack => DsAccent.purple,
    DamageType.spalling => DsAccent.orange,
    DamageType.exposedRebar => DsAccent.red,
    DamageType.corrosion => DsAccent.yellow,
    DamageType.coatingFailure => DsAccent.pink,
    DamageType.delamination => DsAccent.orange,
    DamageType.wear => DsAccent.yellow,
    DamageType.moisture => DsAccent.blue,
    DamageType.decay => DsAccent.green,
    DamageType.breakage => DsAccent.red,
    DamageType.deformation => DsAccent.red,
    DamageType.other => DsNeutral.n500,
  };
}

/// Human label for the runtime id stored with a result.
String engineLabel(String id) => switch (id) {
  'gemini-nano' => 'Gemini Nano · on device',
  'apple-foundation-models' => 'Apple Foundation Models · on device',
  'gemini-cloud' => 'Gemini cloud',
  'catalog' => 'Inspection catalog',
  _ => id,
};
