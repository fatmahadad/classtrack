import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:classtrack/services/excel_roster_import_service.dart';

void main() {
  test('parses student code and name columns from the first worksheet', () {
    final workbook = Excel.createExcel();
    workbook.appendRow('Sheet1', [
      TextCellValue('Student Code'),
      TextCellValue('Student Name'),
    ]);
    workbook.appendRow('Sheet1', [
      TextCellValue(' STU-001 '),
      TextCellValue(' Ahmed Ali '),
    ]);
    workbook.appendRow('Sheet1', [
      TextCellValue('STU-001'),
      TextCellValue('Duplicate'),
    ]);
    workbook.appendRow('Sheet1', [
      TextCellValue(''),
      TextCellValue('Missing code'),
    ]);

    final result = const ExcelRosterImportService()
        .parse(Uint8List.fromList(workbook.encode()!));

    expect(result.rows, hasLength(1));
    expect(result.rows.single.studentId, 'STU-001');
    expect(result.rows.single.name, 'Ahmed Ali');
    expect(result.invalidRows, hasLength(2));
  });

  test('rejectsEmptyFileBytes', () {
    expect(
      () => const ExcelRosterImportService().parse(Uint8List(0)),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejectsMissingRequiredHeaders', () {
    final workbook = _workbook([
      [TextCellValue('Student ID'), TextCellValue('Full Name')],
    ]);

    expect(
      () => const ExcelRosterImportService().parse(workbook),
      throwsA(isA<FormatException>()),
    );
  });

  test('marksRowsWithMissingNamesAsInvalid', () {
    final workbook = _workbook([
      [TextCellValue('Student Code'), TextCellValue('Student Name')],
      [TextCellValue('STU-002'), TextCellValue('')],
    ]);

    final result = const ExcelRosterImportService().parse(workbook);

    expect(result.rows, isEmpty);
    expect(result.invalidRows, contains('Row 2: Student Name is empty.'));
  });

  test('ignoresCompletelyBlankRows', () {
    final workbook = _workbook([
      [TextCellValue('Student Code'), TextCellValue('Student Name')],
      [TextCellValue(''), TextCellValue('')],
      [TextCellValue('STU-003'), TextCellValue('Mona Hassan')],
    ]);

    final result = const ExcelRosterImportService().parse(workbook);

    expect(result.rows, hasLength(1));
    expect(result.rows.single.studentId, 'STU-003');
    expect(result.invalidRows, isEmpty);
  });
}

Uint8List _workbook(List<List<CellValue>> rows) {
  final workbook = Excel.createExcel();
  for (final row in rows) {
    workbook.appendRow('Sheet1', row);
  }
  return Uint8List.fromList(workbook.encode()!);
}
