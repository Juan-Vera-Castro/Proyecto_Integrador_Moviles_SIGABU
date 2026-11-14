import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../theme.dart';
import 'login.dart';
import 'principal.dart';

/// Primera pantalla: verifica la sesión guardada antes de mostrar algo protegido.
///
/// - Sin tokens guardados: login.
/// - Con tokens: los valida contra el backend (GET /yo, renovando si hace falta). Si son
///   válidos, entra directo al panel aunque la app se haya cerrado; si no, login.
/// - Sin conexión: lo informa y permite reintentar (no se borra la sesión).
class PantallaArranque extends StatefulWidget {
  const PantallaArranque({super.key});

  @override
  State<PantallaArranque> createState() => _PantallaArranqueState();
}

class _PantallaArranqueState extends State<PantallaArranque> {
  bool _sinConexion = false;

  @override
  void initState() {
    super.initState();
    _verificar();
  }

  Future<void> _verificar() async {
    setState(() => _sinConexion = false);
    final estado = await authService.verificarSesion();
    if (!mounted) return;

    switch (estado) {
      case EstadoSesion.activa:
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PantallaPrincipal()));
      case EstadoSesion.sinSesion:
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PantallaLogin()));
      case EstadoSesion.sinConexion:
        setState(() => _sinConexion = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colores.verdeOscuro,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('SIGABU', style: TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 2)),
              const Text('Bienestar Universitario · UCEVA', style: TextStyle(color: Colores.verdeNeon, fontWeight: FontWeight.w600)),
              const SizedBox(height: 40),
              if (!_sinConexion) ...[
                const CircularProgressIndicator(color: Colors.white),
                const SizedBox(height: 16),
                const Text('Verificando tu sesión…', style: TextStyle(color: Colors.white70)),
              ] else ...[
                const Icon(Icons.cloud_off, color: Colors.white, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'No hay conexión con el servidor de SIGABU. Revisa tu internet e intenta de nuevo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colores.verdeOscuro),
                  onPressed: _verificar,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PantallaLogin())),
                  child: const Text('Ir al inicio de sesión', style: TextStyle(color: Colors.white70)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
