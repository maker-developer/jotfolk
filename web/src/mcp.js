// Jotfolk as an MCP server (Model Context Protocol), so other AI apps (Claude, ChatGPT, …) can
// read a person's pages. https://modelcontextprotocol.io
//
// Each person makes a private link in the app (Account → Connect AI): /mcp/<key>. The key is
// the only credential: the Worker passes it to read functions in Supabase that answer only what
// its owner can read in the app (supabase/migrations/20261222120000_mcp_keys.sql). The Worker
// holds no secret of its own.
//
// Transport: Streamable HTTP without sessions. Every request is one POST with a JSON-RPC
// message (or a batch); answers come back as plain JSON.
//
// A link made to edit also gets four writing tools (make a page, add to one, add a to-do, check
// one off), which the functions in 20261223120000_mcp_write.sql carry out. Nothing deletes,
// moves or rewrites what is already there.
//
// The `search` and `fetch` tools follow the shape ChatGPT's connectors and deep research
// expect (results with id, title, url; a document with id, title, text, url, metadata), and
// Claude reads them just as well.

import { markdownBlocks, taskBlock } from './markdownBlocks.js';

export const KEY_PATH = /^\/mcp\/([0-9a-f]{64})\/?$/;
const PROTOCOLS = ['2025-06-18', '2025-03-26', '2024-11-05'];
const SERVER = { name: 'jotfolk', title: 'Jotfolk', version: '1.0.0' };
const MAX_TEXT = 120000;

const INSTRUCTIONS = `Jotfolk is the person's notes app: pages with subpages, to-dos with due days, and databases.
Use search to find pages by words in their title or text, then fetch to read one whole (as Markdown, with its subpages and, for a database, its rows).
recent_pages lists what they edited last; open_tasks lists to-dos not done yet, grouped by due day (pass today's date in their time zone).
Pages shared with them by others are included.
If the link may edit, create_page, append_to_page, add_task and complete_task change their pages: only when the person asks, and say what you changed. Nothing can be deleted or rewritten.
Otherwise the link only reads: to change a page, tell the person what to change.
Answer in the language the person writes in. Each page has a jotfolk:// link that opens it in the app.`;

const READ_ONLY = { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false };
const ADDS = { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false };
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const CONTENT = 'Markdown: "## " headings, "- " bullets, "1. " steps, "- [ ] " to-dos, "> " quotes, ``` code, | tables |, and **bold**, *italic*, ==highlight==.';

export const TOOLS = [
  {
    name: 'search',
    title: 'Search pages',
    description: 'Finds pages whose title or text has every word of the query. Titles count first, then the newest. Returns up to 20 results with a short piece of each page; read one whole with fetch.',
    inputSchema: {
      type: 'object',
      properties: { query: { type: 'string', description: 'Words to look for, e.g. "fisiología examen".' } },
      required: ['query'],
      additionalProperties: false,
    },
    annotations: READ_ONLY,
  },
  {
    name: 'fetch',
    title: 'Read a page',
    description: 'Reads one page whole, as Markdown: where it lives, its text, to-dos with their due days, tables, and its subpages. For a database, its rows as a table. Takes an id from search, recent_pages or open_tasks.',
    inputSchema: {
      type: 'object',
      properties: { id: { type: 'string', description: 'The page id.' } },
      required: ['id'],
      additionalProperties: false,
    },
    annotations: READ_ONLY,
  },
  {
    name: 'recent_pages',
    title: 'Recent pages',
    description: 'The pages the person edited last, newest first.',
    inputSchema: {
      type: 'object',
      properties: {
        limit: { type: 'integer', minimum: 1, maximum: 50, description: 'How many, 15 by default.' },
        include_rows: { type: 'boolean', description: 'Also list database rows (off by default).' },
      },
      additionalProperties: false,
    },
    annotations: READ_ONLY,
  },
  {
    name: 'open_tasks',
    title: 'Open to-dos',
    description: 'To-dos not done yet across all pages, grouped as overdue, today, next 7 days, later and without a day, each with its page.',
    inputSchema: {
      type: 'object',
      properties: {
        today: { type: 'string', pattern: '^\\d{4}-\\d{2}-\\d{2}$', description: "Today's date in the person's time zone, yyyy-MM-dd. UTC if left out." },
      },
      additionalProperties: false,
    },
    annotations: READ_ONLY,
  },
];

