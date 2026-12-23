import 'package:JWHelper/features/exam/domain/exam.dart';

class UpcomingExamSelector {
  static List<Exam> select(List<Exam> exams, {int limit = 2}) {
    final now = DateTime.now();
    final upcoming = exams.where((exam) => !_isPast(exam, now)).toList();
    upcoming.sort((a, b) {
      final aTime = _parseSortTime(a.time);
      final bTime = _parseSortTime(b.time);
      if (aTime == null && bTime == null) return 0;
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      return aTime.compareTo(bTime);
    });
    if (upcoming.length <= limit) return upcoming;
    return upcoming.sublist(0, limit);
  }

  static bool _isPast(Exam exam, DateTime now) {
    final examTime = _parseSortTime(exam.time);
    if (examTime == null) return false;
    return examTime.isBefore(now);
  }

  /// Parses common exam time formats (e.g. `2026-06-20 08:30-10:30`,
  /// `2026/6/5 8:30`, ISO-8601, or date-only `2026-06-20`); returns null when unparseable.
  static DateTime? parseExamStartTime(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // 仅对标准 ISO-8601（含 T 分隔符）优先走 DateTime.tryParse；
    // 避免 `2026-06-19 14:30-16:30` 里的 `-16:30` 被误解析为时区偏移。
    if (trimmed.contains('T')) {
      final iso = DateTime.tryParse(trimmed);
      if (iso != null) return iso;
    }

    final dateTimeMatch = RegExp(
      r'(\d{4})[-/](\d{1,2})[-/](\d{1,2}).*?(\d{1,2}):(\d{2})',
    ).firstMatch(trimmed);
    if (dateTimeMatch != null) {
      final year = int.tryParse(dateTimeMatch.group(1)!);
      final month = int.tryParse(dateTimeMatch.group(2)!);
      final day = int.tryParse(dateTimeMatch.group(3)!);
      final hour = int.tryParse(dateTimeMatch.group(4)!);
      final minute = int.tryParse(dateTimeMatch.group(5)!);
      if (year != null &&
          month != null &&
          day != null &&
          hour != null &&
          minute != null) {
        return DateTime(year, month, day, hour, minute);
      }
    }

    final dateOnly =
        RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(trimmed);
    if (dateOnly != null) {
      final year = int.tryParse(dateOnly.group(1)!);
      final month = int.tryParse(dateOnly.group(2)!);
      final day = int.tryParse(dateOnly.group(3)!);
      if (year != null && month != null && day != null) {
        return DateTime(year, month, day);
      }
    }

    return DateTime.tryParse(trimmed.replaceAll('/', '-'));
  }

  /// Parses common periodTime formats; returns null when unparseable.
  static DateTime? _parseSortTime(String raw) => parseExamStartTime(raw);
}
