import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../catalog/rate_card_screen.dart';
import '../../domain/models.dart';
import '../../domain/photos.dart';
import 'processing_screen.dart';

/// Block 01: photos and inspection details. Submitting hands a draft to
/// [ProcessingScreen], which runs blocks 02–05 with a live stepper.
class NewInspectionScreen extends StatefulWidget {
  const NewInspectionScreen({super.key, this.initialSource});
  final ImageSource? initialSource;

  @override
  State<NewInspectionScreen> createState() => _NewInspectionScreenState();
}

class _NewInspectionScreenState extends State<NewInspectionScreen> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _inspector = TextEditingController();
  Weather? _weather;
  DateTime _inspectedAt = DateTime.now();

  /// Indirect costs in percent of the direct cost; all start at 0.
  final Map<AdditionalCost, double> _extras = {for (final c in AdditionalCost.values) c: 0};
  final _picker = ImagePicker();

  final List<Uint8List> _photos = [];
  String? _nameError;
  bool _dragging = false;

  /// Currency the estimate will be priced in; picks the rate card.
  String? _currency;
  final _scroll = ScrollController();

  int get _room => PhotoRules.maxCount - _photos.length;

  @override
  void initState() {
    super.initState();
    if (widget.initialSource != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pick(widget.initialSource!);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _name.dispose();
    _location.dispose();
    _inspector.dispose();
    super.dispose();
  }

  /// Adds photos from any source (camera, gallery, drop), keeping only JPEG or
  /// PNG up to the size limit, and only as many as there is room for.
  void _addPhotos(List<Uint8List> incoming) {
    if (!mounted) return;
    var badType = 0, tooBig = 0, overLimit = 0;
    final accepted = <Uint8List>[];
    for (final b in incoming) {
      if (PhotoRules.mimeOf(b) == null) {
        badType++;
      } else if (b.length > PhotoRules.maxBytes) {
        tooBig++;
      } else if (accepted.length >= _room) {
        overLimit++;
      } else {
        accepted.add(b);
      }
    }
    setState(() => _photos.addAll(accepted));
    String files(int n) => n == 1 ? '1 file' : '$n files';
    final problems = [
      if (badType > 0) '${files(badType)} not JPEG or PNG',
      if (tooBig > 0) '${files(tooBig)} larger than 15 MB',
      if (overLimit > 0) '${files(overLimit)} over the ${PhotoRules.maxCount}-photo limit',
    ];
    if (problems.isNotEmpty) {
      DsToast.show(context, 'Skipped ${problems.join('; ')}', error: true);
    } else if (accepted.length > 1) {
      DsToast.show(context, '${accepted.length} photos added');
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_room == 0) return;
    try {
      // Prepare on the device: bounded size, re-encoded quality.
      final List<XFile> files;
      if (source == ImageSource.camera || _room == 1) {
        final f = await _picker.pickImage(source: source, maxWidth: 2048, maxHeight: 2048, imageQuality: 85);
        files = [?f];
      } else {
        files = await _picker.pickMultiImage(maxWidth: 2048, maxHeight: 2048, imageQuality: 85, limit: _room);
      }
      if (files.isEmpty) return;
      await _readPhotos(files);
    } catch (e) {
      if (!mounted) return;
      final what = source == ImageSource.camera ? 'camera' : 'gallery';
      DsToast.show(context, "Couldn't open the $what", error: true);
    }
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final files = details.files.where((f) => f is! DropItemDirectory).toList();
    if (files.isEmpty) return;
    try {
      await _readPhotos(files);
    } catch (e) {
      if (mounted) DsToast.show(context, 'Could not read dropped photos: $e', error: true);
    }
  }

  Future<void> _readPhotos(List<XFile> files) async {
    final photos = <Uint8List>[];
    var tooLarge = 0;
    var overflow = 0;
    for (final file in files) {
      if (photos.length >= _room) {
        overflow++;
      } else if (await file.length() > PhotoRules.maxBytes) {
        tooLarge++;
      } else {
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        if (PhotoRules.mimeOf(bytes) == null) {
          DsToast.show(context, 'Skipped an unsupported file. Choose JPEG or PNG photos.', error: true);
        } else {
          photos.add(bytes);
        }
      }
    }
    if (!mounted) return;
    _addPhotos(photos);
    if (tooLarge != 0 || overflow != 0) {
      final reasons = [if (tooLarge != 0) '$tooLarge over 15 MB', if (overflow != 0) '$overflow over the photo limit'];
      DsToast.show(context, 'Skipped files: ${reasons.join(', ')}.', error: true);
    }
  }

  void _submit() {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Title is required.');
      return;
    }
    final services = ServicesScope.of(context);
    final draft = InspectionDraft(
      title: _name.text.trim(),
      location: _location.text.trim(),
      inspectorName: _inspector.text.trim(),
      weather: _weather,
      inspectedAt: _inspectedAt,
      currency: _currency ?? services.defaultCurrency,
      additionalCosts: {
        for (final e in _extras.entries)
          if (e.value > 0) e.key: e.value,
      },
      photos: List.unmodifiable(_photos),
    );
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProcessingScreen(draft: draft)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Scaffold(
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.only(left: DsSpace.s2),
          child: Center(
            child: DsIconButton(
              icon: DsIcons.arrowLeft,
              tooltip: 'Back',
              size: DsButtonSize.sm,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        title: const Text('New inspection'),
      ),
      // The whole page accepts drops, so a near miss still lands.
      body: DropTarget(
        enable: true,
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: _onDrop,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(DsSpace.s4),
                children: [
                  Row(
                    children: [
                      const Expanded(child: DsSectionTag('Photos')),
                      DsBadge(
                        '${_photos.length} / ${PhotoRules.maxCount}',
                        tone: _photos.isEmpty ? DsTone.neutral : DsTone.info,
                      ),
                    ],
                  ),
                  const SizedBox(height: DsSpace.s2),
                  _PhotoZone(
                    photos: _photos,
                    dragging: _dragging,
                    locked: false,
                    room: _room,
                    onCamera: () => _pick(ImageSource.camera),
                    onGallery: () => _pick(ImageSource.gallery),
                    onRemove: (i) => setState(() => _photos.removeAt(i)),
                  ),
                  const SizedBox(height: DsSpace.s8),
                  const _SectionHeader(title: 'Inspection details', subtitle: 'Printed at the top of the report.'),
                  const SizedBox(height: DsSpace.s4),
                  DsTextField(
                    label: 'Title',
                    controller: _name,
                    icon: DsIcons.cube,
                    placeholder: 'e.g. Warehouse wall B2, Tank T-01',
                    error: _nameError,
                    onChanged: (_) => _nameError == null ? null : setState(() => _nameError = null),
                  ),
                  const SizedBox(height: DsSpace.s4),
                  DsTextField(
                    label: 'Inspector name',
                    controller: _inspector,
                    icon: DsIcons.user,
                    placeholder: 'Who inspected the object',
                  ),
                  const SizedBox(height: DsSpace.s4),
                  DsTextField(
                    label: 'Location',
                    controller: _location,
                    icon: DsIcons.location,
                    placeholder: 'Site, area, or city',
                  ),
                  const SizedBox(height: DsSpace.s4),
                  DsSelect<Weather?>(
                    label: 'Weather',
                    value: _weather,
                    options: [
                      const DsOption(null, 'Not recorded', icon: DsIcons.cloud),
                      for (final w in Weather.values) DsOption(w, w.label, icon: _weatherIcon(w)),
                    ],
                    onChanged: (w) => setState(() => _weather = w),
                  ),
                  const SizedBox(height: DsSpace.s4),
                  DsDateTimeField(
                    label: 'Date and time',
                    value: _inspectedAt,
                    format: Fmt.date,
                    hint: 'When the inspection took place on site.',
                    onChanged: (d) => setState(() => _inspectedAt = d),
                  ),
                  const SizedBox(height: DsSpace.s8),
                  const _SectionHeader(title: 'Cost', subtitle: 'Used for the repair estimate after review.'),
                  const SizedBox(height: DsSpace.s4),
                  Builder(
                    builder: (context) {
                      final services = ServicesScope.of(context);
                      if (services.currencies.isEmpty) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Create a rate card first: the prices that estimates are calculated with, in your currency.',
                              style: DsText.body,
                            ),
                            const SizedBox(height: DsSpace.s3),
                            DsButton(
                              label: 'Create rate card',
                              icon: DsIcons.coins,
                              onPressed: () async {
                                await Navigator.of(context)
                                    .push(MaterialPageRoute<bool>(builder: (_) => const RateCardScreen()));
                                if (mounted) setState(() {});
                              },
                            ),
                          ],
                        );
                      }
                      return DsSelect<String>(
                        label: 'Currency',
                        value: _currency ?? services.defaultCurrency,
                        hint: 'The estimate uses the rate card for this currency.',
                        options: [
                          for (final code in services.currencies)
                            DsOption(
                              code,
                              Fmt.currencies[code]?.$3 ?? code,
                              flag: Fmt.flags[code],
                              leading: code,
                              caption: Fmt.currencies[code]?.$1,
                            ),
                        ],
                        onChanged: (v) => setState(() => _currency = v),
                      );
                    },
                  ),
                  const SizedBox(height: DsSpace.s5),
                  DsPanel(
                    padding: const EdgeInsets.fromLTRB(DsSpace.s5, DsSpace.s5, DsSpace.s5, DsSpace.s3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Additional costs',
                                    style: DsText.bodyStrong.copyWith(color: context.ds.textStrong),
                                  ),
                                  Text(
                                    'Percent of the direct repair cost',
                                    style: DsText.small.copyWith(
                                      color: context.ds.textSubtle,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DsBadge(
                              'Total ${DsSlider.format(_extras.values.fold(0.0, (a, b) => a + b))}%',
                              tone: _extras.values.any((v) => v > 0) ? DsTone.info : DsTone.neutral,
                            ),
                          ],
                        ),
                        const SizedBox(height: DsSpace.s4),
                        for (final c in AdditionalCost.values)
                          DsSlider(
                            label: c.label,
                            value: _extras[c]!,
                            max: AdditionalCost.maxPercent,
                            onChanged: (v) => setState(() => _extras[c] = v),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DsSpace.s6),
                  const SizedBox(height: DsSpace.s6),
                  DsButton(
                    label: _photos.length > 1 ? 'Start inspection · ${_photos.length} photos' : 'Start inspection',
                    icon: DsIcons.scan,
                    size: DsButtonSize.lg,
                    block: true,
                    onPressed: _photos.isEmpty || ServicesScope.of(context).currencies.isEmpty ? null : _submit,
                  ),
                  const SizedBox(height: DsSpace.s3),
                  Text(
                    'Photos are stored privately. Detection runs on your device when supported; otherwise it uses Gemini in the cloud.',
                    textAlign: TextAlign.center,
                    style: DsText.small.copyWith(
                      fontSize: DsFontSize.xs,
                      color: c.textSubtle,
                      fontWeight: FontWeight.w400,
                    ),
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

/// Drop zone + thumbnail grid. Empty: a large target with the instructions.
/// With photos: a grid with remove buttons, then the add actions.
DsIcons _weatherIcon(Weather w) => switch (w) {
  Weather.sunny => DsIcons.sunny,
  Weather.partlyCloudy => DsIcons.partlyCloudy,
  Weather.cloudy => DsIcons.cloudy,
  Weather.rainy => DsIcons.rainy,
  Weather.thunderstorm => DsIcons.thunderstorm,
  Weather.windy => DsIcons.windy,
  Weather.foggy => DsIcons.foggy,
};

/// Form section heading: plain sentence case, no uppercase tag.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: DsText.h3.copyWith(color: c.textStrong)),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
        ),
      ],
    );
  }
}

