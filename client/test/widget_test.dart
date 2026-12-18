import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/app.dart';
import 'package:nidosync_client/app_state.dart';
import 'package:nidosync_client/core/secure_store.dart';
import 'package:nidosync_client/core/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('sin emparejar, la app muestra la pantalla de emparejar',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final state = AppState(secureStore: SecureStore(), settings: settings);

    await tester.pumpWidget(NidoSyncApp(state: state));

    expect(find.text('Conecta este equipo con tu servidor de casa'),
        findsOneWidget);
    expect(find.text('Emparejar'), findsWidgets);
  });
}
