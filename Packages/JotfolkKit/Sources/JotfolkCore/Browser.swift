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
        return (url.fragment()?.count ?? 0) > 40 || url.path().count > 120 || (url.host()?.count ?? 0) > 60
    }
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
        /// Something that counts outside the app: buying, sending, publishing, deleting, agreeing.
        /// Asked every time, with what it is.
        case each
        /// Only the person does it.
        case person(BrowserElement.Secret)
    }

    /// More words than this written on a page are shown to the person first: a page that has fooled
    /// Jot would ask it for their notes, and that's how they'd go out.
    public static let longest = 160

    /// Whether the page is where one pays or moves money: any button there may be the one.
    public static func isTill(_ url: URL?) -> Bool {
        guard let url else { return false }
        return says(fold(url.path()), ["checkout", "payment", "payments", "pay", "pago", "pagos", "pagar", "billing", "order", "orders", "pedido", "comprar", "compra", "caja", "transfer", "transfers", "transferencia", "transferencias", "bizum", "send money", "wallet", "withdraw"])
    }

    /// What an act on something needs before it's done.
    /// - Parameters:
    ///   - page: where it is.
    ///   - length: how much is written, when it writes.
    public static func need(_ act: Act, on element: BrowserElement, page: URL? = nil, length: Int = 0) -> Need {
        if case .write(let sends) = act {
            if let secret = element.secret { return .person(secret) }
            return length > longest || (sends && (sendsSomething(element) || (isTill(page) && element.form?.isSearch != true))) ? .each : .site
        }
        if act == .press, element.role == .button, isTill(page), !refuses(element.name) { return .each }
        if act == .choose {
            if let secret = element.secret { return .person(secret) }
            return element.role == .check && counts(element.name) ? .each : .site
        }
        if element.role == .field, let secret = element.secret { return .person(secret) }
        let name = element.name
        if counts(name), !refuses(name) { return .each }
        if element.role == .link, !element.sends { return .nothing }
        if element.sends, sendsSomething(element) { return .each }
        return .site
    }

    /// Sending this form tells the site something, rather than looking for something in it.
    private static func sendsSomething(_ element: BrowserElement) -> Bool {
        guard let form = element.form else { return false }
        if form.isSearch { return false }
        return form.hasPassword || form.hasCard || form.fields > 1
    }

    /// Words of what can't be taken back by going to the page before, or that says yes in the
    /// person's name.
    static let counting = [
        "buy", "pay", "purchase", "order", "subscribe", "confirm", "send", "submit", "post", "publish", "tweet", "delete", "remove", "erase",
        "transfer", "withdraw", "deposit", "book", "reserve", "sign up", "register", "create account", "create an account", "accept", "agree", "i agree", "authorize", "authorise", "allow",
        "approve", "grant", "donate", "bid", "sell", "apply", "unsubscribe", "log out", "sign out", "logout", "cancel", "deactivate", "sign", "invite", "share", "comment", "reply", "follow", "like",
        "start trial", "free trial", "place order", "checkout and pay", "save changes", "update password", "change password", "install", "download",
        "comprar", "compra", "pagar", "pedir", "realizar pedido", "confirmar", "confirmo", "enviar", "envia", "publicar", "eliminar", "borrar", "quitar", "transferir", "retirar", "ingresar dinero", "reservar", "suscribirse", "suscribirme", "suscribir",
        "registrarse", "registrarme", "registrar", "crear cuenta", "crear una cuenta", "aceptar", "acepto", "aceptar todo", "de acuerdo", "autorizar", "permitir", "aprobar", "conceder", "donar", "pujar", "vender", "solicitar", "darse de baja", "darme de baja",
        "cerrar sesion", "cancelar", "desactivar", "firmar", "contratar", "invitar", "compartir", "comentar", "responder", "seguir", "me gusta", "prueba gratis", "guardar cambios", "cambiar contrasena", "instalar", "descargar", "finalizar compra", "tramitar pedido",
    ]
    /// Said on what turns something down (cookies, above all) or only leads on: free to press.
    static let refusing = [
        "reject", "decline", "refuse", "deny", "only necessary", "necessary only", "essential only", "no thanks", "not now", "dismiss", "add to cart", "add to basket", "view order", "track order", "sort", "filter",
        "rechazar", "rechazo", "denegar", "solo necesarias", "solo las necesarias", "solo esenciales", "no gracias", "ahora no", "cerrar", "anadir al carrito", "anadir a la cesta", "agregar al carrito", "ver pedido", "seguir comprando", "seguir navegando", "seguir leyendo", "ordenar", "filtrar",
    ]

    public static func counts(_ name: String) -> Bool { says(fold(name), counting) }
    static func refuses(_ name: String) -> Bool {
        let name = fold(name)
        // "Cerrar sesión" isn't "cerrar", and "aceptar o rechazar" says both: what counts wins.
        return says(name, refusing) && !says(name, counting.filter { $0.contains(" ") }) && !says(name.replacing(refusing), counting)
    }

    /// Whether the person named this site themselves: "entra en github" names github.com.
    public static func names(_ site: String, in words: String) -> Bool {
        guard !site.isEmpty else { return false }
        let said = " " + fold(words) + " "
        if said.contains(" " + fold(site) + " ") { return true }
        // By its name alone only the ones everybody means by it: anyone can own "notas.xyz", and
        // "notas" is a word of any request.
        let pieces = site.split(separator: ".").map(String.init)
        guard let name = pieces.first(where: { known[$0] != nil }), known[name]!.contains(site) else { return false }
        return said.contains(" " + name + " ")
    }

    /// Sites called by their name, and the addresses that are really theirs.
    static let known: [String: Set<String>] = [
        "github": ["github.com"], "wikipedia": ["wikipedia.org", "es.wikipedia.org", "en.wikipedia.org", "es.m.wikipedia.org", "en.m.wikipedia.org"],
        "youtube": ["youtube.com", "m.youtube.com"], "amazon": ["amazon.com", "amazon.es", "amazon.com.mx"], "google": ["google.com"], "reddit": ["reddit.com"],
        "linkedin": ["linkedin.com"], "instagram": ["instagram.com"], "facebook": ["facebook.com", "m.facebook.com"], "netflix": ["netflix.com"], "spotify": ["spotify.com", "open.spotify.com"],
        "ebay": ["ebay.com", "ebay.es"], "airbnb": ["airbnb.com", "airbnb.es"], "duckduckgo": ["duckduckgo.com"], "notion": ["notion.so", "notion.com"],
    ]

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

    public init(url: String, title: String, items: [Item], isCovered: Bool = false) {
        self.url = url
        self.title = title
        self.items = items
        self.isCovered = isCovered
    }

    public var elements: [BrowserElement] { items.compactMap { if case .element(let element) = $0 { element } else { nil } } }
    public func element(_ ref: Int) -> BrowserElement? { elements.first { $0.ref == ref } }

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

    static func line(_ element: BrowserElement) -> String {
        let name = element.name.isEmpty ? "(no name)" : element.name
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
