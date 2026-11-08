import 'package:equatable/equatable.dart';

/// «دليل المقاسات» — the measurements a department sizes its pieces by.
///
/// Set on a department and inherited by its leaves, resolved by the server.
/// [rows] are cells in the same order as [columns], so the first cell of each
/// row is the size she picks and the rest are its measurements.
class SizeChart extends Equatable {
  const SizeChart({
    required this.title,
    required this.columns,
    required this.rows,
  });

  final String title;
  final List<String> columns;
  final List<List<String>> rows;

  bool get isEmpty => columns.isEmpty || rows.isEmpty;

  /// Decoded from a category's `size_chart`. Null when the category has none
  /// or the chart carries nothing to draw.
  static SizeChart? tryFromJson(Object? json, {required bool arabic}) {
    if (json is! Map) return null;
    final columns = [
      for (final column in (json['columns'] as List?) ?? const []) '$column',
    ];
    final rows = [
      for (final row in (json['cells'] as List?) ?? const [])
        if (row is List) [for (final cell in row) '$cell'],
    ];
    final title = '${(arabic ? json['name_ar'] : json['name_en']) ?? ''}';
    final chart = SizeChart(title: title, columns: columns, rows: rows);
    return chart.isEmpty ? null : chart;
  }

  @override
  List<Object?> get props => [title, columns, rows];
}
