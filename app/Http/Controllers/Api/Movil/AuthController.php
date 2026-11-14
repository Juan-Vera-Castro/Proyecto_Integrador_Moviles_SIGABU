<?php

namespace App\Http\Controllers\Api\Movil;

use App\Http\Controllers\Controller;
use App\Models\Persona;
use App\Models\User;
use App\Services\Jwt\JwtService;
use App\Services\Jwt\TokenJwtInvalido;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * Autenticación JWT de la app móvil. Mismas reglas que el login web (LoginRequest): correo
 * institucional, cuenta activa, el mismo mensaje si el correo o la contraseña fallan y bloqueo
 * tras 5 intentos. Solo entra el rol estudiante.
 *
 * - POST /login    credenciales => access_token + refresh_token
 * - POST /refresh  refresh_token => par nuevo (el usado queda revocado)
 * - POST /logout   (protegido) revoca el refresh_token
 * - GET  /yo       (protegido) usuario autenticado: sirve para verificar la sesión
 */
class AuthController extends Controller
{
    private const CREDENCIALES_INVALIDAS = 'El correo o la contraseña no son correctos.';

    private const MAX_INTENTOS = 5;

    public function __construct(private readonly JwtService $jwt) {}

    public function login(Request $request): JsonResponse
    {
        $datos = $request->validate([
            'email' => ['required', 'string', 'email'],
            'password' => ['required', 'string'],
            'dispositivo' => ['nullable', 'string', 'max:100'],
        ], [
            'email.required' => 'Escribe tu correo institucional.',
            'email.email' => 'Escribe un correo válido.',
            'password.required' => 'Escribe tu contraseña.',
        ]);

        $clave = Str::transliterate(Str::lower($datos['email']).'|'.$request->ip().'|movil');

        if (RateLimiter::tooManyAttempts($clave, self::MAX_INTENTOS)) {
            $segundos = RateLimiter::availableIn($clave);

            throw ValidationException::withMessages([
                'email' => "Demasiados intentos. Intenta de nuevo en {$segundos} segundos.",
            ]);
        }

        $usuario = Persona::where('correo_inst', $datos['email'])->first()?->usuario;

        if (! $usuario || ! $usuario->estado_activo || ! $this->contrasenaValida($usuario, $datos['password'])) {
            RateLimiter::hit($clave);

            // 422 con el error en "email": credenciales incorrectas (no 401, que es "sin sesión").
            throw ValidationException::withMessages(['email' => self::CREDENCIALES_INVALIDAS]);
        }

        RateLimiter::clear($clave);

        if ($usuario->role !== 'estudiante') {
            return response()->json(['message' => 'La app móvil es solo para estudiantes. Ingresa a SIGABU desde la web con esta cuenta.'], 403);
        }

        return response()->json($this->jwt->emitirPar($usuario, $datos['dispositivo'] ?? 'App móvil') + [
            'usuario' => self::usuario($usuario),
        ]);
    }

    public function refresh(Request $request): JsonResponse
    {
        try {
            [$usuario, $par] = $this->jwt->renovar($request->input('refresh_token'));
        } catch (TokenJwtInvalido $e) {
            return response()->json(['message' => $e->getMessage(), 'error' => $e->codigo], 401);
        }

        if ($usuario->role !== 'estudiante') {
            return response()->json(['message' => 'La app móvil es solo para estudiantes.'], 403);
        }

        return response()->json($par + ['usuario' => self::usuario($usuario)]);
    }

    public function yo(Request $request): JsonResponse
    {
        return response()->json(['usuario' => self::usuario($request->user())]);
    }

    public function logout(Request $request): JsonResponse
    {
        $this->jwt->revocar($request->user(), $request->input('refresh_token'));

        return response()->json(['mensaje' => 'Cerraste sesión.']);
    }

    /**
     * @return array<string, mixed>
     */
    public static function usuario(User $usuario): array
    {
        $persona = $usuario->persona;

        return [
            'id' => $usuario->id_usuario,
            'nombre' => $persona?->nombre_completo,
            'correo' => $persona?->correo_inst,
            'codigo' => $usuario->codigo_unico,
            'documento' => $persona?->numero_documento,
            'tipo_documento' => $persona?->tipo_documento,
            'rol' => $usuario->role,
        ];
    }

    private function contrasenaValida(User $usuario, string $contrasena): bool
    {
        try {
            return Hash::check($contrasena, $usuario->getAuthPassword());
        } catch (\RuntimeException $e) {
            // contrasena_hash no es bcrypt (p. ej. usuario creado a mano en la BD).
            Log::warning('Hash de contraseña inválido para el usuario '.$usuario->id_usuario.': '.$e->getMessage());

            return false;
        }
    }
}
