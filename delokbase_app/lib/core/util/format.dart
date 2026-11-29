/// English number/date formatting without pulling in `intl`. Amounts stay in rupiah.
abstract final class Fmt {
  static String _group(String digits) {
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
      b.write(digits[i]);
    }
    return b.toString();
  }

  /// Puts thousands separators in a run of digits: "1250500" → "1,250,500".
  static String groupThousands(String digits) => _group(digits);

  /// Currencies the app can price in: code → (symbol, decimal places, name).
  /// A currency only appears in the picker when a rate card exists for it.
  /// Map order is the order shown in the currency picker.
  static const currencies = <String, (String, int, String)>{
    'IDR': ('Rp', 0, 'Indonesian rupiah'),
    'USD': (r'$', 2, 'US dollar'),
    'EUR': ('€', 2, 'Euro'),
    'GBP': ('£', 2, 'British pound'),
    'JPY': ('¥', 0, 'Japanese yen'),
    'CNY': ('CN¥', 2, 'Chinese yuan'),
    'SGD': (r'S$', 2, 'Singapore dollar'),
    'MYR': ('RM', 2, 'Malaysian ringgit'),
    'THB': ('฿', 2, 'Thai baht'),
    'PHP': ('₱', 2, 'Philippine peso'),
    'INR': ('₹', 2, 'Indian rupee'),
    'KRW': ('₩', 0, 'South Korean won'),
    'HKD': (r'HK$', 2, 'Hong Kong dollar'),
    'AUD': (r'A$', 2, 'Australian dollar'),
    'CAD': (r'CA$', 2, 'Canadian dollar'),
    'AED': ('AED ', 2, 'UAE dirham'),
  };

  /// Flag shown next to each currency in the picker.
  static const flags = <String, String>{
    'IDR': '🇮🇩',
    'USD': '🇺🇸',
    'EUR': '🇪🇺',
    'GBP': '🇬🇧',
    'JPY': '🇯🇵',
    'CNY': '🇨🇳',
    'SGD': '🇸🇬',
    'MYR': '🇲🇾',
    'THB': '🇹🇭',
    'PHP': '🇵🇭',
    'INR': '🇮🇳',
    'KRW': '🇰🇷',
    'HKD': '🇭🇰',
    'AUD': '🇦🇺',
    'CAD': '🇨🇦',
    'AED': '🇦🇪',
  };

  /// 12500000, IDR → "Rp12,500,000"; 1234.5, USD → "$1,234.50".
  /// Unknown codes fall back to "XYZ 1,234.50". [code] forces "THB 1,234.50"
  /// (used in the PDF, whose fonts may lack symbols like ฿ or ₩).
  static String money(double v, String currency, {bool code = false}) {
    final (sym, decimals, _) = currencies[currency] ?? ('$currency ', 2, currency);
    final symbol = code ? '$currency ' : sym;
    final fixed = v.abs().toStringAsFixed(decimals).split('.');
    final body = _group(fixed[0]) + (decimals > 0 ? '.${fixed[1]}' : '');
    return '${v < 0 ? '−' : ''}$symbol$body';
  }

  /// Shorthand for rupiah.
  static String idr(double v) => money(v, 'IDR');

  /// 1234.5 → "1,234.5".
  static String num(double v, {int digits = 2}) {
    final s = v.toStringAsFixed(digits);
    final parts = s.split('.');
    final whole = _group(parts[0].replaceFirst('-', ''));
    final sign = v < 0 ? '−' : '';
    if (parts.length == 1 || RegExp(r'^0+$').hasMatch(parts[1])) return '$sign$whole';
    return '$sign$whole.${parts[1].replaceFirst(RegExp(r'0+$'), '')}';
  }

  /// Reads an amount typed in either separator style: "1.250.000",
  /// "1,250,000", "1.250,50", "1,250.50", "12,5".
  ///
  /// With [decimals] 0 (rupiah, yen, won) every dot and comma groups
  /// thousands. Otherwise, when both kinds appear the last one is the
  /// decimal point; a separator that appears once is the decimal point
  /// when at most [decimals] digits follow it, and groups thousands when
  /// more do; one that appears more than once groups thousands.
  /// Null when it is not a number.
  static double? parseAmount(String input, {int decimals = 2}) {
    final s = input.trim().replaceAll(RegExp(r'[\s\u00A0_]'), '');
    if (s.isEmpty || !RegExp(r'^[0-9.,]+$').hasMatch(s) || !RegExp(r'[0-9]').hasMatch(s)) return null;
    if (decimals == 0) return double.tryParse(s.replaceAll(RegExp('[.,]'), ''));
    final last = s.lastIndexOf('.') > s.lastIndexOf(',') ? s.lastIndexOf('.') : s.lastIndexOf(',');
    if (last < 0) return double.tryParse(s);
    final mark = s[last];
    final both = s.contains(mark == '.' ? ',' : '.');
    final once = mark.allMatches(s).length == 1;
    final tail = s.length - last - 1;
    final decimalAt = both || (once && tail <= decimals) ? last : -1;
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '.' || ch == ',') {
        if (i == decimalAt) b.write('.');
      } else {
        b.write(ch);
      }
    }
    return double.tryParse(b.toString());
  }

  static String unit(String u) => switch (u) {
    'm2' => 'm²',
    'm' => 'm',
    'unit' => 'unit',
    _ => u,
  };

  static String qty(double v, String unit) => '${num(v)} ${Fmt.unit(unit)}';

  static String percent(double v) => '${(v * 100).round()}%';

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String date(DateTime d) =>
      '${d.day} ${_months[d.month - 1]} ${d.year}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String ago(DateTime d, {DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(d);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes} min ago';
    if (diff.inDays < 1) return '${diff.inHours} h ago';
    if (diff.inDays < 7) return '${diff.inDays} ${diff.inDays == 1 ? 'day' : 'days'} ago';
    return date(d);
  }

  static String duration(Duration d) {
    if (d.inMinutes >= 1) return '${d.inMinutes} min ${d.inSeconds % 60} s';
    return '${d.inSeconds.clamp(1, 59)} s';
  }
}
