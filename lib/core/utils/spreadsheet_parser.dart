import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Parsed workbook containing sheet names mapped to 2D string rows.
class ParsedWorkbook {
  const ParsedWorkbook({required this.sheets});

  final Map<String, List<List<String>>> sheets;
}

/// Thrown when a binary OLE2 BIFF8 `.xls` file cannot be parsed directly.
class UnsupportedBinaryXlsException implements Exception {
  const UnsupportedBinaryXlsException([
    this.message =
        '구버전 바이너리 엑셀(.xls) 형식은 직접 읽을 수 없습니다. '
        '엑셀에서 .xlsx 또는 .csv로 저장하거나 스크린샷 OCR로 가져와 주세요.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Parses RFC-4180 CSV text into rows of cell strings.
List<List<String>> parseCsv(String content) =>
    parseDelimitedText(content, delimiter: ',');

/// Parses delimited text (CSV or TSV) stripping an optional UTF-8 BOM.
///
/// When [delimiter] is omitted, tab vs comma is auto-detected from the first
/// few non-empty lines.
List<List<String>> parseDelimitedText(String content, {String? delimiter}) {
  final clean = content.startsWith('\uFEFF') ? content.substring(1) : content;
  if (clean.trim().isEmpty) return const [];

  final sep = delimiter ?? _detectDelimiter(clean);
  final rows = <List<String>>[];
  final currentRow = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < clean.length; i++) {
    final ch = clean[i];
    if (inQuotes) {
      if (ch == '"' && i + 1 < clean.length && clean[i + 1] == '"') {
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
    } else if (ch == sep) {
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

String _detectDelimiter(String text) {
  var tabs = 0;
  var commas = 0;
  var inspected = 0;
  for (final line in const LineSplitter().convert(text)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    tabs += '\t'.allMatches(line).length;
    commas += ','.allMatches(line).length;
    inspected++;
    if (inspected >= 5) break;
  }
  return tabs > commas ? '\t' : ',';
}

/// Automatically detects and parses `.xlsx`, HTML-table `.xls`,
/// SpreadsheetML XML `.xls`, or CSV/TSV text bytes.
ParsedWorkbook parseSpreadsheetAuto(Uint8List bytes, {String? decodedText}) {
  if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    return parseXlsxBytes(bytes);
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0) {
    throw const UnsupportedBinaryXlsException();
  }

  final text = _resolveTextPayload(bytes, decodedText);
  final lower = text.toLowerCase();
  if (lower.contains('<table') && lower.contains('<tr')) {
    return parseHtmlTable(text);
  }
  if (lower.contains('<workbook') ||
      (lower.contains('<row') && lower.contains('<cell'))) {
    return parseSpreadsheetMlXml(text);
  }
  return ParsedWorkbook(sheets: {'Sheet1': parseDelimitedText(text)});
}

String _resolveTextPayload(Uint8List bytes, String? decodedText) {
  if (decodedText != null) {
    return decodedText.startsWith('\uFEFF')
        ? decodedText.substring(1)
        : decodedText;
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _decodeUtf16Le(bytes, 2);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _decodeUtf16Be(bytes, 2);
  }
  final decoded = utf8.decode(bytes, allowMalformed: true);
  return decoded.startsWith('\uFEFF') ? decoded.substring(1) : decoded;
}

String _decodeUtf16Le(Uint8List bytes, int offset) {
  final units = <int>[];
  for (var i = offset; i + 1 < bytes.length; i += 2) {
    units.add(bytes[i] | (bytes[i + 1] << 8));
  }
  return String.fromCharCodes(units);
}

String _decodeUtf16Be(Uint8List bytes, int offset) {
  final units = <int>[];
  for (var i = offset; i + 1 < bytes.length; i += 2) {
    units.add((bytes[i] << 8) | bytes[i + 1]);
  }
  return String.fromCharCodes(units);
}

/// Parses HTML `<table>` exports (commonly saved as `.xls` by Korean card companies).
ParsedWorkbook parseHtmlTable(String html) {
  final tableMatches = RegExp(
    r'<table\b[^>]*>(.*?)</table>',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(html);
  final sheets = <String, List<List<String>>>{};
  var idx = 1;
  for (final tableMatch in tableMatches) {
    final rows = _parseHtmlRows(tableMatch.group(1) ?? '');
    if (rows.isNotEmpty) {
      sheets['Sheet$idx'] = rows;
      idx++;
    }
  }
  if (sheets.isEmpty) {
    final fallbackRows = _parseHtmlRows(html);
    if (fallbackRows.isNotEmpty) {
      sheets['Sheet1'] = fallbackRows;
    }
  }
  return ParsedWorkbook(sheets: sheets);
}

List<List<String>> _parseHtmlRows(String tableBody) {
  final rows = <List<String>>[];
  final rowMatches = RegExp(
    r'<tr\b[^>]*>(.*?)</tr>',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(tableBody);
  final cellRegex = RegExp(
    r'<(td|th)\b([^>]*)>(.*?)</\1>',
    caseSensitive: false,
    dotAll: true,
  );
  final colspanRegex = RegExp(
    r'''colspan\s*=\s*["']?(\d+)["']?''',
    caseSensitive: false,
  );

  for (final rowMatch in rowMatches) {
    final rowHtml = rowMatch.group(1) ?? '';
    final cells = <String>[];
    for (final cellMatch in cellRegex.allMatches(rowHtml)) {
      final attrs = cellMatch.group(2) ?? '';
      final rawInner = cellMatch.group(3) ?? '';
      final text = _stripHtmlToText(rawInner);
      cells.add(text);
      final spanMatch = colspanRegex.firstMatch(attrs);
      final span = int.tryParse(spanMatch?.group(1) ?? '1') ?? 1;
      for (var s = 1; s < span && s < 50; s++) {
        cells.add('');
      }
    }
    if (cells.isNotEmpty) {
      rows.add(cells);
    }
  }
  return rows;
}

String _stripHtmlToText(String html) {
  final withBreaks = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
      .replaceAll(RegExp(r'<[^>]+>', dotAll: true), '');
  return _unescapeXml(withBreaks)
      .replaceAll('&nbsp;', ' ')
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .trim();
}

/// Parses Office 2003 SpreadsheetML XML (`.xls` XML) workbooks.
ParsedWorkbook parseSpreadsheetMlXml(String xml) {
  final wsRegex = RegExp(
    r'<(?:\w+:)?Worksheet\b([^>]*)>(.*?)</(?:\w+:)?Worksheet>',
    caseSensitive: false,
    dotAll: true,
  );
  final sheets = <String, List<List<String>>>{};
  var idx = 1;
  for (final wsMatch in wsRegex.allMatches(xml)) {
    final attrs = wsMatch.group(1) ?? '';
    final body = wsMatch.group(2) ?? '';
    final nameMatch = RegExp(
      r'ss:Name="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(attrs);
    final name = _unescapeXml(nameMatch?.group(1) ?? 'Sheet$idx');
    final rows = _parseSpreadsheetMlRows(body);
    if (rows.isNotEmpty) {
      sheets[name] = rows;
      idx++;
    }
  }
  if (sheets.isEmpty) {
    final rows = _parseSpreadsheetMlRows(xml);
    if (rows.isNotEmpty) {
      sheets['Sheet1'] = rows;
    }
  }
  return ParsedWorkbook(sheets: sheets);
}

List<List<String>> _parseSpreadsheetMlRows(String body) {
  final rows = <List<String>>[];
  final rowRegex = RegExp(
    r'<(?:\w+:)?Row\b[^>]*>(.*?)</(?:\w+:)?Row>',
    caseSensitive: false,
    dotAll: true,
  );
  final cellRegex = RegExp(
    r'<(?:\w+:)?Cell\b([^/>]*)(?:/>|>(.*?)</(?:\w+:)?Cell>)',
    caseSensitive: false,
    dotAll: true,
  );
  final indexRegex = RegExp(r'ss:Index="(\d+)"', caseSensitive: false);
  final mergeAcrossRegex = RegExp(
    r'ss:MergeAcross="(\d+)"',
    caseSensitive: false,
  );
  final dataRegex = RegExp(
    r'<(?:\w+:)?Data\b[^>]*>(.*?)</(?:\w+:)?Data>',
    caseSensitive: false,
    dotAll: true,
  );

  for (final rowMatch in rowRegex.allMatches(body)) {
    final rowXml = rowMatch.group(1) ?? '';
    final cells = <String>[];
    for (final cellMatch in cellRegex.allMatches(rowXml)) {
      final attrs = cellMatch.group(1) ?? '';
      final cellBody = cellMatch.group(2) ?? '';
      final idxMatch = indexRegex.firstMatch(attrs);
      if (idxMatch != null) {
        final target = (int.tryParse(idxMatch.group(1)!) ?? 1) - 1;
        while (cells.length < target && cells.length < 200) {
          cells.add('');
        }
      }
      final dataMatch = dataRegex.firstMatch(cellBody);
      final value = dataMatch != null
          ? _unescapeXml(dataMatch.group(1) ?? '').trim()
          : '';
      cells.add(value);
      final mergeMatch = mergeAcrossRegex.firstMatch(attrs);
      final mergeAcross = int.tryParse(mergeMatch?.group(1) ?? '0') ?? 0;
      for (var m = 0; m < mergeAcross && m < 50; m++) {
        cells.add('');
      }
    }
    if (cells.isNotEmpty) {
      rows.add(cells);
    }
  }
  return rows;
}

/// Pure-Dart `.xlsx` (ZIP + XML) parser supporting multi-sheet workbooks.
ParsedWorkbook parseXlsxBytes(Uint8List bytes) {
  final rawEntries = _readZipEntries(bytes);
  final entries = <String, Uint8List>{
    for (final entry in rawEntries.entries)
      entry.key.replaceFirst(RegExp(r'^/+'), ''): entry.value,
  };
  final sharedStringsXml = entries['xl/sharedStrings.xml'];
  final sharedStrings = sharedStringsXml != null
      ? _parseSharedStrings(utf8.decode(sharedStringsXml, allowMalformed: true))
      : <String>[];

  final sheetEntries =
      entries.entries
          .where(
            (e) =>
                e.key.startsWith('xl/worksheets/sheet') &&
                e.key.endsWith('.xml'),
          )
          .toList()
        ..sort((a, b) => _sheetNumber(a.key).compareTo(_sheetNumber(b.key)));

  final sheets = <String, List<List<String>>>{};
  final sheetNames = _parseSheetNames(entries);

  for (var i = 0; i < sheetEntries.length; i++) {
    final entry = sheetEntries[i];
    final xml = utf8.decode(entry.value, allowMalformed: true);
    final rows = _parseWorksheet(xml, sharedStrings);
    final name = i < sheetNames.length ? sheetNames[i] : 'Sheet${i + 1}';
    sheets[name] = rows;
  }
  return ParsedWorkbook(sheets: sheets);
}

int _sheetNumber(String path) {
  final match = RegExp(r'sheet(\d+)\.xml$').firstMatch(path);
  return int.tryParse(match?.group(1) ?? '') ?? 999999;
}

Map<String, Uint8List> _readZipEntries(Uint8List bytes) {
  var eocdOffset = -1;
  final minOffset = bytes.length > 65557 ? bytes.length - 65557 : 0;
  for (var i = bytes.length - 22; i >= minOffset; i--) {
    if (_u32(bytes, i) == 0x06054b50) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset < 0) return _readZipEntriesLocalFallback(bytes);

  final cdEntries = _u16(bytes, eocdOffset + 10);
  var pos = _u32(bytes, eocdOffset + 16);
  final files = <String, Uint8List>{};

  for (var i = 0; i < cdEntries; i++) {
    if (pos + 46 > bytes.length || _u32(bytes, pos) != 0x02014b50) break;
    final method = _u16(bytes, pos + 10);
    final compSize = _u32(bytes, pos + 20);
    final nameLen = _u16(bytes, pos + 28);
    final extraLen = _u16(bytes, pos + 30);
    final commentLen = _u16(bytes, pos + 32);
    final localOffset = _u32(bytes, pos + 42);

    if (pos + 46 + nameLen > bytes.length) break;
    final name = utf8.decode(
      bytes.sublist(pos + 46, pos + 46 + nameLen),
      allowMalformed: true,
    );
    pos += 46 + nameLen + extraLen + commentLen;

    if (localOffset + 30 > bytes.length ||
        _u32(bytes, localOffset) != 0x04034b50) {
      continue;
    }
    final lhNameLen = _u16(bytes, localOffset + 26);
    final lhExtraLen = _u16(bytes, localOffset + 28);
    final dataStart = localOffset + 30 + lhNameLen + lhExtraLen;
    if (dataStart + compSize > bytes.length) continue;

    final payload = bytes.sublist(dataStart, dataStart + compSize);
    if (method == 0) {
      files[name] = payload;
    } else if (method == 8) {
      files[name] = Uint8List.fromList(ZLibDecoder(raw: true).convert(payload));
    }
  }
  return files;
}

Map<String, Uint8List> _readZipEntriesLocalFallback(Uint8List bytes) {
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
      r'<c\b([^/>]*)(?:/>|>(.*?)</c>)',
      dotAll: true,
    ).allMatches(rowXml);
    for (final cellMatch in cellMatches) {
      final attrs = cellMatch.group(1) ?? '';
      final body = cellMatch.group(2) ?? '';
      final refMatch = RegExp(r'r="([A-Za-z]+)\d+"').firstMatch(attrs);
      final targetIdx = refMatch != null
          ? _colLettersToIndex(refMatch.group(1)!)
          : cells.length;
      while (cells.length < targetIdx) {
        cells.add('');
      }
      final typeMatch = RegExp(r't="([^"]+)"').firstMatch(attrs);
      final cellType = typeMatch?.group(1) ?? '';
      final vMatch = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body);
      final rawVal = vMatch?.group(1) ?? '';
      String value;
      if (cellType == 's') {
        final idx = int.tryParse(rawVal);
        value = idx != null && idx >= 0 && idx < sharedStrings.length
            ? sharedStrings[idx]
            : '';
      } else if (cellType == 'inlineStr') {
        final tMatches = RegExp(
          r'<t\b[^>]*>(.*?)</t>',
          dotAll: true,
        ).allMatches(body);
        value = tMatches.map((m) => _unescapeXml(m.group(1) ?? '')).join();
      } else if (cellType == 'str') {
        value = _unescapeXml(rawVal);
      } else {
        value = _unescapeXml(rawVal);
      }
      if (targetIdx < cells.length) {
        cells[targetIdx] = value;
      } else {
        cells.add(value);
      }
    }
    if (cells.isNotEmpty) rows.add(cells);
  }
  return rows;
}

int _colLettersToIndex(String letters) {
  var index = 0;
  for (final code in letters.toUpperCase().codeUnits) {
    index = index * 26 + (code - 64);
  }
  return index - 1;
}

String _unescapeXml(String s) {
  var out = s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'");
  out = out.replaceAllMapped(RegExp(r'&#x([0-9A-Fa-f]+);'), (m) {
    final code = int.tryParse(m.group(1)!, radix: 16);
    return code != null ? String.fromCharCode(code) : m.group(0)!;
  });
  out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final code = int.tryParse(m.group(1)!);
    return code != null ? String.fromCharCode(code) : m.group(0)!;
  });
  return out;
}
