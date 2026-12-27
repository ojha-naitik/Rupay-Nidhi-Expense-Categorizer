import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

Future<void> downloadSampleCsv() async {
  final data = await rootBundle.load('assets/sample.csv');
  final bytes = data.buffer.asUint8List();

  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(
      type: 'text/csv;charset=utf-8',
    ),
  );

  final url = web.URL.createObjectURL(blob);

  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = 'sample.csv';

  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();

  await Future<void>.delayed(
    const Duration(seconds: 1),
  );

  web.URL.revokeObjectURL(url);
}
