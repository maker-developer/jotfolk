# Jotfolk: plan de producto y técnico

> Versión 0.2 · 12 de diciembre de 2026 · Decisiones tomadas en la sección 9.
> Idioma: documento en español; el código, los identificadores y los comentarios irán en inglés.

---

## 0. Resumen en 30 segundos

- **Qué es:** una app nativa para iPhone, iPad y Mac donde cada página mezcla **bloques de texto**
  y **lienzos de escritura a mano** con Apple Pencil, con **bases de datos** con vistas, plantillas
  para estudiar y trabajar, y PDF anotables.
- **Cómo:** Swift + SwiftUI multiplataforma, **SwiftData con sincronización por iCloud (CloudKit)**,
  PencilKit, PDFKit y TextKit 2. Sin servidor propio y sin cuentas.
- **MVP (5 partes):** proyecto base → editor de bloques → bases de datos (tabla + tablero) →
  lienzo dentro de la página → sincronización con iCloud.
- **Estado:** decisiones principales tomadas (sección 9). Siguiente paso: parte 1 en cuanto el Mac esté conectado a la sesión.

---

## 1. Decisiones técnicas (propuesta y por qué)

| Tema | Propuesta | Por qué |
|---|---|---|
| UI | **SwiftUI multiplataforma**, un solo target para iOS/iPadOS/macOS. Envoltorios de UIKit/AppKit solo donde SwiftUI no llega (editor de texto, lienzo, PDF). | Una base de código, aspecto nativo en Mac (no Catalyst). |
| Versión mínima | **Recomiendo iOS 26 / iPadOS 26 / macOS 26** en lugar de iOS 18 / macOS 15. | Hoy (dic. 2026) iOS 26 lleva más de un año fuera y la app no saldrá antes de 2027. Ganamos: herencia de modelos en SwiftData, texto enriquecido con `AttributedString` en SwiftUI, el nuevo lenguaje visual del sistema y menos código de compatibilidad. Si prefieres mantener 18/15, se puede: cuesta algo más de trabajo en el editor. |
| Persistencia | **SwiftData**, detrás de una capa de repositorios. | Menos código que Core Data y se integra con SwiftUI (`@Query`). La capa de repositorios permite pasar a Core Data si algún día hace falta (ver "compartir"). |
| Sincronización | **CloudKit, base de datos privada** del usuario (`ModelConfiguration(cloudKitDatabase: .private(...))`). | Gratis para nosotros, sin cuentas, funciona sin conexión y sincroniza al volver. |
| Compartir con otros | **Fuera del MVP.** | SwiftData no soporta todavía compartir registros con otros usuarios de iCloud (`CKShare`); Core Data sí. Si colaborar es importante a medio plazo, lo decidimos ahora (pregunta 5). |
| Editor de texto | **Una vista de texto TextKit 2 por bloque** (`UITextView` en iOS, `NSTextView` en Mac) dentro de una lista perezosa. | Necesitamos controlar Intro (partir bloque), Borrar al inicio (unir bloques), el menú `/` y los atajos tipo Markdown. `TextEditor` de SwiftUI no da ese control de teclado. Limitación aceptada en el MVP: no se puede seleccionar texto a través de varios bloques a la vez. |
| Escritura a mano | **PencilKit** (`PKCanvasView` + `PKToolPicker`). | Latencia mínima, herramientas del sistema, reconocimiento de gestos del Pencil. |
| Lienzo en Mac | **Solo lectura en el MVP** (se renderiza el dibujo como imagen). Edición con ratón/trackpad en una fase posterior. | `PKCanvasView` no existe en macOS nativo; hay que construir una vista propia. Alternativa: usar Mac Catalyst, peor experiencia de Mac en todo lo demás. |
| PDF | **PDFKit** + una capa PencilKit por página (`PDFPageOverlayViewProvider`). Las anotaciones se guardan aparte; el PDF original no se toca. | Se puede borrar o rehacer todo; al exportar se "aplanan". |
| Arquitectura | SwiftUI + `@Observable` (un modelo de vista por pantalla), `@Query` para listas, `ModelActor` para trabajo pesado en segundo plano. **Sin frameworks externos de arquitectura.** | Sencillo, idiomático, fácil de mantener. |
| Proyecto | Código en **paquetes Swift locales** + proyecto de Xcode generado con **XcodeGen** (`project.yml`). | Archivos de texto legibles que puedo escribir sin errores (un `.xcodeproj` hecho a mano se rompe con facilidad). Tú solo ejecutas `xcodegen` una vez. |
| Dependencias de terceros | Ninguna en el MVP. | Menos riesgo; todo lo necesario está en el SDK de Apple. |

