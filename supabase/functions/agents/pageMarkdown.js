// A page as Markdown, for the agents to read: the same as the MCP server's (web/src/mcp.js),
// copied here because the Edge Function and the Worker are deployed apart. Change both.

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

export function tableMarkdown(rows, hasHeader) {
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

export function valueText(property, value, config, titles) {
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

const titleOf = (page) => (page?.title ?? '').trim() || 'Untitled';
const pageURL = (id) => `jotfolk://page/${id}`;
