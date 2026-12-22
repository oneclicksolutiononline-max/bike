import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/services/export_service.dart';
import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the PDF report builds with the bundled font', () async {
    final report = (await FakeApi().get('/api/reports')).data;
    final pdf = await ExportService.buildPdf(report, 'Shine 125');
    final bytes = await pdf.save();
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