/// Offered only on a link made to edit.
export const WRITE_TOOLS = [
  {
    name: 'create_page',
    title: 'Create a page',
    description: 'Makes a new page with a title and content, at the top level or inside another page. Only when the person asks to save or write something in Jotfolk.',
    inputSchema: {
      type: 'object',
      properties: {
        title: { type: 'string', description: 'The page title.' },
        content: { type: 'string', description: `The page body. ${CONTENT}` },
        parent: { type: 'string', description: 'Optional id of the page to put it in.' },
      },
      required: ['title'],
      additionalProperties: false,
    },
    annotations: ADDS,
  },
  {
    name: 'append_to_page',
    title: 'Add to a page',
    description: 'Adds content at the end of an existing page. What is already there stays as it is.',
    inputSchema: {
      type: 'object',
      properties: {
        page: { type: 'string', description: 'The page id, from search, recent_pages or fetch.' },
        content: { type: 'string', description: `What to add. ${CONTENT}` },
      },
      required: ['page', 'content'],
      additionalProperties: false,
    },
    annotations: ADDS,
  },
  {
    name: 'add_task',
    title: 'Add a to-do',
    description: 'Adds one to-do at the end of a page, optionally with a due day.',
    inputSchema: {
      type: 'object',
      properties: {
        page: { type: 'string', description: 'The page id to add it to.' },
        text: { type: 'string', description: 'What to do.' },
        due: { type: 'string', pattern: '^\\d{4}-\\d{2}-\\d{2}$', description: 'Optional due day, yyyy-MM-dd.' },
      },
      required: ['page', 'text'],
      additionalProperties: false,
    },
    annotations: ADDS,
  },
  {
    name: 'complete_task',
    title: 'Check off a to-do',
    description: 'Checks a to-do off, or opens it again with done false. Takes a task id from open_tasks. Repeating to-dos are checked off in the app.',
    inputSchema: {
      type: 'object',
      properties: {
        task: { type: 'string', description: 'The to-do id, from open_tasks.' },
        done: { type: 'boolean', description: 'true to check it off (the default), false to open it again.' },
      },
      required: ['task'],
      additionalProperties: false,
    },
    annotations: { ...ADDS, idempotentHint: true },
  },
];

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Accept, Mcp-Protocol-Version, Mcp-Session-Id, Last-Event-ID',
  'Access-Control-Max-Age': '86400',
};

/// Answers a request to /mcp/<key>.
export async function handleMCP(request, env, key) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  if (request.method !== 'POST') {
    // No server-sent stream: everything is answered on the POST.
    return new Response(null, { status: 405, headers: { ...CORS, Allow: 'POST, OPTIONS' } });
  }
  let body;
  try {
    const text = await request.text();
    if (text.length > 100000) return json(rpcError(null, -32600, 'Request too large.'), 413);
    body = JSON.parse(text);
  } catch {
    return json(rpcError(null, -32700, 'Parse error.'), 400);
  }
  const messages = Array.isArray(body) ? body : [body];
  if (messages.length === 0 || messages.length > 20) return json(rpcError(null, -32600, 'Invalid request.'), 400);

  const answers = [];
  for (const message of messages) {
    const answer = await handleMessage(message, env, key);
    if (answer === GONE) return json(rpcError(message?.id ?? null, -32001, GONE_TEXT), 404);
    if (answer) answers.push(answer);
  }
  if (answers.length === 0) return new Response(null, { status: 202, headers: CORS });
  return json(Array.isArray(body) ? answers : answers[0], 200);
}

