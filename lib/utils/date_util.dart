import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class DateUtil {
  /// UI display based on locale
  static String formatForUser(
    BuildContext context,
    DateTime? date,
  ) {
    if (date == null) return '—';

    final locale = Localizations.localeOf(context).toString();
    return DateFormat.yMd(locale).format(date);
  }

  /// Parse API yyyy-MM-dd → DateTime
  static DateTime? parseApi(String? ymd) {
    if (ymd == null || ymd.isEmpty) return null;
    final p = ymd.split('-');
    if (p.length != 3) return null;

    return DateTime(
      int.parse(p[0]),
      int.parse(p[1]),
      int.parse(p[2]),
    );
  }

  /// Convert DateTime → API yyyy-MM-dd
  static String toApi(DateTime d) {
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }
}
