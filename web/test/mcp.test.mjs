// Run with `node test/mcp.test.mjs` from /web.
import worker from '../src/index.js';
import { pageMarkdown, blocksMarkdown, groupTasks, decodePayload, databaseMarkdown, TOOLS } from '../src/mcp.js';
import assert from 'node:assert/strict';

const KEY = 'a'.repeat(64);
const env = { SUPABASE_URL: 'https://x.supabase.co', SUPABASE_KEY: 'sb_publishable_x' };
const b64 = (value) => Buffer.from(JSON.stringify(value)).toString('base64');

const PAGE = {
  page: { id: '10000000-0000-0000-0000-000000000002', title: 'Fisiología', kind: 'document', updatedAt: 1797000000, shared: false },
  path: [{ id: '10000000-0000-0000-0000-000000000001', title: 'Universidad' }],
  blocks: [
    { type: 'heading1', text: 'Tema 3', indent: 0 },
    { type: 'paragraph', text: 'El corazón tiene cuatro cámaras.', indent: 0 },
    { type: 'todo', text: 'Repasar', checked: false, indent: 0, payload: b64({ due: '2026-12-20' }) },
    { type: 'todo', text: 'Leer', checked: true, indent: 1 },
    { type: 'numbered', text: 'Uno', indent: 0 },
    { type: 'numbered', text: 'Dos', indent: 0 },
    { type: 'code', text: 'let x = 1', payload: b64({ lang: 'swift' }) },
    { type: 'table', payload: b64({ table: { rows: [['A', 'B'], ['1', '2|3']], hasHeaderRow: true } }) },
    { type: 'pageLink', payload: b64({ page: '10000000-0000-0000-0000-00000000000A' }) },
    { type: 'divider' },
    { type: 'canvas' },
  ],
  children: [{ id: '10000000-0000-0000-0000-00000000000a', title: 'Anatomía' }],
};

let calls = [];
let gone = false;
globalThis.fetch = async (url, init) => {
  const body = JSON.parse(init.body);
  calls.push({ url, body, headers: init.headers });
  if (gone || body.p_key !== KEY) return new Response(JSON.stringify({ code: '28000', message: 'gone' }), { status: 403 });
  if (url.endsWith('/mcp_search')) return Response.json([{ id: PAGE.page.id, title: 'Fisiología', snippet: 'Tema 3 corazón', kind: 'document' }]);
  if (url.endsWith('/mcp_recent')) return Response.json([{ id: PAGE.page.id, title: '', kind: 'document', updatedAt: 1797000000 }]);
  if (url.endsWith('/mcp_page')) return Response.json(body.p_id === PAGE.page.id ? PAGE : null);
  if (url.endsWith('/mcp_tasks')) return Response.json([
    { id: 't1', text: 'Sin fecha', payload: null, page: 'p1', pageTitle: 'A' },
    { id: 't2', text: 'Vencida', payload: b64({ due: '2026-12-01' }), page: 'p1', pageTitle: 'A' },
    { id: 't3', text: 'Hoy', payload: b64({ due: '2026-12-15' }), page: 'p2', pageTitle: '' },
  ]);
  return new Response('{}', { status: 500 });
};

const post = (body, path = `/mcp/${KEY}`) => worker.fetch(new Request(`https://w.dev${path}`, {
  method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream' }, body: JSON.stringify(body),
}), env);
const call = async (name, args) => (await (await post({ jsonrpc: '2.0', id: 9, method: 'tools/call', params: { name, arguments: args } })).json()).result;

// Handshake
let r = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-03-26', capabilities: {}, clientInfo: { name: 't', version: '1' } } });
let j = await r.json();
assert.equal(r.status, 200);
assert.equal(r.headers.get('access-control-allow-origin'), '*');
assert.equal(j.result.protocolVersion, '2025-03-26');
assert.equal(j.result.serverInfo.name, 'jotfolk');
assert.ok(j.result.capabilities.tools);
assert.match(j.result.instructions, /read-only/);
r = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '1999-01-01' } });
assert.equal((await r.json()).result.protocolVersion, '2025-06-18');
r = await post({ jsonrpc: '2.0', method: 'notifications/initialized' });
assert.equal(r.status, 202);
r = await post({ jsonrpc: '2.0', id: 2, method: 'ping' });
assert.deepEqual((await r.json()).result, {});

// Tools
r = await post({ jsonrpc: '2.0', id: 3, method: 'tools/list' });
j = await r.json();
assert.deepEqual(j.result.tools.map((t) => t.name), ['search', 'fetch', 'recent_pages', 'open_tasks']);
assert.ok(TOOLS.every((t) => t.annotations.readOnlyHint && t.inputSchema.type === 'object'));

let result = await call('search', { query: 'fisiología' });
let parsed = JSON.parse(result.content[0].text);
assert.equal(parsed.results[0].url, 'jotfolk://page/10000000-0000-0000-0000-000000000002');
assert.equal(parsed.results[0].text, 'Tema 3 corazón');
assert.equal(calls.at(-1).headers.apikey, 'sb_publishable_x');
assert.equal((await call('search', { query: '  ' })).isError, true);