### Reglas que impone CloudKit sobre el modelo (desde el día 1)

Aunque la sincronización se activa en la parte 5, el modelo se diseña ya para ella:

1. Todas las propiedades tienen **valor por defecto u opcional**.
2. **Sin restricciones de unicidad** (`@Attribute(.unique)` no está permitido): la deduplicación se hace con un `uuid` propio.
3. Todas las relaciones son **opcionales y con inversa**.
4. **Sin listas ordenadas** en relaciones: el orden se guarda en un campo `sortKey` con **índices fraccionarios**
   (cadenas como `"a0"`, `"a0V"`) para insertar entre dos elementos sin renumerar los demás.
5. Los enums se guardan como `String` crudo; las configuraciones complejas, como **JSON versionado** en un campo `Data`.
6. Ficheros grandes (dibujos, PDF, imágenes) con `@Attribute(.externalStorage)` → se suben como `CKAsset`.
7. CloudKit resuelve conflictos por registro con "gana el último". Por eso **cada bloque es un registro**:
   si editas el párrafo 3 en el iPad y el 7 en el Mac, no se pisan.
8. Borrado suave: las páginas van a la **Papelera** (`trashedAt`) y se eliminan a los 30 días.

---

## 2. Modelo de datos

Diagrama de relaciones (simplificado):

```
Page ─┬─< Block ──── Canvas (0..1)
      │            └─ Asset (0..1, imagen o PDF)
      ├─< Page (subpáginas, vía parent)
      ├── Database (0..1, si la página "es" una base de datos)
      └─< PropertyValue (si la página es una fila de una base de datos)

Database ─┬─< PropertyDefinition
          ├─< DatabaseView
          └─< Page (filas)

Asset ─< PDFPageAnnotation
```

### 2.1 `Page` (página)

Todo lo que se abre es una página: un documento, una base de datos, una fila de una base de datos.

| Campo | Tipo | Notas |
|---|---|---|
| `uuid` | `UUID` | Identidad estable para enlaces, Spotlight y deduplicación. |
| `title` | `String` | |
| `icon` | `String?` | Nombre de un icono de Glyphfolk o un emoji. |
| `coverAssetID` | `UUID?` | Portada opcional. |
| `kind` | `String` (`document` · `database` · `row`) | |
| `parent` | `Page?` | Árbol de páginas en la barra lateral. |
| `children` | `[Page]?` | Inversa de `parent`. |
| `sortKey` | `String` | Orden entre hermanas. |
| `database` | `Database?` | Si `kind == database`: la base de datos que aloja. |
| `rowOf` | `Database?` | Si `kind == row`: a qué base de datos pertenece. |
| `blocks` | `[Block]?` | Contenido. |
| `propertyValues` | `[PropertyValue]?` | Valores de propiedades (solo filas). |
| `pageStyle` | `String` | `sans` · `serif` · `mono` (tipografía de la página). |
| `isFavorite`, `isTemplate` | `Bool` | |
| `plainTextCache` | `String` | Texto plano de todos los bloques, para búsqueda y Spotlight. |
| `createdAt`, `updatedAt`, `trashedAt?` | `Date` | |

### 2.2 `Block` (bloque)

