/// Quote every cell and neutralize spreadsheet formulas in user-entered text.
String encodeCsv(Iterable<List<Object?>> rows) =>
    '\uFEFF${rows.map((row) => row.map((value) {
      var text = value?.toString() ?? '';
      if (RegExp(r'^[\s\x00-\x1f]*[=+@-]').hasMatch(text) || text.startsWith('\t') || text.startsWith('\r')) {
        text = "'$text";
      }
      return '"${text.replaceAll('"', '""')}"';
    }).join(',')).join('\r\n')}\r\n';
