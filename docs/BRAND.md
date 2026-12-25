# Jotfolk: identidad visual (versión 0.2)

> Ajustada a los recursos reales de Glyphfolk. Página visual completa: `brand/identity.html`
> (se regenera con `python3 brand/src/build.py`).

## Idea

**Glyphfolk es la tinta. Jotfolk, el papel.** Glyphfolk es oscuro y geométrico (una colección de formas);
Jotfolk es claro y manual (una página donde se apunta). Son dos caracteres de la misma familia.

El símbolo es una **j**:

- el **tallo recto** representa el texto tecleado (los bloques);
- el **gancho a mano alzada**, con una curva ligeramente irregular, representa el lápiz (el lienzo);
- el **punto azul** es el *jot*, la nota rápida, y es el mismo punto azul del logo de Glyphfolk.

Archivos en `brand/`: `jotfolk-mark.svg` (símbolo) y `jotfolk-app-icon-{light,dark,tinted}.svg` (icono de app).
Alternativa descartada por ahora: «página y punto» (una hoja con líneas y el punto en la esquina, más parecida a Glyphfolk).

## Reglas compartidas con Glyphfolk

Tomadas de su web:

| Regla | Valor |
|---|---|
| Retícula | 24 × 24 |
| Trazo del símbolo | 2,1, extremos redondeados |
| Trazo de los iconos | 1,5, extremos y uniones redondeados (estilo de línea) |
| Radio de las formas | 2,6 |
| Azul compartido | `#2B3BFF` (Glyphfolk lo usa como `--accent`; en Jotfolk queda solo en el punto del logo) |
| Tinta | `#0E0E0C` |
| Logotipo | Símbolo + nombre con mayúscula inicial en **Geist 700**, espaciado −0,01 em (igual que «Glyphfolk») |

Firma: *«De los creadores de Glyphfolk»* en Ajustes › Acerca de, en la web y en la ficha de App Store.

## Icono de la app

- **Claro:** fondo de papel (degradado blanco → `#ECE9E2`), «j» en tinta y punto `#2B3BFF`.
- **Oscuro:** fondo de tinta (`#232321` → `#0E0E0C`), «j» en papel y punto `#4D5BFF`.
- **Tintado:** versión en grises para el modo tintado de iOS.
- En iOS 26 se monta en **Icon Composer** con tres capas (fondo, trazo y punto) para el efecto de cristal.
- El trazo del icono sube a 2,3 para que aguante en tamaños pequeños.

## Iconografía

Toda la app usa **iconos de Glyphfolk en estilo de línea** (fino y limpio): 24 × 24, trazo de 1,5.

- Tamaños: 16 (listas densas), 20 (barra lateral), 24 (barras de herramientas), 32 (estados vacíos).
- Color: grafito en reposo; azul tinta cuando el elemento está activo o seleccionado.
- Implementación: subconjunto de unos 60 iconos como SVG de plantilla en el catálogo de recursos de Xcode
  («Preserve Vector Data», «Render as Template»). Los que necesitamos están en `brand/glyphfolk/`.
- Nombres usados, entre otros: `file-text` (página), `pen-nib` (lienzo), `table`, `kanban`, `calendar`, `grid` (galería),
  `flashcards`, `book`, `notebook-pen`, `highlighter`, `eraser`, `lasso`, `list-todo`, `heading-1`, `tag`, `link`, `search`, `star`, `cloud`, `trash`.

## Color

| Nombre | Uso | Claro | Oscuro |
|---|---|---|---|
| Página | Fondo de todas las pantallas y hojas (blanco roto, igual en toda la app; las tarjetas van en `#FFFFFF` encima) | `#FCFCFC` | `#121212` |
| Papel | Filas de listas agrupadas, paneles, bloques destacados | `#F4F4F4` | `#1C1C1C` |
| Pozo | Hover y fila seleccionada neutra | `#EAEAEA` | `#262626` |
| Línea | Separadores y bordes de 1 px | `#E4E6EB` | `#2E2F33` |
| Tinta | Texto principal | `#111217` | `#E4E6EB` |
| Tinta 2 | Texto de cuerpo secundario | `#3A3B40` | `#CFD1D6` |
| Grafito | Texto apagado, iconos en reposo | `#676A71` | `#B0B3B8` |
| **Azul** | Acento de la app: acción, interruptores y selección (un azul claro tipo red social) | `#2962CD` | `#3D82F0` |
| **Azul claro** | Tus mensajes en el chat y selección fuerte | `#C0DAFD` | `#24406B` |
| **Azul lavado** | La fila actual de una lista y avisos suaves | `#EDF4FE` | `#18253A` |
| **Carmesí** | Fechas vencidas y lo que no se puede deshacer (solo eso, para que no pierda significado) | `#B93A45` | `#F0858F` |
| **Marcador** | Resaltado de texto | `#F8E7A2` | `#5C5222` |

