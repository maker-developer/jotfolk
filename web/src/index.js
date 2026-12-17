// Jotfolk on the web: shows pages people published from the app, forms anyone can answer
// (/f/<slug>, see supabase/migrations/20261220120000_public_forms.sql), and the MCP server
// other AI apps read a person's pages through (/mcp/<key>, see mcp.js).
//
// The app keeps each published page as a piece of HTML in Supabase Storage (public bucket
// `published`, `<slug>.html`). This Worker reads it and serves it in a page of its own, with
// a policy that lets nothing run: no scripts, no frames, no forms. See
// supabase/migrations/20261218120000_publishing.sql.

import { handleMCP, KEY_PATH } from './mcp.js';

const SLUG = /^\/p\/([0-9a-f]{20})\/?$/;
const FORM = /^\/f\/([0-9a-f]{20})\/?$/;

const WORDS = {
  es: {
    lang: 'es',
    gone: 'Esta página ya no está publicada',
    goneNote: 'Quizá su autor la retiró, o el enlace no está completo.',
    updated: 'Actualizada el',
    madeWith: 'Publicada con Jotfolk',
    unavailable: 'No se pudo abrir la página. Inténtalo de nuevo en un momento.',
    name: 'Nombre',
    send: 'Enviar',
    required: 'Obligatoria',
    missing: 'Responde las preguntas marcadas.',
    answer: 'Responde esta pregunta.',
    number: 'Escribe un número.',
    link: 'Escribe un enlace completo.',
    thanks: '¡Gracias!',
    thanksNote: 'Tu respuesta se envió.',
    another: 'Enviar otra respuesta',
    formGone: 'Este formulario ya no acepta respuestas',
    formGoneNote: 'Quizá su autor lo cerró, o el enlace no está completo.',
    busy: 'El formulario está recibiendo muchas respuestas. Inténtalo de nuevo en un momento.',
    formMadeWith: 'Formulario hecho con Jotfolk',
  },
  en: {
    lang: 'en',
    gone: 'This page isn’t published',
    goneNote: 'Its author may have taken it down, or the link isn’t complete.',
    updated: 'Updated',
    madeWith: 'Published with Jotfolk',
    unavailable: 'The page couldn’t be opened. Try again in a moment.',
    name: 'Name',
    send: 'Send',
    required: 'Required',
    missing: 'Answer the questions marked.',
    answer: 'Answer this question.',
    number: 'Write a number.',
    link: 'Write a full link.',
    thanks: 'Thank you!',
    thanksNote: 'Your answer was sent.',
    another: 'Send another answer',
    formGone: 'This form isn’t taking answers',
    formGoneNote: 'Its author may have closed it, or the link isn’t complete.',
    busy: 'This form is getting a lot of answers. Try again in a moment.',
    formMadeWith: 'Form made with Jotfolk',
  },
};

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const words = language(request.headers.get('Accept-Language'));
    // Other AI apps reading a person's pages through their private link (see mcp.js).
    const mcp = url.pathname.match(KEY_PATH);
    if (mcp) return handleMCP(request, env, mcp[1]);
    // An AI app given the site's address instead of the private link posts to the root: tell it
    // what to use rather than a bare 405, so the person sees why the connector doesn't work.
    const postedToRoot = request.method === 'POST' && url.pathname === '/';
    if (postedToRoot || url.pathname === '/mcp' || url.pathname.startsWith('/mcp/')) {
      return Response.json({ jsonrpc: '2.0', id: null, error: { code: -32001, message: 'This isn’t a Jotfolk link. Make one in Jotfolk → Account → Connect AI.' } }, { status: 404 });
    }
    const form = url.pathname.match(FORM);
    if (form) return answerForm(request, env, form[1], words);
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
    }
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

// MARK: Forms

