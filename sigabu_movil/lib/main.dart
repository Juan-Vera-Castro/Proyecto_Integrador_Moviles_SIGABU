import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'screens/arranque.dart';
import 'screens/login.dart';
import 'services/api_client.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  runApp(const SigabuApp());
}

final navegador = GlobalKey<NavigatorState>();

class SigabuApp extends StatefulWidget {
  const SigabuApp({super.key});

  @override
  State<SigabuApp> createState() => _SigabuAppState();
}

class _SigabuAppState extends State<SigabuApp> {
  @override
  void initState() {
    super.initState();
    // Si la API rechaza el token (vencido sin renovación posible, revocado o inválido), desde
    // cualquier pantalla se vuelve al login con el motivo.
    api.alPerderSesion = (mensaje) {
      navegador.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => PantallaLogin(mensaje: mensaje)),
        (_) => false,
      );
    };
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SIGABU Estudiante',
      debugShowCheckedModeBanner: false,
      navigatorKey: navegador,
      theme: temaSigabu(),
      locale: const Locale('es', 'CO'),
      supportedLocales: const [Locale('es', 'CO'), Locale('es')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Ninguna pantalla protegida se muestra sin antes verificar la sesión.
      home: const PantallaArranque(),
    );
  }
}