Lista **plana con sangría** (`indent`), no un árbol anidado: es más fácil de ordenar, de sincronizar y de editar.

| Campo | Tipo | Notas |
|---|---|---|
| `uuid` | `UUID` | |
| `page` | `Page?` | |
| `type` | `String` | `paragraph`, `heading1/2/3`, `bulleted`, `numbered`, `todo`, `toggle`, `quote`, `callout`, `code`, `divider`, `canvas`, `image`, `pdf`, `pageLink`, `databaseEmbed`. |
| `sortKey` | `String` | |
| `indent` | `Int` | 0…6. |
| `richText` | `Data` | `AttributedString` codificado (negrita, cursiva, código, tachado, enlace, resaltado, color). |
| `isChecked` | `Bool` | Para `todo`. |
| `isCollapsed` | `Bool` | Para `toggle`. |
| `payload` | `Data` (JSON) | Datos propios del tipo: idioma del bloque de código, icono del callout, `pageUUID` del enlace, etc. |
| `canvas` | `Canvas?` | Para `type == canvas`. |
| `asset` | `Asset?` | Para `image` y `pdf`. |

### 2.3 `Canvas` (lienzo)

| Campo | Tipo | Notas |
|---|---|---|
| `uuid` | `UUID` | |
| `block` | `Block?` | |
| `drawing` | `Data` (`.externalStorage`) | `PKDrawing.dataRepresentation()`. |
| `height` | `Double` | Alto en puntos; el ancho se adapta a la página. Se puede alargar arrastrando el borde inferior. |
| `paper` | `String` | `blank` · `lined` · `grid` · `dots`. |
| `thumbnail` | `Data?` (`.externalStorage`) | PNG para Mac, widgets y búsqueda. |
| `recognizedText` | `String` | Fase posterior: texto reconocido de la escritura (Vision) para poder buscarla. |

### 2.4 `Database` (base de datos)

| Campo | Tipo | Notas |
|---|---|---|
| `uuid` | `UUID` | |
| `hostPage` | `Page?` | La página que la contiene (título, icono, posición en el árbol). |
| `properties` | `[PropertyDefinition]?` | |
| `views` | `[DatabaseView]?` | |
| `rows` | `[Page]?` | Cada fila es una página con cuerpo propio. |

### 2.5 `PropertyDefinition` (propiedad)

| Campo | Tipo | Notas |
|---|---|---|
| `uuid` | `UUID` | |
| `database` | `Database?` | |
| `name` | `String` | |
| `type` | `String` | `text`, `number`, `date`, `status`, `select`, `multiSelect` (etiquetas), `checkbox`, `relation`, `url`. El título de la fila es siempre `Page.title`. |
| `sortKey` | `String` | |
| `config` | `Data` (JSON versionado) | Opciones con `id`, `name`, `color` (para estado, selección y etiquetas); formato numérico; si la fecha lleva hora; base de datos destino de una relación. |

El **estado** es una selección con tres grupos fijos: *Por hacer*, *En curso*, *Hecho*. Así el tablero y los widgets saben qué está terminado.

### 2.6 `PropertyValue` (valor)

Un registro por fila y propiedad, con columnas tipadas (solo se usa la que corresponde al tipo):

| Campo | Tipo |
|---|---|
| `uuid`, `row: Page?`, `propertyUUID: UUID` | |
| `text: String`, `number: Double?`, `date: Date?`, `dateEnd: Date?`, `bool: Bool` | |
| `optionIDs: [String]` | selección, estado, etiquetas |
| `relatedPageUUIDs: [UUID]` | relación |
| `url: String` | |

Por qué registros separados y no un JSON por fila: cambiar el estado en el iPhone y la fecha en el Mac a la vez no genera conflicto.

### 2.7 `DatabaseView` (vista)