const GONE = Symbol('gone');
const GONE_TEXT = 'This link doesn’t open Jotfolk anymore. Make a new one in Jotfolk → Account → Connect AI.';

async function handleMessage(message, env, key) {
  if (!message || message.jsonrpc !== '2.0' || typeof message.method !== 'string') {
    return rpcError(message?.id ?? null, -32600, 'Invalid request.');
  }
  const { id, method, params } = message;
  const isNotification = id === undefined || id === null;
  if (isNotification) return null;

  switch (method) {
    case 'initialize': {
      // A link that no longer works says so as the app connects, not at the first question.
      try {
        await rpc(env, 'mcp_recent', { p_key: key, p_limit: 1 });
      } catch (error) {
        if (error.gone) return GONE;
      }
      const asked = params?.protocolVersion;
      return {
        jsonrpc: '2.0', id,
        result: {
          protocolVersion: PROTOCOLS.includes(asked) ? asked : PROTOCOLS[0],
          capabilities: { tools: { listChanged: false } },
          serverInfo: SERVER,
          instructions: INSTRUCTIONS,
        },
      };
    }
    case 'ping':
      return { jsonrpc: '2.0', id, result: {} };
    case 'tools/list': {
      // The writing tools only for a link made to edit.
      let canWrite = false;
      try {
        canWrite = (await rpc(env, 'mcp_key_info', { p_key: key }))?.can_write === true;
      } catch (error) {
        if (error.gone) return GONE;
      }
      return { jsonrpc: '2.0', id, result: { tools: canWrite ? [...TOOLS, ...WRITE_TOOLS] : TOOLS } };
    }
    case 'tools/call':
      return { jsonrpc: '2.0', id, result: await callTool(params?.name, params?.arguments ?? {}, env, key) };
    case 'resources/list':
      return { jsonrpc: '2.0', id, result: { resources: [] } };
    case 'prompts/list':
      return { jsonrpc: '2.0', id, result: { prompts: [] } };
    default:
      return rpcError(id, -32601, `Unknown method: ${method}`);
  }
}

// MARK: - Tools

async function callTool(name, args, env, key) {
  try {
    switch (name) {
      case 'search': return await search(args, env, key);
      case 'fetch': return await fetchPage(args, env, key);
      case 'recent_pages': return await recent(args, env, key);
      case 'open_tasks': return await openTasks(args, env, key);
      case 'create_page': return await createPage(args, env, key);
      case 'append_to_page': return await appendToPage(args, env, key);
      case 'add_task': return await addTask(args, env, key);
      case 'complete_task': return await completeTask(args, env, key);
      default: return toolError(`Unknown tool: ${name}`);
    }
  } catch (error) {
    if (error.gone) return toolError(GONE_TEXT);
    if (error.invalid) return toolError(error.message);
    return toolError('Jotfolk couldn’t be reached. Try again in a moment.');
  }
}

async function search(args, env, key) {
  const query = String(args.query ?? '').trim();
  if (!query) throw invalid('Write what to look for.');
  const pages = await rpc(env, 'mcp_search', { p_key: key, p_query: query.slice(0, 200), p_limit: 20 });
  const results = pages.map((p) => ({ id: p.id, title: titleOf(p), url: pageURL(p.id), text: p.snippet || '' }));
  return { content: [{ type: 'text', text: JSON.stringify({ results }) }], structuredContent: { results } };
}

async function fetchPage(args, env, key) {
  const id = String(args.id ?? '').trim().toLowerCase();
  if (!UUID.test(id)) {
    throw invalid('That isn’t a page id. Use one from search, recent_pages or open_tasks.');
  }
  const page = await rpc(env, 'mcp_page', { p_key: key, p_id: id });
  if (!page) throw invalid('There’s no page with that id, or it was moved to the trash.');
  const text = pageMarkdown(page).slice(0, MAX_TEXT);
  const document = {
    id,
    title: titleOf(page.page),
    text,
    url: pageURL(id),
    metadata: {
      kind: page.page.kind,
      path: page.path.map((p) => p.title || 'Untitled').join(' › '),
      edited: isoDate(page.page.updatedAt),
      shared: page.page.shared,
    },
  };
  return { content: [{ type: 'text', text: JSON.stringify(document) }], structuredContent: document };
}

