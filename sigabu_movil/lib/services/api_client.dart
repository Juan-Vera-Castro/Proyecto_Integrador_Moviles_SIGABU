import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import '../models/sesion_info.dart';
import '../models/usuario.dart';
import 'sesion_storage.dart';

/// Error de la API con el mensaje para el usuario. En los 422 trae los errores por campo; en
/// los 401, el motivo (`token_expirado`, `token_invalido`...).
class ApiException implements Exception {
  ApiException(this.mensaje, {this.estado = 0, this.errores = const {}, this.codigo});

  final String mensaje;
  final int estado;
  final Map<String, List<String>> errores;
  final String? codigo;

  bool get sinSesion => estado == 401;

  bool get sinConexion => estado == 0;

  /// Primer error de un campo del formulario.
  String? error(String campo) => errores[campo]?.first;

  /// Todos los mensajes, sin repetir: para el resumen de errores.
  List<String> get todos {
    final lista = errores.values.expand((e) => e).toSet().toList();
    return lista.isEmpty ? [mensaje] : lista;
  }

  @override
  String toString() => mensaje;
}

/// Cliente HTTP de la app (Dio). Todas las peticiones pasan por el interceptor JWT, que:
///
/// 1. Agrega `Authorization: Bearer <access_token>` a los endpoints protegidos.
/// 2. Verifica la sesión antes de enviar: si el access_token ya venció, lo renueva primero con
///    el refresh_token; si no hay sesión, no envía la petición.
/// 3. Si la API responde 401 por token vencido, renueva y repite la petición una vez.
/// 4. Si la sesión ya no sirve (refresh revocado o vencido, token inválido), borra los datos
///    locales y avisa para volver al login.
class ApiClient {
  ApiClient._() {
    final opciones = BaseOptions(
      baseUrl: Config.api,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 30),
      headers: {'Accept': 'application/json'},
      contentType: Headers.jsonContentType,
    );
    _dio = Dio(opciones)..interceptors.add(_InterceptorJwt(this));
    // Sin interceptor: para /refresh y para repetir la petición con el token nuevo.
    _dioBase = Dio(opciones);
  }

  static final ApiClient instancia = ApiClient._();

  late final Dio _dio;
  late final Dio _dioBase;

  /// Lo llama el interceptor cuando la sesión deja de ser válida, con el mensaje a mostrar.
  void Function(String mensaje)? alPerderSesion;
  bool _sesionPerdidaAvisada = false;

  Future<Map<String, dynamic>> get(String ruta, {Map<String, dynamic>? query}) =>
      _ejecutar(() => _dio.get(ruta, queryParameters: query));

  Future<Map<String, dynamic>> post(String ruta, [Map<String, dynamic>? datos]) => _ejecutar(() => _dio.post(ruta, data: datos ?? {}));

  Future<Map<String, dynamic>> put(String ruta, [Map<String, dynamic>? datos]) => _ejecutar(() => _dio.put(ruta, data: datos ?? {}));

  Future<Map<String, dynamic>> patch(String ruta, [Map<String, dynamic>? datos]) => _ejecutar(() => _dio.patch(ruta, data: datos ?? {}));

  /// Endpoints que no llevan token (login).
  Future<Map<String, dynamic>> postPublico(String ruta, Map<String, dynamic> datos) =>
      _ejecutar(() => _dio.post(ruta, data: datos, options: Options(extra: {'publico': true})));

  /// Descarga un archivo protegido (PDF, recurso) a la carpeta temporal y devuelve su ruta.
  Future<String> descargar(String ruta, String nombre) async {
    final respuesta = await _ejecutarCrudo(() => _dio.get<List<int>>(
          ruta,
          options: Options(responseType: ResponseType.bytes, headers: {'Accept': '*/*'}, receiveTimeout: const Duration(seconds: 90)),
        ));
    final carpeta = await getTemporaryDirectory();
    final archivo = File('${carpeta.path}/${nombre.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}');
    await archivo.writeAsBytes(respuesta.data as List<int>);
    return archivo.path;
  }

  /// Cambia el refresh_token por un par nuevo. Devuelve false si la sesión ya no es válida.
  Future<bool> renovarTokens() async {
    final refresh = await sesionStorage.refreshToken();
    if (refresh == null) return false;
    try {
      final respuesta = await _dioBase.post('/refresh', data: {'refresh_token': refresh});
      final datos = respuesta.data as Map<String, dynamic>;
      await sesionStorage.guardarTokens(access: datos['access_token'] as String, refresh: datos['refresh_token'] as String);
      if (datos['usuario'] is Map<String, dynamic>) {
        await sesionStorage.guardarUsuario(Usuario.fromJson(datos['usuario'] as Map<String, dynamic>));
      }
      return true;
    } on DioException catch (e) {
      final estado = e.response?.statusCode;
      if (estado == 401 || estado == 403) return false;
      // Sin conexión: la sesión puede seguir siendo válida; se informa el error de red.
      throw _convertir(e);
    }
  }

  /// Tras iniciar sesión vuelve a avisar si la sesión se pierde.
  void sesionIniciada() => _sesionPerdidaAvisada = false;

  /// Solo para pruebas: reemplaza la red por un servidor simulado.
  @visibleForTesting
  set adaptadorHttp(HttpClientAdapter adaptador) {
    _dio.httpClientAdapter = adaptador;
    _dioBase.httpClientAdapter = adaptador;
  }

  Future<void> _perderSesion(String mensaje) async {
    await sesionStorage.limpiar();
    if (_sesionPerdidaAvisada) return;
    _sesionPerdidaAvisada = true;
    alPerderSesion?.call(mensaje);
  }

  Future<Map<String, dynamic>> _ejecutar(Future<Response<dynamic>> Function() peticion) async {
    final respuesta = await _ejecutarCrudo(peticion);
    final datos = respuesta.data;
    if (datos is Map<String, dynamic>) return datos;
    return datos == null || datos == '' ? {} : {'datos': datos};
  }

  Future<Response<dynamic>> _ejecutarCrudo(Future<Response<dynamic>> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw _convertir(e);
    }
  }

  ApiException _convertir(DioException e) {
    if (e.error is ApiException) return e.error as ApiException;

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return ApiException('El servidor de SIGABU no responde. Intenta de nuevo en unos minutos.');
      case DioExceptionType.connectionError:
        return ApiException('No hay conexión con SIGABU. Revisa tu internet o que el servidor esté encendido.');
      case DioExceptionType.badResponse:
        return _deRespuesta(e.response!);
      default:
        return e.error is SocketException
            ? ApiException('No hay conexión con SIGABU. Revisa tu internet o que el servidor esté encendido.')
            : ApiException('No fue posible completar la acción. Intenta de nuevo.');
    }
  }

  ApiException _deRespuesta(Response<dynamic> respuesta) {
    final datos = respuesta.data is Map<String, dynamic> ? respuesta.data as Map<String, dynamic> : <String, dynamic>{};
    final estado = respuesta.statusCode ?? 0;

    final errores = <String, List<String>>{};
    final crudos = datos['errors'];
    if (crudos is Map) {
      crudos.forEach((campo, mensajes) => errores[campo.toString()] = (mensajes as List).map((m) => m.toString()).toList());
    }

    final mensajeServidor = datos['message']?.toString();
    final mensaje = switch (estado) {
      401 => mensajeServidor ?? 'Tu sesión terminó. Vuelve a iniciar sesión.',
      403 => mensajeServidor != null && mensajeServidor != 'This action is unauthorized.' ? mensajeServidor : 'No tienes permiso para hacer esto.',
      404 => 'No encontramos lo que buscabas.',
      422 => errores.values.isNotEmpty ? errores.values.first.first : (mensajeServidor ?? 'Revisa los datos.'),
      429 => 'Hiciste demasiados intentos. Espera un momento.',
      503 => mensajeServidor ?? 'SIGABU no está disponible en este momento.',
      >= 500 => 'SIGABU tuvo un problema. Intenta de nuevo en unos minutos.',
      _ => mensajeServidor ?? 'No fue posible completar la acción.',
    };

    return ApiException(mensaje, estado: estado, errores: errores, codigo: datos['error']?.toString());
  }
}

