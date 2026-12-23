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

    private func button(_ name: String, sends: Bool = false, form: BrowserElement.Form? = nil) -> BrowserElement {
        BrowserElement(ref: 1, role: .button, name: name, sends: sends, form: form)
    }

    @Test func asksForWhatCounts() {
        for name in ["Comprar ahora", "Pagar 24,90 €", "Buy now", "Place order", "Enviar", "Send message", "Eliminar cuenta", "Delete", "Acepto los términos", "Accept all cookies",
                     "Confirmar reserva", "Cerrar sesión", "Suscribirme", "Transferir", "CREAR CUENTA", "Aceptar o rechazar", "Autorizar app"] {
            #expect(BrowserRules.need(.press, on: button(name)) == .each, "\(name)")
        }
    }

    @Test func looksAroundWithoutAsking() {
        #expect(BrowserRules.need(.press, on: BrowserElement(ref: 1, role: .link, name: "Precios", link: "https://a.co/precios")) == .nothing)
        // A link that does something, though it's a link.
        #expect(BrowserRules.need(.press, on: BrowserElement(ref: 1, role: .link, name: "Eliminar", link: "https://a.co/x?delete=1")) == .each)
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
    }
}
