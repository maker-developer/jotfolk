# Servidor de Jotfolk (Supabase)

Proyecto **jotfolk** (`xpwcibtudsdzpactqxzl`, región `us-east-1`), en la organización
maker-developer. Para usar la app hace falta una cuenta: sin sesión solo se ve la pantalla de
entrada. Las páginas se guardan en el dispositivo.

## Qué hay

| Pieza | Para qué |
|---|---|
| Auth: correo con código | La entrada a la app: un código por correo (8 cifras, ver abajo), sin contraseña. |
| Auth: Google y GitHub | La otra forma de entrar: la hoja de inicio de sesión del sistema, con PKCE. Vuelve a la app por `jotfolk://auth-callback`. |
| Función `delete-account` | Borra la cuenta de quien la llama (pide `{"confirm":"delete"}`): el usuario de Auth y, en cascada, todo lo suyo. Los archivos de Storage se vacían antes (lista `USER_BUCKETS`). |
| `plans` | Planes y su margen diario de Jot en tokens: gratis 300 000, plus 3 000 000 (invitado 100 000 ya no se usa). Se cambian aquí sin publicar la app. |
| `profiles` | Un perfil por cuenta (se crea solo). La app solo puede cambiar el nombre; el plan, solo el servidor. |
| `jot_usage` | Tokens usados por persona y día (UTC). Solo lo escribe la función `jot`. |
| `my_jot_allowance()` | Lo que le queda hoy a quien pregunta (lo usa Ajustes de Jot). |
| `sync_records` | La sincronización: cada cosa sincronizada (página, bloque, lienzo, base de datos, conversación de Jot…) es una fila con sus campos en JSON. Cada persona solo lee las suyas; nadie escribe directamente. |
| `sync_push(records, device)` | La única forma de escribir en `sync_records`: guarda un lote (máx. 500) y gana el cambio más reciente, registro a registro (`modified_at`). Un bloqueo por persona hace que `seq` siga el orden real, así ningún dispositivo se salta cambios al pedir "lo que vino después de `seq`". |
| `sync_push_v2(records, device)` | La que usa la app ahora. Cada cambio lleva la versión en la que se hizo (`base`); si otro dispositivo cambió ese registro entretanto, en vez de guardarlo responde con la versión del servidor y la app mezcla las dos (campo a campo, el texto palabra a palabra) y la vuelve a enviar. Lo borrado sigue borrado. Sin `base`, gana el más reciente, como antes. `sync_push` sigue para versiones viejas de la app. |
| Canal en vivo `user:<id>` | Canal privado de Realtime por cuenta: solo sus dispositivos entran (políticas en `realtime.messages`). `sync_push` y `sync_push_v2` avisan por él (`changed`) al guardar cambios, y cada dispositivo comparte qué página tiene abierta (presencia, no se guarda). |
| Storage `user-files` | Archivos sincronizados (dibujos, imágenes, PDF), privados, en la carpeta de cada persona y con su SHA-256 por nombre. Máx. 50 MB por archivo. |
| Función `jot` | Jot habla con la IA a través de aquí (formato Chat Completions): la clave del servicio vive solo en el servidor, se comprueba la sesión y el margen diario, y la respuesta llega en streaming tal cual. El servicio se elige con los secretos, sin publicar la app. |

Todas las tablas tienen seguridad por fila: cada persona solo ve lo suyo. Las claves secretas
nunca salen del servidor. La clave *publishable* que lleva la app es pública a propósito.

## Ajustes que se hacen en el panel de Supabase

0. **Authentication › URL Configuration › Redirect URLs:** añadir `jotfolk://auth-callback`.
   Sin esto, Google y GitHub no pueden devolver a la persona a la app (Supabase la manda a la
   Site URL y la hoja de inicio de sesión se queda ahí).
   **Authentication › Sign In / Providers:** Google y GitHub activados, cada uno con su
   Client ID y secreto; en Google Cloud y en GitHub, la URL de retorno es
   `https://xpwcibtudsdzpactqxzl.supabase.co/auth/v1/callback`.
   Si una persona entra con Google o GitHub usando el mismo correo verificado que ya usó con
   el código, Supabase lo une a la misma cuenta (los mismos datos). Con otro correo, es otra
   cuenta.
1. **Authentication › Sign In / Providers › Anonymous sign-ins:** ya no hace falta (la app no
   crea invitados). Se puede desactivar.