result = await call('fetch', { id: PAGE.page.id.toUpperCase() });
parsed = JSON.parse(result.content[0].text);
assert.equal(parsed.title, 'Fisiología');
assert.equal(parsed.metadata.path, 'Universidad');
assert.match(parsed.text, /^# Fisiología\n\n_In: Universidad · Edited 2026-12-11_/);
assert.equal((await call('fetch', { id: 'drop table' })).isError, true);
calls = [];
assert.equal((await call('fetch', { id: 'drop table' })).isError, true);
assert.equal(calls.length, 0, 'bad ids never reach Supabase');
assert.match((await call('fetch', { id: '10000000-0000-0000-0000-0000000000ff' })).content[0].text, /no page/);

result = await call('recent_pages', { limit: 500 });
assert.equal(calls.at(-1).body.p_limit, 50);
assert.match(result.content[0].text, /- Untitled \(document, edited 2026-12-11\)/);

result = await call('open_tasks', { today: '2026-12-15' });
assert.match(result.content[0].text, /## Overdue\n- \[ \] Vencida \(due 2026-12-01\) — in “A”/);
assert.match(result.content[0].text, /## Today\n- \[ \] Hoy \(due 2026-12-15\) — in “Untitled”/);
assert.match(result.content[0].text, /## No due day\n- \[ \] Sin fecha/);
assert.equal((await call('nope', {})).isError, true);

// Markdown
const md = pageMarkdown(PAGE);
assert.match(md, /## Tema 3/);
assert.match(md, /- \[ \] Repasar \(due 2026-12-20\)\n  - \[x\] Leer/);
assert.match(md, /1\. Uno\n2\. Dos/);
assert.match(md, /```swift\nlet x = 1\n```/);
assert.match(md, /\| A \| B \|\n\| --- \| --- \|\n\| 1 \| 2\\\|3 \|/);
assert.match(md, /→ \[Anatomía\]\(jotfolk:\/\/page\/10000000-0000-0000-0000-00000000000a\)/);
assert.match(md, /\[Drawing\]/);
assert.match(md, /## Subpages\n- \[Anatomía\]/);
assert.equal(blocksMarkdown([{ type: 'paragraph', text: '  ' }]), '');
assert.deepEqual(decodePayload('%%%'), {});
assert.deepEqual(decodePayload(null), {});

const props = [
  { id: 'p1', name: 'Estado', type: 'status', config: b64({ options: [{ id: 'o1', name: 'Hecho' }] }) },
  { id: 'p2', name: 'Fecha', type: 'date' },
  { id: 'p3', name: 'Total', type: 'formula' },
  { id: 'p4', name: 'Listo', type: 'checkbox' },
];
const table = databaseMarkdown(props, [{ id: 'r1', title: 'Final', values: [
  { property: 'P1', options: ['o1'] }, { property: 'p2', date: 1797000000, dateEnd: 1797086400 }, { property: 'p4', bool: true },
] }]);
assert.equal(table, '| Name | Estado | Fecha | Listo |\n| --- | --- | --- | --- |\n| Final | Hecho | 2026-12-11 → 2026-12-12 | Yes |');
assert.equal(databaseMarkdown(props, []), '_No rows yet._');

const groups = groupTasks([{ id: 'x', text: 'Semana', payload: b64({ due: '2026-12-22' }), page: 'p', pageTitle: 'P' },
                           { id: 'y', text: 'Luego', payload: b64({ due: '2026-12-23' }), page: 'p', pageTitle: 'P' }], '2026-12-15');
assert.equal(groups.week[0].text, 'Semana');
assert.equal(groups.later[0].text, 'Luego');

// Batches, bad input, methods
r = await post([{ jsonrpc: '2.0', id: 1, method: 'ping' }, { jsonrpc: '2.0', method: 'notifications/x' }, { jsonrpc: '2.0', id: 2, method: 'nope' }]);
j = await r.json();
assert.equal(j.length, 2);
assert.equal(j[1].error.code, -32601);
r = await worker.fetch(new Request(`https://w.dev/mcp/${KEY}`, { method: 'POST', body: '{nope' }), env);
assert.equal(r.status, 400);
assert.equal((await r.json()).error.code, -32700);
r = await worker.fetch(new Request(`https://w.dev/mcp/${KEY}`, { method: 'GET' }), env);
assert.equal(r.status, 405);
r = await worker.fetch(new Request(`https://w.dev/mcp/${KEY}`, { method: 'OPTIONS' }), env);
assert.equal(r.status, 204);
assert.match(r.headers.get('access-control-allow-headers'), /Mcp-Protocol-Version/);
calls = [];
r = await post({ jsonrpc: '2.0', id: 1, method: 'ping' }, '/mcp/short');
assert.equal(r.status, 404);
assert.equal(calls.length, 0);

// A revoked link says so as the app connects, and on any tool.
gone = true;
r = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: {} });
assert.equal(r.status, 404);
assert.match((await r.json()).error.message, /doesn’t open Jotfolk anymore/);
result = await call('search', { query: 'x' });
assert.equal(result.isError, true);
assert.match(result.content[0].text, /Connect AI/);

console.log('MCP OK');
