// Copied from web/src/markdownBlocks.js (the MCP server's), because the Edge Function and the
// Worker are deployed apart. Change both.

// Markdown an AI app writes, as Jotfolk blocks: the same reading as the app's
// MarkdownBlocks.swift, so a page written through the MCP server looks like one Jot wrote.
// `## Title` is a heading, `- item` a bulleted item, `1. step` a numbered one, `- [ ] task` a
// to-do, `> words` a quote, a fence a code block and `| a | b |` lines a table; `**bold**`,
// `*italic*`, `~~struck~~` and `==highlighted==` become formatting instead of symbols.
//
// A block is { type, text, rich, indent, checked, payload }, with rich and payload in Base64 as
// sync keeps them (see SyncEngine.swift).

const MAX_INDENT = 6;
const BOLD = 1, ITALIC = 2, HIGHLIGHT = 4, STRIKE = 8;
const PAIRS = [['**', BOLD], ['__', BOLD], ['~~', STRIKE], ['==', HIGHLIGHT], ['*', ITALIC], ['_', ITALIC], ['`', 0]];

const LANGUAGES = {
  swift: 'swift', py: 'python', python: 'python', python3: 'python',
  js: 'javascript', javascript: 'javascript', jsx: 'javascript', node: 'javascript',
  ts: 'typescript', typescript: 'typescript', tsx: 'typescript',
  java: 'java', kt: 'kotlin', kotlin: 'kotlin', c: 'c', h: 'c',
  cpp: 'cpp', 'c++': 'cpp', cc: 'cpp', hpp: 'cpp', cs: 'csharp', csharp: 'csharp', 'c#': 'csharp',
  go: 'go', golang: 'go', rs: 'rust', rust: 'rust', rb: 'ruby', ruby: 'ruby', php: 'php',
  sql: 'sql', postgres: 'sql', postgresql: 'sql', mysql: 'sql', sqlite: 'sql',
  html: 'html', xml: 'html', svg: 'html', css: 'css', scss: 'css',
  json: 'json', yaml: 'yaml', yml: 'yaml',
  sh: 'shell', bash: 'shell', zsh: 'shell', shell: 'shell', console: 'shell',
  text: 'plain', txt: 'plain', plain: 'plain', plaintext: 'plain',
};

/// The blocks in `markdown`, in order.
export function markdownBlocks(markdown) {
  const blocks = [];
  let code = null;
  let language = null;
  let table = [];

  const flushTable = () => {
    if (!table.length) return;
    const block = tableBlock(table);
    if (block) blocks.push(block);
    table = [];
  };

  for (const raw of String(markdown ?? '').split(/\r?\n/)) {
    const trimmed = raw.trim();
    if (trimmed.startsWith('```')) {
      if (code) {
        blocks.push(make('code', code.join('\n'), { payload: language ? { lang: language } : null }));
        code = null;
      } else {
        flushTable();
        code = [];
        language = LANGUAGES[trimmed.slice(3).trim().toLowerCase()] ?? null;
      }
      continue;
    }
    if (code) { code.push(raw); continue; }
    if (trimmed.startsWith('|')) { table.push(trimmed); continue; }
    flushTable();
    if (!trimmed) continue;
    // A rule has no block of its own here: the spacing already parts things.
    if (trimmed.length >= 3 && /^[-*_ ]+$/.test(trimmed) && new Set(trimmed).size <= 2) continue;

    const line = parseLine(trimmed);
    const { text, rich } = inline(line.body);
    if (!text && line.type !== 'todo') continue;
    blocks.push(make(line.type, text, {
      rich,
      indent: line.type.startsWith('heading') ? 0 : Math.min(leadingIndent(raw), MAX_INDENT),
      checked: line.checked,
    }));
  }
  if (code) blocks.push(make('code', code.join('\n'), { payload: language ? { lang: language } : null }));
  flushTable();
  return blocks;
}

/// One to-do, with its due day when there is one.
export function taskBlock(text, due) {
  const { text: clean, rich } = inline(String(text ?? '').trim().replace(/^[-*+•]\s+(\[[ xX]\]\s+)?/, '').replace(/^\[[ xX]\]\s+/, ''));
  return make('todo', clean, { rich, payload: due ? { due } : null });
}

function make(type, text, { rich = null, indent = 0, checked = false, payload = null } = {}) {
  return {
    type,
    text,
    rich: rich && rich.runs.length ? base64(JSON.stringify(rich)) : '',
    indent,
    checked,
    payload: payload ? base64(JSON.stringify(payload)) : '',
  };
}

