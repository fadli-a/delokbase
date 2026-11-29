import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

/// `TextField.onTapOutside` for every field: a tap elsewhere closes the
/// keyboard. Flutter leaves focus alone on touch, and the iOS number pad has
/// no Done key, so the keyboard would otherwise stay up.
void dsDismissKeyboard(PointerDownEvent _) => FocusManager.instance.primaryFocus?.unfocus();

/// `.field` + `.input`: surface-filled field that turns into a strong outline
/// when focused, and red when [error] is set.
class DsTextField extends StatefulWidget {
  const DsTextField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.placeholder,
    this.error,
    this.icon,
    this.suffix,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.obscure = false,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.trailing,
    this.enabled = true,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? placeholder;
  final String? error;
  final DsIcons? icon;
  final String? suffix;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  /// Hides the text (passwords).
  final bool obscure;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  /// Widget at the end of the field, e.g. a show-password button.
  final Widget? trailing;
  final bool enabled;

  @override
  State<DsTextField> createState() => _DsTextFieldState();
}

class _DsTextFieldState extends State<DsTextField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final focused = _focus.hasFocus;
    final hasError = widget.error != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.label,
          style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
        ),
        const SizedBox(height: 6),
        AnimatedContainer(
          duration: DsMotion.base,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4),
          decoration: BoxDecoration(
            color: focused ? c.bg : c.surface,
            borderRadius: BorderRadius.circular(DsRadius.md),
            border: Border.all(width: 1.5, color: hasError ? c.danger : (focused ? c.textStrong : Colors.transparent)),
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                DsIcon(widget.icon!, color: c.textSubtle),
                const SizedBox(width: DsSpace.s2),
              ],
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  onTapOutside: dsDismissKeyboard,
                  keyboardType: widget.keyboardType,
                  inputFormatters: widget.inputFormatters,
                  onChanged: widget.onChanged,
                  obscureText: widget.obscure,
                  enableSuggestions: !widget.obscure,
                  autocorrect: !widget.obscure,
                  autofillHints: widget.autofillHints,
                  textInputAction: widget.textInputAction,
                  onSubmitted: widget.onSubmitted,
                  enabled: widget.enabled,
                  style: DsText.body.copyWith(color: c.textStrong),
                  cursorColor: c.textStrong,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: widget.placeholder,
                    hintStyle: DsText.body.copyWith(color: c.textSubtle),
                  ),
                ),
              ),
              if (widget.suffix != null)
                Text(
                  widget.suffix!,
                  style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textSubtle),
                ),
              ?widget.trailing,
            ],
          ),
        ),
        if (widget.error != null || widget.hint != null) ...[
          const SizedBox(height: 6),
          Text(
            widget.error ?? widget.hint!,
            style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: hasError ? c.danger : c.textSubtle),
          ),
        ],
      ],
    );
  }
}