/// A form: its questions (GET), or an answer to keep (POST).
async function answerForm(request, env, slug, words) {
  if (!['GET', 'HEAD', 'POST'].includes(request.method)) {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD, POST' } });
  }
  let spec;
  try {
    spec = await rpc(env, 'form_get', { p_slug: slug });
  } catch {
    return page(words, null, message(words.unavailable, ''), 503, true);
  }
  if (!spec || typeof spec !== 'object' || !Array.isArray(spec.questions)) {
    return page(words, null, message(words.formGone, words.formGoneNote), 404, true);
  }
  const questions = spec.questions.filter((q) => q && typeof q.id === 'string' && typeof q.type === 'string');
  if (request.method !== 'POST') {
    return page(words, spec.title, formHTML(words, spec, questions, {}, {}, ''), 200, true);
  }

  const length = Number(request.headers.get('Content-Length') || 0);
  if (length > 65536) return page(words, null, message(words.unavailable, ''), 413, true);
  let data;
  try {
    data = await request.formData();
  } catch {
    return page(words, spec.title, formHTML(words, spec, questions, {}, {}, ''), 400, true);
  }
  // A field people never see: only robots fill it in. They're thanked, and nothing is kept.
  if ((data.get('website') || '').toString().trim() !== '') {
    return page(words, spec.title, thanksHTML(words, spec, slug), 200, true);
  }
  const { answers, errors, values } = readAnswers(questions, data, words);
  if (Object.keys(errors).length > 0) {
    return page(words, spec.title, formHTML(words, spec, questions, values, errors, words.missing), 422, true);
  }
  try {
    await rpc(env, 'form_submit', { p_slug: slug, p_answers: answers });
  } catch (error) {
    const note = error.status === 404 || error.code === 'P0002' ? null : words.busy;
    if (!note) return page(words, null, message(words.formGone, words.formGoneNote), 404, true);
    return page(words, spec.title, formHTML(words, spec, questions, values, {}, note), 503, true);
  }
  return page(words, spec.title, thanksHTML(words, spec, slug), 200, true);
}