function parseLine(line) {
  const strip = (prefixes, from = line) => {
    for (const prefix of prefixes) if (from.startsWith(prefix)) return from.slice(prefix.length).trim();
    return null;
  };
  let rest;
  if ((rest = strip(['#### ', '### '])) !== null) return { type: 'heading3', body: rest };
  if ((rest = strip(['## ', '# '])) !== null) return { type: 'heading2', body: rest };
  for (const bullet of ['- ', '* ', '+ ', '• ']) {
    if ((rest = strip([bullet])) === null) continue;
    let task;
    if ((task = strip(['[ ] '], rest)) !== null) return { type: 'todo', body: task };
    if ((task = strip(['[x] ', '[X] '], rest)) !== null) return { type: 'todo', body: task, checked: true };
    return { type: 'bulleted', body: rest };
  }
  if ((rest = strip(['[ ] '])) !== null) return { type: 'todo', body: rest };
  if ((rest = strip(['[x] ', '[X] '])) !== null) return { type: 'todo', body: rest, checked: true };
  if ((rest = strip(['> '])) !== null || line === '>') return { type: 'quote', body: rest ?? '' };
  const numbered = /^(\d{1,3})[.)] (.*)$/.exec(line);
  if (numbered) return { type: 'numbered', body: numbered[2].trim() };
  return { type: 'paragraph', body: line };
}

/// Two spaces or a tab per level.
function leadingIndent(line) {
  let spaces = 0;
  for (const character of line) {
    if (character === ' ') spaces += 1;
    else if (character === '\t') spaces += 2;
    else break;
  }
  return Math.floor(spaces / 2);
}

/// A Markdown table as a table block, read as TableContent(markdown:) reads it: a second
/// line of dashes makes the first a header row.
function tableBlock(lines) {
  const rows = [];
  let hasHeaderRow = false;
  lines.forEach((line, index) => {
    const cells = tableCells(line);
    if (index === 1 && cells.every((cell) => cell && /^[-: ]+$/.test(cell))) {
      hasHeaderRow = true;
      return;
    }
    rows.push(cells);
  });
  if (!rows.length) return null;
  const kept = rows.slice(0, 200);
  const width = Math.min(Math.max(1, ...kept.map((row) => row.length)), 20);
  const even = kept.map((row) => [...row.slice(0, width), ...Array(Math.max(0, width - row.length)).fill('')]);
  const text = even.map((row) => row.filter(Boolean).join(' · ')).filter(Boolean).join('\n');
  return make('table', text, { payload: { table: { rows: even, hasHeaderRow, hasHeaderColumn: false } } });
}

function tableCells(line) {
  let body = line;
  if (body.startsWith('|')) body = body.slice(1);
  if (body.endsWith('|') && !body.endsWith('\\|')) body = body.slice(0, -1);
  const cells = [];
  let current = '';
  let escaped = false;
  for (const character of body) {
    if (escaped) { current += character; escaped = false; }
    else if (character === '\\') escaped = true;
    else if (character === '|') { cells.push(current.trim()); current = ''; }
    else current += character;
  }
  cells.push(current.trim());
  return cells;
}

// MARK: - Inline

/// The text without its Markdown symbols, and the formatting they stood for, as RichText
/// runs over UTF-16 units ({runs: [{l, n, m}]}).
export function inline(text) {
  const characters = Array.from(String(text ?? ''));
  const out = { text: '', marks: [] };
  render(characters, 0, characters.length, 0, out);
  const runs = [];
  out.marks.forEach((marks, offset) => {
    if (!marks) return;
    const last = runs[runs.length - 1];
    if (last && last.l + last.n === offset && last.m === marks) last.n += 1;
    else runs.push({ l: offset, n: 1, m: marks });
  });
  return { text: out.text, rich: { runs } };
}

function render(chars, start, end, current, out) {
  let index = start;
  while (index < end) {
    const character = chars[index];
    // A link: keep its words, drop the address.
    if (character === '[') {
      const close = indexOf(chars, ']', index, end);
      if (close >= 0 && close + 1 < end && chars[close + 1] === '(') {
        const last = indexOf(chars, ')', close + 1, end);
        if (last >= 0) {
          render(chars, index + 1, close, current, out);
          index = last + 1;
          continue;
        }
      }
    }
    const pair = opening(chars, index, start, end);
    if (pair) {
      render(chars, index + pair.token.length, pair.close, current | pair.mark, out);
      index = pair.close + pair.token.length;
      continue;
    }
    out.text += character;
    for (let unit = 0; unit < character.length; unit += 1) out.marks.push(current);
    index += 1;
  }
}

function opening(chars, index, start, end) {
  const isSpace = (c) => /\s/.test(c);
  const isWord = (c) => /[\p{L}\p{N}]/u.test(c ?? '');
  const at = (i, token) => i + token.length <= end && chars.slice(i, i + token.length).join('') === token;
  for (const [token, mark] of PAIRS) {
    const length = token.length;
    if (!at(index, token)) continue;
    const inner = index + length;
    if (inner >= end || isSpace(chars[inner])) continue;
    if (token.startsWith('_') && index > start && isWord(chars[index - 1])) continue;
    let search = inner + 1;
    while (search + length <= end) {
      if (at(search, token) && !isSpace(chars[search - 1])) {
        const after = search + length;
        if (length === 1 && after < end && chars[after] === chars[search]) { search += 2; continue; }
        if (token.startsWith('_') && after < end && isWord(chars[after])) { search += 1; continue; }
        return { token, mark, close: search };
      }
      search += 1;
    }
  }
  return null;
}

function indexOf(chars, wanted, from, end) {
  for (let i = from; i < end; i += 1) if (chars[i] === wanted) return i;
  return -1;
}

function base64(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}