async function recent(args, env, key) {
  const limit = clampInt(args.limit, 1, 50, 15);
  const pages = await rpc(env, 'mcp_recent', { p_key: key, p_limit: limit, p_rows: args.include_rows === true });
  const items = pages.map((p) => ({ id: p.id, title: titleOf(p), kind: p.kind, edited: isoDate(p.updatedAt), url: pageURL(p.id) }));
  const lines = items.map((p) => `- ${p.title} (${p.kind}${p.edited ? `, edited ${p.edited}` : ''}) — id ${p.id}`);
  return {
    content: [{ type: 'text', text: lines.length ? lines.join('\n') : 'No pages yet.' }],
    structuredContent: { pages: items },
  };
}

async function openTasks(args, env, key) {
  const today = /^\d{4}-\d{2}-\d{2}$/.test(args.today ?? '') ? args.today : new Date().toISOString().slice(0, 10);
  const rows = await rpc(env, 'mcp_tasks', { p_key: key, p_limit: 300 });
  const groups = groupTasks(rows, today);
  const order = [
    ['overdue', 'Overdue'], ['today', 'Today'], ['week', 'Next 7 days'], ['later', 'Later'], ['undated', 'No due day'],
  ];
  const parts = [];
  for (const [name, heading] of order) {
    if (!groups[name].length) continue;
    parts.push(`## ${heading}\n` + groups[name].map((t) => `- [ ] ${t.text}${t.due ? ` (due ${t.due})` : ''} — in “${t.page}” (page id ${t.pageId}, task id ${t.id})`).join('\n'));
  }
  return {
    content: [{ type: 'text', text: parts.length ? parts.join('\n\n') : 'Nothing left to do.' }],
    structuredContent: { today, ...groups },
  };
}

/// To-dos sorted into overdue, today, the next 7 days, later and undated; dated ones by day.
export function groupTasks(rows, today) {
  const weekEnd = addDays(today, 7);
  const groups = { overdue: [], today: [], week: [], later: [], undated: [] };
  const tasks = rows.map((r) => ({
    id: r.id, text: r.text, due: decodePayload(r.payload).due ?? null, page: r.pageTitle || 'Untitled', pageId: r.page,
  }));
  tasks.sort((a, b) => (a.due ?? '9999') < (b.due ?? '9999') ? -1 : (a.due ?? '9999') > (b.due ?? '9999') ? 1 : 0);
  for (const task of tasks) {
    if (!task.due || !/^\d{4}-\d{2}-\d{2}$/.test(task.due)) groups.undated.push({ ...task, due: null });
    else if (task.due < today) groups.overdue.push(task);
    else if (task.due === today) groups.today.push(task);
    else if (task.due <= weekEnd) groups.week.push(task);
    else groups.later.push(task);
  }
  return groups;
}

// MARK: - Writing tools

async function createPage(args, env, key) {
  const title = String(args.title ?? '').trim().slice(0, 200);
  if (!title) throw invalid('Give the page a title.');
  const parent = args.parent == null || args.parent === '' ? null : pageID(args.parent);
  const blocks = markdownBlocks(String(args.content ?? '').slice(0, MAX_TEXT));
  const made = await rpc(env, 'mcp_create_page', { p_key: key, p_title: title, p_blocks: blocks, p_parent: parent });
  const result = { id: made.id, title: made.title, url: pageURL(made.id), blocks: blocks.length };
  return done(`Made the page “${made.title}” with ${blocks.length} block${blocks.length === 1 ? '' : 's'} — id ${made.id}, ${result.url}`, result);
}