| Campo | Tipo | Notas |
|---|---|---|
| `uuid`, `database`, `name`, `sortKey` | | |
| `type` | `String` | `table` · `board` · `calendar` · `gallery`. |
| `config` | `Data` (JSON versionado) | Filtros, órdenes, propiedad de agrupación (tablero), propiedad de fecha (calendario), propiedad de portada (galería), propiedades visibles y su orden, anchos de columna. |

### 2.8 `Asset` y `PDFPageAnnotation`

- `Asset`: `uuid`, `kind` (`image` · `pdf`), `filename`, `data` (`.externalStorage`), `pageCount`, `thumbnail`.
- `PDFPageAnnotation`: `uuid`, `asset`, `pageIndex`, `drawing` (`.externalStorage`). Un dibujo por página del PDF.

### 2.9 Tarjetas de repaso (fase posterior)

Las tarjetas son **filas de una base de datos** creada desde la plantilla "Tarjetas" (propiedades *Anverso*, *Reverso*, *Mazo*).
El estado de repaso se guarda en un registro `ReviewState` (`cardUUID`, `due`, `stability`, `difficulty`, `reps`, `lapses`, `lastReview`)
con el algoritmo **FSRS** (más preciso que el clásico SM-2 y de dominio público). Así cualquier base de datos puede convertirse en un mazo.

### 2.10 Plantillas

- Las plantillas de serie van dentro de la app como JSON (páginas, bloques, bases de datos, propiedades y vistas).
- Las plantillas del usuario son páginas normales con `isTemplate = true`.
- Instanciar una plantilla = copiar con `uuid` nuevos.

---

## 3. Arquitectura

```
Jotfolk/
├── project.yml                 XcodeGen: targets, firmas, capacidades (iCloud, App Groups)
├── App/                        Punto de entrada, escenas, comandos de menú (Mac), atajos de teclado
├── Packages/
│   ├── JotfolkCore/            Swift puro y testeable: índices fraccionarios, conversión de texto
│   │                           enriquecido, filtros/órdenes de bases de datos, FSRS, plantillas
│   ├── JotfolkData/            Esquema SwiftData, migraciones, repositorios, datos de ejemplo,
│   │                           monitor de sincronización, papelera
│   ├── JotfolkDesign/          Colores, tipografía, espaciado, iconos (Glyphfolk), componentes base
│   └── JotfolkFeatures/
│       ├── Library/            Barra lateral, árbol de páginas, inicio, favoritos, papelera
│       ├── Editor/             Lista de bloques, vista de texto TextKit 2, menú "/", barra de formato
│       ├── Database/           Tabla, tablero (después calendario y galería), editor de propiedades
│       ├── Canvas/             Lienzo PencilKit, papeles, modo pantalla completa
│       ├── PDF/                Visor y anotación (fase 6)
│       ├── Review/             Tarjetas de repaso (fase 8)
│       └── Search/             Búsqueda rápida (⌘K)
├── Widgets/                    Extensión WidgetKit (fase 9)
└── Tests/
```

**Flujo de datos:** las vistas leen con `@Query` o a través de un modelo de vista `@Observable`; las escrituras pasan
por repositorios (`PageRepository`, `BlockRepository`, `DatabaseRepository`) que aplican las reglas (índices, `updatedAt`,
`plainTextCache`, papelera). El trabajo pesado (importar PDF, generar miniaturas, indexar en Spotlight) va en un `ModelActor`.

**Pruebas:** `JotfolkCore` y `JotfolkData` con Swift Testing (en memoria, sin interfaz). Las vistas, a mano en el simulador
en cada parte, con una lista de comprobación concreta.

---

## 4. Pantallas principales

### iPad y Mac (tres columnas → dos columnas)

