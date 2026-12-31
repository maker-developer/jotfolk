import Foundation
import Testing
@testable import JotfolkCore

/// Web pages read into articles, the way read_link and save_link see them.
struct WebReaderTests {
    let url = URL(string: "https://www.example.org/salud/rcp-2025")!

    let page = """
    <!DOCTYPE html>
    <html lang="es">
    <head>
      <meta charset="utf-8">
      <title>Qué cambia en la RCP de 2025 | Diario Salud</title>
      <meta property="og:site_name" content="Diario Salud">
      <meta name="description" content="Las guías de 2025 mantienen las compresiones de alta calidad.">
      <meta name="author" content="Ana Pérez">
      <script>var tracking = "<p>no</p>";</script>
      <style>p { color: red }</style>
    </head>
    <body>
      <nav><ul><li>Inicio</li><li>Salud</li></ul></nav>
      <div class="cookie-banner"><p>Usamos cookies</p><div><p>Aceptar</p></div></div>
      <article>
        <h1>Qué cambia en la RCP de 2025</h1>
        <p>Las guías de la <strong>AHA</strong> y el ERC se publicaron en octubre.&nbsp;Resumen:</p>
        <h2>Compresiones</h2>
        <ul><li>100&ndash;120 por minuto</li><li>5&#8211;6 cm de profundidad</li></ul>
        <ol><li>Llamar al 112</li><li>Empezar compresiones</li></ol>
        <blockquote><p>Cada minuto cuenta.</p></blockquote>
        <div class="share-buttons"><span>Compartir</span></div>
        <pre><code>ritmo = 110
    profundidad = 5.5</code></pre>
        <table>
          <tr><th>Fase</th><th>Ritmo</th></tr>
          <tr><td>Adulto</td><td>100–120</td></tr>
          <tr><td>Niño</td><td>100–120</td></tr>
        </table>
        <p>Fuente: Consejo Europeo de Resucitaci&oacute;n.</p>
      </article>
      <aside><p>Lo más leído</p></aside>
      <footer><p>© 2025</p></footer>
    </body>
    </html>
    """

    @Test func readsTheHeadAndDropsTheSiteFromTheTitle() {
        let article = WebReader.article(html: page, url: url)
        #expect(article.title == "Qué cambia en la RCP de 2025")
        #expect(article.site == "Diario Salud")
        #expect(article.summary == "Las guías de 2025 mantienen las compresiones de alta calidad.")
        #expect(article.byline == "Ana Pérez")
        #expect(article.language == "es")
        #expect(article.host == "example.org")
    }

    @Test func keepsTheArticleAndLeavesTheFurniture() {
        let article = WebReader.article(html: page, url: url)
        let text = article.markdown()
        // The article, in order and in its shapes.
        #expect(article.elements.first == .paragraph("Las guías de la AHA y el ERC se publicaron en octubre. Resumen:"))
        #expect(article.elements.contains(.heading(level: 2, text: "Compresiones")))
        #expect(article.elements.contains(.bullet("100–120 por minuto")))
        #expect(article.elements.contains(.bullet("5–6 cm de profundidad")))
        #expect(article.elements.contains(.numbered("Llamar al 112")))
        #expect(article.elements.contains(.quote("Cada minuto cuenta.")))
        #expect(article.elements.contains(.code("ritmo = 110\nprofundidad = 5.5")))
        #expect(article.elements.contains(.table([["Fase", "Ritmo"], ["Adulto", "100–120"], ["Niño", "100–120"]])))
        #expect(text.contains("Consejo Europeo de Resucitación."))
        // Never the menus, banners, scripts or the title again as a heading.
        for gone in ["Inicio", "cookies", "Aceptar", "Compartir", "tracking", "color: red", "Lo más leído", "© 2025"] {
            #expect(!text.contains(gone), "“\(gone)” should not be read")
        }
        #expect(!article.elements.contains(.heading(level: 1, text: "Qué cambia en la RCP de 2025")))
        #expect(!article.isThin || article.characterCount > 0)
    }

    @Test func writesListsAndTablesAsMarkdown() {
        let text = WebReader.article(html: page, url: url).markdown()
        #expect(text.contains("- 100–120 por minuto\n- 5–6 cm de profundidad\n\n"))
        #expect(text.contains("1. Llamar al 112\n2. Empezar compresiones\n\n"))
        #expect(text.contains("| Fase | Ritmo |\n|---|---|\n| Adulto | 100–120 |"))
        #expect(text.contains("```\nritmo = 110\nprofundidad = 5.5\n```"))
    }

    @Test func turnsTheArticleIntoBlockSpecs() {
        let (specs, truncated) = WebReader.article(html: page, url: url).blockSpecs()
        #expect(!truncated)
        #expect(specs.first?["type"]?.stringValue == "paragraph")
        #expect(specs.contains { $0["type"]?.stringValue == "heading2" && $0["text"]?.stringValue == "Compresiones" })
        #expect(specs.contains { $0["type"]?.stringValue == "numbered" })
        #expect(specs.contains { $0["type"]?.stringValue == "table" && ($0["text"]?.stringValue ?? "").hasPrefix("| Fase") })
        let (few, cut) = WebReader.article(html: page, url: url).blockSpecs(limit: 2)
        #expect(few.count == 2)
        #expect(cut)
    }

