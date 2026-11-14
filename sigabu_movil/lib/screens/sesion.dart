import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config.dart';
import '../models/sesion_info.dart';
import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets/comunes.dart';
import 'principal.dart';

/// Información de la sesión: usuario autenticado, estado, si hay token guardado (sin mostrarlo)
/// y cierre de sesión.
class PantallaSesion extends StatefulWidget {
  const PantallaSesion({super.key});

  @override
  State<PantallaSesion> createState() => _PantallaSesionState();
}

class _PantallaSesionState extends State<PantallaSesion> {
  late Future<SesionInfo> _info = authService.info();
  bool _verificando = false;
  String? _resultado;
  bool _resultadoOk = true;

  void _recargar() => setState(() => _info = authService.info());

  /// Pregunta al backend si el token sigue siendo válido (GET /yo). Si el access_token venció,
  /// el interceptor lo renueva con el refresh_token antes de enviar la petición.
  Future<void> _verificar() async {
    setState(() {
      _verificando = true;
      _resultado = null;
    });
    final estado = await authService.verificarSesion();
    if (!mounted) return;
    setState(() {
      _verificando = false;
      _resultadoOk = estado == EstadoSesion.activa;
      _resultado = switch (estado) {
        EstadoSesion.activa => 'El servidor validó tu token: la sesión está activa.',
        EstadoSesion.sinConexion => 'No se pudo contactar al servidor. La sesión guardada se conserva.',
        EstadoSesion.sinSesion => 'El servidor rechazó el token: la sesión ya no es válida.',
      };
    });
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mi sesión')),
      body: FutureBuilder<SesionInfo>(
        future: _info,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final info = snapshot.data!;
          final formato = DateFormat("d MMM yyyy, h:mm a", 'es');

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Seccion(
                titulo: 'Usuario autenticado',
                children: [
                  Dato('Nombre', info.usuario?.nombre ?? 'Sin sesión'),
                  Dato('Correo electrónico', info.usuario?.correo ?? '—'),
                  Row(children: [
                    const Text('ESTADO  ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colores.gris, letterSpacing: 0.4)),
                    Pildora(info.activa ? 'Sesión activa' : 'Sin sesión', color: info.activa ? Colores.verde : Colores.rojo),
                  ]),
                  if (info.iniciadaEn != null) ...[
                    const SizedBox(height: 8),
                    Dato('Inició sesión', formato.format(info.iniciadaEn!)),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Seccion(
                titulo: 'Token de acceso (JWT)',
                subtitulo: 'Se guarda cifrado en el almacenamiento seguro del teléfono. Por seguridad no se muestra completo.',
                children: [
                  _Indicador(
                    titulo: 'access_token',
                    existe: info.tieneAccessToken,
                    detalle: info.tieneAccessToken
                        ? '${info.accessEnmascarado ?? ''}\n${info.accessVigente ? 'Vence: ${formato.format(info.accessVence!)}' : 'Vencido: se renovará automáticamente en la próxima petición'}'
                        : 'No hay token de acceso guardado',
                    vigente: info.accessVigente,
                  ),
                  const SizedBox(height: 10),
                  _Indicador(
                    titulo: 'refresh_token',
                    existe: info.tieneRefreshToken,
                    detalle: info.tieneRefreshToken
                        ? 'Permite renovar el acceso sin volver a escribir la contraseña.${info.refreshVence != null ? '\nVence: ${formato.format(info.refreshVence!)}' : ''}'
                        : 'No hay token de renovación guardado',
                    vigente: info.activa,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_resultado != null) ...[
                Aviso(_resultado!, tipo: _resultadoOk ? TipoAviso.exito : TipoAviso.alerta),
                const SizedBox(height: 14),
              ],
              OutlinedButton.icon(
                onPressed: _verificando || !info.activa ? null : _verificar,
                icon: _verificando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.cloud_done_outlined),
                label: const Text('Verificar sesión con el servidor'),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colores.rojo),
                onPressed: () => llavePrincipal.currentState?.cerrarSesion(),
                icon: const Icon(Icons.logout),
                label: const Text('Cerrar sesión'),
              ),
              const SizedBox(height: 10),
              Text('Servidor: ${Config.apiUrl}', textAlign: TextAlign.center, style: const TextStyle(color: Colores.gris, fontSize: 11)),
            ],
          );
        },
      ),
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador({required this.titulo, required this.existe, required this.detalle, required this.vigente});

  final String titulo;
  final bool existe;
  final String detalle;
  final bool vigente;

  @override
  Widget build(BuildContext context) {
    final color = !existe ? Colores.rojo : (vigente ? Colores.verde : Colores.ambar);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(existe ? Icons.key : Icons.key_off, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$titulo: ${existe ? 'almacenado' : 'no almacenado'}', style: TextStyle(fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 2),
            Text(detalle, style: const TextStyle(fontSize: 12.5, height: 1.4, fontFamily: 'monospace')),
          ]),
        ),
      ]),
    );
  }
}