async function appendToPage(args, env, key) {
  const page = pageID(args.page);
  const blocks = markdownBlocks(String(args.content ?? '').slice(0, MAX_TEXT));
  if (!blocks.length) throw invalid('Write something to add.');
  const added = await rpc(env, 'mcp_append', { p_key: key, p_page: page, p_blocks: blocks });
  const title = (added.title ?? '').trim() || 'Untitled';
  const result = { page: added.page, title, url: pageURL(added.page), blocks: added.blocks.length };
  return done(`Added ${added.blocks.length} block${added.blocks.length === 1 ? '' : 's'} to the end of “${title}”.`, result);
}

async function addTask(args, env, key) {
  const page = pageID(args.page);
  const text = String(args.text ?? '').trim().slice(0, 2000);
  if (!text) throw invalid('Say what the to-do is.');
  let due = null;
  if (args.due != null && args.due !== '') {
    if (!validDay(args.due)) throw invalid('Give the due day as yyyy-MM-dd.');
    due = args.due;
  }
  const added = await rpc(env, 'mcp_append', { p_key: key, p_page: page, p_blocks: [taskBlock(text, due)] });
  const title = (added.title ?? '').trim() || 'Untitled';
  const result = { task: added.blocks[0], page: added.page, title, due };
  return done(`Added the to-do “${text}”${due ? ` due ${due}` : ''} to “${title}” — task id ${added.blocks[0]}.`, result);
}

async function completeTask(args, env, key) {
  const task = String(args.task ?? '').trim().toLowerCase();
  if (!UUID.test(task)) throw invalid('That isn’t a task id. Use one from open_tasks.');
  const isDone = args.done !== false;
  const changed = await rpc(env, 'mcp_set_task', { p_key: key, p_task: task, p_done: isDone });
  const title = (changed.pageTitle ?? '').trim() || 'Untitled';
  return done(`${isDone ? 'Checked off' : 'Opened again'} “${changed.text}” in “${title}”.`, changed);
}

function pageID(value) {
  const id = String(value ?? '').trim().toLowerCase();
  if (!UUID.test(id)) throw invalid('That isn’t a page id. Use one from search, recent_pages or fetch.');
  return id;
}

