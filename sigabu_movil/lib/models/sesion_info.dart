import 'dart:convert';

import 'usuario.dart';

/// Lo que la app sabe de la sesión, para la pantalla "Mi sesión". Nunca guarda ni muestra
/// el token completo: solo si existe, su comienzo y cuándo vence.
class SesionInfo {
  const SesionInfo({
    required this.usuario,
    required this.tieneAccessToken,
    required this.tieneRefreshToken,
    this.accessVence,
    this.refreshVence,
    this.accessEnmascarado,
    this.iniciadaEn,
  });

  final Usuario? usuario;
  final bool tieneAccessToken;
  final bool tieneRefreshToken;
  final DateTime? accessVence;
  final DateTime? refreshVence;
  final String? accessEnmascarado;
  final DateTime? iniciadaEn;

  /// Hay sesión si hay un refresh_token vigente: con él se obtiene un access_token nuevo.
  bool get activa =>
      tieneRefreshToken && (refreshVence == null || refreshVence!.isAfter(DateTime.now()));

  bool get accessVigente => tieneAccessToken && accessVence != null && accessVence!.isAfter(DateTime.now());

  static const sinSesion = SesionInfo(usuario: null, tieneAccessToken: false, tieneRefreshToken: false);
}

/// Lee el contenido (payload) de un JWT sin verificar la firma: la app solo lo usa para saber
/// cuándo vence. La validación real la hace el backend en cada petición.
class Jwt {
  static Map<String, dynamic>? contenido(String? token) {
    if (token == null) return null;
    final partes = token.split('.');
    if (partes.length != 3) return null;
    try {
      final json = utf8.decode(base64Url.decode(base64Url.normalize(partes[1])));
      final datos = jsonDecode(json);
      return datos is Map<String, dynamic> ? datos : null;
    } catch (_) {
      return null;
    }
  }

  static DateTime? vence(String? token) {
    final exp = contenido(token)?['exp'];
    return exp is int ? DateTime.fromMillisecondsSinceEpoch(exp * 1000) : null;
  }

  /// "eyJhbGciOi…x9Qw" + longitud: suficiente para saber que existe, inútil para usarlo.
  static String? enmascarar(String? token) {
    if (token == null || token.length < 16) return null;
    return '${token.substring(0, 10)}…${token.substring(token.length - 4)} (${token.length} caracteres)';
  }
}