2. **Authentication › Email Templates:** en **Magic Link** y **Confirm signup**, poner el código
   `{{ .Token }}` en el correo (así llega un código y no un enlace).
   El largo del código es **Email OTP Length** (en Authentication › Sign In / Providers › Email):
   ahora 8. La app entra sola al teclear ese número de cifras (`CloudConfig.emailCodeLength`) y
   acepta cualquier largo de 6 a 10 con el botón, así que cambiarlo no deja a nadie fuera.
3. **Edge Functions › Secrets:** el servicio de IA de Jot. Ahora mismo, **Cloudflare Workers AI**:
   - `CLOUDFLARE_ACCOUNT_ID`: el id de la cuenta de Cloudflare (aparece en el panel de
     Cloudflare, en la barra lateral o en la URL).
   - `CLOUDFLARE_API_TOKEN`: un token de API de Workers AI (en Cloudflare: Manage Account ›
     Account API Tokens › Create Token › plantilla *Workers AI*).
   - Opcional: `JOT_MODEL` para cambiar el modelo (por defecto `@cf/zai-org/glm-4.7-flash`).
   - Para volver a Gemini más adelante: `GEMINI_API_KEY` y `JOT_BACKEND = gemini` (modelo por
     defecto `gemini-3.6-flash`). Sin `JOT_BACKEND`, se usa el primero que esté configurado,
     Cloudflare antes que Gemini.

   El uso gratuito de Workers AI (10 000 *Neurons* al día por cuenta) es **uno para todos** los
   usuarios de Jot: cuando se acaba, Jot dice «no disponible» hasta el día siguiente (UTC) aunque
   a cada persona le quede margen propio. Con el plan de pago de Workers, sigue funcionando y se
   cobra lo que pase de ese margen.
4. **Antes de tener usuarios reales:** un servicio de correo propio (SMTP, por ejemplo Resend) en
   **Authentication › Emails › SMTP Settings**. El correo de serie de Supabase solo escribe a los
   miembros del equipo del proyecto y con un límite muy bajo por hora.

## Archivos

- `migrations/`: el esquema, en orden. Ya aplicado en el proyecto.
- `functions/delete-account/index.ts`: borrar la cuenta desde la app (Cuenta › Borrar cuenta).
- `functions/jot/index.ts`: la función de Jot (`verify_jwt = false`: comprueba la sesión ella
  misma, como piden las claves nuevas de Supabase).
- `functions/share-link/index.ts`: el enlace para compartir una página (`verify_jwt = false`):
  redirige a `jotfolk://share/<token>` y la app se une con `share_join`.

## Compartir páginas

Una página compartida (y todo lo que tiene dentro) sigue siendo de su dueño: sus registros en
`sync_records` son del dueño y llevan `share_id`. Las personas invitadas (`share_members`, con
rol lector, comentarista o editor) los leen por RLS y los editores los escriben con
`sync_push_v3`, que los guarda como del dueño. Las invitaciones a correos sin cuenta esperan en
`share_invites` hasta que esa cuenta entra (`share_claim_invites`). Los archivos están en la
carpeta del dueño: los miembros los leen y los editores suben ahí.

Lo que sale de una página compartida (el dueño la mueve fuera) queda en `share_departures`, y los
miembros leen `share_feed` (registros y salidas juntos, por `seq`), así su copia desaparece. Los
cambios de quién está en qué se avisan por el canal en vivo de cada cuenta (evento `shares`), y
cada página compartida tiene su canal `share:<id>` con los cambios y quién la tiene abierta.

## Comentarios y menciones

Los comentarios viven solo en el servidor (`comments`): cada uno es de una página (y quizá de un
bloque, con sus palabras de entonces) y puede responder a otro (hilos). Los leen el dueño de la
página y quienes la tienen compartida; los escriben el dueño, comentaristas y editores, siempre con
`comment_add`, `comment_edit`, `comment_delete` y `comment_resolve`. Las menciones, respuestas y
comentarios en tus páginas crean `activity` (la campana de la app) y se avisan al instante por el
canal de la cuenta (`activity`); cada cambio de comentarios se avisa en el canal de la página
(`comments`).

## Publicar en la web

El dueño de una página la publica con `publish_page` (le da un `slug` al azar, en
`published_pages`) y la app sube un trozo de HTML de la página al bucket público `published` como
`<slug>.html`; mientras está publicada, la app lo vuelve a subir unos segundos después de cada
cambio. Para dejar de publicarla, la app borra la copia y llama a `publish_stop`. La web (un
Cloudflare Worker, en `/web`) lee esa copia y la muestra; Supabase no sirve páginas HTML en su
propio dominio.
