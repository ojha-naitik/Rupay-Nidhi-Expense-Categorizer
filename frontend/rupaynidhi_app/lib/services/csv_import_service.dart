import 'dart:convert';

class CsvInspection {
  final List<String> headers;
  final List<List<String>> previewRows;
  final List<List<String>> allRows;
  final Map<String, int?> detectedMapping;
  final int headerRowIndex;

  const CsvInspection({
    required this.headers,
    required this.previewRows,
    required this.allRows,
    required this.detectedMapping,
    required this.headerRowIndex,
  });
}

class CsvImportService {
  static const List<String> fields = [
    'date',
    'description',
    'debit',
    'credit',
    'amount',
    'type',
  ];

  CsvInspection inspect(List<int> bytes) {
    final content = _decode(bytes);
    if (content.trim().isEmpty) {
      throw const FormatException('The CSV file is empty.');
    }

    // Try each delimiter. A recognised header wins, then consistent columns.
    var rows = <List<String>>[];
    var best = -1;
    for (final delimiter in [',', ';', '\t', '|']) {
      final parsed = _parseRows(content, delimiter);
      if (parsed.isEmpty) continue;
      final header = _findHeaderRow(parsed);
      final widths = <int, int>{};
      for (final row in parsed) {
        if (row.length > 1) widths[row.length] = (widths[row.length] ?? 0) + 1;
      }
      final consistent = widths.values.fold(0, (a, b) => a > b ? a : b);
      final score =
          (header < 0 ? 0 : _headerScore(parsed[header]) * 100000) + consistent;
      if (score > best) {
        best = score;
        rows = parsed;
      }
    }
    if (rows.isEmpty) {
      throw const FormatException('No rows found in this file.');
    }

    final headerIndex = _findHeaderRow(rows);
    final data = rows.sublist(headerIndex + 1); // -1 keeps every row
    var width = headerIndex < 0 ? 0 : rows[headerIndex].length;
    if (headerIndex < 0) {
      for (final row in data) {
        if (row.length > width) width = row.length;
      }
    }
    final headers = List.generate(width, (i) {
      final value = headerIndex < 0 ? '' : rows[headerIndex][i];
      return value.isEmpty ? 'Column ${i + 1}' : value;
    });

    final mapping = headerIndex < 0
        ? _guessMapping(data, width)
        : _detectMapping(headers);
    // A column headed "Debit/Credit" or "Dr/Cr" may hold the amounts.
    final type = mapping['type'];
    if (type != null &&
        mapping['amount'] == null &&
        mapping['debit'] == null &&
        mapping['credit'] == null &&
        data.any((r) => type < r.length && _parseAmount(r[type]) != null)) {
      mapping['amount'] = type;
      mapping['type'] = null;
    }

    return CsvInspection(
      headers: headers,
      previewRows: data.take(8).toList(),
      allRows: data,
      detectedMapping: mapping,
      headerRowIndex: headerIndex,
    );
  }