```
┌──────────────┬──────────────────────────────────────────────┐
│ Jotfolk      │  ‹ Biología › Tema 4: La célula      ★  ⋯    │
│ ⌕ Buscar  ⌘K │                                              │
│              │   🧫                                          │
│ Inicio       │   Tema 4: La célula                          │
│ Favoritos    │   ─────────────────────────                  │
│              │   La célula es la unidad básica…             │
│ PÁGINAS      │   • Membrana plasmática                      │
│ ▾ Biología   │   • Citoplasma                               │
│   Tema 4     │   ┌────────────────────────────────────┐     │
│   Exámenes   │   │  ~~ dibujo a mano de la célula ~~  │     │
│ ▸ Proyecto X │   │      (lienzo PencilKit)            │     │
│ ▸ Reuniones  │   └────────────────────────────────────┘     │
│              │   ☐ Repasar mitocondria                      │
│ Plantillas   │                                              │
│ Papelera     │                                  [✎ Lápiz]   │
└──────────────┴──────────────────────────────────────────────┘
```

| # | Pantalla | Qué hace |
|---|---|---|
| 1 | **Barra lateral** | Buscar, Inicio, Favoritos, árbol de páginas (arrastrar para mover), Plantillas, Papelera, estado de iCloud abajo. |
| 2 | **Inicio** | Campo "Apunta algo…" que crea una nota al instante, páginas recientes, tareas de hoy, tarjetas pendientes (fase 8). |
| 3 | **Página** | Portada, icono, título, bloques. Menú `/` para insertar, atajos Markdown (`# `, `- `, `[] `, `> `, `---`), asa ⋮⋮ para arrastrar bloques, barra de formato al seleccionar. Botón de lápiz para insertar un lienzo. |
| 4 | **Lienzo** | Dentro de la página, a todo el ancho. Paleta de herramientas del sistema, cambio de papel, alargar arrastrando, abrir a pantalla completa. Con Apple Pencil se dibuja; con el dedo se desplaza la página. |
| 5 | **Base de datos** | Pestañas de vistas, barra con Filtrar · Ordenar · Agrupar · Nuevo. Tabla con columnas redimensionables; tablero con columnas por estado/selección y tarjetas que se arrastran. |
| 6 | **Fila abierta** | Panel lateral (iPad/Mac) u hoja (iPhone) con las propiedades arriba y bloques debajo. |
| 7 | **Búsqueda rápida** | ⌘K / gesto: buscar páginas por título y contenido, saltar o crear. |
| 8 | **Ajustes** | Estado de iCloud, apariencia (claro/oscuro/sistema), papel por defecto, tipografía por defecto, exportar todo. |
| 9 | **PDF** (fase 6) | Visor con miniaturas, escribir encima con el lápiz, resaltar, exportar aplanado. |
| 10 | **Repaso** (fase 8) | Tarjeta a pantalla completa, voltear, valorar Otra vez · Difícil · Bien · Fácil. |

### iPhone

- Pila de navegación: Inicio → Página. La barra lateral se convierte en la pantalla Inicio con secciones.
- Las bases de datos abren en tablero o lista compacta (la tabla ancha se desplaza en horizontal).
- Lienzo: dibujar con el dedo activando el modo lápiz (botón), porque no hay Apple Pencil.

### Mac

- Barra lateral nativa, menús completos (Archivo, Edición, Formato, Ver), atajos de teclado para todo, varias ventanas.
- Lienzos en solo lectura en el MVP.

---

## 5. Plan por fases

Escala de esfuerzo: **S** = una entrega corta · **M** = una entrega normal · **L** = dos o tres entregas.
Cada parte termina con algo que puedes **abrir en el simulador y probar** con una lista de comprobación.

### MVP