Etiquetas (fondo claro / oscuro; el texto siempre en Tinta):

| Arena | Salvia | Cielo | Lavanda | Rosa | Melocotón | Menta | Niebla |
|---|---|---|---|---|---|---|---|
| `#EDE6D6` / `#3A3427` | `#DDEAD8` / `#24342A` | `#DCE5F8` / `#1F2B45` | `#E6E1F7` / `#2E2944` | `#F6E0E5` / `#432A31` | `#F8E4D2` / `#45321F` | `#D7EFE8` / `#1E3A33` | `#E8E6E1` / `#2C2B28` |

Estados (etiqueta con punto de color): *Por hacer* = Niebla + punto `#8D8A82` · *En curso* = Cielo + punto azul · *Hecho* = Salvia + punto `#30A46C`.

Colores de tinta del lápiz por defecto: tinta `#0E0E0C`, azul `#2B3BFF`, rojo `#E5484D`, verde `#30A46C`, y marcador amarillo.

## Tipografía

| Rol | Fuente |
|---|---|
| Marca (logotipo, web, App Store) | **Geist** 700 (la de Glyphfolk; licencia libre OFL) |
| Interfaz y texto | **SF Pro** (sistema, con Dynamic Type) |
| Estilo de página «Serif» | **New York** (sistema) |
| Código y estilo «Mono» | **SF Mono** (sistema) |

Siete letras y ninguna más (`Font.jf…`, crecen con el ajuste de la persona): título 34 · H1 28 · H2 22 · H3 20 · texto 17 ·
secundario 15 · etiqueta 13. Dentro de algo de tamaño fijo (una celda, una insignia), `Theme.Size`: 10, 12, 14, 16, 18, 32 y 64.
Interlineado del texto 1,55. Las fechas, en el orden del idioma («23 dic»), con `Written`.

## Forma y espacio

- Retícula de 4 pt. Columna de lectura de ~720 pt.
- Un solo margen lateral: 16 (`Theme.Space.edge`).
- Cinco esquinas concéntricas (`Theme.Radius`): 3 (marcas), 6 (casillas y etiquetas), 10 (botones y campos), 16 (tarjetas),
  26 (paneles). La de dentro sigue la curva de la de fuera.
- Dos sombras (`Elevation`): `resting`, lo que se apoya en la página, y `lifted`, lo que se lleva en la mano o flota.
- Doce tonos (`Hue`), todos con la misma fuerza, para que ninguna carpeta pese más que otra. Cada uno tiene su cara, su borde, su
  lavado y su tinta.
- La pintura es solo de las carpetas y las estaciones del Calendario. La firma de Jotfolk son los agentes, no los adornos.
- `DesignRulesTests` lee el código de la app y falla si aparece una medida que no es de aquí.
- Papeles del lienzo: liso, rayado, cuadrícula y puntos (puntos en Grafito al 45 %).
- Barras flotantes con material translúcido, como el sistema en iOS 26.

- **Las barras que flotan son Liquid Glass del sistema, tal cual:** sin teñirlas del color de la página y sin nada opaco justo debajo,
  o no tienen qué doblar y parecen una tira blanca. Lo que pasa por detrás se ve dentro del cristal y se desvanece antes de su borde
  de abajo (`FieldFade`). Un círculo dentro del cristal es translúcido, no macizo.
- **Las herramientas de abajo de una página son cápsulas de cristal** (`PageFoot` y `GlassRow`, en `GlassFoot.swift`), en todos los
  formatos: sin franja ni línea encima, y con las celdas, las filas o las notas siguiendo por detrás hasta el borde de la pantalla. Lo que
  no cabe se desliza y se desvanece en la orilla; lo elegido es una cápsula translúcida (`Theme.inGlass`). Lo último se alcanza siempre.

## Voz

Calmada, breve y útil. Tuteo.

- «Apunta algo…» · «Escribe o pulsa / para insertar»
- «Aquí aún no hay nada. Empieza con una plantilla o con una página en blanco.»
- «Todo se guarda en este dispositivo. Se sincronizará al volver la conexión.»
