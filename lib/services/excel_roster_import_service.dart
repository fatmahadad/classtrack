import 'dart:convert';
import 'dart:typed_data';

// These are dependencies of excel; this service needs their public ZIP/XML APIs
// to normalize XLSX relationship paths before decoding the workbook.
// ignore: depend_on_referenced_packages
import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
// ignore: depend_on_referenced_packages
import 'package:xml/xml.dart';

class AllowedStudentRow {
  const AllowedStudentRow({
    required this.studentId,
    required this.name,
    required this.rowNumber,
  });

  final String studentId;
  final String name;
  final int rowNumber;
}

class ExcelRosterParseResult {
  const ExcelRosterParseResult({
    required this.rows,
    required this.invalidRows,
  });

  final List<AllowedStudentRow> rows;
  final List<String> invalidRows;
}

class ExcelRosterImportService {
  const ExcelRosterImportService();

  ExcelRosterParseResult parse(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('The Excel file is empty.');
    }

    final workbook = Excel.decodeBytes(_normalizeWorksheetTargets(bytes));
    if (workbook.tables.isEmpty) {
      throw const FormatException('The Excel file has no worksheets.');
    }

    final sheet = workbook.tables.values.first;
    if (sheet.rows.isEmpty) {
      throw const FormatException('The first worksheet is empty.');
    }

    final headerRow = sheet.rows.first;
    final headers = <String, int>{};
    for (var index = 0; index < headerRow.length; index++) {
      final header = _cellText(headerRow[index]).toLowerCase();
      if (header.isNotEmpty) headers[header] = index;
    }

    final codeColumn = headers['student code'];
    final nameColumn = headers['student name'];
    if (codeColumn == null || nameColumn == null) {
      throw const FormatException(
          'The first row must contain Student Code and Student Name columns.');
    }

    final rows = <AllowedStudentRow>[];
    final invalidRows = <String>[];
    final seenCodes = <String>{};
    for (var index = 1; index < sheet.rows.length; index++) {
      final row = sheet.rows[index];
      final code = _cellText(_cellAt(row, codeColumn)).trim();
      final name = _cellText(_cellAt(row, nameColumn)).trim();
      if (code.isEmpty && name.isEmpty) continue;
      if (code.isEmpty) {
        invalidRows.add('Row ${index + 1}: Student Code is empty.');
        continue;
      }
      if (name.isEmpty) {
        invalidRows.add('Row ${index + 1}: Student Name is empty.');
        continue;
      }
      if (!seenCodes.add(code)) {
        invalidRows.add('Row ${index + 1}: duplicate Student Code "$code".');
        continue;
      }
      rows.add(AllowedStudentRow(
        studentId: code,
        name: name,
        rowNumber: index + 1,
      ));
    }

    return ExcelRosterParseResult(rows: rows, invalidRows: invalidRows);
  }

  Data? _cellAt(List<Data?> row, int index) =>
      index < row.length ? row[index] : null;

  String _cellText(Data? cell) => cell?.value?.toString() ?? '';

  Uint8List _normalizeWorksheetTargets(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final relationships = archive.findFile('xl/_rels/workbook.xml.rels');
    if (relationships == null) return bytes;

    final document = XmlDocument.parse(
      utf8.decode(relationships.content as List<int>),
    );
    var changed = false;
    for (final relationship in document.findAllElements('Relationship')) {
      final target = relationship.getAttribute('Target');
      if (target != null && target.startsWith('/xl/')) {
        relationship.setAttribute('Target', target.substring('/xl/'.length));
        changed = true;
      }
    }
    if (!changed) return bytes;

    final normalizedRelationships = utf8.encode(document.toXmlString());
    archive.addFile(ArchiveFile(
      relationships.name,
      normalizedRelationships.length,
      normalizedRelationships,
    ));
    final normalizedBytes = ZipEncoder().encode(archive);
    if (normalizedBytes == null) {
      throw const FormatException('Could not normalize the Excel file.');
    }
    return Uint8List.fromList(normalizedBytes);
  }
}