class _PhotoZone extends StatelessWidget {
  const _PhotoZone({
    required this.photos,
    required this.dragging,
    required this.locked,
    required this.room,
    required this.onCamera,
    required this.onGallery,
    required this.onRemove,
  });

  final List<Uint8List> photos;
  final bool dragging;
  final bool locked;
  final int room;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final canAdd = !locked && room > 0;
    final platform = Theme.of(context).platform;
    final supportsCamera = kIsWeb || platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final actions = Wrap(
      alignment: WrapAlignment.center,
      spacing: DsSpace.s2,
      runSpacing: DsSpace.s2,
      children: [
        if (supportsCamera)
          DsButton(label: 'Camera', icon: DsIcons.camera, size: DsButtonSize.sm, onPressed: canAdd ? onCamera : null),
        DsButton(
          label: 'Choose photos',
          icon: DsIcons.image,
          size: DsButtonSize.sm,
          variant: supportsCamera ? DsButtonVariant.secondary : DsButtonVariant.primary,
          onPressed: canAdd ? onGallery : null,
        ),
      ],
    );

    return AnimatedContainer(
      duration: DsMotion.base,
      padding: EdgeInsets.all(photos.isEmpty ? 0 : DsSpace.s3),
      decoration: BoxDecoration(
        color: dragging ? c.info.withValues(alpha: .08) : c.surface,
        borderRadius: BorderRadius.circular(DsRadius.xl),
        border: Border.all(color: dragging ? c.info : Colors.transparent, width: 2),
      ),
      child: photos.isEmpty
          ? AspectRatio(
              aspectRatio: 4 / 3,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  DsAvatar(
                    icon: dragging ? DsIcons.upload : DsIcons.image,
                    color: dragging ? c.info : c.bg,
                    foreground: dragging ? Colors.white : c.textStrong,
                    size: 56,
                  ),
                  const SizedBox(height: DsSpace.s3),
                  Text(
                    dragging ? 'Drop to add photos' : 'Drag & drop photos here',
                    style: DsText.bodyStrong.copyWith(color: c.textStrong),
                  ),
                  Text(
                    'Up to ${PhotoRules.maxCount} JPEG or PNG photos of the same object',
                    textAlign: TextAlign.center,
                    style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                  ),
                  const SizedBox(height: DsSpace.s4),
                  actions,
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 140,
                    mainAxisSpacing: DsSpace.s2,
                    crossAxisSpacing: DsSpace.s2,
                  ),
                  itemCount: photos.length,
                  itemBuilder: (context, i) =>
                      _Thumb(bytes: photos[i], index: i, onRemove: locked ? null : () => onRemove(i)),
                ),
                const SizedBox(height: DsSpace.s3),
                Text(
                  dragging
                      ? 'Drop to add photos'
                      : room == 0
                      ? 'Photo limit reached'
                      : 'Drag & drop more photos, or',
                  textAlign: TextAlign.center,
                  style: DsText.small.copyWith(color: dragging ? c.info : c.textSubtle),
                ),
                const SizedBox(height: DsSpace.s2),
                actions,
              ],
            ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.bytes, required this.index, required this.onRemove});
  final Uint8List bytes;
  final int index;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(DsRadius.md),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 300),
          Positioned(
            left: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: DsNeutral.n900.withValues(alpha: .7),
                borderRadius: BorderRadius.circular(DsRadius.pill),
              ),
              child: Text('${index + 1}', style: DsText.mono(size: 11).copyWith(color: Colors.white)),
            ),
          ),
          if (onRemove != null)
            Positioned(
              right: 4,
              top: 4,
              child: DsIconButton(
                icon: DsIcons.close,
                tooltip: 'Remove photo ${index + 1}',
                size: DsButtonSize.sm,
                variant: DsButtonVariant.secondary,
                onPressed: onRemove,
              ),
            ),
        ],
      ),
    );
  }
}