function validDay(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T12:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

const done = (text, structuredContent) => ({ content: [{ type: 'text', text }], structuredContent });

// MARK: - Markdown

/// A page as Markdown: its title, where it lives, its blocks, its subpages and, for a
/// database, its rows as a table.
export function pageMarkdown(page) {
  const out = [`# ${titleOf(page.page)}`];
  const facts = [];
  if (page.path.length) facts.push(`In: ${page.path.map((p) => p.title || 'Untitled').join(' › ')}`);
  if (page.page.kind === 'database') facts.push('Database');
  const edited = isoDate(page.page.updatedAt);
  if (edited) facts.push(`Edited ${edited}`);
  if (page.page.shared) facts.push('Shared page');
  if (facts.length) out.push(`_${facts.join(' · ')}_`);

  const titles = new Map(page.children.map((c) => [c.id, titleOf(c)]));
  const body = blocksMarkdown(page.blocks, titles);
  if (body) out.push(body);
  if (page.page.kind === 'database') out.push(databaseMarkdown(page.properties ?? [], page.rows ?? []));
  if (page.children.length) {
    out.push('## Subpages\n' + page.children.map((c) => `- [${titleOf(c)}](${pageURL(c.id)}) — id ${c.id}`).join('\n'));
  }
  return out.join('\n\n');
}

/// Blocks in order, each as its Markdown line (or lines, for code and tables).
export function blocksMarkdown(blocks, titles = new Map()) {
  const lines = [];
  let numbers = [];
  for (const block of blocks) {
    const indent = '  '.repeat(Math.max(0, Math.min(block.indent ?? 0, 8)));
    const text = (block.text ?? '').trim();
    const payload = decodePayload(block.payload);
    if (block.type !== 'numbered') numbers = [];
    switch (block.type) {
      case 'heading1': if (text) lines.push(`## ${text}`); break;
      case 'heading2': if (text) lines.push(`### ${text}`); break;
      case 'heading3': if (text) lines.push(`#### ${text}`); break;
      case 'bulleted': case 'toggle': if (text) lines.push(`${indent}- ${text}`); break;
      case 'numbered': {
        const level = block.indent ?? 0;
        numbers = numbers.slice(0, level + 1);
        numbers[level] = (numbers[level] ?? 0) + 1;
        if (text) lines.push(`${indent}${numbers[level]}. ${text}`);
        break;
      }
      case 'todo': {
        const due = payload.due ? ` (due ${payload.due})` : '';
        lines.push(`${indent}- [${block.checked ? 'x' : ' '}] ${text}${due}`);
        break;
      }
      case 'quote': case 'callout': if (text) lines.push(text.split('\n').map((l) => `> ${l}`).join('\n')); break;
      case 'code': lines.push('```' + (payload.lang ?? '') + '\n' + (block.text ?? '') + '\n```'); break;
      case 'equation': if (text) lines.push(`$$${text}$$`); break;
      case 'divider': lines.push('---'); break;
      case 'table': if (payload.table?.rows?.length) lines.push(tableMarkdown(payload.table.rows, payload.table.hasHeaderRow !== false)); break;
      case 'bookmark': if (payload.bookmark?.url) lines.push(`[${payload.bookmark.title || payload.bookmark.url}](${payload.bookmark.url})`); break;
      case 'pageLink': case 'databaseEmbed': {
        if (payload.page) lines.push(`→ [${titles.get(payload.page.toLowerCase()) ?? 'Linked page'}](${pageURL(payload.page.toLowerCase())}) — id ${payload.page.toLowerCase()}`);
        break;
      }
      case 'image': lines.push(text ? `[Image: ${text}]` : '[Image]'); break;
      case 'pdf': lines.push(text ? `[PDF: ${text}]` : '[PDF]'); break;
      case 'canvas': lines.push('[Drawing]'); break;
      case 'paper': lines.push('_A document on paper_'); break;
      case 'deck': lines.push('_A presentation_'); break;
      case 'slide': lines.push(slideMarkdown(payload.slide)); break;
      case 'file': lines.push(text ? `[File: ${text}]` : '[File]'); break;
      case 'audio': lines.push('[Audio]'); break;
      case 'tableOfContents': case 'columns': case 'columnBreak': break;
      default: if (text) lines.push(indent ? `${indent}${text}` : text);
    }
  }
  return lines.join('\n\n').replace(/\n\n(?=\s*(- |\d+\. ))/g, '\n');
}

/// A slide's words, with what's to be said with it.
function slideMarkdown(slide) {
  const lines = ['---'];
  for (const item of slide?.items ?? []) {
    if (item.table?.rows?.length) { lines.push('', tableMarkdown(item.table.rows, item.table.hasHeaderRow !== false), ''); continue; }
    if (item.chart?.labels?.length) {
      const series = item.chart.series ?? [];
      lines.push('', tableMarkdown([['', ...series.map((s) => s.name)], ...item.chart.labels.map((label, i) => [label, ...series.map((s) => s.values?.[i] ?? '')])], true), '');
      continue;
    }
    for (const line of item.p ?? []) {
      if (!line.t) continue;
      const pad = '  '.repeat(line.l ?? 0);
      lines.push(line.m === 'bullet' ? `${pad}- ${line.t}` : line.m === 'number' ? `${pad}1. ${line.t}` : item.role === 'title' ? `### ${line.t}` : line.t);
    }
  }
  if (slide?.notes) lines.push('', `> ${slide.notes.replace(/\n/g, '\n> ')}`);
  return lines.join('\n');
}

function tableMarkdown(rows, hasHeader) {
  const width = Math.max(...rows.map((r) => r.length));
  const cell = (v) => String(v ?? '').replace(/\|/g, '\\|').replace(/\n/g, ' ');
  const line = (r) => `| ${Array.from({ length: width }, (_, i) => cell(r[i])).join(' | ')} |`;
  const header = hasHeader ? rows[0] : Array.from({ length: width }, () => '');
  const body = hasHeader ? rows.slice(1) : rows;
  return [line(header), `| ${Array(width).fill('---').join(' | ')} |`, ...body.map(line)].join('\n');
}

/// A database's rows as a table: the name first, then each property it can show.
export function databaseMarkdown(properties, rows) {
  const shown = properties.filter((p) => !['formula', 'rollup', 'createdTime', 'editedTime', 'uniqueID'].includes(p.type));
  const configs = new Map(shown.map((p) => [p.id, decodePayload(p.config)]));
  const titles = new Map(rows.map((r) => [r.id, r.title || 'Untitled']));
  const header = ['Name', ...shown.map((p) => p.name || 'Property')];
  const table = rows.map((row) => {
    const values = new Map(row.values.map((v) => [String(v.property).toLowerCase(), v]));
    return [row.title || 'Untitled', ...shown.map((p) => valueText(p, values.get(p.id), configs.get(p.id), titles))];
  });
  if (!table.length) return '_No rows yet._';
  const note = rows.length >= 500 ? '\n\n_The first 500 rows._' : '';
  return tableMarkdown([header, ...table], true) + note;
}

function valueText(property, value, config, titles) {
  if (!value) return '';
  const options = new Map((config.options ?? []).map((o) => [o.id, o.name]));
  switch (property.type) {
    case 'number': return typeof value.number === 'number' ? String(value.number) : '';
    case 'date': {
      const start = isoDate(value.date);
      const end = isoDate(value.dateEnd);
      return start ? (end && end !== start ? `${start} → ${end}` : start) : '';
    }
    case 'checkbox': return value.bool ? 'Yes' : 'No';
    case 'status': case 'select': case 'multiSelect':
      return (value.options ?? []).map((id) => options.get(id) ?? '').filter(Boolean).join(', ');
    case 'relation':
      return (value.related ?? []).map((id) => titles.get(String(id).toLowerCase()) ?? 'Linked page').join(', ');
    case 'url': return value.url || '';
    default: return value.text || '';
  }
}

// MARK: - Helpers

/// A block's or property's JSON kept as Base64, or {} when there's none or it doesn't read.
export function decodePayload(base64) {
  if (typeof base64 !== 'string' || !base64) return {};
  try {
    const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
    const value = JSON.parse(new TextDecoder().decode(bytes));
    return value && typeof value === 'object' ? value : {};
  } catch {
    return {};
  }
}

/// A day as yyyy-MM-dd from seconds since 1970.
export function isoDate(seconds) {
  return typeof seconds === 'number' && Number.isFinite(seconds) ? new Date(seconds * 1000).toISOString().slice(0, 10) : null;
}

function addDays(day, days) {
  const date = new Date(`${day}T12:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

const titleOf = (page) => (page?.title ?? '').trim() || 'Untitled';
const pageURL = (id) => `jotfolk://page/${id}`;
const clampInt = (value, min, max, fallback) => Number.isInteger(value) ? Math.min(Math.max(value, min), max) : fallback;
const invalid = (message) => Object.assign(new Error(message), { invalid: true });

function toolError(text) {
  return { content: [{ type: 'text', text }], isError: true };
}

function rpcError(id, code, message) {
  return { jsonrpc: '2.0', id, error: { code, message } };
}

function json(value, status) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

async function rpc(env, name, body) {
  const response = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { apikey: env.SUPABASE_KEY, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify(body),
  });
  if (response.ok) return response.json();
  const problem = await response.json().catch(() => ({}));
  if (problem?.code === '28000') throw Object.assign(new Error('gone'), { gone: true });
  // The writing functions' own refusals, said to the app as they are.
  if (['42501', '22023', 'P0002', '53400'].includes(problem?.code) && problem.message && !/^permission denied/i.test(problem.message)) {
    throw invalid(problem.message);
  }
  throw new Error(`Supabase ${response.status}`);
}
