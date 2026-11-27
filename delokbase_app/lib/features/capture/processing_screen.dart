import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';
import '../../domain/services.dart';
import '../inspection/inspection_screen.dart';
import '../inspection/pipeline.dart';
import 'summary_dialog.dart';

/// Everything the New inspection form collected, handed to [ProcessingScreen].
class InspectionDraft {
  InspectionDraft({
    required this.title,
    required this.location,
    required this.inspectorName,
    required this.weather,
    required this.inspectedAt,
    required this.currency,
    required this.additionalCosts,
    required this.photos,
  }) : requestId = _newRequestId();

  final String title;
  final String location;
  final String inspectorName;
  final Weather? weather;
  final DateTime inspectedAt;
  final String currency;
  final Map<AdditionalCost, double> additionalCosts;
  final List<Uint8List> photos;

  /// One id per draft so a retried submit is idempotent on the server.
  final String requestId;

  static String _newRequestId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

enum _Step {
  submitted('Submitted'),
  uploading('Uploading photos'),
  queued('Queued for detection'),
  detecting('Detecting damage'),
  completed('Completed');

  const _Step(this.label);
  final String label;
}

/// Runs blocks 02–05 for a draft and shows them as an animated vertical
/// stepper. When detection completes it opens the inspection report.
class ProcessingScreen extends StatefulWidget {
  const ProcessingScreen({super.key, required this.draft});
  final InspectionDraft draft;

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> {
  int _active = 0;
  final Map<_Step, DateTime> _doneAt = {};
  final Map<_Step, String> _detail = {};
  _Step? _failedAt;
  String? _error;
  Duration? _retryAfter;
  Timer? _ticker;

  // Resume state: a retry skips what already succeeded.
  String? _inspectionId;
  final Set<int> _uploaded = {};

  InspectionDraft get d => widget.draft;
  bool get _running => _failedAt == null && !_doneAt.containsKey(_Step.completed);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _start(_Step s, [String? detail]) => setState(() {
    _active = s.index;
    if (detail != null) _detail[s] = detail;
  });

  void _done(_Step s) => setState(() {
    _doneAt[s] ??= DateTime.now();
    _active = s.index + 1;
  });

  String _photoCount(int done) => '$done of ${d.photos.length} ${d.photos.length == 1 ? 'photo' : 'photos'}';

  Future<void> _run() async {
    setState(() {
      _failedAt = null;
      _error = null;
    });
    final pipeline = InspectionPipeline(ServicesScope.of(context));
    try {
      if (_inspectionId == null || _uploaded.length < d.photos.length) {
        _inspectionId = await pipeline.beginAndUpload(
          requestId: d.requestId,
          objectName: d.title,
          location: d.location,
          inspectorName: d.inspectorName,
          weather: d.weather,
          inspectedAt: d.inspectedAt,
          additionalCosts: d.additionalCosts,
          photos: d.photos,
          currency: d.currency,
          uploaded: _uploaded,
          onStep: (step) {
            if (step == 2) _start(_Step.submitted);
            if (step == 3) {
              _done(_Step.submitted);
              _start(_Step.uploading, _photoCount(_uploaded.length));
            }
            if (step == 4) _done(_Step.uploading);
          },
          onUploaded: (i) {
            _uploaded.add(i);
            setState(() => _detail[_Step.uploading] = _photoCount(_uploaded.length));
          },
        );
      }
      _done(_Step.submitted);
      _done(_Step.uploading);
      // The server queues detection once the last photo lands.
      _start(_Step.queued);
      _done(_Step.queued);

      _start(_Step.detecting, 'Photo 1 of ${d.photos.length}');
      final detection = await pipeline.detect(
        _inspectionId!,
        photos: d.photos,
        onProgress: (done, total) => setState(
          () => _detail[_Step.detecting] = done < total ? 'Photo ${done + 1} of $total' : 'All $total analyzed',
        ),
      );
      final n = detection.findings.length;
      _detail[_Step.detecting] = n == 0 ? 'No visible damage' : '$n ${n == 1 ? 'finding' : 'findings'}';
      _done(_Step.detecting);
      _done(_Step.completed);

      // Let the last check land, then celebrate with the totals.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      final card = ServicesScope.of(context).rateCardFor(d.currency);
      final action = await showInspectionSummary(
        context,
        title: d.title,
        photos: d.photos.length,
        findings: n,
        preliminary: card.preliminary(detection.findings, additional: d.additionalCosts),
      );
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (action == SummaryAction.home) {
        nav.popUntil((route) => route.isFirst);
      } else {
        unawaited(
          nav.pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => InspectionScreen(inspectionId: _inspectionId!)),
            (route) => route.isFirst,
          ),
        );
      }
    } on RateLimitedException catch (e) {
      _fail('Inspection limit reached.');
      _countdown(e.retryAfter);
    } catch (e) {
      _fail('$e');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _failedAt = _Step.values[_active.clamp(0, _Step.values.length - 1)];
      _error = message;
    });
  }

  void _countdown(Duration d) {
    _ticker?.cancel();
    final until = DateTime.now().add(d);
    setState(() => _retryAfter = d);
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      final left = until.difference(DateTime.now());
      if (!mounted) return t.cancel();
      setState(() => _retryAfter = left.isNegative ? null : left);
      if (left.isNegative) t.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final completed = _doneAt.containsKey(_Step.completed);
    return PopScope(
      canPop: !_running,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: _running ? DsSpace.s4 : null,
          leading: _running
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: DsSpace.s2),
                  child: Center(
                    child: DsIconButton(
                      icon: DsIcons.close,
                      tooltip: 'Close',
                      size: DsButtonSize.sm,
                      onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                    ),
                  ),
                ),
          title: Text(completed ? 'Inspection ready' : 'Processing'),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(DsSpace.s4),
                children: [
                  Text(d.title, style: DsText.h3.copyWith(color: c.textStrong)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      '${d.photos.length} ${d.photos.length == 1 ? 'photo' : 'photos'}',
                      if (d.location.isNotEmpty) d.location,
                      d.currency,
                    ].join(' · '),
                    style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                  ),
                  const SizedBox(height: DsSpace.s4),
                  SizedBox(
                    height: 56,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: d.photos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: DsSpace.s2),
                      itemBuilder: (_, i) => ClipRRect(
                        borderRadius: BorderRadius.circular(DsRadius.sm),
                        child: Image.memory(d.photos[i], width: 56, height: 56, fit: BoxFit.cover, cacheWidth: 120),
                      ),
                    ),
                  ),
                  const SizedBox(height: DsSpace.s5),
                  DsCard(
                    padding: const EdgeInsets.symmetric(horizontal: DsSpace.s5, vertical: DsSpace.s2),
                    child: Column(
                      children: [
                        for (final s in _Step.values)
                          _StepRow(
                            label: s.label,
                            detail: _detail[s],
                            state: _failedAt == s
                                ? _NodeState.failed
                                : _doneAt.containsKey(s)
                                ? _NodeState.done
                                : s.index == _active
                                ? (_failedAt == null ? _NodeState.active : _NodeState.pending)
                                : _NodeState.pending,
                            time: _doneAt[s],
                            first: s == _Step.values.first,
                            last: s == _Step.values.last,
                            lineDone: _doneAt.containsKey(s),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DsSpace.s4),
                  if (_error != null) ...[
                    Container(
                      padding: const EdgeInsets.all(DsSpace.s3),
                      decoration: BoxDecoration(
                        color: c.danger.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(DsRadius.md),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DsIcon(DsIcons.alert, color: c.danger),
                          const SizedBox(width: DsSpace.s2),
                          Expanded(
                            child: Text(
                              _retryAfter != null ? '$_error Try again in ${Fmt.duration(_retryAfter!)}.' : _error!,
                              style: DsText.small.copyWith(color: c.danger),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DsSpace.s4),
                    DsButton(
                      label: 'Try again',
                      icon: DsIcons.refresh,
                      size: DsButtonSize.lg,
                      block: true,
                      onPressed: _retryAfter != null ? null : _run,
                    ),
                    const SizedBox(height: DsSpace.s2),
                    DsButton(
                      label: 'Back to home',
                      variant: DsButtonVariant.ghost,
                      block: true,
                      onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                    ),
                  ] else
                    Text(
                      completed
                          ? 'Inspection ready.'
                          : 'Keep this screen open. You will see a summary when detection is done.',
                      textAlign: TextAlign.center,
                      style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _NodeState { pending, active, done, failed }

/// One stepper row: node and connector on the left, label, detail and time
/// on the right, hairline between rows.
class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.detail,
    required this.state,
    required this.time,
    required this.first,
    required this.last,
    required this.lineDone,
  });

  final String label;
  final String? detail;
  final _NodeState state;
  final DateTime? time;
  final bool first;
  final bool last;

  /// Whether the connector below this node is filled (this step is done).
  final bool lineDone;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final on = state != _NodeState.pending;
    final color = switch (state) {
      _NodeState.failed => c.danger,
      _NodeState.pending => c.textSubtle.withValues(alpha: .6),
      _ => c.info,
    };
    final rail = Color.lerp(c.line, c.textSubtle, .3)!;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                // Connector from the row above, then the node, then below.
                Container(width: 3, height: 18, color: first ? Colors.transparent : (on ? c.info : rail)),
                _Node(state: state, color: color),
                Expanded(
                  child: AnimatedContainer(
                    duration: DsMotion.slow,
                    curve: DsMotion.easeOut,
                    width: 3,
                    color: last ? Colors.transparent : (lineDone ? c.info : rail),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DsSpace.s3),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: DsSpace.s4),
              decoration: BoxDecoration(
                border: last ? null : Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: DsMotion.base,
                          style: DsText.bodyLg.copyWith(
                            fontWeight: FontWeight.w600,
                            color: on ? color : c.textSubtle.withValues(alpha: .7),
                          ),
                          child: Text(label),
                        ),
                        if (detail != null && state != _NodeState.pending)
                          Text(
                            detail!,
                            style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                          ),
                      ],
                    ),
                  ),
                  if (time != null)
                    Text(
                      Fmt.date(time!),
                      style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stepper node: hollow ring (pending), filled node with a centred spinner
/// (active), filled check
/// that pops in with the brandkit spring (done), red cross (failed).
class _Node extends StatelessWidget {
  const _Node({required this.state, required this.color});
  final _NodeState state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const size = 26.0;
    final filled = state == _NodeState.done || state == _NodeState.failed;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Hollow ring while pending.
          AnimatedOpacity(
            duration: DsMotion.base,
            opacity: state == _NodeState.pending ? 1 : 0,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.ds.bg,
                border: Border.all(color: color, width: 2.5),
              ),
            ),
          ),
          // Active: filled blue node with a small light spinner in its centre.
          if (state == _NodeState.active)
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              alignment: Alignment.center,
              child: SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  strokeCap: StrokeCap.round,
                  color: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: .35),
                ),
              ),
            ),
          // Filled check / cross pops in.
          AnimatedScale(
            duration: DsMotion.slow,
            curve: DsMotion.easeSpring,
            scale: filled ? 1 : 0,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              alignment: Alignment.center,
              child: DsIcon(
                state == _NodeState.failed ? DsIcons.close : DsIcons.check,
                color: Colors.white,
                size: 16,
                strokeWidth: 2.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