| Parte | Contenido | Esfuerzo | Cómo lo pruebas |
|---|---|---|---|
| **1. Proyecto base** | `project.yml`, paquetes, esquema SwiftData completo (aunque algunas partes aún no tengan pantalla), índices fraccionarios con tests, sistema de diseño (colores, tipos, espaciado), barra lateral con árbol de páginas, crear/renombrar/mover/borrar/restaurar páginas, título e icono, página de bienvenida de ejemplo. | **M** | Crear páginas y subpáginas, reordenar arrastrando, cerrar y abrir la app y ver que todo sigue ahí. En iPhone, iPad y Mac. |
| **Diseño base** ✓ | Barra de pestañas de Liquid Glass en iPhone (Inicio, Páginas, Buscar), barra «Apunta algo…» sobre las pestañas, Inicio minimalista, iconos dibujados como vectores con trazo fino (1,3). | **M** | Hecho y probado en iPhone. |
| **2A. Escribir** | Editor de bloques: Intro parte, Borrar une o deshace el formato, atajos al escribir (`#`, `-`, `1.`, `[]`, `>`, `"`, `!`, `---`, tres comillas invertidas), desplegables pregunta → respuesta, barra de cristal sobre el teclado (tipo, tarea, sangría, mover, duplicar, borrar, ocultar teclado). | **M** | Escribir unos apuntes de clase solo desde el iPhone. |
| **2B. Formato** | Negrita, cursiva, subrayador, enlaces, arrastrar bloques, enlaces a páginas, deshacer/rehacer. | **M** | Subrayar y reordenar unos apuntes. |
| **2. Editor de bloques** (plan original, ahora 2A + 2B) | Párrafo, títulos 1-3, listas con viñetas y numeradas, tareas, cita, separador, código, toggle. Intro parte bloque, Borrar une, Tab sangra. Menú `/`, atajos Markdown, negrita/cursiva/tachado/código/enlace, arrastrar bloques, deshacer/rehacer. | **L** (la parte más delicada) | Escribir unos apuntes completos solo con teclado; deshacer; reordenar; reabrir. |
| **3. Bases de datos** | Crear base de datos (página completa o insertada en otra), propiedades: texto, número, fecha, estado, selección, etiquetas, casilla, URL (relación al final de esta parte o en la 7). Vista **tabla** (editar celdas, añadir columnas) y **tablero** (agrupar por estado o selección, arrastrar tarjetas). Filtros y orden simples. Abrir fila como página. | **L** | Montar una base de datos "Tareas" con estado y fecha, pasar tarjetas de columna, filtrar por etiqueta. |
| **4. Lienzo** | Bloque lienzo en la página, `PKToolPicker`, alto ajustable, cuatro papeles, pantalla completa, miniatura, dibujo con dedo en iPhone, solo lectura en Mac. | **M** | Dibujar en una página entre dos párrafos, alargar el lienzo, reabrir. En simulador se dibuja con el ratón; la presión real requiere un iPad. |
| **5. iCloud** (requiere cuenta de pago; al final) | Contenedor CloudKit, activar sincronización, inicializar esquema de desarrollo, indicador de estado, primera ejecución sin duplicar datos de ejemplo, prueba con dos dispositivos/simuladores, guía para pasar el esquema a producción. | **M** | Misma cuenta de iCloud en dos simuladores (o simulador + tu iPhone): crear en uno, ver en el otro; editar sin conexión y reconectar. |

### Después del MVP

| Fase | Contenido | Esfuerzo |
|---|---|---|
| 6 | **PDF:** importar (Archivos, arrastrar, compartir), visor, anotar con el lápiz, resaltar, exportar aplanado, PDF como bloque dentro de una página. | M |
| 7 | **Plantillas y vistas:** propiedad relación, vistas **calendario** y **galería**; plantillas de estudio (Asignatura, Apuntes de clase, Examen, Tareas, Tarjetas) y de trabajo (Proyecto, Reunión, Objetivos/OKR, Diario de trabajo). | L |
| 7b | **Tareas y agenda:** tareas con fecha en cualquier página (no solo en bases de datos), vista «Hoy» y «Próximos días», horario semanal de clases o turnos, recordatorios. Pensado para estudiantes y trabajo. | M |
| 8 | **Repaso espaciado:** cada desplegable pregunta → respuesta puede ser una tarjeta; mazos desde cualquier base de datos, sesión de repaso, FSRS, recordatorio diario. | M |
| 9 | **Sistema:** App Intents (Atajos/Siri: "Apunta en Jotfolk…", "Añade tarea", "Repasar tarjetas"), widgets (nota rápida, tareas de hoy, tarjetas pendientes), control del Centro de control, Spotlight, extensión Compartir, arrastrar y soltar entre apps. | M |
| 10 | **Pulido y lanzamiento:** edición del lienzo en Mac, exportar a Markdown/PDF, importar Markdown, accesibilidad (VoiceOver, Dynamic Type), localización es/en, icono final, App Store. | L |
| Más adelante | Compartir y colaborar (requiere `CKShare`), búsqueda dentro de la escritura a mano (Vision), funciones de IA en el dispositivo (resumir apuntes, generar tarjetas) con el framework Foundation Models de Apple. | — |

