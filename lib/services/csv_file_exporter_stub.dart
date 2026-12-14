import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';

Future<void> downloadCsvFile({
  required String filename,
  required String contents,
}) async {
  final name = filename.endsWith('.csv')
      ? filename.substring(0, filename.length - 4)
      : filename;
  await FileSaver.instance.saveAs(
    name: name,
    bytes: Uint8List.fromList(utf8.encode(contents)),
    fileExtension: 'csv',
    mimeType: MimeType.custom,
    customMimeType: 'text/csv',
  );
}
