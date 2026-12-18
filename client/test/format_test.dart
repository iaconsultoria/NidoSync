import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/ui/format.dart';

void main() {
  group('formatBytes', () {
    test('bytes sueltos', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
    });

    test('kilobytes y megabytes con coma decimal', () {
      expect(formatBytes(1024), '1,0 KB');
      expect(formatBytes(1536), '1,5 KB');
      expect(formatBytes(1024 * 1024), '1,0 MB');
    });

    test('valores grandes sin decimales', () {
      expect(formatBytes(10 * 1024 * 1024), '10 MB');
      expect(formatBytes(5 * 1024 * 1024 * 1024), '5,0 GB');
    });
  });

  group('formatDateTime', () {
    test('texto no interpretable se devuelve tal cual', () {
      expect(formatDateTime('no es fecha'), 'no es fecha');
      expect(formatDateTime(''), '');
    });

    test('fecha válida se formatea de forma legible', () {
      final out = formatDateTime('2026-12-18T14:30:00');
      expect(out, '18/12/2026 a las 14:30');
    });
  });
}
