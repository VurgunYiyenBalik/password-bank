/// RFC 4180 CSV parser (quoted fields, escaped quotes, CRLF/LF, BOM). Blank lines are skipped.
List<List<String>> parseCsv(String text) {
  final input = text.startsWith('﻿') ? text.substring(1) : text;
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var fieldStarted = false;

  void endField() {
    row.add(field.toString());
    field.clear();
    fieldStarted = false;
  }

  void endRow() {
    endField();
    if (!(row.length == 1 && row.first.isEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (inQuotes) {
      if (char == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(char);
      }
      continue;
    }
    if (char == '"' && !fieldStarted) {
      inQuotes = true;
      fieldStarted = true;
    } else if (char == ',') {
      endField();
    } else if (char == '\n' || char == '\r') {
      if (char == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
      endRow();
    } else {
      field.write(char);
      fieldStarted = true;
    }
  }
  if (field.isNotEmpty || row.isNotEmpty || fieldStarted) endRow();
  return rows;
}

final _needsQuotes = RegExp(r'[",\r\n]|^\s|\s$');

String _escape(String value) =>
    _needsQuotes.hasMatch(value) ? '"${value.replaceAll('"', '""')}"' : value;

String stringifyCsv(List<List<String>> rows) =>
    '${rows.map((row) => row.map(_escape).join(',')).join('\r\n')}\r\n';
