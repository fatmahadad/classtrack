import 'csv_file_exporter_stub.dart'
    if (dart.library.js_interop) 'csv_file_exporter_web.dart' as platform;

Future<void> downloadCsvFile({
  required String filename,
  required String contents,
}) =>
    platform.downloadCsvFile(filename: filename, contents: contents);
