# Sonidos de Jotfolk

## delete — al eliminar

- `delete.caf`: versión para la app (iOS, iPadOS y macOS). Es la que se usa en el código.
- `delete.wav`: el original (44,1 kHz, 16 bits, mono, unos 0,2 s). Un swoosh suave con un tic
  pequeño al final.

### Cuándo suena

Cuando el usuario elimina una nota, una página o una carpeta.

### Cómo debe sonar

- A volumen bajo.
- Una sola vez por eliminación, aunque se borren varias cosas a la vez.
- Junto con la animación de eliminar, no antes ni después.
- No suena cuando el dispositivo está en silencio (en iPhone, usar una sesión de audio
  `.ambient`, que respeta el interruptor de silencio y no corta la música de otras apps).
- Si la app tiene un ajuste de sonidos, respetarlo.

### Para integrarlo

Esta carpeta está fuera del target de la app a propósito. Al conectar el sonido, copia
`delete.caf` a `Jotfolk/Resources/Sounds/`; como el target usa una carpeta sincronizada, entra
en la app sin tocar el proyecto de Xcode.
