import 'package:intl/intl.dart';

/// Shared Indian-friendly date (`DD-MM-YYYY`) and currency (`1,39,475`) helpers.

final _dmyRegex = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$');
final _ymdRegex = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})');

/// Formats a [DateTime] as `DD-MM-YYYY` (e.g. `01-04-2019`).
String formatDateDdMmYyyy(DateTime? d) {
  if (d == null) return '';
  final day = d.day.toString().padLeft(2, '0');
  final month = d.month.toString().padLeft(2, '0');
  final year = d.year.toString().padLeft(4, '0');
  return '$day-$month-$year';
}

/// Converts a flexible date value (`2019-04-01`, ISO timestamp, `1-4-2019`, or [DateTime])
/// into `DD-MM-YYYY`. Returns the raw string if unparseable.
String formatDateStrDdMmYyyy(dynamic raw) {
  if (raw == null) return '';
  if (raw is DateTime) return formatDateDdMmYyyy(raw);
  final s = raw.toString().trim();
  if (s.isEmpty) return '';
  final parsed = parseFlexibleDate(s);
  if (parsed == null) return s;
  return formatDateDdMmYyyy(parsed);
}

/// Parses `DD-MM-YYYY`, `DD/MM/YYYY`, `D-M-YYYY`, `YYYY-MM-DD`, or ISO timestamps.
DateTime? parseFlexibleDate(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;

  final dmy = _dmyRegex.firstMatch(s);
  if (dmy != null) {
    final day = int.tryParse(dmy.group(1)!);
    final month = int.tryParse(dmy.group(2)!);
    final year = int.tryParse(dmy.group(3)!);
    if (day != null &&
        month != null &&
        year != null &&
        month >= 1 &&
        month <= 12 &&
        day >= 1 &&
        day <= 31) {
      final candidate = DateTime(year, month, day);
      if (candidate.year == year &&
          candidate.month == month &&
          candidate.day == day) {
        return candidate;
      }
    }
    return null;
  }

  final ymd = _ymdRegex.firstMatch(s.split('T').first);
  if (ymd != null) {
    final year = int.tryParse(ymd.group(1)!);
    final month = int.tryParse(ymd.group(2)!);
    final day = int.tryParse(ymd.group(3)!);
    if (day != null &&
        month != null &&
        year != null &&
        month >= 1 &&
        month <= 12 &&
        day >= 1 &&
        day <= 31) {
      final candidate = DateTime(year, month, day);
      if (candidate.year == year &&
          candidate.month == month &&
          candidate.day == day) {
        return candidate;
      }
    }
    return null;
  }

  return DateTime.tryParse(s);
}

/// Formats a [DateTime] as API wire format `YYYY-MM-DD`.
String toIsoDateString(DateTime d) {
  final year = d.year.toString().padLeft(4, '0');
  final month = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Normalizes a flexible date string (`DD-MM-YYYY` or `YYYY-MM-DD`) to `YYYY-MM-DD`.
String normalizeToIsoDateOrEmpty(String? raw) {
  final parsed = parseFlexibleDate(raw);
  if (parsed == null) return '';
  return toIsoDateString(parsed);
}

/// Adds [months] safely, clamping day to the last day of the target month.
DateTime addMonthsClamped(DateTime d, int months) {
  final totalMonths = (d.month - 1) + months;
  final targetYear = d.year + (totalMonths >= 0 ? totalMonths ~/ 12 : ((totalMonths - 11) ~/ 12));
  final targetMonth = ((totalMonths % 12) + 12) % 12 + 1;
  final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
  final clampedDay = d.day > lastDay ? lastDay : d.day;
  return DateTime(targetYear, targetMonth, clampedDay);
}

/// Computes the inclusive lease end date given [start] and tenure in [months].
/// Example: `01-04-2019` + `105` months -> `31-12-2027`.
DateTime computeInclusiveEndDate(DateTime start, int months) {
  final safeMonths = months < 1 ? 1 : months;
  final nextBoundary = addMonthsClamped(start, safeMonths);
  return DateTime(nextBoundary.year, nextBoundary.month, nextBoundary.day - 1);
}

/// Computes tenure months, extra broken days, and a plain-English label from
/// inclusive start & end dates.
/// Example: `01-04-2019` to `31-12-2027` -> `(months: 105, extraDays: 0, label: '105 months (8 yrs 9 mos)')`.
({int months, int extraDays, String label}) computeTenureSummary(
  DateTime start,
  DateTime inclusiveEnd,
) {
  final startOnly = DateTime(start.year, start.month, start.day);
  final endExclusive = DateTime(
    inclusiveEnd.year,
    inclusiveEnd.month,
    inclusiveEnd.day + 1,
  );
  if (!endExclusive.isAfter(startOnly)) {
    return (months: 0, extraDays: 0, label: 'Invalid date range');
  }

  // Mid-month move-in aligned to month-end expiry (e.g. 18-05-2024 to 31-03-2025)
  int months = 0;
  DateTime cursor = startOnly;
  while (true) {
    final next = addMonthsClamped(startOnly, months + 1);
    if (!next.isAfter(endExclusive)) {
      months += 1;
      cursor = next;
    } else {
      break;
    }
  }
  final extraDays = endExclusive.difference(cursor).inDays;
  final displayMonths = extraDays > 0 ? months + 1 : months;

  final yrs = months ~/ 12;
  final remMos = months % 12;
  final parts = <String>[];
  if (yrs > 0) parts.add('$yrs ${yrs == 1 ? 'yr' : 'yrs'}');
  if (remMos > 0) parts.add('$remMos ${remMos == 1 ? 'mo' : 'mos'}');
  final ymText = parts.isNotEmpty ? ' (${parts.join(' ')})' : '';

  final label = extraDays > 0
      ? '$displayMonths months ($months full ${months == 1 ? 'mo' : 'mos'} + $extraDays ${extraDays == 1 ? 'day' : 'days'})'
      : '$months ${months == 1 ? 'month' : 'months'}$ymText';

  return (months: displayMonths, extraDays: extraDays, label: label);
}

/// Formats a number using Indian comma grouping (e.g. `139475` -> `1,39,475`).
String formatInr(num value, {int decimals = 0}) {
  final pattern = decimals > 0 ? '#,##,##0.${'0' * decimals}' : '#,##,##0';
  return NumberFormat(pattern, 'en_IN').format(value);
}

/// Parses an Indian-formatted currency/number string (strips `₹`, `,`, spaces).
double? tryParseInr(String? raw) {
  if (raw == null) return null;
  final cleaned = raw
      .replaceAll('₹', '')
      .replaceAll(',', '')
      .replaceAll(' ', '')
      .trim();
  if (cleaned.isEmpty) return null;
  return double.tryParse(cleaned);
}

/// Same as [tryParseInr] but returns `0` when empty or invalid.
double parseInrOrZero(String? raw) => tryParseInr(raw) ?? 0;