    @Test func cutsALongPageIntoParts() {
        let paragraphs = (1...40).map { "<p>Párrafo \($0): " + String(repeating: "texto ", count: 60) + "</p>" }.joined()
        let article = WebReader.article(html: "<html><body><main>\(paragraphs)</main></body></html>", url: url)
        let parts = article.parts(size: 2_000)
        #expect(parts.count > 5)
        #expect(parts.allSatisfy { $0.count <= 2_400 })
        #expect(parts[0].hasPrefix("Párrafo 1:"))
        #expect(parts.last?.contains("Párrafo 40:") == true)
    }

    @Test func fallsBackToTheBodyWhenTheMainRegionIsATeaser() {
        let body = (1...6).map { "<p>Una idea completa número \($0) con bastante texto para leer con calma.</p>" }.joined()
        let html = "<html><body><main><p>Corto.</p></main><div class=\"content\">\(body)</div></body></html>"
        let article = WebReader.article(html: html, url: url)
        #expect(article.markdown().contains("número 6"))
    }

    @Test func layoutTablesBecomeParagraphs() {
        let html = "<html><body><table><tr><td>Solo una fila con texto</td></tr></table></body></html>"
        let article = WebReader.article(html: html, url: url)
        #expect(article.elements == [.paragraph("Solo una fila con texto")])
    }

    @Test func decodesEntitiesAndCharsets() {
        #expect(WebReader.decodeEntities("Resucitaci&oacute;n &amp; &#233;xito &#x2014; &laquo;ya&raquo; &bogus;") == "Resucitación & éxito — «ya» &bogus;")
        let latin = "<meta charset=\"iso-8859-1\"><p>canción</p>".data(using: .isoLatin1)!
        #expect(WebReader.decode(latin, contentType: nil).contains("canción"))
        let declared = "<p>niño</p>".data(using: .isoLatin1)!
        #expect(WebReader.decode(declared, contentType: "text/html; charset=ISO-8859-1").contains("niño"))
        #expect(WebReader.decode("<p>año</p>".data(using: .utf8)!, contentType: "text/html").contains("año"))
    }

    @Test func readsPlainTextAndMarkdown() {
        let article = WebReader.article(text: "# Apuntes\n\nPrimera línea\nsigue aquí.\n\n## Tema\n- uno\n- dos", url: URL(string: "https://example.org/apuntes.md")!)
        #expect(article.title == "Apuntes")
        #expect(article.elements == [.paragraph("Primera línea sigue aquí."), .heading(level: 2, text: "Tema"), .bullet("uno"), .bullet("dos")])
    }

    @Test func aSelfClosedButtonDoesNotSwallowThePage() {
        let html = "<html><body><main><button id=\"menu\" /><p>Primero un párrafo con suficientes palabras.</p><button>Cerrar</button><p>Y otro después.</p></main></body></html>"
        let article = WebReader.article(html: html, url: url)
        #expect(article.elements == [.paragraph("Primero un párrafo con suficientes palabras."), .paragraph("Y otro después.")])
    }

    @Test func aReferencePageIsNotNoiseButFootnoteMarksAre() {
        let html = "<html><body><main><div class=\"layout__body reference-layout__body\"><p>El elemento body contiene la página<sup class=\"reference\">[1]</sup>.</p></div></main></body></html>"
        let article = WebReader.article(html: html, url: url)
        #expect(article.elements == [.paragraph("El elemento body contiene la página.")])
    }

    @Test func dropsTheSiteNameFromTitles() {
        #expect(WebReader.withoutSiteName("Reanimación cardiopulmonar - Wikipedia, la enciclopedia libre", site: nil, host: "es.wikipedia.org") == "Reanimación cardiopulmonar")
        #expect(WebReader.withoutSiteName("Diabetes | OMS", site: "OMS", host: "www.who.int") == "Diabetes")
        #expect(WebReader.withoutSiteName("La guerra de los mundos - Un clásico", site: nil, host: "example.org") == "La guerra de los mundos - Un clásico")
        #expect(WebReader.withoutSiteName("Lo último | El País", site: nil, host: "elpais.com") == "Lo último")
    }

    @Test func aPageOfScriptsIsThin() {
        let html = "<html><head><title>App</title></head><body><div id=\"root\"></div><script>render()</script></body></html>"
        let article = WebReader.article(html: html, url: url)
        #expect(article.title == "App")
        #expect(article.isThin)
    }

    /// A long page in little: how it begins and what it says of the question, in its order.
    @Test func bringsWhatAPageSaysOfAQuestion() {
        let article = WebArticle(url: URL(string: "https://faros.example/")!, title: "Faros", elements: [
            .paragraph("Portada"), .paragraph("Una guía de los faros de la costa."), .paragraph("Se fundó un club de amigos."), .paragraph("Se venden postales."), .paragraph("Los domingos hay café."),
            .heading(level: 2, text: "Alturas"), .paragraph("El faro de Chipiona mide 69 metros y es el más alto de España."), .paragraph(String(repeating: "Sin relación. ", count: 200)),
        ])
        let said = article.passages(about: "¿Cuál es el faro más alto de España?", limit: 300)
        #expect(said == "Una guía de los faros de la costa.\n## Alturas\nEl faro de Chipiona mide 69 metros y es el más alto de España.")
        // It isn't about that at all.
        #expect(article.passages(about: "volcanes") == "")
        #expect(WebArticle(url: article.url, title: "", elements: []).passages(about: "x") == "")
    }
}
