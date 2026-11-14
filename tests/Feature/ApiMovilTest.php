<?php

namespace Tests\Feature;

use App\Models\Actuacion;
use App\Models\Caso;
use App\Models\Facultad;
use App\Models\JwtRefreshToken;
use App\Models\PropuestaCita;
use App\Models\SolicitudAtencion;
use App\Models\User;
use App\Services\Jwt\JwtService;
use Firebase\JWT\JWT;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\Concerns\CreaEsquemaSigabu;
use Tests\TestCase;

/**
 * API de la app móvil del estudiante (routes/api.php): autenticación JWT (access_token y
 * refresh_token), protección de los endpoints en el backend, solo para estudiantes, y acciones
 * de la web respondidas en JSON.
 */
class ApiMovilTest extends TestCase
{
    use CreaEsquemaSigabu, RefreshDatabase;

    private User $estudiante;

    protected function setUp(): void
    {
        parent::setUp();

        Carbon::setTestNow(Carbon::parse('2026-10-06 11:30:00', Actuacion::ZONA_HORARIA));
        config(['jwt.secret' => str_repeat('clave-de-prueba-', 4), 'jwt.ttl_acceso' => 15]);
        $this->crearEsquemaSigabu();
        $this->estudiante = $this->crearUsuarioConRol('Persona', ['correo_inst' => 'ana@uceva.edu.co', 'nombre_completo' => 'Ana Pérez']);
    }

    protected function tearDown(): void
    {
        Carbon::setTestNow();

        parent::tearDown();
    }

    /**
     * @return array<string, mixed>
     */
    private function par(?User $usuario = null): array
    {
        return app(JwtService::class)->emitirPar($usuario ?? $this->estudiante, 'prueba');
    }

    private function token(?User $usuario = null): string
    {
        return $this->par($usuario)['access_token'];
    }

    private static function decodificarParte(string $parte): array
    {
        return json_decode(base64_decode(strtr($parte, '-_', '+/')), true);
    }

    /**
     * DADO un estudiante activo,
     * CUANDO inicia sesión con su correo y contraseña,
     * ENTONCES recibe un JWT de acceso y uno de renovación, y con el de acceso entra a su inicio.
     */
    public function test_el_estudiante_inicia_sesion_y_recibe_un_jwt(): void
    {
        $respuesta = $this->postJson('/api/movil/login', ['email' => 'ana@uceva.edu.co', 'password' => 'password'])
            ->assertOk()
            ->assertJsonPath('token_type', 'Bearer')
            ->assertJsonPath('expires_in', 900)
            ->assertJsonPath('usuario.nombre', 'Ana Pérez')
            ->assertJsonPath('usuario.rol', 'estudiante')
            ->assertJsonStructure(['access_token', 'refresh_token', 'refresh_expires_in']);

        // Un JWT: tres partes en base64url, cabecera HS256 y sin datos personales en el contenido.
        $partes = explode('.', $respuesta->json('access_token'));
        $this->assertCount(3, $partes);
        $this->assertSame('HS256', self::decodificarParte($partes[0])['alg']);
        $contenido = self::decodificarParte($partes[1]);
        $this->assertSame($this->estudiante->id_usuario, $contenido['sub']);
        $this->assertSame('access', $contenido['typ']);
        $this->assertArrayNotHasKey('correo', $contenido);

        $this->withToken($respuesta->json('access_token'))
            ->getJson('/api/movil/inicio')
            ->assertOk()
            ->assertJsonPath('usuario.correo', 'ana@uceva.edu.co')
            ->assertJsonStructure(['tareas', 'proxima_cita', 'filtros', 'avisos_sin_leer']);
    }

    public function test_credenciales_invalidas_dan_el_mismo_mensaje(): void
    {
        $this->postJson('/api/movil/login', ['email' => 'ana@uceva.edu.co', 'password' => 'mala'])
            ->assertStatus(422)
            ->assertJsonPath('errors.email.0', 'El correo o la contraseña no son correctos.')
            ->assertJsonMissingPath('access_token');

        $this->postJson('/api/movil/login', ['email' => 'nadie@uceva.edu.co', 'password' => 'password'])
            ->assertStatus(422)
            ->assertJsonPath('errors.email.0', 'El correo o la contraseña no son correctos.');
    }

    /**
     * DADO un profesional,
     * CUANDO intenta entrar a la app o usar la API con un JWT válido,
     * ENTONCES se le niega: la app es solo para estudiantes.
     */
    public function test_solo_entran_estudiantes(): void
    {
        $profesional = $this->crearUsuarioConRol('Profesional', ['correo_inst' => 'pro@uceva.edu.co']);

        $this->postJson('/api/movil/login', ['email' => 'pro@uceva.edu.co', 'password' => 'password'])->assertForbidden();
        $this->withToken($this->token($profesional))->getJson('/api/movil/citas')->assertForbidden();
    }

