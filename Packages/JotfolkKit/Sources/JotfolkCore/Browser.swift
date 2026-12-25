import Foundation

// The rules of Jot's browser: which addresses may be opened, what each thing on a page is, what
// may be done with it and when the person is asked. Here, away from the web and from the model, so
// neither a page nor what a model writes can talk its way around them.

// MARK: - Addresses

public enum BrowserAddress {
    /// The scheme of the sample sites the app tries itself on; only debug builds serve it.
    public static let sampleScheme = "jotfolk-sample"

    /// What someone wrote, as an address: "github.com" gets its https, and http becomes https. Words
    /// that aren't an address give `nil`.
    public static func url(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if text.lowercased().hasPrefix("http://") { text = "https://" + text.dropFirst(7) }
        if !text.contains("://") {
            // "mailto:x" and "javascript:x" aren't the web.
            if let colon = text.firstIndex(of: ":"), !text[text.index(after: colon)...].prefix(while: { $0 != "/" }).allSatisfy(\.isNumber) { return nil }
            text = "https://" + text
        }
        guard let url = URL(string: text), let host = url.host(), !host.isEmpty else { return nil }
        if url.scheme == sampleScheme { return url }
        guard url.scheme?.lowercased() == "https", host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return url
    }

    /// Whether it's the open web: never this device or its network, whatever a page asks for.
    public static func isPublic(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user() == nil, url.password() == nil,
              let host = url.host()?.lowercased(), !host.isEmpty else { return false }
        if host == "localhost" || host.contains(":") || host.hasPrefix("[") || !host.contains(".") { return false }
        for suffix in [".local", ".localhost", ".internal", ".lan", ".home", ".arpa", ".onion"] where host.hasSuffix(suffix) { return false }
        let pieces = host.split(separator: ".", omittingEmptySubsequences: false)
        // An address made only of numbers, in any of the ways of writing one, isn't a site.
        if let last = pieces.last, last.isEmpty || last.allSatisfy(\.isNumber) || last.hasPrefix("0x") {
            let numbers = pieces.compactMap { Int($0) }
            guard pieces.count == 4, numbers.count == 4, numbers.allSatisfy({ (0...255).contains($0) }) else { return false }
            let (a, b) = (numbers[0], numbers[1])
            if a == 0 || a == 10 || a == 127 || a >= 224 || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b))
                || (a == 192 && b == 168) || (a == 100 && (64...127).contains(b)) { return false }
        }
        return true
    }

    /// The site of an address: its host, without the "www." that changes nothing.
    public static func site(_ url: URL?) -> String {
        guard let host = url?.host()?.lowercased() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The addresses of the search pages Jot may write a question into.
    static let searchHosts: Set<String> = ["google.com", "duckduckgo.com", "bing.com", "es.wikipedia.org", "en.wikipedia.org", "youtube.com", "github.com"]

    /// A page to look things up in: it holds nothing of anyone's.
    public static func isSearch(_ site: String) -> Bool { ["duckduckgo.com", "google.com", "bing.com"].contains(site) }

    /// Whether an address says more than where to go: what follows the "?", or a long path, can carry
    /// something of the person's out to a site. A plain search on a known page doesn't count.
    public static func carriesWords(_ url: URL) -> Bool {
        let query = url.query(percentEncoded: false) ?? ""
        if !query.isEmpty {
            let isSearch = searchHosts.contains(site(url)) && query.count <= 120 && !query.contains("@")
            if !isSearch { return true }
        }
        return isLong(url)
    }

    private static func isLong(_ url: URL) -> Bool { (url.fragment()?.count ?? 0) > 40 || url.path().count > 120 || (url.host()?.count ?? 0) > 60 }

    /// The same, for an address put together from what they've asked: “el tiempo en Lisboa” is what a page
    /// about the weather has to be told. Anything else in it isn't, however short: a code is six figures.
    public static func carriesWords(_ url: URL, beyond asked: String) -> Bool {
        guard carriesWords(url) else { return false }
        guard !isLong(url), let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems, !items.isEmpty, items.count <= 8 else { return true }
        func words(_ text: String) -> [String] { BrowserRules.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let known = Set(words(asked)).union(usual)
        return !items.allSatisfy { askable.contains($0.name.lowercased()) && words($0.value ?? "").allSatisfy(known.contains) }
    }
    private static let askable: Set<String> = ["q", "query", "s", "search", "k", "text", "place", "city", "location", "loc", "country", "lang", "language", "hl", "gl", "l", "locale", "unit", "units", "u", "page", "p", "sort", "category", "type", "topic", "day", "date", "from", "to"]
    private static let usual: Set<String> = ["es", "en", "us", "mx", "ar", "co", "cl", "metric", "imperial", "c", "f", "celsius", "fahrenheit", "today", "tomorrow", "now", "hourly", "daily", "true", "false", "asc", "desc", "relevance", "newest", "price", "0", "1", "2"]
}

// MARK: - What's on a page

/// Something on a page that can be used, as the app's own script reads it.
public struct BrowserElement: Codable, Hashable, Sendable {
    public enum Role: String, Codable, Sendable {
        case link, button, field, choice, check
    }

    public var ref: Int
    public var role: Role
    /// What's written on it, or what it's called.
    public var name: String
    /// A field's type, as the page says it: "text", "email", "password"…
    public var type: String
    /// What the page says it's for: "current-password", "cc-number", "one-time-code"…
    public var purpose: String
    /// Where a link goes.
    public var link: String
    /// Whether pressing it sends the form it's in.
    public var sends: Bool
    /// What its form has.
    public var form: Form?
    /// What's in a field now. Never what a secret one holds.
    public var value: String
    public var options: [String]
    public var isOn: Bool
    /// It's told inside a sentence or a title, with its number: it has no line of its own.
    public var inline: Bool?
    /// The picture in it, by its number on the page.
    public var picture: Int?
    /// What's beside a button, in its row: tells one "Delete" from the next.
    public var near: String?

    public struct Form: Codable, Hashable, Sendable {
        public var hasPassword: Bool
        public var hasCard: Bool
        /// How many fields to write in it has.
        public var fields: Int
        public var isSearch: Bool

        public init(hasPassword: Bool = false, hasCard: Bool = false, fields: Int = 0, isSearch: Bool = false) {
            self.hasPassword = hasPassword
            self.hasCard = hasCard
            self.fields = fields
            self.isSearch = isSearch
        }
    }

    public init(ref: Int, role: Role, name: String, type: String = "", purpose: String = "", link: String = "", sends: Bool = false,
                form: Form? = nil, value: String = "", options: [String] = [], isOn: Bool = false) {
        self.ref = ref
        self.role = role
        self.name = name
        self.type = type
        self.purpose = purpose
        self.link = link
        self.sends = sends
        self.form = form
        self.value = value
        self.options = options
        self.isOn = isOn
    }

    /// What only the person writes: passwords, cards and the codes that arrive by phone.
    public var isSecret: Bool { secret != nil }

    public enum Secret: String, Sendable { case password, card, code }

    public var secret: Secret? {
        guard role == .field || role == .choice else { return nil }
        let purpose = purpose.lowercased(), name = BrowserRules.fold(name)
        if type == "password" || purpose.contains("password") { return .password }
        if purpose.hasPrefix("cc-") || purpose.contains(" cc-") { return .card }
        if purpose.contains("one-time-code") { return .code }
        if BrowserRules.says(name, ["password", "passcode", "contrasena", "clave de acceso", "pin", "mot de passe", "senha"]) { return .password }
        if BrowserRules.says(name, ["card number", "numero de tarjeta", "numero de la tarjeta", "cvv", "cvc", "codigo de seguridad", "security code", "iban", "account number", "numero de cuenta", "routing number"]) { return .card }
        if BrowserRules.says(name, ["verification code", "codigo de verificacion", "one time code", "2fa", "otp", "authentication code", "codigo sms", "seed phrase", "recovery phrase", "frase de recuperacion", "private key"]) { return .code }
        return nil
    }
}

// MARK: - What may be done

public enum BrowserRules {
    /// Whether a page is the very page of a thing (a product, an article), and not a list or a search
    /// where it turns up: then its address is the thing's.
    public static func isPage(_ url: URL, titled title: String, of thing: String) -> Bool {
        func words(_ text: String) -> Set<String> {
            Set(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
        }
        let asked = Set((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { $0.name.lowercased() })
        let isList = !asked.isDisjoint(with: ["k", "q", "query", "search", "searchterm", "st"]) || ["s", "search", "buscar"].contains(url.lastPathComponent.lowercased())
        let wanted = words(thing)
        guard !isList, url.path().count > 1, !wanted.isEmpty else { return false }
        return wanted.intersection(words(title)).count * 2 >= wanted.count
    }

    public enum Act: Equatable, Sendable {
        /// Presses it.
        case press
        /// Writes in it; `sends` presses Return after.
        case write(sends: Bool)
        case choose
    }

    public enum Need: Equatable, Sendable {
        /// Looking around: nothing to ask.
        case nothing
        /// Using a site: asked once for each.
        case site
        /// Something that's done many times over and that one yes can settle for the whole request:
        /// deleting, unfollowing… Its kind.
        case once(String)
        /// Something that binds the person or speaks for them: buying, sending, publishing, agreeing.
        /// Asked every time, with what it is.
        case each
        /// Only the person does it.
        case person(BrowserElement.Secret)
    }

    /// More words than this written on a page are shown to the person first: a page that has fooled
    /// Jot would ask it for their notes, and that's how they'd go out.
    public static let longest = 160

    /// Whether the page is where one pays, moves money or calls something off: any button there may
    /// be the one.
    public static func isTill(_ url: URL?) -> Bool {
        guard let url else { return false }
        let path = fold(url.path()).replacing(["order history", "order details", "order detail"])
        return says(path, ["checkout", "payment", "payments", "pay", "buy", "spc", "pago", "pagos", "pagar", "billing", "order", "pedido", "comprar", "compra", "caja", "transfer", "transfers", "transferencia",
                           "transferencias", "bizum", "send money", "wallet", "withdraw", "cancel", "cancelar", "cancellation", "cancelacion", "baja", "deactivate"])
    }

    /// Whether it's a shop's cart: taking things out of it undoes nothing that can't be put back.
    /// Only by the end of its address, or by its host: "github.com/ana/cart/issues" isn't one.
    public static func isCart(_ url: URL?) -> Bool {
        guard let url, let host = url.host()?.lowercased() else { return false }
        let carts: Set<String> = ["cart", "basket", "bag", "carrito", "cesta", "carro", "shoppingcart", "shopping-cart", "shopping_cart", "shopping-bag"]
        if let first = host.split(separator: ".").first, carts.contains(String(first)) { return true }
        // Amazon's, on a phone.
        if host.split(separator: ".").contains("amazon"), url.path().hasPrefix("/gp/aw/c"), url.path().split(separator: "/").count == 3 { return true }
        let pieces = url.path().lowercased().split(separator: "/").map { $0.split(separator: ".").first.map(String.init) ?? "" }
        guard let last = pieces.last else { return false }
        if carts.contains(last) { return pieces.count <= 3 }
        return pieces.count >= 2 && pieces.count <= 4 && carts.contains(pieces[pieces.count - 2]) && ["view", "index", "items", "v2", "show", "home"].contains(last)
    }

    /// What an act on something needs before it's done.
    /// - Parameters:
    ///   - page: where it is.
    ///   - length: how much is written, when it writes.
    public static func need(_ act: Act, on element: BrowserElement, page: URL? = nil, length: Int = 0) -> Need {
        if let secret = element.secret { return .person(secret) }
        let form = element.form, hasSecret = form?.hasPassword == true || form?.hasCard == true
        if case .write(let sends) = act {
            if length > longest { return .each }
            // Return in a field sends it: a message, a comment, an order. Only looking for something doesn't.
            return sends && (hasSecret || !(form?.isSearch == true || element.type == "search" || looksUp(element.name))) ? .each : .site
        }
        if element.role == .choice || element.role == .check {
            // The name of a box can be anything (a product, a message): only what agrees to something counts.
            return element.role == .check && says(fold(element.name), agreeing) ? .each : .site
        }
        let name = element.name, isLink = element.role == .link && !element.sends
        // A headline that says "compra" or "order" is still only somewhere to go. Not where one pays, nor
        // when it says what a button there would.
        if isLink, !isCommand(name), !costs(name), !(isTill(page) && weight(name) != .light) { return .nothing }
        if isCart(page), takesOut(name) { return .site }
        if costs(name) { return .each }
        switch weight(name) {
        case .binds: return .each
        case .repeats(let kind): return form?.isSearch == true ? .site : .once(kind)
        case .light:
            if isLink { return .nothing }
            if refuses(name) || leadsOn(name) { return .site }
            if isTill(page) { return .each }
            return element.sends && sendsSomething(element) && !isCart(page) && (hasSecret || !looksUp(name)) ? .each : .site
        }
    }

    /// Sending this form tells the site something, rather than looking for something in it.
    private static func sendsSomething(_ element: BrowserElement) -> Bool {
        guard let form = element.form else { return false }
        if form.isSearch { return false }
        return form.hasPassword || form.hasCard || form.fields > 1
    }

    // MARK: What a button says

    enum Weight: Equatable {
        case light
        /// Can be done and settled many at a time.
        case repeats(String)
        case binds
    }

    /// What a button's name means. In a long one only its first words are its own: the rest is what
    /// it's about ("Eliminar Harry Potter y la Orden del Fénix").
    static func weight(_ name: String) -> Weight {
        let words = window(name)
        if refuses(name) { return .light }
        // "Cerrar mi cuenta", "Cancelar vuelo": it ends something. "Cancelar" alone only goes back.
        let first = words.split(separator: " ").first.map(String.init) ?? ""
        if ending.contains(first), says(words, standing) || (first.hasPrefix("cancel") && !leadsOn(name)) { return .binds }
        if says(words, binding) { return .binds }
        guard let kind = repeated.first(where: { says(words, $0.words) })?.kind else { return .light }
        return says(words, sweeping + standing) ? .binds : .repeats(kind)
    }

    /// The kind of what's done many times over that a button does, if it's one.
    public static func kind(of name: String, page: URL? = nil) -> String? {
        if isCart(page), takesOut(name) { return "delete" }
        if case .repeats(let kind) = weight(name) { return kind }
        return nil
    }

    private static func window(_ name: String) -> String {
        let words = fold(name).split(separator: " ")
        return words.prefix(words.count > 6 ? 4 : 6).joined(separator: " ")
    }

    /// A link that does something, and not a title with one of those words in it.
    private static func isCommand(_ name: String) -> Bool {
        let words = fold(name)
        return words.split(separator: " ").count <= 4 && (binding + repeated.flatMap(\.words)).contains { words == $0 || words.hasPrefix($0 + " ") }
    }

    /// Buying, whatever it's drawn as: "Place your order", "Realizar el pago".
    private static func costs(_ name: String) -> Bool {
        let words = fold(name)
        return words.split(separator: " ").count <= 6 && says(words, ["buy now", "buy it now", "pay", "purchase", "place order", "place your order", "place the order", "submit order", "complete order", "complete your order", "check out and pay",
                                                                     "comprar ahora", "pagar", "el pago", "realizar pedido", "hacer pedido", "finalizar compra", "finalizar pedido", "tramitar pedido", "confirmar compra", "confirmar pedido", "suscribirme", "subscribe now"])
    }

    /// "Eliminar" and what follows, in a cart. Not the account, though it were said there.
    private static func takesOut(_ name: String) -> Bool {
        let words = fold(name).split(separator: " ").map(String.init)
        guard let first = words.first, repeated[0].words.contains(first) else { return false }
        return !says(words.prefix(4).joined(separator: " "), standing)
    }

    /// Words that bind the person, cost them money or are said to others in their name.
    static let binding = [
        "buy", "pay", "purchase", "order", "subscribe", "confirm", "send", "submit", "post", "publish", "tweet",
        "transfer", "withdraw", "deposit", "book", "reserve", "sign up", "register", "create account", "create an account", "accept", "agree", "i agree", "authorize", "authorise", "allow",
        "approve", "grant", "donate", "bid", "sell", "apply now", "deactivate", "sign", "invite", "comment", "reply",
        "start trial", "free trial", "place order", "upgrade", "premium", "checkout and pay", "update password", "change password", "share now",
        "cancel subscription", "cancel membership", "cancel plan", "cancel order", "cancel booking", "cancel reservation", "cancel account", "cancel my",
        "comprar", "compra", "pagar", "pedir", "realizar pedido", "confirmar", "confirmo", "enviar", "envia", "publicar", "transferir", "retirar", "ingresar dinero", "reservar", "suscribirse", "suscribirme", "suscribir",
        "registrarse", "registrarme", "registrar", "crear cuenta", "crear una cuenta", "aceptar", "acepto", "aceptar todo", "de acuerdo", "autorizar", "permitir", "aprobar", "conceder", "donar", "pujar", "vender", "solicitar",
        "desactivar", "firmar", "contratar", "invitar", "comentar", "responder", "prueba gratis", "cambiar contrasena", "finalizar compra", "tramitar pedido", "compartir ahora",
        "cancelar suscripcion", "cancelar la suscripcion", "cancelar membresia", "cancelar plan", "cancelar pedido", "cancelar el pedido", "cancelar reserva", "cancelar la reserva", "cancelar cita", "cancelar cuenta", "cancelar mi",
    ]

    /// What's done to many things in a row, by kind: one yes is enough for a request. Deleting, first.
    static let repeated: [(kind: String, words: [String])] = [
        ("delete", ["delete", "remove", "erase", "discard", "clear", "empty", "trash", "move to trash", "eliminar", "elimina", "borrar", "borra", "quitar", "quita", "vaciar", "descartar", "suprimir", "mover a la papelera", "enviar a la papelera"]),
        ("unsubscribe", ["unsubscribe", "darse de baja", "darme de baja", "cancelar boletin"]),
        ("follow", ["follow", "unfollow", "like", "unlike", "seguir", "dejar de seguir", "me gusta"]),
        ("leave", ["log out", "sign out", "logout", "cerrar sesion"]),
        ("save", ["save changes", "guardar cambios"]),
    ]

    /// Everything at once, or for good: never settled by a yes to one of many.
    static let sweeping = ["all", "every", "everything", "todo", "todos", "todas", "toda", "permanently", "permanent", "forever", "permanentemente", "definitivamente", "para siempre"]
    /// What isn't one thing among many, but the place where they all are.
    static let standing = ["account", "profile", "repository", "organization", "organisation", "workspace", "database", "domain", "website", "cuenta", "perfil", "repositorio", "organizacion", "espacio de trabajo", "base de datos", "dominio", "sitio web"]

    /// What ends something, with what it ends.
    static let ending = ["close", "cancel", "terminate", "end", "leave", "cerrar", "cancelar", "terminar", "finalizar", "abandonar"]

    /// Agreeing to something by ticking it.
    static let agreeing = ["accept", "agree", "consent", "authorize", "subscribe", "sign me up", "acepto", "aceptar", "consiento", "autorizo", "autorizar", "suscribirme", "de acuerdo", "quiero recibir", "deseo recibir"]

    /// Said on what turns something down (cookies, above all) or only leads on: free to press.
    static let refusing = [
        "reject", "decline", "refuse", "deny", "only necessary", "necessary only", "essential only", "no thanks", "not now", "dismiss", "add to cart", "add to basket", "add to bag", "view order", "track order", "order history", "sort", "filter",
        "deliver to this address", "ship to this address", "sign in", "log in",
        "rechazar", "rechazo", "denegar", "solo necesarias", "solo las necesarias", "solo esenciales", "no gracias", "ahora no", "anadir al carrito", "anadir a la cesta", "agregar al carrito", "ver pedido", "ordenar por", "seguir comprando", "seguir navegando", "seguir leyendo", "ordenar", "filtrar",
        "enviar a esta direccion", "entregar en esta direccion", "comprar mas", "ver compra",
    ]

    /// How a button starts that only opens or goes back over something, in the middle of paying too.
    static let leading = [
        "change", "edit", "modify", "back", "go back", "view", "show", "see", "details", "select", "choose", "more", "add a", "add new", "use this address", "use this payment method", "track", "apply",
        "cambiar", "editar", "modificar", "volver", "atras", "ver", "mostrar", "detalles", "seleccionar", "elegir", "mas", "anadir una", "anadir un", "agregar una", "agregar un", "usar esta direccion", "usar este metodo de pago", "rastrear", "aplicar",
    ]

    /// The whole of what's said on a button that only goes back or takes something out of the way.
    static let leaving: Set<String> = ["close", "cancel", "cerrar", "cancelar", "close window", "close menu", "close dialog", "close this window", "close ad", "cancel search", "cancel edit", "cancel editing",
                                       "cerrar ventana", "cerrar menu", "cerrar aviso", "cerrar dialogo", "cerrar esta ventana", "cerrar anuncio", "cancelar busqueda", "cancelar edicion"]

    /// Said on what looks for something with what's been filled in.
    static let lookingUp = ["search", "find", "filter", "show results", "see results", "check availability", "see prices", "calculate", "buscar", "busca", "encontrar", "filtrar", "ver resultados", "mostrar resultados", "ver disponibilidad", "consultar disponibilidad", "ver precios", "calcular"]

    public static func counts(_ name: String) -> Bool { weight(name) != .light }

    static func refuses(_ name: String) -> Bool {
        let name = window(name), all = binding + repeated.flatMap(\.words)
        // "Cerrar sesión" isn't "cerrar", and "aceptar o rechazar" says both: what counts wins.
        return says(name, refusing) && !says(name.replacing(refusing), all) && !says(name, all.filter { phrase in phrase.contains(" ") && !refusing.contains { $0.hasPrefix(phrase) } })
    }

    private static func leadsOn(_ name: String) -> Bool {
        let name = fold(name)
        return leaving.contains(name) || leading.contains { name == $0 || name.hasPrefix($0 + " ") }
    }

    private static func looksUp(_ name: String) -> Bool { says(window(name), lookingUp) }

    // MARK: "Are you sure?"

    /// Whether what a page asks after a button is only whether that button was meant: "¿Eliminar este
    /// producto?" after "Eliminar". Anything more in it (everything, the account, money) is for the
    /// person to answer.
    public static func settles(_ question: String, _ kind: String) -> Bool {
        let words = fold(question)
        guard !words.isEmpty, words.count < 400, let stems = asking[kind], words.split(separator: " ").contains(where: { word in stems.contains { word.hasPrefix($0) } }) else { return false }
        return !says(words, sweeping + standing) && !words.split(separator: " ").contains { word in costing.contains { word.hasPrefix($0) } }
    }

    /// Whether what a page asks costs money, or is about everything or about the account: the person
    /// answers, whatever its button says.
    public static func isGrave(_ question: String) -> Bool {
        let words = fold(question)
        guard !words.isEmpty else { return false }
        if question.contains(where: { "€$£¥".contains($0) }) { return true }
        return says(words, sweeping + standing + binding.filter { $0.count > 4 && !["confirm", "confirmar", "accept", "aceptar", "allow", "permitir", "agree"].contains($0) })
            || words.split(separator: " ").contains { word in costing.contains { word.hasPrefix($0) } }
    }

    /// Whether it says yes to something, alone or with what comes after: "Sí, cambiar".
    public static func assents(_ name: String) -> Bool {
        let name = fold(name)
        return confirms(name) || ["yes", "si", "ok", "confirm", "confirmar", "accept", "aceptar", "continue", "continuar"].contains { name.hasPrefix($0 + " ") }
    }

    /// Whether the button a login goes with is one that only lets in. Pages that ask for the password
    /// again to delete, to pay or to change something look just like the way in.
    public static func letsIn(_ button: String, page: URL?) -> Bool {
        guard !isTill(page), !isEnd(page) else { return false }
        let name = fold(button)
        if name.isEmpty { return true }
        let ways = ["log in", "login", "sign in", "signin", "log on", "enter", "next", "continue", "go", "submit", "access", "verify", "unlock", "entrar", "iniciar", "inicia", "acceder", "accede", "ingresar", "ingresa", "continuar", "siguiente", "conectar", "conectarse", "verificar", "desbloquear", "identificarse", "enviar", "validar", "ok", "aceptar", "confirm", "confirmar"]
        guard ways.contains(where: { name == $0 || (name.hasPrefix($0 + " ") && !["enviar", "submit", "ok", "aceptar", "confirm", "confirmar"].contains($0)) }) else {
            return weight(button) == .light && !says(name, standing + sweeping)
        }
        return !costs(button) && !says(name, sweeping + ["pay", "buy", "delete", "pagar", "comprar", "eliminar", "borrar"])
    }

    /// Whether the page is where something ends: an account, a subscription.
    static func isEnd(_ url: URL?) -> Bool {
        guard let url else { return false }
        return says(fold(url.path()), ["delete", "remove", "close account", "deactivate", "disable", "terminate", "eliminar", "borrar", "cerrar cuenta", "desactivar", "danger"])
    }

    /// Whether some words are only for looking something up, and nothing of the person's: short, with
    /// no address nor number that could be a code.
    public static func isLight(_ text: String) -> Bool {
        text.count <= 40 && !text.contains("@") && !text.split(whereSeparator: { !$0.isNumber }).contains { $0.count >= 4 }
    }

    /// Whether it's the button that says yes to that question.
    public static func confirms(_ name: String) -> Bool {
        ["confirm", "confirmar", "yes", "si", "ok", "okay", "accept", "aceptar", "continue", "continuar", "de acuerdo"].contains(fold(name))
    }

    private static let asking = [
        "delete": ["delet", "remov", "eras", "discard", "clear", "empty", "elimin", "borrar", "quit", "vaci", "descart"],
        "unsubscribe": ["unsubscri", "baja", "boletin"], "follow": ["follow", "unfollow", "segui"], "leave": ["log", "sign", "sesion"], "save": ["save", "guard", "cambios"],
    ]
    private static let costing = ["pay", "buy", "purchas", "charg", "order", "send", "publish", "transfer", "pag", "compr", "cobr", "pedido", "envi", "public", "cargo", "reembols", "refund", "subscri", "suscri"]

    // MARK: What the person said

    /// They asked for all of something: the yes they give is for all of it.
    public static func wantsAll(_ words: String) -> Bool {
        says(fold(words), ["all", "every", "everything", "empty", "clear", "todo", "todos", "toda", "todas", "entero", "entera", "enteros", "enteras", "vacia", "vaciar", "vaciame", "limpia", "limpiar", "limpiame"])
    }

    /// Whether the person named this site themselves: "entra en github" names github.com.
    public static func names(_ site: String, in words: String) -> Bool {
        guard !site.isEmpty else { return false }
        let said = " " + fold(words) + " "
        if said.contains(" " + fold(site) + " ") { return true }
        // By its name alone only the ones everybody means by it: anyone can own "notas.xyz", and
        // "notas" is a word of any request.
        return known.contains { $0.value.contains(site) && said.contains(" " + $0.key + " ") }
    }

    /// Sites called by their name, and the addresses that are really theirs.
    static let known: [String: Set<String>] = [
        "github": ["github.com"], "wikipedia": ["wikipedia.org", "es.wikipedia.org", "en.wikipedia.org", "es.m.wikipedia.org", "en.m.wikipedia.org"],
        "youtube": ["youtube.com", "m.youtube.com"], "google": ["google.com"], "gmail": ["mail.google.com"], "outlook": ["outlook.live.com", "outlook.office.com"], "reddit": ["reddit.com"],
        "amazon": ["amazon.com", "amazon.es", "amazon.com.mx", "amazon.com.br", "amazon.co.uk", "amazon.de", "amazon.fr", "amazon.it", "amazon.ca", "amazon.co.jp", "amazon.in", "amazon.com.au"],
        "linkedin": ["linkedin.com"], "instagram": ["instagram.com"], "facebook": ["facebook.com", "m.facebook.com"], "twitter": ["x.com", "twitter.com"], "tiktok": ["tiktok.com"], "whatsapp": ["web.whatsapp.com"],
        "netflix": ["netflix.com"], "spotify": ["spotify.com", "open.spotify.com"], "ebay": ["ebay.com", "ebay.es", "cart.ebay.com", "cart.payments.ebay.com"], "walmart": ["walmart.com"], "costco": ["costco.com"],
        "mercadolibre": mercado, "mercado libre": mercado, "aliexpress": ["aliexpress.com", "es.aliexpress.com", "m.aliexpress.com"], "temu": ["temu.com"], "shein": ["shein.com", "us.shein.com", "es.shein.com", "m.shein.com"],
        "airbnb": ["airbnb.com", "airbnb.es"], "duckduckgo": ["duckduckgo.com"], "notion": ["notion.so", "notion.com"],
    ]
    private static let mercado: Set<String> = ["mercadolibre.com", "mercadolibre.com.mx", "mercadolibre.com.ar", "mercadolibre.com.co", "mercadolibre.cl"]

    /// A name as it's read: some shops write "loci&oacute;n" in the names they give their buttons.
    public static func plain(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = "", rest = Substring(text)
        while let at = rest.firstIndex(of: "&") {
            result += rest[..<at]
            rest = rest[at...]
            let body = rest.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "#" }
            let end = rest.index(after: rest.startIndex) ..< rest.endIndex
            let after = rest[end].dropFirst(body.count)
            if after.first == ";", let letter = entity(String(body)) {
                result += letter
                rest = after.dropFirst()
            } else if after.first == "…", !body.isEmpty {
                // Cut in the middle of one.
                rest = after
            } else {
                result += "&"
                rest = rest.dropFirst()
            }
        }
        return result + rest
    }

    private static func entity(_ name: String) -> String? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        if let known = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "iexcl": "¡", "iquest": "¿", "ordf": "ª", "ordm": "º", "deg": "°", "euro": "€", "pound": "£", "copy": "©", "reg": "®", "trade": "™",
                         "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "times": "×", "middot": "·", "bull": "•", "szlig": "ß", "frac12": "½", "frac14": "¼"][name] { return known }
        // "oacute", "Ntilde", "uuml": a letter and its mark.
        guard let letter = name.first, letter.isASCII, letter.isLetter, let mark = ["acute": "\u{301}", "grave": "\u{300}", "circ": "\u{302}", "tilde": "\u{303}", "uml": "\u{308}", "cedil": "\u{327}", "ring": "\u{30A}"][String(name.dropFirst())] else { return nil }
        return (String(letter) + mark).precomposedStringWithCanonicalMapping
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    /// Whether whole words of `text` are any of these.
    static func says(_ text: String, _ words: [String]) -> Bool {
        let padded = " " + text + " "
        return words.contains { padded.contains(" " + $0 + " ") }
    }
}

private extension String {
    /// Without these words, to see what's left.
    func replacing(_ words: [String]) -> String {
        var padded = " " + self + " "
        for word in words { padded = padded.replacingOccurrences(of: " " + word + " ", with: " ") }
        return padded.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - A page, as Jot reads it

/// What a page says and what can be used on it, in the order it's read.
public struct BrowserPage: Codable, Hashable, Sendable {
    public enum Item: Codable, Hashable, Sendable {
        case heading(String)
        case text(String)
        case element(BrowserElement)
    }

    public var url: String
    public var title: String
    public var items: [Item]
    /// Something covers the page: a dialog, a cookie notice.
    public var isCovered: Bool
    /// Where its pictures are, by the numbers they're told with: to show one, its address isn't read
    /// nor written by the model.
    public var pictures: [Int: String] = [:]

    public init(url: String, title: String, items: [Item], isCovered: Bool = false) {
        self.url = url
        self.title = title
        self.items = items
        self.isCovered = isCovered
    }

    public var elements: [BrowserElement] { items.compactMap { if case .element(let element) = $0 { element } else { nil } } }
    public func element(_ ref: Int) -> BrowserElement? { elements.first { $0.ref == ref } }

    /// The line the page's script puts between what covers a page and the page.
    static let behind = "(Behind that:)"
    /// What the dialog over the page says, without its buttons.
    public var cover: String {
        guard isCovered else { return "" }
        return items.prefix { $0 != .text(Self.behind) }.compactMap { item in
            switch item {
            case .heading(let text), .text(let text): text
            case .element: nil
            }
        }.joined(separator: " ")
    }

    /// How much of a page is told at once.
    public static let partLength = 5_000

    /// The page in lines, each thing that can be used with its number in brackets.
    public func lines() -> [String] {
        items.compactMap { item in
            switch item {
            case .heading(let text): return "# " + text
            case .text(let text): return text
            case .element(let element): return element.inline == true ? nil : Self.line(element)
            }
        }
    }

    /// The lines about something, each with the one before and the one after: a long page in little.
    public func lines(about words: String) -> [String] {
        let all = lines(), wanted = BrowserRules.fold(words).split(separator: " ").map(String.init).filter { $0.count > 2 }
        guard !wanted.isEmpty else { return all }
        var kept: Set<Int> = []
        for (index, line) in all.enumerated() where wanted.contains(where: { BrowserRules.fold(line).contains($0) }) {
            kept.formUnion([index - 1, index, index + 1, index + 2].filter(all.indices.contains))
        }
        return kept.sorted().prefix(120).map { all[$0] }
    }

    /// On a page of results, what it answers by itself before any of them: the weather, a conversion, a
    /// definition. Not what's written on its own buttons and links.
    public var answer: String {
        let home = BrowserAddress.site(URL(string: url))
        var said: [String] = []
        for item in items {
            switch item {
            case .element(let element):
                if element.role == .link, let link = URL(string: element.link), BrowserAddress.isPublic(link), !BrowserAddress.site(link).hasSuffix(home) { return Self.whole(said) }
            case .text(let text), .heading(let text): said.append(text)
            }
        }
        // Without any result it's only a page that says something of its own.
        return ""
    }
    private static func whole(_ said: [String]) -> String {
        let text = said.joined(separator: " · ")
        return text.count > 40 && text.contains(where: \.isNumber) ? String(text.prefix(700)) : ""
    }

    /// On a page of results, where each goes, in its order and once: its title, its address and what's
    /// said under it. Not what only leads to the search site itself, its advertisements among it. The
    /// ones it cites on top come without a title.
    public func results(limit: Int = 8) -> [(title: String, url: URL, says: String)] {
        let home = BrowserAddress.site(URL(string: url))
        var found: [(title: String, url: URL, says: String)] = [], at: Int?
        for item in items {
            switch item {
            case .element(let element) where element.role == .link:
                guard let link = URL(string: element.link), BrowserAddress.isPublic(link), !BrowserAddress.site(link).hasSuffix(home) else { continue }
                let same = found.firstIndex { $0.url.host() == link.host() && $0.url.path() == link.path() && $0.url.query() == link.query() }
                // Its address is written over the title, as another link to the same place.
                let isAddress = element.name.isEmpty || element.name.contains("›") || element.name.hasPrefix("http") || !element.name.contains(" ")
                if let same {
                    if !isAddress, found[same].title.isEmpty { found[same].title = element.name }
                    at = same
                } else {
                    guard found.count < limit else { return found }
                    found.append((isAddress ? "" : element.name, link, ""))
                    at = found.count - 1
                }
            // Its title is written twice: as the link it is, and as a heading.
            case .text(let text):
                guard let at, found[at].says.count < 320, text.count > 24 else { continue }
                found[at].says += (found[at].says.isEmpty ? "" : " ") + String(text.prefix(320))
            default: continue
            }
        }
        return found
    }

    static func line(_ element: BrowserElement) -> String {
        let name = (element.name.isEmpty ? "(no name)" : element.name) + (element.picture.map { " (picture \($0))" } ?? "")
        switch element.role {
        case .link: return "[\(element.ref)] link: \(name)"
        case .button: return "[\(element.ref)] button: \(name)"
        case .check: return "[\(element.ref)] \(element.isOn ? "checked" : "unchecked"): \(name)"
        case .choice:
            let options = element.options.prefix(12).joined(separator: " | ")
            return "[\(element.ref)] choice: \(name) = \(element.value.isEmpty ? "nothing" : element.value) (\(options)\(element.options.count > 12 ? " | …" : ""))"
        case .field:
            switch element.secret {
            case .password: return "[\(element.ref)] password field: only sign_in or the person fills it"
            case .card: return "[\(element.ref)] payment field “\(name)”: only the person fills it"
            case .code: return "[\(element.ref)] code field “\(name)”: only the person fills it"
            case nil: return "[\(element.ref)] field: \(name)\(element.value.isEmpty ? "" : " = “\(element.value)”")"
            }
        }
    }

    /// One part of it, and how many there are.
    public func part(_ number: Int) -> (text: String, number: Int, of: Int) {
        var parts: [String] = [], current = ""
        for line in lines() {
            if !current.isEmpty, current.count + line.count > Self.partLength { parts.append(current); current = "" }
            current += current.isEmpty ? line : "\n" + line
        }
        if !current.isEmpty || parts.isEmpty { parts.append(current) }
        let index = min(max(number, 1), parts.count)
        return (String(parts[index - 1].prefix(Self.partLength + 1_500)), index, parts.count)
    }
}

// MARK: - Saved logins

/// A way into a site, as the vault lists it. The password isn't here: it's apart, in the Keychain,
/// and only comes out with the person's face, finger or code.
public struct SavedLogin: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var username: String
    /// The sites it was saved for, and any the person added: only on these is it ever written.
    public var sites: [String]
    public var savedAt: Date
    public var usedAt: Date?

    public init(id: UUID = UUID(), username: String, sites: [String], savedAt: Date = .now, usedAt: Date? = nil) {
        self.id = id
        self.username = username
        self.sites = sites.map(Self.clean).filter { !$0.isEmpty }
        self.savedAt = savedAt
        self.usedAt = usedAt
    }

    public var site: String { sites.first ?? "" }

    /// Only on the very site: one that looks alike, or that hangs from it, isn't it.
    public func opens(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https" || url.scheme == BrowserAddress.sampleScheme, url.port == nil || url.port == 443 else { return false }
        let site = BrowserAddress.site(url)
        return !site.isEmpty && sites.contains(site)
    }

    /// "https://www.GitHub.com/login" is "github.com".
    public static func clean(_ site: String) -> String {
        BrowserAddress.url(site).map(BrowserAddress.site) ?? ""
    }
}
