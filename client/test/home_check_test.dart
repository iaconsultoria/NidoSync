import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/home_check.dart';

void main() {
  const expected = HomeExpectation(
    serverId: 'abc123',
    certFingerprintSha256: 'deadbeef',
  );

  test('en casa cuando todo coincide', () {
    final r = evaluateHome(
      expected,
      const HomeObservation(
        reachable: true,
        certFingerprintSha256: 'deadbeef',
        serverId: 'abc123',
      ),
    );
    expect(r.isHome, isTrue);
    expect(r.reason, 'En casa');
  });

  test('no está en casa si no es accesible', () {
    final r = evaluateHome(
      expected,
      const HomeObservation(reachable: false),
    );
    expect(r.isHome, isFalse);
    expect(r.reachable, isFalse);
  });

  test('rechaza si el certificado no coincide (posible suplantación)', () {
    final r = evaluateHome(
      expected,
      const HomeObservation(
        reachable: true,
        certFingerprintSha256: 'otro',
        serverId: 'abc123',
      ),
    );
    expect(r.isHome, isFalse);
    expect(r.certMatch, isFalse);
  });

  test('rechaza si el server_id no coincide aunque el cert sí', () {
    final r = evaluateHome(
      expected,
      const HomeObservation(
        reachable: true,
        certFingerprintSha256: 'deadbeef',
        serverId: 'otro-servidor',
      ),
    );
    expect(r.isHome, isFalse);
    expect(r.certMatch, isTrue);
    expect(r.serverIdMatch, isFalse);
  });
}
