#if DEBUG
/// Pages of each kind, to see how they sit on the whole screen: `-project web -webKind <name> -webPreview`.
enum WebSamples {
    private static let head = "<!doctype html><html lang=es><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'><title>Muestra</title><style>*{box-sizing:border-box}body{margin:0;font:17px -apple-system,sans-serif}"

    static let pages = [
        // As tall as the screen, everything in the middle, a gradient on the body.
        "app": head + "body{min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:24px;background:linear-gradient(135deg,#4f46e5,#7e36e0 50%,#ec4d8b);color:#fff}b{font-size:90px;font-weight:200}</style></head><body><h1>Mi primer app Swift</h1><b>0</b><p>Pulsa + para empezar</p></body></html>",
        // A title at the very top and a lot to read.
        "article": head + "body{padding:0 20px 20px;background:#fffdf7;color:#222;line-height:1.6}h1{margin:16px 0}</style></head><body><h1>La luz de la mañana</h1>" + String(repeating: "<p>Al amanecer la luz entra baja y larga, y las sombras dibujan lo que a mediodía no se ve. Vale la pena madrugar para mirarla un rato.</p>", count: 14) + "<p><b>Fin.</b></p></body></html>",
        // Its own bars, fixed at the top and at the foot.
        "tabs": head + "body{background:#f3f4f8;padding:64px 16px 80px}header,footer{position:fixed;left:0;right:0;background:#0f766e;color:#fff;padding:14px 16px;font-weight:600;display:flex;justify-content:space-between}header{top:0}footer{bottom:0}div{background:#fff;border-radius:14px;padding:18px;margin:12px 0}</style></head><body><header><span>\u{2630} Tienda</span><span>Carrito</span></header>" + String(repeating: "<div>Producto con su precio</div>", count: 16) + "<footer><span>Inicio</span><span>Buscar</span><span>Cuenta</span></footer></body></html>",
        // Dark, with a title near the top.
        "dark": head + "body{min-height:100vh;background:#0b0d14;color:#e8eaf2;padding:18px}button{border:0;border-radius:12px;padding:12px 18px}</style></head><body><h2>Panel</h2><p>Todo en orden.</p><button onclick='nada.hacer()'>Probar</button><script>console.error('Falta la clave')</script></body></html>",
    ]
}
#endif
