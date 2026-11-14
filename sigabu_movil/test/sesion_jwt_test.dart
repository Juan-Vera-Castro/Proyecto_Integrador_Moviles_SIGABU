import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sigabu_movil/models/sesion_info.dart';
import 'package:sigabu_movil/models/usuario.dart';
import 'package:sigabu_movil/services/api_client.dart';
import 'package:sigabu_movil/services/auth_service.dart';
import 'package:sigabu_movil/services/sesion_storage.dart';

/// JWT de prueba (sin firma real: la app no la verifica, solo lee "exp").
String jwt({required Duration venceEn, String typ = 'access'}) {
  String b64(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().add(venceEn).millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256', 'typ': 'JWT'})}.${b64({'sub': 'u1', 'exp': exp, 'typ': typ})}.firma';
}

/// Servidor simulado: responde según la ruta y registra lo que recibió.
class ServidorFalso implements HttpClientAdapter {
  final peticiones = <RequestOptions>[];
  late ResponseBody Function(RequestOptions opciones) responder;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    peticiones.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(int estado, Map<String, dynamic> cuerpo) =>
    ResponseBody.fromString(jsonEncode(cuerpo), estado, headers: {'content-type': ['application/json']});

Map<String, dynamic> usuarioJson = {'id': 'u1', 'nombre': 'Ana Pérez', 'correo': 'ana@uceva.edu.co', 'codigo': '900000001', 'rol': 'estudiante'};

void main() {
  late ServidorFalso servidor;
  String? sesionPerdida;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    await sesionStorage.limpiar();
    servidor = ServidorFalso();
    api.adaptadorHttp = servidor;
    sesionPerdida = null;
    api.alPerderSesion = (mensaje) => sesionPerdida = mensaje;
    api.sesionIniciada();
  });

  group('Jwt', () {
    test('lee el vencimiento del token y lo enmascara sin mostrarlo completo', () {
      final token = jwt(venceEn: const Duration(minutes: 15));
      expect(Jwt.vence(token)!.isAfter(DateTime.now()), isTrue);
      final mascara = Jwt.enmascarar(token)!;
      expect(mascara.contains(token), isFalse);
      expect(mascara, contains('caracteres'));
      expect(Jwt.vence('no-es-jwt'), isNull);
    });
  });

  test('login guarda los tokens en almacenamiento seguro y el usuario en preferencias, no la contraseña', () async {
    servidor.responder = (o) => json(200, {
          'access_token': jwt(venceEn: const Duration(minutes: 15)),
          'refresh_token': jwt(venceEn: const Duration(days: 7), typ: 'refresh'),
          'usuario': usuarioJson,
        });

    final usuario = await authService.login('ana@uceva.edu.co', 'Secreta123');

    expect(usuario.nombre, 'Ana Pérez');
    expect(servidor.peticiones.single.headers['Authorization'], isNull, reason: 'el login no lleva token');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('usuario_correo'), 'ana@uceva.edu.co');
    expect(prefs.getKeys().any((k) => (prefs.get(k) ?? '').toString().contains('Secreta123')), isFalse);
    expect(prefs.getKeys().any((k) => k.contains('token')), isFalse, reason: 'los tokens no van en shared_preferences');
    expect(await sesionStorage.accessToken(), isNotNull);

    final info = await authService.info();
    expect(info.activa, isTrue);
    expect(info.tieneAccessToken, isTrue);
  });

  test('credenciales incorrectas: el error del backend llega con su mensaje', () async {
    servidor.responder = (o) => json(422, {
          'message': 'El correo o la contraseña no son correctos.',
          'errors': {'email': ['El correo o la contraseña no son correctos.']},
        });

    expect(
      () => authService.login('ana@uceva.edu.co', 'mala'),
      throwsA(isA<ApiException>().having((e) => e.mensaje, 'mensaje', 'El correo o la contraseña no son correctos.')),
    );
  });

  test('envía el token en el encabezado Authorization: Bearer', () async {
    final access = jwt(venceEn: const Duration(minutes: 15));
    await sesionStorage.guardarTokens(access: access, refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    servidor.responder = (o) => json(200, {'ok': true});

    await api.get('/inicio');

    expect(servidor.peticiones.single.headers['Authorization'], 'Bearer $access');
  });

  test('sin sesión, una petición protegida no sale al servidor', () async {
    servidor.responder = (o) => json(200, {});

    await expectLater(api.get('/citas'), throwsA(isA<ApiException>().having((e) => e.sinSesion, 'sinSesion', isTrue)));
    expect(servidor.peticiones, isEmpty);
  });

  test('con el access_token vencido, lo renueva antes de enviar la petición', () async {
    await sesionStorage.guardarTokens(access: jwt(venceEn: const Duration(minutes: -1)), refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    final nuevo = jwt(venceEn: const Duration(minutes: 15));
    servidor.responder = (o) => o.path == '/refresh'
        ? json(200, {'access_token': nuevo, 'refresh_token': jwt(venceEn: const Duration(days: 7), typ: 'refresh'), 'usuario': usuarioJson})
        : json(200, {'ok': true});

    await api.get('/inicio');

    expect(servidor.peticiones.map((p) => p.path), ['/refresh', '/inicio']);
    expect(servidor.peticiones.last.headers['Authorization'], 'Bearer $nuevo');
  });

  test('si la API responde token_expirado, renueva y repite la petición una vez', () async {
    await sesionStorage.guardarTokens(access: jwt(venceEn: const Duration(minutes: 10)), refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    var intentos = 0;
    servidor.responder = (o) {
      if (o.path == '/refresh') {
        return json(200, {'access_token': jwt(venceEn: const Duration(minutes: 15)), 'refresh_token': jwt(venceEn: const Duration(days: 7), typ: 'refresh')});
      }
      intentos++;
      return intentos == 1 ? json(401, {'message': 'Tu sesión expiró.', 'error': 'token_expirado'}) : json(200, {'datos': 'ok'});
    };

    final respuesta = await api.get('/citas');

    expect(respuesta['datos'], 'ok');
    expect(servidor.peticiones.map((p) => p.path), ['/citas', '/refresh', '/citas']);
    expect(sesionPerdida, isNull);
  });

  test('si el refresh_token fue revocado, borra la sesión y avisa para volver al login', () async {
    await sesionStorage.guardarTokens(access: jwt(venceEn: const Duration(minutes: -1)), refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    await sesionStorage.guardarUsuario(Usuario.fromJson(usuarioJson));
    servidor.responder = (o) => json(401, {'message': 'La sesión se cerró. Vuelve a iniciar sesión.', 'error': 'token_revocado'});

    await expectLater(api.get('/inicio'), throwsA(isA<ApiException>()));

    expect(sesionPerdida, isNotNull);
    expect(await sesionStorage.accessToken(), isNull);
    expect(await sesionStorage.usuario(), isNull);
    expect((await authService.info()).activa, isFalse);
  });

  test('un token inválido (401) cierra la sesión local', () async {
    await sesionStorage.guardarTokens(access: jwt(venceEn: const Duration(minutes: 10)), refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    servidor.responder = (o) => json(401, {'message': 'El token de acceso no es válido.', 'error': 'token_invalido'});

    await expectLater(api.get('/perfil'), throwsA(isA<ApiException>()));
    expect(sesionPerdida, 'El token de acceso no es válido.');
    expect(await sesionStorage.refreshToken(), isNull);
  });

  test('cerrar sesión revoca en el backend y borra los datos locales aunque no haya red', () async {
    await sesionStorage.guardarTokens(access: jwt(venceEn: const Duration(minutes: 10)), refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    servidor.responder = (o) => throw DioException.connectionError(requestOptions: o, reason: 'sin red');

    await authService.logout();

    expect(servidor.peticiones.single.path, '/logout');
    expect(await sesionStorage.accessToken(), isNull);
    expect(await sesionStorage.refreshToken(), isNull);
  });

  test('servidor caído: mensaje de conexión, sin cerrar la sesión', () async {
    await sesionStorage.guardarTokens(access: jwt(venceEn: const Duration(minutes: 10)), refresh: jwt(venceEn: const Duration(days: 7), typ: 'refresh'));
    servidor.responder = (o) => throw DioException.connectionError(requestOptions: o, reason: 'sin red');

    expect(await authService.verificarSesion(), EstadoSesion.sinConexion);
    expect(await sesionStorage.refreshToken(), isNotNull);
  });
}