/// Interceptor JWT. Es "Queued": las peticiones pasan de a una por él, así varias peticiones a
/// la vez con el token vencido provocan una sola renovación.
class _InterceptorJwt extends QueuedInterceptor {
  _InterceptorJwt(this._cliente);

  final ApiClient _cliente;

  static const _margen = Duration(seconds: 20);

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (options.extra['publico'] == true) return handler.next(options);

    var access = await sesionStorage.accessToken();
    final refresh = await sesionStorage.refreshToken();

    // Sin sesión guardada: la petición protegida ni siquiera sale.
    if (access == null && refresh == null) {
      return handler.reject(_errorSesion(options, 'Debes iniciar sesión para continuar.'), true);
    }

    // Verifica la sesión antes de enviar: si el token venció (o está por vencer), lo renueva.
    final vence = Jwt.vence(access);
    if (access == null || vence == null || vence.isBefore(DateTime.now().add(_margen))) {
      try {
        if (!await _cliente.renovarTokens()) {
          await _cliente._perderSesion('Tu sesión expiró. Vuelve a iniciar sesión.');
          return handler.reject(_errorSesion(options, 'Tu sesión expiró. Vuelve a iniciar sesión.'), true);
        }
      } on ApiException catch (e) {
        return handler.reject(DioException(requestOptions: options, error: e), true);
      }
      access = await sesionStorage.accessToken();
    }

    options.headers['Authorization'] = 'Bearer $access';
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final opciones = err.requestOptions;
    if (err.response?.statusCode != 401 || opciones.extra['publico'] == true) return handler.next(err);

    final datos = err.response?.data;
    final codigo = datos is Map ? datos['error']?.toString() : null;

    // Token vencido entre el envío y la respuesta: renueva y repite una sola vez.
    if (codigo == 'token_expirado' && opciones.extra['reintentado'] != true) {
      try {
        if (await _cliente.renovarTokens()) {
          final access = await sesionStorage.accessToken();
          opciones
            ..extra['reintentado'] = true
            ..headers['Authorization'] = 'Bearer $access';
          return handler.resolve(await _cliente._dioBase.fetch(opciones));
        }
      } on DioException catch (e) {
        return handler.next(e);
      } on ApiException {
        return handler.next(err);
      }
    }

    // Token inválido, revocado o cuenta inactiva: la sesión no sirve.
    final mensaje = datos is Map ? (datos['message']?.toString() ?? '') : '';
    await _cliente._perderSesion(mensaje.isNotEmpty ? mensaje : 'Tu sesión terminó. Vuelve a iniciar sesión.');
    handler.next(err);
  }

  DioException _errorSesion(RequestOptions options, String mensaje) => DioException(
        requestOptions: options,
        error: ApiException(mensaje, estado: 401, codigo: 'sin_sesion'),
      );
}

final api = ApiClient.instancia;
