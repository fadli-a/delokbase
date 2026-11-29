import 'package:flutter/services.dart';

import 'format.dart';

/// Groups thousands while an amount is typed: "1250500.75" shows as
/// "1,250,500.75".
///
/// A dot starts the decimals (none when [decimals] is 0) and the field puts
/// the commas in, so typed commas are skipped. Pasted text is read in either
/// separator style with [Fmt.parseAmount], so "1.250,50" becomes "1,250.5".
class AmountInputFormatter extends TextInputFormatter {
  const AmountInputFormatter({this.decimals = 2});

  /// Decimal places the amount may have: 0 for rupiah, yen and won.
  final int decimals;

  /// Digits before the decimal point; larger amounts are not rates.
  static const maxWholeDigits = 13;

  /// The keyboard that suits an amount with [decimals] places.
  static TextInputType keyboard(int decimals) =>
      decimals == 0 ? TextInputType.number : const TextInputType.numberWithOptions(decimal: true);

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final before = oldValue.text;
    var after = newValue.text;
    var cursor = newValue.selection.end.clamp(0, after.length);

    // What the edit replaced: before[start, before.length - end) became
    // after[start, after.length - end).
    var start = 0;
    while (start < before.length && start < after.length && before[start] == after[start]) {
      start++;
    }
    var end = 0;
    while (end < before.length - start &&
        end < after.length - start &&
        before[before.length - 1 - end] == after[after.length - 1 - end]) {
      end++;
    }
    final inserted = after.substring(start, after.length - end);
    final removed = before.substring(start, before.length - end);

    if (inserted.length > 1) {
      // Pasted: read the whole amount, whichever separators it uses.
      final v = Fmt.parseAmount(after, decimals: decimals);
      if (v == null) return oldValue;
      final text = Fmt.num(v, digits: decimals);
      return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    }

    // Backspace over a comma deletes the digit before it.
    if (inserted.isEmpty && removed == ',' && start > 0 && oldValue.selection.end == start + 1) {
      after = after.substring(0, start - 1) + after.substring(start);
      cursor = start - 1;
    }

    final whole = StringBuffer();
    final fraction = StringBuffer();
    var dot = false;
    var right = 0; // digits and dot kept to the right of the cursor
    for (var i = 0; i < after.length; i++) {
      final ch = after[i];
      if (ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39) {
        if (!dot) {
          whole.write(ch);
        } else if (fraction.length < decimals) {
          fraction.write(ch);
        } else {
          return oldValue; // one decimal too many
        }
      } else if (ch == '.' && decimals > 0 && !dot) {
        dot = true;
      } else {
        continue; // commas, a second dot, anything else
      }
      if (i >= cursor) right++;
    }

    var digits = whole.toString().replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (digits.length > maxWholeDigits) return oldValue;
    if (digits.isEmpty && dot) digits = '0';
    final text = digits.isEmpty ? '' : '${Fmt.groupThousands(digits)}${dot ? '.$fraction' : ''}';

    // Keep as many digits to the right of the cursor as before.
    var offset = text.length;
    var seen = 0;
    while (offset > 0 && seen < right) {
      offset--;
      if (text[offset] != ',') seen++;
    }
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset));
  }
}
