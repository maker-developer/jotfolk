import Foundation
import JotfolkCore

/// The sample web project: a sheet of watercolor paper where each tap drops a drop of paint
/// that spreads slowly. It runs live in the project's Preview, with its console.
extension SampleContent {
    static let webProjectKey = "jotfolk.didSeedSamples.project.web.v1"

    static let webProjectFiles: [ProjectTemplate.File] = [
        .init(path: "index.html", text: """
        <!doctype html>
        <html lang="es">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
          <title>Acuarela</title>
          <link rel="stylesheet" href="styles.css">
        </head>
        <body>
          <header>
            <h1>Acuarela</h1>
            <p id="hint">Toca el papel para dejar caer una gota.</p>
          </header>
          <canvas id="paper" aria-label="Papel de acuarela"></canvas>
          <footer>
            <div class="palette" role="radiogroup" aria-label="Colores"></div>
            <button id="clear" type="button">Limpiar</button>
          </footer>
          <script src="js/paint.js"></script>
        </body>
        </html>
        """),
        .init(path: "styles.css", text: """
        :root {
          --ink: #1f2328;
          --muted: rgba(31, 35, 40, 0.55);
          --paper: #fbf8f2;
          --line: rgba(31, 35, 40, 0.12);
        }

        * { box-sizing: border-box; margin: 0; }
        html, body { height: 100%; }

        body {
          display: flex;
          flex-direction: column;
          padding: env(safe-area-inset-top) 0 env(safe-area-inset-bottom);
          background: var(--paper);
          color: var(--ink);
          font-family: -apple-system, system-ui, sans-serif;
          -webkit-user-select: none;
          user-select: none;
        }

        header { padding: 28px 24px 4px; }
        h1 { font-size: 34px; letter-spacing: -0.02em; }
        #hint { margin-top: 6px; color: var(--muted); font-size: 15px; }

        canvas {
          display: block;
          flex: 1;
          width: 100%;
          touch-action: none;
        }

        footer {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 12px;
          padding: 12px 24px 88px;
        }

        .palette { display: flex; gap: 10px; }

        .swatch {
          width: 30px;
          height: 30px;
          border: 0;
          border-radius: 50%;
          box-shadow: inset 0 0 0 1px var(--line);
          transition: transform 0.2s ease;
        }

        .swatch[aria-checked="true"] {
          transform: scale(1.15);
          box-shadow: inset 0 0 0 1px var(--line), 0 0 0 2px var(--paper), 0 0 0 3.5px var(--ink);
        }

        #clear {
          padding: 8px 16px;
          border: 1px solid var(--line);
          border-radius: 999px;
          background: transparent;
          color: var(--ink);
          font: inherit;
          font-size: 15px;
        }

        @media (prefers-color-scheme: dark) {
          :root {
            --ink: #ece7de;
            --muted: rgba(236, 231, 222, 0.55);
            --paper: #1c1b19;
            --line: rgba(236, 231, 222, 0.16);
          }
        }
        """),
        .init(path: "js/paint.js", text: """
        // Acuarela: cada toque deja caer una gota que se abre despacio en el papel.
        const colors = ['#A9C2F0', '#A8CF9E', '#F5BF8E', '#E9A7B8', '#C3B4EC', '#EBCB86'];
        const canvas = document.getElementById('paper');
        const context = canvas.getContext('2d');
        const palette = document.querySelector('.palette');
        const hint = document.getElementById('hint');
        const dark = window.matchMedia('(prefers-color-scheme: dark)').matches;
        let color = colors[0];
        let drops = 0;

        function resize() {
          const ratio = window.devicePixelRatio || 1;
          const box = canvas.getBoundingClientRect();
          canvas.width = Math.round(box.width * ratio);
          canvas.height = Math.round(box.height * ratio);
          context.setTransform(ratio, 0, 0, ratio, 0, 0);
        }

        function midpoint(a, b) {
          return [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
        }

        // A soft, uneven outline: a circle pushed in and out at random.
        function blob(x, y, radius) {
          const points = [];
          const count = 18;
          for (let i = 0; i < count; i++) {
            const angle = (i / count) * Math.PI * 2;
            const reach = radius * (0.82 + Math.random() * 0.36);
            points.push([x + Math.cos(angle) * reach, y + Math.sin(angle) * reach]);
          }
          return points;
        }

        function fill(points, alpha) {
          const count = points.length;
          const start = midpoint(points[count - 1], points[0]);
          context.globalAlpha = alpha;
          context.beginPath();
          context.moveTo(start[0], start[1]);
          for (let i = 0; i < count; i++) {
            const next = midpoint(points[i], points[(i + 1) % count]);
            context.quadraticCurveTo(points[i][0], points[i][1], next[0], next[1]);
          }
          context.closePath();
          context.fill();
        }

        // Thin layers, one each frame, while the drop spreads: together they read as one wash.
        function drop(x, y, tint) {
          const size = 26 + Math.random() * 34;
          const started = performance.now();
          function step(now) {
            const progress = Math.min(1, (now - started) / 700);
            const eased = 1 - Math.pow(1 - progress, 3);
            context.globalCompositeOperation = dark ? 'screen' : 'multiply';
            context.fillStyle = tint;
            fill(blob(x, y, size * (0.35 + eased * 0.65)), 0.05);
            if (progress < 1) {
              requestAnimationFrame(step);
            } else {
              fill(blob(x, y, size * 1.02), 0.05);
            }
          }
          requestAnimationFrame(step);
        }

        colors.forEach((value, index) => {
          const swatch = document.createElement('button');
          swatch.className = 'swatch';
          swatch.type = 'button';
          swatch.style.background = value;
          swatch.setAttribute('role', 'radio');
          swatch.setAttribute('aria-checked', index === 0 ? 'true' : 'false');
          swatch.setAttribute('aria-label', 'Color ' + (index + 1));
          swatch.addEventListener('click', () => {
            color = value;
            palette.querySelectorAll('.swatch').forEach((other) => {
              other.setAttribute('aria-checked', other === swatch ? 'true' : 'false');
            });
          });
          palette.appendChild(swatch);
        });

        canvas.addEventListener('pointerdown', (event) => {
          const box = canvas.getBoundingClientRect();
          drop(event.clientX - box.left, event.clientY - box.top, color);
          drops += 1;
          hint.textContent = drops === 1 ? '1 gota' : drops + ' gotas';
        });

        document.getElementById('clear').addEventListener('click', () => {
          context.clearRect(0, 0, canvas.width, canvas.height);
          drops = 0;
          hint.textContent = 'Toca el papel para dejar caer una gota.';
        });

        window.addEventListener('resize', resize);
        resize();

        // A first few drops, so the paper isn't blank.
        [[0.3, 0.3], [0.64, 0.45], [0.42, 0.66]].forEach((spot, index) => {
          setTimeout(() => {
            const box = canvas.getBoundingClientRect();
            drop(box.width * spot[0], box.height * spot[1], colors[index * 2]);
          }, 200 + 260 * index);
        });

        console.log('Acuarela lista: toca el papel.');
        """),
    ]

    @MainActor
    static func seedWebProject(using repository: PageRepository) {
        let root = repository.createPage(title: "Acuarela", icon: "folder", uuid: IDs.webProject)
        repository.appendBlock(to: root, type: .callout, text: "Un proyecto web de ejemplo: papel de acuarela con gotas que se abren al tocarlo. Toca «Vista previa» para verlo funcionando aquí mismo, con su consola.")
        repository.appendBlock(to: root, type: .bulleted, text: "Edita un archivo y la vista previa se actualiza sola.")
        repository.appendBlock(to: root, type: .bulleted, text: "Pídele al asistente: «Añade a Acuarela un botón para deshacer la última gota». Prueba la página en su propio navegador y corrige los errores antes de terminar.")
        repository.appendBlock(to: root, type: .bulleted, text: "Antes de cambiar el proyecto, el asistente guarda un punto en el Historial; sus cambios se revisan archivo por archivo.")
        for file in webProjectFiles {
            _ = try? repository.writeFile(at: file.path, text: file.text, in: root)
        }
        _ = repository.writeReadme(for: root)
    }
}
