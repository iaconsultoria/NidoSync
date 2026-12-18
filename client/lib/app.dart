/// Raíz de la app: tema y enrutado según el estado de emparejamiento.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';
import 'ui/pairing_screen.dart';

class NidoSyncApp extends StatelessWidget {
  final AppState state;
  const NidoSyncApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'NidoSync',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D6B)),
          useMaterial3: true,
        ),
        home: const _RootGate(),
      ),
    );
  }
}

/// Decide qué pantalla mostrar: emparejar o inicio.
class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return state.isPaired ? const HomeScreen() : const PairingScreen();
  }
}
