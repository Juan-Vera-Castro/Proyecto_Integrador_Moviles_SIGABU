import 'api_client.dart';

/// Servicios de los módulos del estudiante. Cada uno conoce sus endpoints de la API; las
/// pantallas solo llaman a estos métodos y nunca arman rutas ni peticiones HTTP. Todos los
/// endpoints son protegidos: el interceptor JWT de [ApiClient] agrega el token.
typedef Json = Map<String, dynamic>;

/// Inicio, perfil y avisos.
class CuentaService {
  const CuentaService();

  Future<Json> inicio({String filtroTareas = 'todas'}) => api.get('/inicio', query: filtroTareas == 'todas' ? null : {'tareas': filtroTareas});

  Future<Json> perfil() => api.get('/perfil');

  Future<Json> actualizarPerfil({required String nombre, required String correo}) => api.patch('/perfil', {'name': nombre, 'email': correo});

  Future<Json> cambiarContrasena({required String actual, required String nueva, required String confirmacion}) =>
      api.put('/perfil/contrasena', {'current_password': actual, 'password': nueva, 'password_confirmation': confirmacion});

  Future<Json> avisos({int pagina = 1}) => api.get('/notificaciones', query: pagina > 1 ? {'page': '$pagina'} : null);

  Future<Json> leerAviso(String id) => api.post('/notificaciones/$id/leer');

  Future<Json> leerTodosLosAvisos() => api.post('/notificaciones/leer-todas');
}

/// Solicitudes de cita, mis citas y horarios propuestos.
class CitasService {
  const CitasService();

  Future<Json> misCitas() => api.get('/citas');

  Future<Json> formularioSolicitud() => api.get('/citas/formulario');

  Future<Json> solicitar(Json datos) => api.post('/citas', datos);

  Future<Json> elegirHorario(String idPropuesta) => api.post('/propuestas/$idPropuesta/elegir');

  Future<Json> rechazarHorarios(String idCaso) => api.post('/casos/$idCaso/propuestas/rechazar');
}

/// Consentimiento informado (general y del Proceso de Inclusión).
class ConsentimientoService {
  const ConsentimientoService();

  Future<Json> formularioGeneral(String idCaso) => api.get('/casos/$idCaso/consentimiento');

  Future<Json> registrarGeneral(String idCaso, Json datos) => api.post('/casos/$idCaso/consentimiento', datos);

  Future<String> pdfGeneral(String idAceptacion, String nombre) => api.descargar('/consentimientos/$idAceptacion/documento.pdf', nombre);

  Future<Json> formularioInclusion(String idCaso) => api.get('/casos/$idCaso/inclusion/consentimiento/formulario');

  Future<Json> guardarBorradorInclusion(String idCaso, Json datos) => api.put('/casos/$idCaso/inclusion/borradores/consentimiento', {'datos': datos});

  Future<Json> enviarInclusion(String idCaso, Json datos) => api.post('/casos/$idCaso/inclusion/consentimiento', datos);

  Future<Json> verInclusion(String idCaso) => api.get('/casos/$idCaso/inclusion/consentimiento');

  Future<Json> revocarInclusion(String idCaso) => api.post('/casos/$idCaso/inclusion/consentimiento/revocar');

  Future<String> pdfInclusion(String idCaso, String nombre) => api.descargar('/casos/$idCaso/inclusion/consentimiento.pdf', nombre);
}

/// Violencias de Género, apoyo alimentario y recursos.
class BienestarService {
  const BienestarService();

  Future<Json> reportes() => api.get('/reportes');

  Future<Json> enviarReporte(Json datos) => api.post('/reportes', datos);

  Future<Json> alimentario() => api.get('/alimentario');

  Future<Json> consultarFicha(String codigo) => api.get('/alimentario/consultar-ficha', query: {'codigo': codigo});

  Future<Json> solicitarMercado(Json datos) => api.post('/alimentario', datos);

  Future<Json> recursos() => api.get('/recursos');

  Future<String> descargarRecurso(int id, String nombre) => api.descargar('/recursos/$id/archivo', nombre);
}

const cuentaService = CuentaService();
const citasService = CitasService();
const consentimientoService = ConsentimientoService();
const bienestarService = BienestarService();
