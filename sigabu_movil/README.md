# SIGABU Estudiante (Flutter)

App móvil del panel del estudiante de SIGABU, con autenticación JWT. Cómo correrla y cómo funciona la autenticación: sección *App móvil del estudiante (Flutter)* del [README principal](../README.md).

## Estructura

| Carpeta | Qué hay |
|---|---|
| `lib/config.dart` | Dirección del backend (`--dart-define=API_URL=...`) |
| `lib/models/` | `Usuario` y `SesionInfo` (estado de la sesión, lectura del vencimiento del JWT) |
| `lib/services/api_client.dart` | Dio con el interceptor JWT: agrega el token, lo renueva y maneja el 401 |
| `lib/services/sesion_storage.dart` | Tokens en flutter_secure_storage; nombre y correo en shared_preferences |
| `lib/services/auth_service.dart` | Login, logout, verificar la sesión e información de la sesión |
| `lib/services/estudiante_services.dart` | Un servicio por módulo: cuenta, citas, consentimiento y bienestar |
| `lib/screens/` | Pantallas: arranque (verifica la sesión), login, Mi sesión y las del panel |
| `lib/widgets/firma.dart` | Firma táctil: exporta un PNG transparente como el lienzo de la web |

## Pruebas

```
flutter analyze
flutter test
```

`test/sesion_jwt_test.dart` simula el servidor y prueba el interceptor: envío del token, renovación cuando vence, repetición tras `token_expirado`, cierre de sesión local cuando el token es inválido o fue revocado, y que la contraseña y los tokens no queden en shared_preferences.
