# Servidor de Jotfolk (Supabase)

Proyecto **jotfolk** (`xpwcibtudsdzpactqxzl`, región `us-east-1`), en la organización
maker-developer. La app funciona entera sin cuenta; el servidor solo añade cosas encima.

## Qué hay

| Pieza | Para qué |
|---|---|
| Auth: invitados (anónimos) | La primera vez que se usa Jot se crea una sesión de invitado sola: Jot funciona sin pedir nada. |
| Auth: correo con código | Iniciar sesión (opcional, en Cuenta): un código de 6 dígitos por correo, sin contraseña. |
| `plans` | Planes y su margen diario de Jot en tokens: invitado 100 000, gratis 300 000, plus 3 000 000. Se cambian aquí sin publicar la app. |
| `profiles` | Un perfil por cuenta (se crea solo). La app solo puede cambiar el nombre; el plan, solo el servidor. |
| `jot_usage` | Tokens usados por persona y día (UTC). Solo lo escribe la función `jot`. |
| `my_jot_allowance()` | Lo que le queda hoy a quien pregunta (lo usa Ajustes de Jot). |
| Función `jot` | Jot habla con Gemini a través de aquí: la clave de Gemini vive solo en el servidor, se comprueba la sesión y el margen diario, y la respuesta llega en streaming tal cual. |

Todas las tablas tienen seguridad por fila: cada persona solo ve lo suyo. Las claves secretas
nunca salen del servidor. La clave *publishable* que lleva la app es pública a propósito.

## Ajustes que se hacen en el panel de Supabase

1. **Authentication › Sign In / Providers › Anonymous sign-ins:** activado (para los invitados).
2. **Authentication › Email Templates:** en **Magic Link** y **Confirm signup**, poner el código
   `{{ .Token }}` en el correo (así llega un código y no un enlace).
3. **Edge Functions › Secrets:** `GEMINI_API_KEY` con la clave de Gemini del proyecto.
   Opcional: `JOT_MODEL` para cambiar el modelo (por defecto `gemini-3.6-flash`).
4. **Antes de tener usuarios reales:** un servicio de correo propio (SMTP, por ejemplo Resend) en
   **Authentication › Emails › SMTP Settings**. El correo de serie de Supabase solo escribe a los
   miembros del equipo del proyecto y con un límite muy bajo por hora.

## Archivos

- `migrations/`: el esquema, en orden. Ya aplicado en el proyecto.
- `functions/jot/index.ts`: la función de Jot (`verify_jwt = false`: comprueba la sesión ella
  misma, como piden las claves nuevas de Supabase).
