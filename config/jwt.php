<?php

/*
| Autenticación JWT de la app móvil del estudiante (routes/api.php).
|
| - access_token: JWT firmado con HS256, de vida corta. Va en cada petición protegida con
|   "Authorization: Bearer <token>" y el backend lo valida sin consultar la sesión.
| - refresh_token: JWT de vida larga que solo sirve para pedir un par nuevo. Su identificador
|   (jti) queda en jwt_refresh_tokens: se puede revocar (cerrar sesión) y se usa una sola vez.
*/

return [

    // Clave con que se firman los tokens. Si no se define, se deriva de APP_KEY.
    'secret' => env('JWT_SECRET'),

    'algoritmo' => 'HS256',

    // Quién emite el token (claim "iss"): se comprueba al validarlo.
    'emisor' => env('JWT_EMISOR', 'sigabu'),

    // Minutos de vida del access_token.
    'ttl_acceso' => (int) env('JWT_TTL_MINUTOS', 15),

    // Minutos de vida del refresh_token (7 días).
    'ttl_renovacion' => (int) env('JWT_REFRESH_TTL_MINUTOS', 10080),

    // Segundos de tolerancia por diferencias de reloj entre servidores.
    'tolerancia' => 30,
];