---

## 6. Riesgos y cómo los reducimos

| Riesgo | Mitigación |
|---|---|
| El editor de bloques es lo más complejo (foco entre bloques, teclado, deshacer). | Se construye primero lo esencial y se prueba a fondo antes de añadir tipos de bloque. Selección multibloque fuera del MVP. |
| Particularidades de SwiftData + CloudKit (esquema, migraciones, duplicados). | Modelo diseñado con sus reglas desde la parte 1; `uuid` propio; migraciones versionadas; repositorios que aíslan SwiftData. |
| PencilKit no existe en macOS nativo. | Solo lectura en Mac en el MVP; vista de dibujo propia en la fase 10. |
| Dibujos y PDF pesados en iCloud. | Almacenamiento externo (`CKAsset`), miniaturas ligeras, carga perezosa. |
| **No puedo compilar apps de Apple en este entorno** (Linux en la nube). | Opción A (recomendada): conectas tu Mac a esta sesión con Remote Control y yo compilo con `xcodebuild` y lanzo el simulador antes de entregarte nada. Opción B: compilo la lógica pura (`JotfolkCore`) aquí con Swift para Linux y tú pruebas la interfaz en Xcode; cuando algo falle me pegas el error. |

---

## 7. Identidad visual

Ver [`BRAND.md`](BRAND.md) y la carpeta [`../brand`](../brand).

---

## 8. Glosario rápido

- **Bloque:** cada pieza de contenido de una página (párrafo, título, tarea, lienzo…).
- **Lienzo:** zona de escritura a mano dentro de una página.
- **Base de datos:** colección de páginas (filas) con propiedades comunes y varias vistas.
- **Vista:** forma de ver una base de datos (tabla, tablero, calendario, galería) con sus filtros y orden.

---

## 9. Decisiones

| # | Tema | Decisión |
|---|---|---|
| 1 | Mac y Xcode | Hay Mac con Xcode 26 y 27. Se conecta a la sesión con Remote Control para compilar y probar en el simulador. |
| 2 | Cuenta de Apple | Cuenta gratuita por ahora. Las partes 1 a 4 funcionan en el simulador (y en un dispositivo propio, con perfiles de 7 días). **La sincronización con iCloud necesita la cuenta de pago**, así que la parte 5 se deja para el final y se activa cuando el producto lo merezca. El código se escribe desde el principio preparado para ella. |
| 3 | Versión mínima | iOS / iPadOS / macOS 26. |
| 4 | Glyphfolk | Recursos revisados. Iconos de línea fina (24 × 24, trazo 1,5), azul `#2B3BFF`, Geist. Ver `BRAND.md`. |
| 5 | Compartir y colaborar | Sin decidir; no entra en el MVP. Se mantiene SwiftData detrás de repositorios para poder pasar a Core Data si hace falta. |
| 6 | Idiomas | Español e inglés desde la parte 1 (catálogo de cadenas). |
| 7 | Identificadores | `com.jotfolk.app` · contenedor `iCloud.com.jotfolk.app` (este último cuando haya cuenta de pago). |
| 8 | Modelo de negocio | Se decide más adelante; primero se construye el producto. |