    /**
     * Los endpoints protegidos, de lectura y de escritura, rechazan con 401 una petición sin
     * token, aunque no pida JSON, y no guardan nada.
     */
    public function test_sin_token_responde_401(): void
    {
        $this->get('/api/movil/inicio')->assertUnauthorized()->assertJsonPath('error', 'token_ausente');
        $this->postJson('/api/movil/citas', ['tipo_servicio' => 'Salud Mental'])->assertUnauthorized();
        $this->postJson('/api/movil/reportes', [])->assertUnauthorized();
        $this->patchJson('/api/movil/perfil', ['name' => 'Otro', 'email' => 'otro@uceva.edu.co'])->assertUnauthorized();

        $this->assertSame('Ana Pérez', $this->estudiante->persona->fresh()->nombre_completo);
    }

    public function test_token_alterado_o_ajeno_responde_401(): void
    {
        [$cabecera, $contenido, $firma] = explode('.', $this->token());
        $falso = self::decodificarParte($contenido);
        $falso['sub'] = $this->crearUsuarioConRol('Persona')->id_usuario;
        $contenidoFalso = rtrim(strtr(base64_encode(json_encode($falso)), '+/', '-_'), '=');

        $this->withToken("{$cabecera}.{$contenidoFalso}.{$firma}")->getJson('/api/movil/yo')
            ->assertUnauthorized()->assertJsonPath('error', 'token_invalido');
        $this->withToken('no-es-un-jwt')->getJson('/api/movil/yo')
            ->assertUnauthorized()->assertJsonPath('error', 'token_invalido');

        // Firmado con otra clave.
        $ajeno = JWT::encode([
            'iss' => 'sigabu', 'sub' => $this->estudiante->id_usuario, 'exp' => now()->addHour()->getTimestamp(), 'jti' => 'x', 'typ' => 'access',
        ], str_repeat('otra-clave-ajena', 4), 'HS256');
        $this->withToken($ajeno)->getJson('/api/movil/yo')->assertUnauthorized()->assertJsonPath('error', 'token_invalido');
    }

    public function test_token_expirado_responde_401(): void
    {
        $token = $this->token();

        $this->withToken($token)->getJson('/api/movil/yo')->assertOk();

        Carbon::setTestNow(now()->addMinutes(16));

        $this->withToken($token)->getJson('/api/movil/yo')
            ->assertUnauthorized()
            ->assertJsonPath('error', 'token_expirado')
            ->assertJsonPath('message', 'Tu sesión expiró. Vuelve a iniciar sesión.');
    }

    public function test_el_refresh_token_no_sirve_como_token_de_acceso(): void
    {
        $this->withToken($this->par()['refresh_token'])->getJson('/api/movil/yo')
            ->assertUnauthorized()->assertJsonPath('error', 'token_invalido');
    }

    /**
     * DADO un access_token vencido,
     * CUANDO la app pide un par nuevo con el refresh_token,
     * ENTONCES recibe tokens nuevos y el refresh_token usado ya no vuelve a servir (rotación).
     */
    public function test_renovar_con_el_refresh_token(): void
    {
        $par = $this->par();
        Carbon::setTestNow(now()->addMinutes(20));

        $nuevo = $this->postJson('/api/movil/refresh', ['refresh_token' => $par['refresh_token']])
            ->assertOk()
            ->assertJsonStructure(['access_token', 'refresh_token', 'usuario']);

        $this->withToken($nuevo->json('access_token'))->getJson('/api/movil/yo')->assertOk();

        $this->postJson('/api/movil/refresh', ['refresh_token' => $par['refresh_token']])
            ->assertUnauthorized()->assertJsonPath('error', 'token_revocado');
        // Un access_token (aunque esté vigente) no sirve para renovar.
        $this->postJson('/api/movil/refresh', ['refresh_token' => $nuevo->json('access_token')])
            ->assertUnauthorized()->assertJsonPath('error', 'token_invalido');
    }

    public function test_cerrar_sesion_revoca_el_refresh_token(): void
    {
        $par = $this->par();

        $this->withToken($par['access_token'])->postJson('/api/movil/logout', ['refresh_token' => $par['refresh_token']])->assertOk();

        $this->assertNotNull(JwtRefreshToken::sole()->revocado_en);
        $this->postJson('/api/movil/refresh', ['refresh_token' => $par['refresh_token']])
            ->assertUnauthorized()->assertJsonPath('error', 'token_revocado');
    }

    public function test_una_cuenta_desactivada_deja_de_tener_acceso(): void
    {
        $token = $this->token();
        $this->estudiante->forceFill(['estado_activo' => false])->save();

        $this->withToken($token)->getJson('/api/movil/yo')->assertUnauthorized()->assertJsonPath('error', 'usuario_inactivo');
    }

