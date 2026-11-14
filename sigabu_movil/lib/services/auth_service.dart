import '../models/sesion_info.dart';
import '../models/usuario.dart';
import 'api_client.dart';
import 'sesion_storage.dart';

/// Resultado de verificar la sesión al abrir la app.
enum EstadoSesion { activa, sinSesion, sinConexion }

/// Autenticación JWT contra la API de SIGABU.
class AuthService {
  AuthService._();

  static final AuthService instancia = AuthService._();

  /// Valida las credenciales en el backend y guarda la sesión: tokens en almacenamiento
  /// seguro y nombre/correo en shared_preferences. La contraseña no se guarda.
  Future<Usuario> login(String correo, String contrasena) async {
    final datos = await api.postPublico('/login', {
      'email': correo.trim(),
      'password': contrasena,
      'dispositivo': 'App móvil Flutter',
    });

    final usuario = Usuario.fromJson(datos['usuario'] as Map<String, dynamic>);
    await sesionStorage.guardarTokens(access: datos['access_token'] as String, refresh: datos['refresh_token'] as String);
    await sesionStorage.guardarUsuario(usuario, nuevaSesion: true);
    api.sesionIniciada();
    return usuario;
  }

  /// Cierra la sesión: revoca el refresh_token en el backend y borra los datos locales. Si no
  /// hay conexión, igual se borran los datos del teléfono.
  Future<void> logout() async {
    final refresh = await sesionStorage.refreshToken();
    try {
      if (refresh != null) await api.post('/logout', {'refresh_token': refresh});
    } on ApiException {
      // Sin red o con el token ya vencido: lo importante es borrar la sesión local.
    } finally {
      await sesionStorage.limpiar();
    }
  }

  /// Verifica con el backend que la sesión guardada siga siendo válida (GET /yo). El
  /// interceptor renueva el access_token si hace falta.
  Future<EstadoSesion> verificarSesion() async {
    if (await sesionStorage.refreshToken() == null) return EstadoSesion.sinSesion;
    try {
      final datos = await api.get('/yo');
      await sesionStorage.guardarUsuario(Usuario.fromJson(datos['usuario'] as Map<String, dynamic>));
      return EstadoSesion.activa;
    } on ApiException catch (e) {
      if (e.sinConexion || e.estado >= 500) return EstadoSesion.sinConexion;
      await sesionStorage.limpiar();
      return EstadoSesion.sinSesion;
    }
  }

  Future<Usuario?> usuarioGuardado() => sesionStorage.usuario();

  /// Datos de la sesión para mostrarlos, sin exponer los tokens.
  Future<SesionInfo> info() async {
    final access = await sesionStorage.accessToken();
    final refresh = await sesionStorage.refreshToken();
    if (access == null && refresh == null) return SesionInfo.sinSesion;
    return SesionInfo(
      usuario: await sesionStorage.usuario(),
      tieneAccessToken: access != null,
      tieneRefreshToken: refresh != null,
      accessVence: Jwt.vence(access),
      refreshVence: Jwt.vence(refresh),
      accessEnmascarado: Jwt.enmascarar(access),
      iniciadaEn: await sesionStorage.iniciadaEn(),
    );
  }
}

final authService = AuthService.instancia;
