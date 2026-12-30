import 'package:flutter_test/flutter_test.dart';
import 'package:wardwatch/core/report_id.dart';

void main() {
  test('report IDs are distinct RFC 4122 version 4 UUIDs', () {
    final pattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final ids = List.generate(100, (_) => newReportId());
    expect(ids.every(pattern.hasMatch), isTrue);
    expect(ids.toSet(), hasLength(ids.length));
  });
}