    /**
     * DADO un estudiante sin facultad registrada,
     * CUANDO solicita una cita desde la app,
     * ENTONCES se crea el caso con las reglas de la web y la respuesta trae el mensaje en JSON.
     */
    public function test_solicitar_cita_reutiliza_las_reglas_de_la_web(): void
    {
        $facultad = Facultad::where('nombre', 'Facultad de Ingeniería')->sole();
        $token = $this->token();

        $this->withToken($token)->postJson('/api/movil/citas', ['tipo_servicio' => 'Salud Mental'])
            ->assertStatus(422)
            ->assertJsonValidationErrors(['id_facultad', 'jornada', 'franja_horaria']);

        $this->withToken($token)->postJson('/api/movil/citas', [
            'tipo_servicio' => 'Salud Mental',
            'id_facultad' => $facultad->id_facultad,
            'jornada' => 'Diurna',
            'franja_horaria' => 'Tarde',
        ])->assertOk()->assertJsonPath('mensaje', fn (string $mensaje) => str_starts_with($mensaje, 'Recibimos tu solicitud'));

        $this->withToken($token)->getJson('/api/movil/citas')
            ->assertOk()
            ->assertJsonCount(1, 'casos')
            ->assertJsonPath('casos.0.servicio', 'Salud Mental')
            ->assertJsonPath('casos.0.estado', Caso::CITA_PENDIENTE);
    }

    /**
     * DADO un caso con dos horarios propuestos por el profesional,
     * CUANDO el estudiante elige uno desde la app,
     * ENTONCES queda la cita, y elegir otra vez responde el error de la web en JSON.
     */
    public function test_elegir_un_horario_propuesto(): void
    {
        $profesional = $this->crearUsuarioConRol('Profesional');
        $solicitud = SolicitudAtencion::create(['id_persona' => $this->estudiante->persona->id_persona, 'tipo_servicio' => 'Inclusión']);
        $caso = Caso::where('id_solicitud_origen', $solicitud->id_solicitud)->sole();
        $caso->forceFill(['id_profesional' => $profesional->id_usuario, 'estado_caso' => Caso::ESTADO_ABIERTO])->save();
        $propuesta = PropuestaCita::create([
            'id_caso' => $caso->id_caso,
            'id_profesional' => $profesional->id_usuario,
            'fecha_hora' => '2026-10-08 09:00:00',
            'fecha_propuesta' => now()->toDateTimeString(),
        ]);
        $token = $this->token();

        $this->withToken($token)->getJson('/api/movil/citas')->assertJsonPath('casos.0.propuestas.0.id', $propuesta->id_propuesta);

        $this->withToken($token)->postJson("/api/movil/propuestas/{$propuesta->id_propuesta}/elegir")
            ->assertOk()
            ->assertJsonPath('mensaje', 'Tu cita quedó agendada el 2026-10-08 a las 9:00 am.');

        $this->withToken($token)->postJson("/api/movil/propuestas/{$propuesta->id_propuesta}/elegir")
            ->assertStatus(422)
            ->assertJsonPath('errors.propuesta.0', 'Ese horario ya no está disponible. Revisa los horarios vigentes.');

        $this->withToken($token)->getJson('/api/movil/inicio')->assertJsonPath('proxima_cita.fecha_hora', '2026-10-08T09:00:00');
    }

    public function test_no_ve_ni_responde_casos_de_otro_estudiante(): void
    {
        $otro = $this->crearUsuarioConRol('Persona');
        $solicitud = SolicitudAtencion::create(['id_persona' => $otro->persona->id_persona, 'tipo_servicio' => 'Salud Mental']);
        $caso = Caso::where('id_solicitud_origen', $solicitud->id_solicitud)->sole();
        $token = $this->token();

        $this->withToken($token)->getJson('/api/movil/citas')->assertJsonCount(0, 'casos');
        $this->withToken($token)->postJson("/api/movil/casos/{$caso->id_caso}/propuestas/rechazar")->assertForbidden();
        $this->withToken($token)->getJson("/api/movil/casos/{$caso->id_caso}/consentimiento")->assertForbidden();
    }

    /**
     * Las acciones de la web que terminan con un mensaje de error en la sesión responden 409.
     */
    public function test_errores_de_la_web_salen_como_409(): void
    {
        $token = $this->token();
        $datos = ['situacion' => 'Cabeza de familia', 'estrato' => 2, 'acepta_datos' => true];

        $this->withToken($token)->postJson('/api/movil/alimentario', $datos)->assertOk();
        $this->withToken($token)->postJson('/api/movil/alimentario', $datos)
            ->assertStatus(409)
            ->assertJsonPath('message', fn (string $mensaje) => str_starts_with($mensaje, 'Ya tienes una solicitud pendiente'));
    }

    public function test_reporte_anonimo_devuelve_su_codigo(): void
    {
        $this->withToken($this->token())->postJson('/api/movil/reportes', [
            'tipo_reportante' => 'Anónimo',
            'relato' => 'Relato de prueba con suficientes caracteres.',
            'acepta_datos' => true,
        ])->assertOk()->assertJsonPath('datos.anonimo', true)->assertJsonStructure(['datos' => ['codigo']]);
    }
}