/// `.switch`: success-green when on, spring knob.
class DsSwitch extends StatelessWidget {
  const DsSwitch({super.key, required this.value, required this.onChanged, required this.label});
  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Semantics(
      toggled: value,
      label: label,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: DsMotion.base,
          width: 46,
          height: 28,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? c.success : DsNeutral.n300,
            borderRadius: BorderRadius.circular(DsRadius.pill),
          ),
          child: AnimatedAlign(
            duration: DsMotion.base,
            curve: DsMotion.easeSpring,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 22,
              height: 22,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: DsShadow.sh1),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.segmented`: sliding indicator over 2–4 equal options.
class DsSegmented<T> extends StatelessWidget {
  const DsSegmented({super.key, required this.options, required this.value, required this.onChanged});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final keys = options.keys.toList();
    final index = keys.indexOf(value);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.pill)),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth.isFinite ? box.maxWidth / keys.length : 120.0;
          return SizedBox(
            height: 36,
            width: w * keys.length,
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: DsMotion.slow,
                  curve: DsMotion.easeOut,
                  left: w * index,
                  width: w,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: c.bg,
                      borderRadius: BorderRadius.circular(DsRadius.pill),
                      boxShadow: DsShadow.sh2,
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final k in keys)
                      Expanded(
                        child: Semantics(
                          selected: k == value,
                          button: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(k),
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: DsMotion.base,
                                style: DsText.body.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: k == value ? c.textStrong : c.textMuted,
                                ),
                                child: Text(options[k]!, maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Percentage slider: label and value on one line, then a 6px track in the
/// brandkit `.steps` style (surface-2 rail, primary fill) with the white,
/// softly shadowed knob of `.switch`.
class DsSlider extends StatelessWidget {
  const DsSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 20,
    this.step = .5,
    this.suffix = '%',
    this.enabled = true,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final double step;
  final String suffix;
  final bool enabled;

  static String format(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
              ),
            ),
            AnimatedContainer(
              duration: DsMotion.base,
              padding: const EdgeInsets.symmetric(horizontal: DsSpace.s2),
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: value > min ? c.primary : c.surface,
                borderRadius: BorderRadius.circular(DsRadius.pill),
              ),
              child: Text(
                '${format(value)}$suffix',
                style: DsText.mono(
                  size: 12,
                  w: FontWeight.w500,
                ).copyWith(color: value > min ? c.onPrimary : c.textSubtle),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 6,
            activeTrackColor: c.primary,
            // Darker than `line`: the slider usually sits on a surface panel.
            inactiveTrackColor: Color.lerp(c.line, c.textSubtle, .3),
            thumbColor: Colors.white,
            overlayColor: c.primary.withValues(alpha: .08),
            thumbShape: const _KnobThumb(),
            trackShape: const RoundedRectSliderTrackShape(),
            showValueIndicator: ShowValueIndicator.never,
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min) / step).round(),
            semanticFormatterCallback: (v) => '${format(v)}$suffix',
            onChanged: enabled ? (v) => onChanged((v / step).round() * step) : null,
          ),
        ),
      ],
    );
  }
}

/// White knob with a hairline ring and sh-1, like the `.switch` knob.
class _KnobThumb extends SliderComponentShape {
  const _KnobThumb();

  static const _radius = 11.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center.translate(0, 1),
      _radius,
      Paint()
        ..color = const Color(0x22000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(center, _radius, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      _radius - .5,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0x14000000),
    );
  }
}

/// Date and time in one field: field-styled trigger that opens the date
/// picker, then the time picker.
class DsDateTimeField extends StatelessWidget {
  const DsDateTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.format,
    this.hint,
    this.enabled = true,
  });

  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// How the chosen moment is shown, e.g. "28 Nov 2026, 14:30".
  final String Function(DateTime) format;
  final String? hint;
  final bool enabled;

  Future<void> _pick(BuildContext context) async {
    final date = await showDatePicker(
      context: context,
      initialDate: value,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(value));
    if (!context.mounted) return;
    final t = time ?? TimeOfDay.fromDateTime(value);
    onChanged(DateTime(date.year, date.month, date.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
        ),
        const SizedBox(height: 6),
        Semantics(
          button: true,
          label: '$label: ${format(value)}',
          excludeSemantics: true,
          child: Material(
            color: c.surface,
            borderRadius: BorderRadius.circular(DsRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(DsRadius.md),
              onTap: enabled ? () => _pick(context) : null,
              child: SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4),
                  child: Opacity(
                    opacity: enabled ? 1 : .5,
                    child: Row(
                      children: [
                        DsIcon(DsIcons.calendar, color: c.textSubtle),
                        const SizedBox(width: DsSpace.s2),
                        Expanded(
                          child: Text(format(value), style: DsText.body.copyWith(color: c.textStrong)),
                        ),
                        DsIcon.sm(DsIcons.clock, color: c.textSubtle),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(
            hint!,
            style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: c.textSubtle),
          ),
        ],
      ],
    );
  }
}
