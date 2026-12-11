import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Parsed workbook containing sheet names mapped to 2D string rows.
class ParsedWorkbook {
  const ParsedWorkbook({required this.sheets});

  final Map<String, List<List<String>>> sheets;
}

/// Parses RFC-4180 CSV text into rows of trimmed cell strings.
List<List<String>> parseCsv(String content) {
  final rows = <List<String>>[];
  final currentRow = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < content.length; i++) {
    final ch = content[i];
    if (inQuotes) {
      if (ch == '"' && i + 1 < content.length && content[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (ch == '"') {
        inQuotes = false;
      } else {
        cell.write(ch);
      }
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      currentRow.add(cell.toString());
      cell.clear();
    } else if (ch == '\r') {
      continue;
    } else if (ch == '\n') {
      currentRow.add(cell.toString());
      rows.add(List<String>.from(currentRow));
      currentRow.clear();
      cell.clear();
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || currentRow.isNotEmpty) {
    currentRow.add(cell.toString());
    rows.add(currentRow);
  }
  return rows;
}

/// Pure-Dart `.xlsx` (ZIP + XML) parser supporting `sample_data` workbooks.
ParsedWorkbook parseXlsxBytes(Uint8List bytes) {
  final entries = _readZipEntries(bytes);
  final sharedStringsXml = entries['xl/sharedStrings.xml'];
  final sharedStrings = sharedStringsXml != null
      ? _parseSharedStrings(utf8.decode(sharedStringsXml, allowMalformed: true))
      : <String>[];

  final sheets = <String, List<List<String>>>{};
  final sheetNames = _parseSheetNames(entries);

  var index = 1;
  for (final entry in entries.entries) {
    if (!entry.key.startsWith('xl/worksheets/sheet') ||
        !entry.key.endsWith('.xml')) {
      continue;
    }
    final xml = utf8.decode(entry.value, allowMalformed: true);
    final rows = _parseWorksheet(xml, sharedStrings);
    final name = index <= sheetNames.length
        ? sheetNames[index - 1]
        : 'Sheet$index';
    sheets[name] = rows;
    index++;
  }
  return ParsedWorkbook(sheets: sheets);
}

Map<String, Uint8List> _readZipEntries(Uint8List bytes) {
  final files = <String, Uint8List>{};
  var offset = 0;
  while (offset + 30 <= bytes.length) {
    final sig = _u32(bytes, offset);
    if (sig != 0x04034b50) break;
    final method = _u16(bytes, offset + 8);
    final compSize = _u32(bytes, offset + 18);
    final nameLen = _u16(bytes, offset + 26);
    final extraLen = _u16(bytes, offset + 28);
    final nameStart = offset + 30;
    final dataStart = nameStart + nameLen + extraLen;
    if (dataStart + compSize > bytes.length) break;

    final name = utf8.decode(bytes.sublist(nameStart, nameStart + nameLen));
    final payload = bytes.sublist(dataStart, dataStart + compSize);
    if (method == 0) {
      files[name] = payload;
    } else if (method == 8) {
      files[name] = Uint8List.fromList(ZLibDecoder(raw: true).convert(payload));
    }
    offset = dataStart + compSize;
  }
  return files;
}

int _u16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);

int _u32(Uint8List b, int o) =>
    b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

List<String> _parseSheetNames(Map<String, Uint8List> entries) {
  final wb = entries['xl/workbook.xml'];
  if (wb == null) return const [];
  final xml = utf8.decode(wb, allowMalformed: true);
  final matches = RegExp(r'<sheet[^>]*name="([^"]+)"').allMatches(xml);
  return matches.map((m) => _unescapeXml(m.group(1) ?? '')).toList();
}

List<String> _parseSharedStrings(String xml) {
  final siMatches = RegExp(
    r'<si\b[^>]*>(.*?)</si>',
    dotAll: true,
  ).allMatches(xml);
  final result = <String>[];
  for (final si in siMatches) {
    final inner = si.group(1) ?? '';
    final tMatches = RegExp(
      r'<t\b[^>]*>(.*?)</t>',
      dotAll: true,
    ).allMatches(inner);
    final text = tMatches.map((m) => _unescapeXml(m.group(1) ?? '')).join();
    result.add(text);
  }
  return result;
}

List<List<String>> _parseWorksheet(String xml, List<String> sharedStrings) {
  final rows = <List<String>>[];
  final rowMatches = RegExp(
    r'<row\b[^>]*>(.*?)</row>',
    dotAll: true,
  ).allMatches(xml);
  for (final rowMatch in rowMatches) {
    final rowXml = rowMatch.group(1) ?? '';
    final cells = <String>[];
    final cellMatches = RegExp(
      r'<c\b([^>]*)>(.*?)</c>',
      dotAll: true,
    ).allMatches(rowXml);
    for (final cellMatch in cellMatches) {
      final attrs = cellMatch.group(1) ?? '';
      final body = cellMatch.group(2) ?? '';
      final typeMatch = RegExp(r't="([^"]+)"').firstMatch(attrs);
      final cellType = typeMatch?.group(1) ?? '';
      final vMatch = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body);
      final rawVal = vMatch?.group(1) ?? '';
      if (cellType == 's') {
        final idx = int.tryParse(rawVal);
        cells.add(
          idx != null && idx >= 0 && idx < sharedStrings.length
              ? sharedStrings[idx]
              : '',
        );
      } else if (cellType == 'inlineStr') {
        final tMatch = RegExp(
          r'<t\b[^>]*>(.*?)</t>',
          dotAll: true,
        ).firstMatch(body);
        cells.add(_unescapeXml(tMatch?.group(1) ?? ''));
      } else {
        cells.add(_unescapeXml(rawVal));
      }
    }
    if (cells.isNotEmpty) rows.add(cells);
  }
  return rows;
}

String _unescapeXml(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'");
