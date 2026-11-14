<?php

namespace App\Services\Jwt;

use App\Models\JwtRefreshToken;
use App\Models\User;
use Firebase\JWT\ExpiredException;
use Firebase\JWT\JWT;
use Firebase\JWT\Key;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use stdClass;
use Throwable;

/**
 * Emite y valida los JWT de la app móvil (config/jwt.php).
 *
 * Claims: iss (emisor), sub (id_usuario), iat, nbf, exp, jti y typ ("access" o "refresh").
 * No llevan datos personales: el contenido de un JWT solo está codificado, no cifrado.
 */
class JwtService
{
    public const ACCESO = 'access';

    public const RENOVACION = 'refresh';

    /**
     * Inicia sesión: un access_token y un refresh_token nuevos.
     *
     * @return array{access_token: string, refresh_token: string, token_type: string, expires_in: int, refresh_expires_in: int}
     */
    public function emitirPar(User $usuario, ?string $dispositivo = null): array
    {
        $jti = (string) Str::uuid();
        $venceRenovacion = now()->addMinutes($this->ttlRenovacion());

        JwtRefreshToken::create([
            'jti' => $jti,
            'id_usuario' => $usuario->id_usuario,
            'dispositivo' => $dispositivo ? Str::limit($dispositivo, 100, '') : null,
            'creado_en' => now(),
            'vence_en' => $venceRenovacion,
        ]);

        return [
            'access_token' => $this->firmar($usuario, self::ACCESO, (string) Str::uuid(), $this->ttlAcceso()),
            'refresh_token' => $this->firmar($usuario, self::RENOVACION, $jti, $this->ttlRenovacion()),
            'token_type' => 'Bearer',
            'expires_in' => $this->ttlAcceso() * 60,
            'refresh_expires_in' => $this->ttlRenovacion() * 60,
        ];
    }

    /**
     * Valida un access_token y devuelve su usuario (activo).
     *
     * @throws TokenJwtInvalido
     */
    public function usuarioDeAcceso(?string $token): User
    {
        $claims = $this->decodificar($token, self::ACCESO);

        return $this->usuarioActivo($claims);
    }

    /**
     * Cambia un refresh_token vigente por un par nuevo y revoca el usado (rotación): un
     * refresh_token robado sirve, como mucho, una vez.
     *
     * @return array{0: User, 1: array<string, mixed>}
     *
     * @throws TokenJwtInvalido
     */
    public function renovar(?string $refreshToken): array
    {
        $claims = $this->decodificar($refreshToken, self::RENOVACION);
        $usuario = $this->usuarioActivo($claims);

        return DB::transaction(function () use ($claims, $usuario) {
            $registro = JwtRefreshToken::whereKey($claims->jti)->lockForUpdate()->first();

            if (! $registro || $registro->id_usuario !== $usuario->id_usuario || ! $registro->estaVigente()) {
                throw new TokenJwtInvalido(TokenJwtInvalido::REVOCADO);
            }

            $registro->update(['revocado_en' => now()]);

            return [$usuario, $this->emitirPar($usuario, $registro->dispositivo)];
        });
    }

    /**
     * Cierra la sesión: revoca el refresh_token indicado (si es del usuario) o, sin él, todos
     * los del usuario. El access_token deja de servir cuando vence (vida corta).
     */
    public function revocar(User $usuario, ?string $refreshToken = null): int
    {
        $consulta = JwtRefreshToken::where('id_usuario', $usuario->id_usuario)->whereNull('revocado_en');

        if ($refreshToken) {
            try {
                $claims = $this->decodificar($refreshToken, self::RENOVACION);
            } catch (TokenJwtInvalido) {
                return 0;
            }
            $consulta->whereKey($claims->jti);
        }

        return $consulta->update(['revocado_en' => now()]);
    }

    /**
     * @throws TokenJwtInvalido
     */
    public function decodificar(?string $token, string $tipo): stdClass
    {
        if ($token === null || trim($token) === '') {
            throw new TokenJwtInvalido(TokenJwtInvalido::AUSENTE);
        }

        JWT::$leeway = (int) config('jwt.tolerancia', 0);
        // El vencimiento se compara con el mismo reloj con que se firmó (now() de Laravel).
        JWT::$timestamp = now()->getTimestamp();

        try {
            $claims = JWT::decode($token, new Key($this->clave(), (string) config('jwt.algoritmo')));
        } catch (ExpiredException) {
            throw new TokenJwtInvalido(TokenJwtInvalido::EXPIRADO);
        } catch (Throwable) {
            // Firma alterada, mal formado, algoritmo distinto o aún no válido (nbf).
            throw new TokenJwtInvalido(TokenJwtInvalido::INVALIDO);
        }

        // Un refresh_token no sirve como access_token ni al revés, y solo valen los nuestros.
        if (($claims->typ ?? null) !== $tipo || ($claims->iss ?? null) !== config('jwt.emisor') || empty($claims->sub) || empty($claims->jti)) {
            throw new TokenJwtInvalido(TokenJwtInvalido::INVALIDO);
        }

        return $claims;
    }

    private function firmar(User $usuario, string $tipo, string $jti, int $minutos): string
    {
        $ahora = now()->getTimestamp();

        return JWT::encode([
            'iss' => config('jwt.emisor'),
            'sub' => $usuario->id_usuario,
            'iat' => $ahora,
            'nbf' => $ahora,
            'exp' => $ahora + $minutos * 60,
            'jti' => $jti,
            'typ' => $tipo,
        ], $this->clave(), (string) config('jwt.algoritmo'));
    }

    /**
     * @throws TokenJwtInvalido
     */
    private function usuarioActivo(stdClass $claims): User
    {
        $usuario = User::find($claims->sub);

        if (! $usuario || ! $usuario->estado_activo) {
            throw new TokenJwtInvalido(TokenJwtInvalido::USUARIO_INACTIVO);
        }

        return $usuario;
    }

    /**
     * JWT_SECRET o, si no está, una clave de 256 bits derivada de APP_KEY.
     */
    private function clave(): string
    {
        $secreto = (string) config('jwt.secret');

        return $secreto !== '' ? $secreto : hash('sha256', 'sigabu-jwt|'.config('app.key'), true);
    }

    private function ttlAcceso(): int
    {
        return max(1, (int) config('jwt.ttl_acceso'));
    }

    private function ttlRenovacion(): int
    {
        return max(1, (int) config('jwt.ttl_renovacion'));
    }
}
