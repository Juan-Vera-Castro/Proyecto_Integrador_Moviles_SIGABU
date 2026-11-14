<?php

namespace App\Http\Middleware;

use App\Services\Jwt\JwtService;
use App\Services\Jwt\TokenJwtInvalido;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

/**
 * Protege los endpoints de la app móvil: exige "Authorization: Bearer <access_token>" y valida
 * el JWT (firma, emisor, tipo y vencimiento) antes de llegar al controlador. Sin token, con
 * un token inválido o vencido responde 401 con el código del motivo:
 *
 *   {"message": "Tu sesión expiró...", "error": "token_expirado"}
 *
 * Si es válido, el usuario queda autenticado en el guard "api" para esta petición, así
 * $request->user(), las políticas y las validaciones de la web funcionan igual.
 */
class AutenticarJwt
{
    public function __construct(private readonly JwtService $jwt) {}

    public function handle(Request $request, Closure $next): Response
    {
        try {
            $usuario = $this->jwt->usuarioDeAcceso($request->bearerToken());
        } catch (TokenJwtInvalido $e) {
            return response()->json(['message' => $e->getMessage(), 'error' => $e->codigo], 401, [
                'WWW-Authenticate' => 'Bearer error="invalid_token"',
            ]);
        }

        $request->attributes->set('usuario_jwt', $usuario);
        Auth::shouldUse('api');

        return $next($request);
    }
}
