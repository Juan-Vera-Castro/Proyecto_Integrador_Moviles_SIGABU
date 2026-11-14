<?php

namespace App\Services\Jwt;

use RuntimeException;

/**
 * Un token que no sirve: ausente, mal formado o con firma alterada, vencido o revocado. La
 * API lo responde con 401 y el código, para que la app sepa si debe renovar o volver al login.
 */
class TokenJwtInvalido extends RuntimeException
{
    public const AUSENTE = 'token_ausente';

    public const INVALIDO = 'token_invalido';

    public const EXPIRADO = 'token_expirado';

    public const REVOCADO = 'token_revocado';

    public const USUARIO_INACTIVO = 'usuario_inactivo';

    private const MENSAJES = [
        self::AUSENTE => 'Debes iniciar sesión: la petición no trae el token de acceso.',
        self::INVALIDO => 'El token de acceso no es válido. Vuelve a iniciar sesión.',
        self::EXPIRADO => 'Tu sesión expiró. Vuelve a iniciar sesión.',
        self::REVOCADO => 'La sesión se cerró. Vuelve a iniciar sesión.',
        self::USUARIO_INACTIVO => 'Tu cuenta no está activa. Comunícate con Bienestar Universitario.',
    ];

    public function __construct(public readonly string $codigo)
    {
        parent::__construct(self::MENSAJES[$codigo] ?? self::MENSAJES[self::INVALIDO]);
    }
}