  String _decode(List<int> bytes) {
    bool starts(List<int> magic) =>
        bytes.length >= magic.length &&
        List.generate(
          magic.length,
          (i) => bytes[i] == magic[i],
        ).every((x) => x);

    if (starts([0x50, 0x4B]) ||
        starts([0xD0, 0xCF]) ||
        starts([0x25, 0x50, 0x44, 0x46])) {
      throw const FormatException(
        'This is an Excel or PDF file. Save it as CSV first.',
      );
    }
    // UTF-16, which Excel writes for "Unicode text".
    if (starts([0xFF, 0xFE]) || starts([0xFE, 0xFF])) {
      final little = bytes[0] == 0xFF;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          little
              ? bytes[i] | (bytes[i + 1] << 8)
              : (bytes[i] << 8) | bytes[i + 1],
      ]);
    }
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    return text.replaceFirst('\uFEFF', '');
  }

  /// Handles \r\n, \n and \r, quoted cells, and stray quotes inside text.
  List<List<String>> _parseRows(String content, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;

    void endCell() {
      row.add(cell.toString().trim());
      cell.clear();
    }

    void endRow() {
      endCell();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = [];
    }

    for (var i = 0; i < content.length; i++) {
      final c = content[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < content.length && content[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && cell.toString().trim().isEmpty) {
        cell.clear();
        quoted = true;
      } else if (c == delimiter) {
        endCell();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < content.length && content[i + 1] == '\n') i++;
        endRow();
      } else {
        cell.write(c);
      }
    }
    endRow();
    return rows;
  }

  // Aliases are in order of preference.
  static const Map<String, List<String>> _aliases = {
    'date': [
      'transactiondate',
      'txndate',
      'transdate',
      'date',
      'postingdate',
      'postdate',
      'valuedate',
      'valuedt',
    ],
    'description': [
      'narration',
      'description',
      'transactiondescription',
      'transactionremarks',
      'particulars',
      'transactiondetails',
      'details',
      'remarks',
      'merchant',
      'merchantname',
      'payee',
    ],
    'debit': [
      'debit',
      'debitamount',
      'debitamt',
      'withdrawal',
      'withdrawals',
      'withdrawalamount',
      'withdrawalamt',
      'withdrawalamtdr',
      'dr',
      'dramount',
      'moneyout',
      'paidout',
      'amountdebited',
    ],
    'credit': [
      'credit',
      'creditamount',
      'creditamt',
      'deposit',
      'deposits',
      'depositamount',
      'depositamt',
      'depositamtcr',
      'cr',
      'cramount',
      'moneyin',
      'paidin',
      'amountcredited',
    ],
    'amount': [
      'amount',
      'transactionamount',
      'txnamount',
      'amt',
      'transactionvalue',
      'value',
      'amountdrcr',
      'drcramount',
      'amountcrdr',
      'debitcreditamount',
      'creditdebitamount',
      'withdrawaldeposit',
      'depositwithdrawal',
    ],
    'type': [
      'drcr',
      'crdr',
      'type',
      'transactiontype',
      'txntype',
      'debitcredit',
      'creditdebit',
      'drorcr',
    ],
  };

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'\(\s*(inr|rs\.?|₹)\s*\)'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '')
      .replaceAll(RegExp(r'inr$'), '');

  Map<String, int?> _detectMapping(List<String> headers) {
    final names = headers.map(_normalize).toList();
    return {
      for (final field in fields)
        field: _aliases[field]!
            .map(names.indexOf)
            .where((i) => i >= 0)
            .firstOrNull,
    };
  }

  int _headerScore(List<String> row) {
    final found = _detectMapping(row);
    return found.values.where((v) => v != null).length +
        (found['description'] != null ? 2 : 0);
  }

  /// Banks often put account details above the table, so search 60 rows.
  int _findHeaderRow(List<List<String>> rows) {
    var index = -1;
    var score = 1;
    for (var i = 0; i < rows.length && i < 60; i++) {
      final s = _headerScore(rows[i]);
      if (s > score) {
        score = s;
        index = i;
      }
    }
    return index;
  }

  /// For files with no header row: guess from the values.
  Map<String, int?> _guessMapping(List<List<String>> rows, int width) {
    final mapping = <String, int?>{for (final field in fields) field: null};
    final sample = rows.take(30).toList();
    var longest = 0;
    for (var i = 0; i < width; i++) {
      final values = [
        for (final row in sample)
          if (i < row.length && row[i].isNotEmpty) row[i],
      ];
      if (values.isEmpty) continue;
      bool mostly(bool Function(String) test) =>
          values.where(test).length > values.length / 2;
      final length = values.join().length ~/ values.length;
      if (mostly((v) => _dateParts(v) != null)) {
        mapping['date'] ??= i;
      } else if (mostly((v) => _parseAmount(v) != null)) {
        mapping['amount'] ??= i;
      } else if (length > longest) {
        longest = length;
        mapping['description'] = i;
      }
    }
    return mapping;
  }

  List<Map<String, dynamic>> parseWithMapping(
    CsvInspection inspection,
    Map<String, int?> mapping,
  ) {
    final descriptionIndex = mapping['description'];
    final debitIndex = mapping['debit'];
    final creditIndex = mapping['credit'];
    final amountIndex = mapping['amount'];

    if (descriptionIndex == null) {
      throw const FormatException(
        'Please select the column containing transaction descriptions.',
      );
    }
    if (debitIndex == null && creditIndex == null && amountIndex == null) {
      throw const FormatException(
        'Please select a Debit, Credit, or Amount column.',
      );
    }

    String cell(List<String> row, int? i) =>
        i == null || i < 0 || i >= row.length ? '' : row[i];

    // One money column can arrive as Amount, as only Debit or Credit, or
    // under a heading like "Debit/Credit" that looks like a type column.
    int? single = amountIndex;
    var typeIndex = mapping['type'];
    if (debitIndex == null || creditIndex == null) {
      single ??= debitIndex ?? creditIndex;
    }
    bool mixed(int? i) => inspection.allRows.any((r) {
      final v = cell(r, i);
      return (_parseAmount(v) ?? 0) < 0 || _marker(v) != null;
    });
    // Only Debit (or only Credit) with no Dr/Cr or minus signs means just that.
    final oneSided =
        amountIndex == null &&
        (debitIndex == null) != (creditIndex == null) &&
        !mixed(single) &&
        typeIndex == null;
    final split = (debitIndex != null && creditIndex != null) || oneSided;
    if (!split && single == null) single = typeIndex;
    if (single == typeIndex) typeIndex = null;

    // In a signed column, positive means money in.
    final signed =
        !split &&
        inspection.allRows.any((r) => (_parseAmount(cell(r, single)) ?? 0) < 0);
    // A running balance shows the direction of each row.
    final balanceIndex = inspection.headers.indexWhere(
      (h) => _normalize(h).contains('balance'),
    );
    final fromBalance = split || balanceIndex < 0
        ? const <int, bool>{}
        : _directionsFromBalance(inspection.allRows, single!, balanceIndex);
    // Month-first only if some date cannot be day-first.
    final monthFirst = inspection.allRows.any((r) {
      final p = _dateParts(cell(r, mapping['date']));
      return p != null && p.$1 <= 12 && p.$2 > 12;
    });

    final transactions = <Map<String, dynamic>>[];
    for (var n = 0; n < inspection.allRows.length; n++) {
      final row = inspection.allRows[n];
      final description = cell(row, descriptionIndex);
      if (description.isEmpty ||
          RegExp(
            r'^(opening balance|closing balance|total\b|grand total)',
            caseSensitive: false,
          ).hasMatch(description)) {
        continue;
      }

      double debit = 0, credit = 0;
      if (split) {
        debit = (_parseAmount(cell(row, debitIndex)) ?? 0).abs();
        credit = (_parseAmount(cell(row, creditIndex)) ?? 0).abs();
      } else {
        final raw = cell(row, single);
        final value = _parseAmount(raw) ?? 0;
        // Most reliable first.
        final isCredit =
            _direction(cell(row, typeIndex)) ??
            _marker(raw) ??
            (value < 0 ? false : null) ??
            (signed ? true : null) ??
            fromBalance[n] ??
            _fromNarration(description) ??
            _looksLikeIncome(description);
        if (isCredit) {
          credit = value.abs();
        } else {
          debit = value.abs();
        }
      }
      // Skips balance-only lines, footers and repeated headers.
      if (debit == 0 && credit == 0) continue;

      transactions.add({
        'date': _parseDate(cell(row, mapping['date']), monthFirst),
        'description': description,
        'debit': debit,
        'credit': credit,
        'category': 'Needs Review',
      });
    }

    if (transactions.isEmpty) {
      throw const FormatException(
        'No transactions found. Check your column mapping.',
      );
    }
    return transactions;
  }

  /// true = money in, false = money out, null = unknown.
  bool? _direction(String value) {
    final v = value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (const ['cr', 'c', 'credit', 'deposit'].contains(v)) return true;
    if (const ['dr', 'd', 'debit', 'withdrawal'].contains(v)) return false;
    return null;
  }

  /// Dr or Cr written beside the amount.
  bool? _marker(String raw) {
    final m = RegExp(
      r'(cr|dr)\.?\s*\)?$|^\(?\s*(cr|dr)\b',
      caseSensitive: false,
    ).firstMatch(raw.trim());
    return m == null ? null : (m[1] ?? m[2])!.toLowerCase() == 'cr';
  }

  /// Direction written inside the description by the bank.
  bool? _fromNarration(String description) {
    final d = description.toUpperCase();
    if (RegExp(r'\bDEP TFR\b|/CR/|^CR[-/ ]|\bBY TRANSFER\b|\bNEFT CR\b')
        .hasMatch(d)) {
      return true;
    }
    if (RegExp(r'\bWDL\b|/DR/|^DR[-/ ]|\bTO TRANSFER\b|\bNEFT DR\b|^POS\b')
        .hasMatch(d)) {
      return false;
    }
    return null;
  }

  /// Compares each balance with the one before it. Works for statements
  /// listed oldest first or newest first.
  Map<int, bool> _directionsFromBalance(
    List<List<String>> rows,
    int amount,
    int balance,
  ) {
    double? read(List<String> row, int i) {
      if (i >= row.length) return null;
      final value = _parseAmount(row[i]);
      if (value == null) return null;
      return _marker(row[i]) == false ? -value.abs() : value;
    }

    Map<int, bool> walk(int step) {
      final found = <int, bool>{};
      for (var i = 0; i < rows.length; i++) {
        if (i - step < 0 || i - step >= rows.length) continue;
        final now = read(rows[i], balance);
        final before = read(rows[i - step], balance);
        final money = read(rows[i], amount)?.abs();
        if (now == null || before == null || money == null) continue;
        if ((now - before - money).abs() < 0.01) found[i] = true;
        if ((before - now - money).abs() < 0.01) found[i] = false;
      }
      return found;
    }

    final oldestFirst = walk(1), newestFirst = walk(-1);
    return oldestFirst.length >= newestFirst.length ? oldestFirst : newestFirst;
  }

  bool _looksLikeIncome(String description) => RegExp(
    r'\b(salary|refund|cashback|interest cr|interest credit|reversal|received|credited)\b',
    caseSensitive: false,
  ).hasMatch(description);

  /// Returns a signed number, or null if the text is not an amount.
  double? _parseAmount(String value) {
    var text = value.toLowerCase().replaceAll(
      RegExp(r'rs\.|rs|inr|cr\.?|dr\.?|[₹$€£\s\u00a0+]'),
      '',
    );
    var negative = false;
    if (text.startsWith('(') && text.endsWith(')')) {
      negative = true;
      text = text.substring(1, text.length - 1);
    }
    if (text.startsWith('-') || text.endsWith('-')) {
      negative = true;
      text = text.replaceAll('-', '');
    }
    // European style 1.234,56
    if (RegExp(r'^(\d{1,3}(\.\d{3})+|\d+),\d{2}$').hasMatch(text)) {
      text = text.replaceAll('.', '').replaceAll(',', '.');
    } else {
      text = text.replaceAll(',', '');
    }
    if (!RegExp(r'^(\d+(\.\d*)?|\.\d+)$').hasMatch(text)) return null;
    final number = double.parse(text);
    return negative ? -number : number;
  }

  /// (first, second, year) as written; year-first dates become (day, month, year).
  (int, int, int)? _dateParts(String value) {
    final text = value.trim().toLowerCase();
    final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})')
        .firstMatch(text);
    if (iso != null) {
      return (int.parse(iso[3]!), int.parse(iso[2]!), int.parse(iso[1]!));
    }
    final m = RegExp(
      r'^(\d{1,2})[-/. ](\d{1,2}|[a-z]{3,9})[-/. ,]+(\d{4}|\d{2})(?!\d)',
    ).firstMatch(text);
    if (m == null) return null;
    var month = int.tryParse(m[2]!);
    if (month == null) {
      const names = [
        'jan',
        'feb',
        'mar',
        'apr',
        'may',
        'jun',
        'jul',
        'aug',
        'sep',
        'oct',
        'nov',
        'dec',
      ];
      month = names.indexOf(m[2]!.substring(0, 3)) + 1;
      if (month == 0) return null;
    }
    var year = int.parse(m[3]!);
    if (year < 100) year += 2000;
    return (int.parse(m[1]!), month, year);
  }

  String _parseDate(String value, bool monthFirst) {
    final p = _dateParts(value);
    if (p == null) return value.trim();
    var (day, month, year) = p;
    final yearFirst = RegExp(r'^\s*\d{4}').hasMatch(value);
    final named = RegExp(r'[a-z]{3}', caseSensitive: false).hasMatch(value);
    if (monthFirst && !yearFirst && !named) (day, month) = (month, day);
    if (month < 1 || month > 12 || day < 1 || day > 31) return value.trim();
    return '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
  }

  // Compatibility wrapper for any older code still using parse().
  List<Map<String, dynamic>> parse(List<int> bytes) {
    final inspection = inspect(bytes);
    return parseWithMapping(inspection, inspection.detectedMapping);
  }
}
