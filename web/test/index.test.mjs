// Run with `node test/index.test.mjs` from /web.
import worker, { clean, titleOf, language, day, readAnswers, parseNumber, escape } from '../src/index.js';
import assert from 'node:assert/strict';
const env = { SUPABASE_URL: 'https://x.supabase.co' };
let calls = [];
globalThis.fetch = async (url) => {
  calls.push(url);
  if (url.includes('aaaaaaaaaaaaaaaaaaaa')) return new Response('<h1 class="title">Fisio &amp; notas</h1>\n<p>Hola<script>alert(1)</script></p><meta http-equiv="refresh" content="0;url=https://evil">', { headers: { 'Last-Modified': 'Mon, 14 Dec 2026 10:00:00 GMT' } });
  return new Response('{"error":"not_found"}', { status: 400 });
};
const get = (p, lang='es-ES,es;q=0.9') => worker.fetch(new Request('https://w.dev' + p, { headers: { 'Accept-Language': lang } }), env);
let r = await get('/p/aaaaaaaaaaaaaaaaaaaa');
let t = await r.text();
assert.equal(r.status, 200);
assert.match(r.headers.get('content-security-policy'), /default-src 'none'/);
assert.match(t, /<title>Fisio &amp; notas<\/title>/);
assert.ok(!t.includes('<script'), 'no script');
assert.ok(!t.includes('http-equiv'), 'no meta refresh');
assert.match(t, /Actualizada el 14 de diciembre de 2026 · Publicada con Jotfolk/);
r = await get('/p/bbbbbbbbbbbbbbbbbbbb', 'en-US'); t = await r.text();
assert.equal(r.status, 404); assert.match(t, /isn’t published/);
calls = [];
r = await get('/p/../../secret'); assert.equal(r.status, 404); assert.equal(calls.length, 0);
r = await get('/p/AAAAAAAAAAAAAAAAAAAA'); assert.equal(r.status, 404); assert.equal(calls.length, 0);
r = await worker.fetch(new Request('https://w.dev/p/aaaaaaaaaaaaaaaaaaaa', { method: 'POST', body: 'x' }), env); assert.equal(r.status, 405);
// An AI app given the site's address instead of the private link hears what to use.
r = await worker.fetch(new Request('https://w.dev/', { method: 'POST', body: '{"jsonrpc":"2.0","id":1,"method":"initialize"}' }), env);
assert.equal(r.status, 404); assert.match((await r.json()).error.message, /Connect AI/);
assert.equal(clean('<SCRIPT >x</script >ok<iframe src=x></iframe><base href=x>'), 'ok');
assert.equal(titleOf('<p>x</p>'), 'Jotfolk');
assert.equal(language('en').lang, 'en');
assert.equal(day('nope', 'es'), '');

// Forms
const spec = { v: 1, title: 'Pedir <días>', description: 'Para el equipo', questions: [
  { id: 'title', name: '', type: 'text', required: true },
  { id: 'A1', name: 'Desde', type: 'date', required: true },
  { id: 'B2', name: 'Motivo', type: 'choice', required: false, options: [{ id: 'o1', name: 'Vacaciones' }, { id: 'o2', name: 'Médico' }] },
  { id: 'C3', name: 'Horas', type: 'number', required: false },
  { id: 'D4', name: 'Avisé', type: 'checkbox', required: false },
] };
const fenv = { SUPABASE_URL: 'https://x.supabase.co', SUPABASE_KEY: 'sb_publishable_x' };
let sent = [];
globalThis.fetch = async (url, init) => {
  const body = JSON.parse(init.body);
  sent.push({ url, body, key: init.headers.apikey });
  if (url.endsWith('/rpc/form_get')) return new Response(body.p_slug === 'cccccccccccccccccccc' ? JSON.stringify(spec) : 'null');
  if (url.endsWith('/rpc/form_submit')) return new Response(null, { status: 204 });
  return new Response('', { status: 500 });
};
const F = 'https://w.dev/f/cccccccccccccccccccc';
r = await worker.fetch(new Request(F, { headers: { 'Accept-Language': 'es' } }), fenv); t = await r.text();
assert.equal(r.status, 200);
assert.match(r.headers.get('content-security-policy'), /form-action 'self'/);
assert.match(r.headers.get('content-security-policy'), /sandbox allow-forms/);
assert.ok(!r.headers.get('content-security-policy').includes('script-src'), 'no scripts');
assert.equal(r.headers.get('cache-control'), 'no-store');
assert.match(t, /<title>Pedir &lt;días&gt;<\/title>/);
assert.match(t, /Nombre <span class="req"/);
assert.match(t, /name="website"/);
assert.equal(sent[0].key, 'sb_publishable_x');
r = await worker.fetch(new Request('https://w.dev/f/dddddddddddddddddddd'), fenv);
assert.equal(r.status, 404); assert.match(await r.text(), /isn’t taking answers/);
const post = (fields) => { const d = new FormData(); for (const [k, v] of fields) d.append(k, v); return worker.fetch(new Request(F, { method: 'POST', body: d, headers: { 'Accept-Language': 'es' } }), fenv); };
sent = [];
r = await post([['title', ''], ['A1', '2026-12-20']]); t = await r.text();
assert.equal(r.status, 422); assert.match(t, /Responde esta pregunta/); assert.match(t, /value="2026-12-20"/);
assert.ok(!sent.some((c) => c.url.endsWith('form_submit')));
sent = [];
r = await post([['title', ' Lucía '], ['A1', '2026-12-20'], ['B2', 'o2'], ['C3', '1,5'], ['D4', 'on']]); t = await r.text();
assert.equal(r.status, 200); assert.match(t, /¡Gracias!/);
const sub = sent.find((c) => c.url.endsWith('form_submit'));
assert.deepEqual(sub.body, { p_slug: 'cccccccccccccccccccc', p_answers: { title: 'Lucía', A1: '2026-12-20', B2: 'o2', C3: 1.5, D4: true } });
sent = [];
r = await post([['title', 'Bot'], ['A1', '2026-12-20'], ['website', 'spam.example']]);
assert.equal(r.status, 200); assert.ok(!sent.some((c) => c.url.endsWith('form_submit')), 'honeypot keeps nothing');
r = await worker.fetch(new Request(F, { method: 'PUT' }), fenv); assert.equal(r.status, 405);
const w = language('es');
const fd = new FormData(); fd.append('C3', 'doce'); fd.append('B2', 'nope');
const read = readAnswers(spec.questions.slice(2, 4), fd, w);
assert.equal(read.errors.C3, w.number); assert.equal(read.answers.B2, undefined);
assert.equal(parseNumber('1 200'), 1200); assert.equal(parseNumber('1,5'), 1.5); assert.equal(parseNumber('x'), null);
assert.equal(escape('<a href="x">'), '&lt;a href=&quot;x&quot;&gt;');
console.log('worker tests ok');
