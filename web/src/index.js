// Jotfolk on the web: shows pages people published from the app.
//
// The app keeps each published page as a piece of HTML in Supabase Storage (public bucket
// `published`, `<slug>.html`). This Worker reads it and serves it in a page of its own, with
// a policy that lets nothing run: no scripts, no frames, no forms. See
// supabase/migrations/20261218120000_publishing.sql.

const SLUG = /^\/p\/([0-9a-f]{20})\/?$/;

const WORDS = {
  es: {
    lang: 'es',
    gone: 'Esta página ya no está publicada',
    goneNote: 'Quizá su autor la retiró, o el enlace no está completo.',
    updated: 'Actualizada el',
    madeWith: 'Publicada con Jotfolk',
    unavailable: 'No se pudo abrir la página. Inténtalo de nuevo en un momento.',
  },
  en: {
    lang: 'en',
    gone: 'This page isn’t published',
    goneNote: 'Its author may have taken it down, or the link isn’t complete.',
    updated: 'Updated',
    madeWith: 'Published with Jotfolk',
    unavailable: 'The page couldn’t be opened. Try again in a moment.',
  },
};

export default {
  async fetch(request, env) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
    }
    const url = new URL(request.url);
    const words = language(request.headers.get('Accept-Language'));
    if (url.pathname === '/robots.txt') {
      return new Response('User-agent: *\nDisallow: /\n', { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
    }
    const match = url.pathname.match(SLUG);
    if (!match) return page(words, null, message(words.gone, words.goneNote), 404);

    let stored;
    try {
      stored = await fetch(`${env.SUPABASE_URL}/storage/v1/object/public/published/${match[1]}.html`, {
        cf: { cacheTtl: 30, cacheEverything: true },
      });
    } catch {
      return page(words, null, message(words.unavailable, ''), 503);
    }
    if (stored.status === 400 || stored.status === 404) {
      return page(words, null, message(words.gone, words.goneNote), 404);
    }
    if (!stored.ok) return page(words, null, message(words.unavailable, ''), 503);

    const body = clean(await stored.text());
    const title = titleOf(body);
    const modified = stored.headers.get('Last-Modified');
    const footer = `<footer>${modified ? `${words.updated} ${day(modified, words.lang)} · ` : ''}${words.madeWith}</footer>`;
    return page(words, title, `<article>${body}</article>${footer}`, 200);
  },
};

/// Spanish for anyone whose browser asks for it first, English otherwise.
export function language(header) {
  const first = (header || '').split(',')[0].trim().toLowerCase();
  return first.startsWith('es') ? WORDS.es : WORDS.en;
}

/// Takes out what has no place in a page to read (the policy blocks it anyway).
export function clean(html) {
  return html
    .replace(/<\s*(script|style|iframe|object|embed|form|template|noscript)\b[\s\S]*?<\s*\/\s*\1\s*>/gi, '')
    .replace(/<\s*\/?\s*(script|style|iframe|object|embed|form|template|noscript|meta|base|link|html|head|body)\b[^>]*>/gi, '');
}

/// The page's title, from its heading (already escaped by the app).
export function titleOf(html) {
  const found = html.match(/<h1 class="title">([^<]*)<\/h1>/);
  return found ? found[1].trim() : 'Jotfolk';
}

export function day(httpDate, lang) {
  const date = new Date(httpDate);
  if (Number.isNaN(date.getTime())) return '';
  return date.toLocaleDateString(lang === 'es' ? 'es-ES' : 'en-US', { day: 'numeric', month: 'long', year: 'numeric' });
}

function message(title, note) {
  return `<main class="gone"><h1>${title}</h1>${note ? `<p>${note}</p>` : ''}</main>`;
}

function page(words, title, content, status) {
  const html = `<!DOCTYPE html>
<html lang="${words.lang}"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${title ?? 'Jotfolk'}</title>
<style>${STYLE}</style>
</head><body>${content}</body></html>`;
  return new Response(html, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': status === 200 ? 'public, max-age=30' : 'no-store',
      'Content-Security-Policy':
        "default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; " +
        'sandbox allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation',
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
      'X-Robots-Tag': 'noindex',
    },
  });
}

// Calm paper, the page's own colours. Light only: handwriting and equations are drawn dark on light.
const STYLE = `
:root { color-scheme: light; }
* { box-sizing: border-box; }
html { background: #FAF9F6; -webkit-text-size-adjust: 100%; }
body { margin: 0; padding: 56px 24px 72px; font: 17px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", "Helvetica Neue", sans-serif; color: #1C1B19; }
article, footer, main { max-width: 680px; margin: 0 auto; }
h1.title { font-size: 34px; line-height: 1.2; letter-spacing: -0.02em; margin: 0 0 28px; }
h2 { font-size: 25px; line-height: 1.3; margin: 36px 0 8px; } h3 { font-size: 20px; margin: 28px 0 6px; } h4 { font-size: 17px; margin: 22px 0 4px; }
p { margin: 0 0 12px; } p.item { margin: 0 0 6px; padding-left: 26px; text-indent: -26px; }
.marker { color: #7A766E; display: inline-block; min-width: 26px; text-indent: 0; }
.due, .note, .link, .toc { color: #7A766E; } .due { font-size: 14px; }
blockquote { border-left: 2px solid #3A3936; margin: 12px 0; padding-left: 16px; }
.callout { background: #F1EFEA; border-radius: 12px; padding: 14px 16px; margin: 12px 0; }
pre { background: #F1EFEA; border-radius: 12px; padding: 14px 16px; font: 14px/1.5 ui-monospace, Menlo, monospace; white-space: pre-wrap; overflow-wrap: anywhere; }
hr { border: none; border-top: 1px solid #E4E1D9; margin: 28px 0; }
table { border-collapse: collapse; margin: 12px 0 20px; display: block; overflow-x: auto; max-width: 100%; font-size: 15px; }
td, th { border: 1px solid #E4E1D9; padding: 6px 10px; text-align: left; vertical-align: top; } th { background: #F1EFEA; font-weight: 600; }
img { max-width: 100%; height: auto; border-radius: 10px; }
.equation { text-align: center; margin: 16px 0; } .equation img { border-radius: 0; }
mark { background: #F6E36B; }
.bookmark { border: 1px solid #E4E1D9; border-radius: 12px; padding: 12px 14px; margin: 12px 0; overflow-wrap: anywhere; }
.bookmark a { color: #1C1B19; font-weight: 600; text-decoration: none; }
a { color: #1C1B19; text-underline-offset: 2px; }
footer { margin-top: 56px; padding-top: 16px; border-top: 1px solid #E4E1D9; color: #7A766E; font-size: 13px; }
main.gone { padding-top: 18vh; text-align: center; } main.gone h1 { font-size: 24px; margin: 0 0 8px; } main.gone p { color: #7A766E; }
@media (max-width: 520px) { body { padding: 32px 20px 56px; font-size: 16px; } h1.title { font-size: 28px; } }
@media print { html { background: none; } body { padding: 0; } footer { display: none; } }
`;
