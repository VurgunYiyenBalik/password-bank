/// Timestamps are stored as strict ISO-8601 UTC strings with milliseconds
/// (`2026-11-15T12:00:00.000Z`), so every device writes and compares them identically.
String isoTimestamp(DateTime time) {
  final utc = time.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-${two(utc.day)}T'
      '${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}.'
      '${utc.millisecond.toString().padLeft(3, '0')}Z';
}

final _timestampPattern = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,3}))?Z$',
);

/// Milliseconds since the epoch of a valid timestamp, or null.
int? parseTimestamp(Object? value) {
  if (value is! String) return null;
  final match = _timestampPattern.firstMatch(value);
  if (match == null) return null;
  final [year, month, day, hour, minute, second] = [
    for (var i = 1; i <= 6; i++) int.parse(match.group(i)!),
  ];
  final fraction = match.group(7);
  final millis = fraction == null ? 0 : int.parse(fraction.padRight(3, '0'));
  if (month < 1 || month > 12 || hour > 23 || minute > 59 || second > 59) return null;
  final daysInMonth = DateTime.utc(year, month + 1, 0).day;
  if (day < 1 || day > daysInMonth) return null;
  return DateTime.utc(year, month, day, hour, minute, second, millis).millisecondsSinceEpoch;
}

bool isTimestamp(Object? value) => parseTimestamp(value) != null;

/// Milliseconds of a stored timestamp (0 for anything unreadable).
int timeOf(String timestamp) => parseTimestamp(timestamp) ?? 0;
