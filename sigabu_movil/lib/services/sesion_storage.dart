import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/usuario.dart';

/// Dónde se guarda la sesión en el teléfono:
///
/// - flutter_secure_storage (Keystore de Android / Keychain de iOS): access_token y refresh_token.
/// - shared_preferences: solo datos no sensibles del usuario (nombre, correo, código).
///
/// La contraseña nunca se guarda.
class SesionStorage {
  SesionStorage._();

  static final SesionStorage instancia = SesionStorage._();

  // En Android cifra con una clave del Keystore; en iOS usa el Keychain.
  static const _seguro = FlutterSecureStorage();

  static const _claveAccess = 'access_token';
  static const _claveRefresh = 'refresh_token';
  static const _prefijoUsuario = 'usuario_';
  static const _claveIniciada = 'sesion_iniciada_en';
  static const _camposUsuario = ['id', 'nombre', 'correo', 'codigo'];

  // Copia en memoria para no leer el almacenamiento seguro en cada petición.
  String? _access;
  String? _refresh;
  bool _cargado = false;

  Future<void> _cargar() async {
    if (_cargado) return;
    _access = await _seguro.read(key: _claveAccess);
    _refresh = await _seguro.read(key: _claveRefresh);
    _cargado = true;
  }

  Future<String?> accessToken() async {
    await _cargar();
    return _access;
  }

  Future<String?> refreshToken() async {
    await _cargar();
    return _refresh;
  }

  Future<void> guardarTokens({required String access, required String refresh}) async {
    _access = access;
    _refresh = refresh;
    _cargado = true;
    await _seguro.write(key: _claveAccess, value: access);
    await _seguro.write(key: _claveRefresh, value: refresh);
  }

  Future<void> guardarUsuario(Usuario usuario, {bool nuevaSesion = false}) async {
    final prefs = await SharedPreferences.getInstance();
    for (final campo in _camposUsuario) {
      await prefs.remove('$_prefijoUsuario$campo');
    }
    for (final e in usuario.toPreferencias().entries) {
      await prefs.setString('$_prefijoUsuario${e.key}', e.value);
    }
    if (nuevaSesion) await prefs.setString(_claveIniciada, DateTime.now().toIso8601String());
  }

  Future<Usuario?> usuario() async {
    final prefs = await SharedPreferences.getInstance();
    final datos = {for (final c in _camposUsuario) c: prefs.getString('$_prefijoUsuario$c')};
    return datos['id'] == null ? null : Usuario.fromPreferencias(datos);
  }

  Future<DateTime?> iniciadaEn() async {
    final prefs = await SharedPreferences.getInstance();
    final valor = prefs.getString(_claveIniciada);
    return valor == null ? null : DateTime.tryParse(valor);
  }

  /// Cierra la sesión en el teléfono: borra tokens y datos del usuario.
  Future<void> limpiar() async {
    _access = null;
    _refresh = null;
    _cargado = true;
    await _seguro.delete(key: _claveAccess);
    await _seguro.delete(key: _claveRefresh);
    final prefs = await SharedPreferences.getInstance();
    for (final campo in _camposUsuario) {
      await prefs.remove('$_prefijoUsuario$campo');
    }
    await prefs.remove(_claveIniciada);
  }
}

final sesionStorage = SesionStorage.instancia;
