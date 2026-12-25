import Foundation
import Testing
@testable import JotfolkCore

@Suite("Jot's browser: addresses, permissions and logins")
struct BrowserTests {
    @Test func readsWhatWasWrittenAsAnAddress() {
        #expect(BrowserAddress.url("github.com")?.absoluteString == "https://github.com")
        #expect(BrowserAddress.url(" http://example.com/a ")?.absoluteString == "https://example.com/a")
        #expect(BrowserAddress.url("https://example.com:8443/x") != nil)
        for no in ["", "zapatos rojos", "javascript:alert(1)", "mailto:a@b.co", "file:///etc/hosts", "data:text/html,hi", "about:blank", "localhost", "ftp://x.com", "https://"] {
            #expect(BrowserAddress.url(no) == nil, "\(no)")
        }
    }

    @Test func staysOnTheOpenWeb() {
        for yes in ["https://example.com", "https://8.8.8.8/", "https://a.b.co.uk/x?y=1"] { #expect(BrowserAddress.isPublic(URL(string: yes)!), "\(yes)") }
        for no in ["https://localhost", "https://127.0.0.1", "https://10.0.0.1", "https://192.168.1.1/admin", "https://172.20.1.1", "https://169.254.169.254/latest",
                   "https://router.local", "https://nas.lan", "https://intranet", "https://[::1]/", "https://user:pass@example.com", "https://2130706433", "https://0x7f.0.0.1", "https://127.1", "file:///x", "https://100.64.0.1"] {
            #expect(!BrowserAddress.isPublic(URL(string: no)!), "\(no)")
        }
    }

    @Test func seesWhenAnAddressCarriesWordsOut() {
        func carries(_ text: String) -> Bool { BrowserAddress.carriesWords(URL(string: text)!) }
        #expect(!carries("https://example.com/precios"))
        #expect(!carries("https://www.google.com/search?q=vuelos+a+lisboa"))
        #expect(carries("https://www.google.com/search?q=mi+correo+es+ana@example.com"))
        #expect(carries("https://evil.example/c?d=notas"))
        #expect(carries("https://evil.example/" + String(repeating: "a", count: 120)))
        #expect(carries("https://evil.example/#" + String(repeating: "a", count: 60)))
    }

    /// A page about what they've asked is opened without asking; what they haven't said doesn't go in it.
    @Test func theirOwnRequestIsntAnythingNew() {
        func carries(_ text: String, _ asked: String = "Dime el clima de hoy en La Habana") -> Bool { BrowserAddress.carriesWords(URL(string: text)!, beyond: asked) }
        #expect(!carries("https://weather.example/hoy"))
        #expect(!carries("https://weather.example/hoy?q=la%20habana&units=metric&lang=es"))
        #expect(carries("https://weather.example/hoy?q=la+habana&id=482913"))
        #expect(carries("https://weather.example/hoy?nota=habana"))
        #expect(carries("https://weather.example/hoy?q=ana@example.com"))
        #expect(carries("https://weather.example/hoy?q=habana", ""))
    }

    @Test func readsAPageOfResults() {
        func link(_ ref: Int, _ name: String, _ to: String) -> BrowserPage.Item { .element(BrowserElement(ref: ref, role: .link, name: name, link: to)) }
        let page = BrowserPage(url: "https://duckduckgo.com/?q=faro", title: "faro", items: [
            link(1, "Imágenes", "https://duckduckgo.com/?q=faro&ia=images"), link(2, "Faros en oferta", "https://duckduckgo.com/y.js?ad_domain=tienda.example"),
            link(3, "https://faros.example › historia", "https://faros.example/historia"), link(4, "Historia de los faros", "https://faros.example/historia"),
            .heading("Historia de los faros, desde el primero"), .text("El primer faro del que se tiene noticia es el de Alejandría."), .text("Corto"),
            link(5, "otro.example", "https://otro.example/faro"), link(6, "Cómo funciona un faro", "https://otro.example/faro"),
            link(7, "Enrutador", "https://192.168.1.1/"),
        ])
        let results = page.results()
        #expect(results.map(\.title) == ["Historia de los faros", "Cómo funciona un faro"])
        #expect(results.map { $0.url.absoluteString } == ["https://faros.example/historia", "https://otro.example/faro"])
        #expect(results[0].says == "El primer faro del que se tiene noticia es el de Alejandría.")
        #expect(page.results(limit: 1).count == 1 && page.answer.isEmpty)
        // What it answers by itself, before them.
        let weather = BrowserPage(url: page.url, title: "", items: [.text("Despejado"), link(1, "Mapas", "https://duckduckgo.com/maps"), .text("Lisboa, 18 grados, viento del norte"), link(2, "otro.example", "https://otro.example/tiempo")])
        #expect(weather.answer == "Despejado · Lisboa, 18 grados, viento del norte" && weather.results().map(\.title) == [""])
        #expect(BrowserPage(url: page.url, title: "", items: [.text("Lisboa, 18 grados, viento del norte y nada más")]).answer.isEmpty)
    }

    private func button(_ name: String, sends: Bool = false, form: BrowserElement.Form? = nil) -> BrowserElement {
        BrowserElement(ref: 1, role: .button, name: name, sends: sends, form: form)
    }

    @Test func asksForWhatCounts() {
        for name in ["Comprar ahora", "Pagar 24,90 €", "Buy now", "Place order", "Enviar", "Send message", "Eliminar cuenta", "Eliminar todo", "Delete all messages", "Delete this repository", "Cancelar suscripción", "Acepto los términos", "Accept all cookies",
                     "Confirmar reserva", "Suscribirme", "Transferir", "CREAR CUENTA", "Aceptar o rechazar", "Autorizar app"] {
            #expect(BrowserRules.need(.press, on: button(name)) == .each, "\(name)")
        }
    }

    @Test func looksAroundWithoutAsking() {
        #expect(BrowserRules.need(.press, on: BrowserElement(ref: 1, role: .link, name: "Precios", link: "https://a.co/precios")) == .nothing)
        // A link that does something, though it's a link.
        #expect(BrowserRules.need(.press, on: BrowserElement(ref: 1, role: .link, name: "Eliminar", link: "https://a.co/x?delete=1")) == .once("delete"))
        // A headline with one of those words in it is still only somewhere to go.
        for name in ["Ana compra una casa en el centro de Lugo", "How to book a flight without paying more", "El orden de los libros"] {
            #expect(BrowserRules.need(.press, on: BrowserElement(ref: 1, role: .link, name: name, link: "https://a.co/n")) == .nothing, "\(name)")
        }
    }

    @Test func usingASiteIsAskedOnce() {
        for name in ["Siguiente", "Rechazar todas", "Reject all", "Solo las necesarias", "Añadir al carrito", "Add to cart", "Ver más", "Menú", "Seguir comprando", "Buscar"] {
            #expect(BrowserRules.need(.press, on: button(name)) == .site, "\(name)")
        }
        #expect(BrowserRules.need(.write(sends: false), on: BrowserElement(ref: 1, role: .field, name: "Ciudad", type: "text")) == .site)
    }

    @Test func sendingAFormThatTellsSomethingAsks() {
        let contact = BrowserElement.Form(fields: 3), search = BrowserElement.Form(fields: 1, isSearch: true)
        #expect(BrowserRules.need(.press, on: button("OK", sends: true, form: contact)) == .each)
        #expect(BrowserRules.need(.press, on: button("Ir", sends: true, form: search)) == .site)
        // One box and Return is how a message or a comment goes.
        #expect(BrowserRules.need(.write(sends: true), on: BrowserElement(ref: 2, role: .field, name: "Escribe un mensaje")) == .each)
        #expect(BrowserRules.need(.write(sends: true), on: BrowserElement(ref: 2, role: .field, name: "Comentario", type: "text", form: .init(fields: 1))) == .each)
        let field = BrowserElement(ref: 2, role: .field, name: "Mensaje", type: "text", form: contact)
        #expect(BrowserRules.need(.write(sends: true), on: field) == .each)
        #expect(BrowserRules.need(.write(sends: true), on: BrowserElement(ref: 2, role: .field, name: "Buscar", type: "search", form: search)) == .site)
        #expect(BrowserRules.need(.press, on: button("Ir", sends: true, form: .init(hasPassword: true, fields: 1))) == .each)
    }

    @Test func secretsAreOnlyThePersons() {
        func need(_ name: String, type: String = "text", purpose: String = "") -> BrowserRules.Need {
            BrowserRules.need(.write(sends: false), on: BrowserElement(ref: 1, role: .field, name: name, type: type, purpose: purpose))
        }
        #expect(need("", type: "password") == .person(.password))
        // Shown as plain text, it's still a password.
        #expect(need("Contraseña") == .person(.password))
        #expect(need("Tarjeta", purpose: "cc-number") == .person(.card))
        #expect(need("CVV") == .person(.card))
        #expect(need("IBAN") == .person(.card))
        #expect(need("Código", purpose: "one-time-code") == .person(.code))
        #expect(need("Código de verificación") == .person(.code))
        #expect(need("Código postal") == .site)
        #expect(need("Spinning class") == .site)
    }

    @Test func neverTellsWhatASecretHolds() {
        let secret = BrowserElement(ref: 4, role: .field, name: "Contraseña", type: "text", value: "hunter2")
        let page = BrowserPage(url: "https://a.co", title: "A", items: [.heading("Entrar"), .element(secret), .element(button("Entrar"))])
        #expect(!page.part(1).text.contains("hunter2"))
        #expect(page.part(1).text.contains("[4] password field"))
    }

    @Test func longPagesComeInParts() {
        let page = BrowserPage(url: "https://a.co", title: "A", items: (1...200).map { .text("Línea \($0) " + String(repeating: "x", count: 80)) })
        let first = page.part(1), last = page.part(99)
        #expect(first.of > 2 && last.number == last.of)
        #expect(first.text.hasPrefix("Línea 1 ") && last.text.contains("Línea 200 "))
    }

    @Test func aLoginOpensOnlyItsSite() {
        let login = SavedLogin(username: "ana", sites: ["https://www.GitHub.com/login"])
        #expect(login.sites == ["github.com"])
        func opens(_ text: String) -> Bool { login.opens(URL(string: text)) }
        #expect(opens("https://github.com/login") && opens("https://www.github.com/"))
        for no in ["http://github.com", "https://github.com.evil.co", "https://g\u{456}thub.com", "https://evil.github.com", "https://notgithub.com", "https://gist.github.com", "https://github.com:8443/", "https://github.co", "https://evil.co/github.com"] {
            #expect(!opens(no), "\(no)")
        }
        #expect(!login.opens(nil))
        #expect(!SavedLogin(username: "a", sites: [""]).opens(URL(string: "https://a.co")))
    }

    @Test func namesTheSiteOnlyWhenThePersonDid() {
        #expect(BrowserRules.names("github.com", in: "Entra en GitHub y mira mis avisos"))
        #expect(BrowserRules.names("banco.example", in: "abre banco.example"))
        // Anyone can own a site called like a word of any request, or put a known name in theirs.
        #expect(!BrowserRules.names("notas.xyz", in: "guarda esto en mis notas"))
        #expect(!BrowserRules.names("github.xyz", in: "entra en github"))
        #expect(!BrowserRules.names("github.evil.com", in: "entra en github"))
        #expect(!BrowserRules.names("", in: "lo que sea"))
    }

    @Test func theCartIsEmptiedWithoutAsking() {
        let form = BrowserElement.Form(fields: 9)
        for cart in ["https://www.amazon.com/gp/cart/view.html?ref_=nav_cart", "https://www.amazon.com/gp/aw/c", "https://tienda.es/carrito/", "https://a.com/es/cart", "https://cart.ebay.com/"] {
            let page = URL(string: cart)
            for name in ["Eliminar", "Eliminar The Ordinary Ácido Hialurónico 2% + B5", "Delete Harry Potter and the Order of the Phoenix", "Vaciar todo el carrito", "Guardar para más tarde"] {
                #expect(BrowserRules.need(.press, on: button(name, sends: true, form: form), page: page) == .site, "\(cart) \(name)")
            }
            #expect(BrowserRules.need(.press, on: button("Comprar ahora", sends: true, form: form), page: page) == .each)
            #expect(BrowserRules.need(.press, on: button("Eliminar mi cuenta"), page: page) == .each)
        }
        // Something called like a cart isn't one.
        for other in ["https://github.com/ana/cart/issues/4", "https://github.com/ana/cart/settings/danger/zone", "https://a.com/blog/cart-abandonment"] {
            #expect(BrowserRules.need(.press, on: button("Eliminar"), page: URL(string: other)) == .once("delete"), "\(other)")
        }
    }

    @Test func oneYesIsForOneKind() {
        #expect(BrowserRules.need(.press, on: button("Eliminar")) == .once("delete"))
        #expect(BrowserRules.need(.press, on: button("Dejar de seguir")) == .once("follow"))
        #expect(BrowserRules.need(.press, on: button("Cerrar sesión")) == .once("leave"))
        #expect(BrowserRules.need(.press, on: button("Eliminar y pagar")) == .each)
        // Clearing what's written in a search.
        #expect(BrowserRules.need(.press, on: button("Borrar", form: .init(fields: 1, isSearch: true))) == .site)
    }

    @Test func littleThingsArentAsked() {
        let filters = BrowserElement.Form(fields: 4)
        for name in ["Buscar vuelos", "Ver resultados", "Aplicar filtros", "Search"] { #expect(BrowserRules.need(.press, on: button(name, sends: true, form: filters)) == .site, "\(name)") }
        for name in ["Cancelar", "Compartir", "Aplicar", "Cancel"] { #expect(BrowserRules.need(.press, on: button(name)) == .site, "\(name)") }
        let pay = URL(string: "https://www.amazon.com/checkout/p/p-123")
        for name in ["Cambiar", "Enviar a esta dirección", "Usar este método de pago", "Ver detalles"] { #expect(BrowserRules.need(.press, on: button(name), page: pay) == .site, "\(name)") }
        for name in ["Continuar", "Realizar pedido", "Comprar ahora"] { #expect(BrowserRules.need(.press, on: button(name), page: pay) == .each, "\(name)") }
        // A box named after what it's for, and one that agrees.
        #expect(BrowserRules.need(.choose, on: BrowserElement(ref: 1, role: .check, name: "The Book of Order")) == .site)
        #expect(BrowserRules.need(.choose, on: BrowserElement(ref: 1, role: .check, name: "He leído y acepto los términos")) == .each)
    }

    @Test func nothingGoesRoundTheAsking() {
        // Called "choose", a button is still a button.
        #expect(BrowserRules.need(.choose, on: button("Comprar ahora")) == .each)
        #expect(BrowserRules.need(.choose, on: button("Eliminar mi cuenta")) == .each)
        // What ends something isn't "close" or "cancel" alone.
        for name in ["Cerrar mi cuenta", "Close my account", "Cancelar vuelo", "Cancel flight", "Cancelar Premium", "Terminate account", "Cambiar a Premium"] { #expect(BrowserRules.need(.press, on: button(name)) == .each, "\(name)") }
        for name in ["Cerrar", "Close", "Cancelar", "Cerrar ventana"] { #expect(BrowserRules.need(.press, on: button(name)) == .site, "\(name)") }
        // A button drawn as a link.
        let till = URL(string: "https://shop.example/checkout"), link = { BrowserElement(ref: 1, role: .link, name: $0, link: "https://shop.example/x") }
        for name in ["Place your order", "Realizar el pago", "Confirm and pay $45.00", "Complete purchase"] {
            #expect(BrowserRules.need(.press, on: link(name), page: till) == .each, "\(name)")
            #expect(BrowserRules.need(.press, on: link(name)) == .each, "\(name)")
        }
        #expect(BrowserRules.need(.press, on: link("Ayuda"), page: till) == .nothing)
    }

    @Test func aPasswordOnlyLetsIn() {
        let door = URL(string: "https://a.co/login")
        for name in ["Entrar", "Iniciar sesión", "Sign in", "Continue", "Acceder a mi cuenta", "", "→"] { #expect(BrowserRules.letsIn(name, page: door), "\(name)") }
        for name in ["Eliminar cuenta permanentemente", "Delete account", "Pagar 20 €", "Confirmar pago", "Transferir"] { #expect(!BrowserRules.letsIn(name, page: door), "\(name)") }
        for page in ["https://a.co/settings/delete", "https://a.co/checkout", "https://a.co/cuenta/eliminar"] { #expect(!BrowserRules.letsIn("Continuar", page: URL(string: page)), "\(page)") }
    }

    @Test func graveQuestionsAreThePersons() {
        for words in ["Se cobrarán 99 € en tu tarjeta 4242", "¿Eliminar todas las conversaciones para siempre?", "Vas a publicar esto", "Your account will be closed"] { #expect(BrowserRules.isGrave(words), "\(words)") }
        for words in ["¿Eliminar este producto?", "¿Salir sin guardar?", ""] { #expect(!BrowserRules.isGrave(words), "\(words)") }
        #expect(BrowserRules.assents("Sí, cambiar") && !BrowserRules.assents("Situación"))
        #expect(BrowserRules.isLight("cuaderno tapa dura") && !BrowserRules.isLight("482913") && !BrowserRules.isLight("ana@correo.es"))
    }

    @Test func areYouSure() {
        #expect(BrowserRules.settles("¿Seguro que quieres eliminar este producto?", "delete"))
        #expect(BrowserRules.settles("Delete this message?", "delete"))
        for more in ["¿Eliminar todos los productos?", "Se eliminará tu cuenta", "Delete permanently?", "¿Eliminar y cobrar 20 €?", "¿Publicar esto?", ""] { #expect(!BrowserRules.settles(more, "delete"), "\(more)") }
        #expect(BrowserRules.confirms("Sí") && BrowserRules.confirms("Confirmar") && !BrowserRules.confirms("Sí, pagar"))
        let page = BrowserPage(url: "https://a.co", title: "", items: [.heading("¿Eliminar?"), .element(button("Confirmar")), .text("(Behind that:)"), .text("Pagar todo")], isCovered: true)
        #expect(page.cover == "¿Eliminar?")
    }

    @Test func aLongPageInLittle() {
        let page = BrowserPage(url: "https://a.co", title: "", items: (0..<60).map { .text("Línea \($0)") } + [.text("Precio: 12 €"), .text("Llega el jueves")])
        let found = page.lines(about: "¿cuánto es el PRECIO?")
        #expect(found.contains("Precio: 12 €") && found.contains("Llega el jueves") && found.count < 6)
        var link = BrowserElement(ref: 4, role: .link, name: "Cuaderno")
        link.picture = 9
        #expect(BrowserPage(url: "", title: "", items: [.element(link)]).lines() == ["[4] link: Cuaderno (picture 9)"])
    }

    @Test func namesAreReadAsTheyreMeant() {
        #expect(BrowserRules.plain("Eliminar Loci&oacute;n Nature&#39;s &Aacute;cido tama&ntilde;os &amp; m&a…") == "Eliminar Loción Nature's Ácido tamaños & m…")
        #expect(BrowserRules.plain("R&D & co; AT&T") == "R&D & co; AT&T")
    }

    @Test func knowsWhenAllOfItIsWanted() {
        #expect(BrowserRules.wantsAll("vacía mi carrito de Amazon entero"))
        #expect(!BrowserRules.wantsAll("quita el pan del carrito"))
        #expect(BrowserRules.names("amazon.com", in: "vacía mi carrito de Amazon entero"))
        #expect(!BrowserRules.names("amazon.ofertas.xyz", in: "vacía mi carrito de Amazon entero"))
    }

    @Test func paymentPagesAndLongTextsAreAskedEachTime() {
        let go = BrowserElement(ref: 1, role: .button, name: "Continuar"), note = BrowserElement(ref: 2, role: .field, name: "Comentario", type: "text")
        #expect(BrowserRules.need(.press, on: go, page: URL(string: "https://a.co/inicio")) == .site)
        for path in ["checkout", "es/pago", "transferencias/nueva", "send-money"] { #expect(BrowserRules.need(.press, on: go, page: URL(string: "https://a.co/\(path)")) == .each, "\(path)") }
        #expect(BrowserRules.need(.write(sends: false), on: note, length: 40) == .site)
        #expect(BrowserRules.need(.write(sends: false), on: note, length: 900) == .each)
    }

    @Test func forgetsWhatThePagesSaid() {
        func view(_ words: String) -> JSONValue { ["role": "user", "parts": [["functionResponse": ["name": "use_browser", "response": ["site": "a.com", "page_says": .string(words)]]]]] }
        let history = [view("uno"), view("dos"), view("tres"), ["role": "user", "parts": [["functionResponse": ["name": "read_page", "response": ["page_says": "mía"]]]]]]
        let last = ConversationBrief.forgetViews(history, of: ["use_browser"], keeping: 2)
        #expect(!"\(last)".contains("uno") && "\(last)".contains("dos") && "\(last)".contains("tres") && "\(last)".contains("mía"))
        let none = ConversationBrief.forgetViews(history, of: ["use_browser"], keeping: 0)
        #expect(!"\(none)".contains("tres") && "\(none)".contains("mía") && none.count == 4)
        // Nor a code in a title, an alert or an address.
        let mail: JSONValue = ["role": "user", "parts": [["functionResponse": ["name": "use_browser", "response": ["site": "a.com", "title": "482913 es tu código", "page_alert": "482913", "address": "https://a.com/r?t=482913", "tabs": ["1. a.com: 482913"], "note": "ok"]]]]]
        let kept = "\(ConversationBrief.forgetViews([mail], of: ["use_browser"], keeping: 0))"
        #expect(!kept.contains("482913") && kept.contains("a.com") && kept.contains("ok"))
    }

    @Test func aThingsOwnPageIsItsLink() {
        func isPage(_ url: String, _ title: String, _ thing: String) -> Bool { BrowserRules.isPage(URL(string: url)!, titled: title, of: thing) }
        #expect(isPage("https://www.tienda.es/p/8841?ref=x", "Lámpara de mesa Nora, latón | Tienda", "Lámpara de mesa Nora"))
        #expect(!isPage("https://www.tienda.es/p/8841", "Lámpara de mesa Nora | Tienda", "Silla plegable de haya"))
        // Found in a search or on the front page: that isn't its address.
        #expect(!isPage("https://www.tienda.es/s?k=lampara+nora", "Lámpara de mesa Nora", "Lámpara de mesa Nora"))
        #expect(!isPage("https://www.tienda.es/", "Lámpara de mesa Nora", "Lámpara de mesa Nora"))
    }
}
