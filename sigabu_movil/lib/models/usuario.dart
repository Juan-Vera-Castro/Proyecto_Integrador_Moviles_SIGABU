/// Estudiante autenticado, tal como lo entrega la API (`usuario` en /login, /refresh y /yo).
class Usuario {
  const Usuario({
    required this.id,
    required this.nombre,
    required this.correo,
    this.codigo,
    this.documento,
    this.tipoDocumento,
    this.rol,
  });

  final String id;
  final String nombre;
  final String correo;
  final String? codigo;
  final String? documento;
  final String? tipoDocumento;
  final String? rol;

  String get primerNombre => nombre.trim().split(RegExp(r'\s+')).first;

  factory Usuario.fromJson(Map<String, dynamic> json) => Usuario(
        id: json['id']?.toString() ?? '',
        nombre: json['nombre']?.toString() ?? '',
        correo: json['correo']?.toString() ?? '',
        codigo: json['codigo']?.toString(),
        documento: json['documento']?.toString(),
        tipoDocumento: json['tipo_documento']?.toString(),
        rol: json['rol']?.toString(),
      );

  /// Solo datos no sensibles: es lo que se guarda en shared_preferences.
  Map<String, String> toPreferencias() => {
        'id': id,
        'nombre': nombre,
        'correo': correo,
        'codigo': ?codigo,
      };

  factory Usuario.fromPreferencias(Map<String, String?> datos) => Usuario(
        id: datos['id'] ?? '',
        nombre: datos['nombre'] ?? '',
        correo: datos['correo'] ?? '',
        codigo: datos['codigo'],
      );
}