async function rpc(env, name, body) {
  const response = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { apikey: env.SUPABASE_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const text = await response.text();
  if (!response.ok) {
    let code = '';
    try { code = JSON.parse(text).code || ''; } catch {}
    const error = new Error(`rpc ${name} ${response.status}`);
    error.status = response.status;
    error.code = code;
    throw error;
  }
  return text ? JSON.parse(text) : null;
}

/// The answers as the server keeps them, what was typed (to show again), and what's wrong.
export function readAnswers(questions, data, words) {
  const answers = {};
  const errors = {};
  const values = {};
  for (const q of questions) {
    const raw = (data.get(q.id) || '').toString();
    const text = raw.trim().slice(0, 5000);
    const options = Array.isArray(q.options) ? q.options.map((o) => o.id) : [];
    let empty = true;
    switch (q.type) {
      case 'choices': {
        const picked = data.getAll(q.id).map(String).filter((id) => options.includes(id));
        values[q.id] = picked;
        if (picked.length) { answers[q.id] = picked; empty = false; }
        break;
      }
      case 'choice':
        values[q.id] = text;
        if (options.includes(text)) { answers[q.id] = text; empty = false; }
        break;
      case 'checkbox':
        values[q.id] = raw === 'on';
        if (raw === 'on') { answers[q.id] = true; empty = false; }
        break;
      case 'number': {
        values[q.id] = text;
        if (text) {
          const number = parseNumber(text);
          if (number === null) errors[q.id] = words.number;
          else { answers[q.id] = number; empty = false; }
        }
        break;
      }
      case 'date':
        values[q.id] = text;
        if (/^\d{4}-\d{2}-\d{2}$/.test(text)) { answers[q.id] = text; empty = false; }
        break;
      case 'link':
        values[q.id] = text;
        if (text) {
          if (/^\S+\.\S+$/.test(text)) { answers[q.id] = text.slice(0, 2000); empty = false; }
          else errors[q.id] = words.link;
        }
        break;
      default:
        values[q.id] = raw.slice(0, 5000);
        if (text) { answers[q.id] = text; empty = false; }
    }
    if (empty && q.required && !errors[q.id]) errors[q.id] = words.answer;
  }
  return { answers, errors, values };
}

export function parseNumber(text) {
  const compact = text.replace(/[\s\u00A0]/g, '');
  let value = Number(compact);
  if (compact && Number.isFinite(value)) return value;
  if ((compact.match(/,/g) || []).length === 1 && !compact.includes('.')) {
    value = Number(compact.replace(',', '.'));
    if (Number.isFinite(value)) return value;
  }
  return null;
}

export function escape(text) {
  return String(text ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

function formHTML(words, spec, questions, values, errors, note) {
  const fields = questions.map((q) => {
    const id = escape(q.id);
    const name = escape(q.id === 'title' && !q.name ? words.name : q.name);
    const mark = q.required ? ` <span class="req" title="${words.required}">*</span>` : '';
    const error = errors[q.id] ? `<p class="error">${escape(errors[q.id])}</p>` : '';
    const value = values[q.id];
    const options = Array.isArray(q.options) ? q.options : [];
    let control;
    switch (q.type) {
      case 'choice':
      case 'choices': {
        const type = q.type === 'choice' ? 'radio' : 'checkbox';
        const chosen = Array.isArray(value) ? value : [value];
        control = `<div class="chips">${options.map((o) => `<label class="chip"><input type="${type}" name="${id}" value="${escape(o.id)}"${chosen.includes(o.id) ? ' checked' : ''}><span>${escape(o.name)}</span></label>`).join('')}</div>`;
        break;
      }
      case 'checkbox':
        return `<div class="q${errors[q.id] ? ' bad' : ''}"><label class="check"><input type="checkbox" name="${id}"${value ? ' checked' : ''}><span>${name}${mark}</span></label>${error}</div>`;
      case 'number':
        control = `<input type="text" inputmode="decimal" name="${id}" id="${id}" value="${escape(value)}">`;
        break;
      case 'date':
        control = `<input type="date" name="${id}" id="${id}" value="${escape(value)}">`;
        break;
      case 'link':
        control = `<input type="url" inputmode="url" name="${id}" id="${id}" value="${escape(value)}" placeholder="https://">`;
        break;
      default:
        control = q.id === 'title'
          ? `<input type="text" name="${id}" id="${id}" value="${escape(value)}" maxlength="300" autocomplete="name">`
          : `<textarea name="${id}" id="${id}" rows="3" maxlength="5000">${escape(value)}</textarea>`;
    }
    return `<div class="q${errors[q.id] ? ' bad' : ''}"><label class="label" for="${id}">${name}${mark}</label>${control}${error}</div>`;
  }).join('');
  const description = spec.description ? `<p class="lead">${escape(spec.description)}</p>` : '';
  return `<main class="form"><h1 class="title">${escape(spec.title || 'Jotfolk')}</h1>${description}
<form method="post" accept-charset="utf-8">${note ? `<p class="note bad">${escape(note)}</p>` : ''}${fields}
<div class="trap" aria-hidden="true"><label>Website <input type="text" name="website" tabindex="-1" autocomplete="off"></label></div>
<button type="submit">${words.send}</button></form></main><footer>${words.formMadeWith}</footer>`;
}

function thanksHTML(words, spec, slug) {
  return `<main class="gone"><h1>${words.thanks}</h1><p>${words.thanksNote}</p><p><a href="/f/${slug}">${words.another}</a></p></main>`;
}

function page(words, title, content, status, isForm = false) {
  const html = `<!DOCTYPE html>
<html lang="${words.lang}"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${isForm ? escape(title || 'Jotfolk') : title ?? 'Jotfolk'}</title>
<style>${STYLE}</style>
</head><body>${content}</body></html>`;
  return new Response(html, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': status === 200 && !isForm ? 'public, max-age=30' : 'no-store',
      // Forms may only send to themselves; nothing runs on any page.
      'Content-Security-Policy':
        `default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action ${isForm ? "'self'" : "'none'"}; frame-ancestors 'none'; ` +
        `sandbox ${isForm ? 'allow-forms allow-same-origin ' : ''}allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation`,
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
main.form .lead { color: #4A4740; margin: -12px 0 28px; }
.q { margin: 0 0 22px; } .label { display: block; font-weight: 600; margin: 0 0 8px; } .req { color: #7A766E; } .bad .req { color: #B93A45; }
input[type=text], input[type=url], input[type=date], textarea { width: 100%; font: inherit; color: inherit; background: #fff; border: 1px solid #E4E1D9; border-radius: 10px; padding: 10px 12px; }
input:focus, textarea:focus { outline: 2px solid #2962CD; outline-offset: 1px; border-color: transparent; }
.bad input, .bad textarea { border-color: #B93A45; }
.chips { display: flex; flex-wrap: wrap; gap: 8px; }
.chip input { position: absolute; opacity: 0; } .chip span { display: inline-block; padding: 7px 14px; border: 1px solid #E4E1D9; border-radius: 999px; background: #fff; cursor: pointer; }
.chip input:checked + span { background: #2962CD; border-color: #2962CD; color: #fff; font-weight: 600; } .chip input:focus-visible + span { outline: 2px solid #2962CD; outline-offset: 2px; }
.check { display: flex; gap: 10px; align-items: flex-start; font-weight: 600; cursor: pointer; } .check input { width: 20px; height: 20px; margin-top: 3px; accent-color: #2962CD; }
.error, .note.bad { color: #B93A45; font-size: 14px; margin: 6px 0 0; } .note.bad { margin: 0 0 20px; }
button { width: 100%; font: inherit; font-weight: 600; color: #fff; background: #2962CD; border: none; border-radius: 12px; padding: 13px 16px; cursor: pointer; margin-top: 8px; }
.trap { position: absolute; left: -10000px; width: 1px; height: 1px; overflow: hidden; }
@media (max-width: 520px) { body { padding: 32px 20px 56px; font-size: 16px; } h1.title { font-size: 28px; } }
@media print { html { background: none; } body { padding: 0; } footer { display: none; } }
`;
