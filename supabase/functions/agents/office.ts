// Documents like Word's and presentations like PowerPoint's, written on the server: what an agent
// makes at night, with the app closed, is a real document in the morning. The same as the app's
// PaperMarkdown.swift and AssistantPaperTools.swift, whose words describe the tools (appTools.ts).
// Its pictures are drawn first (drawings.ts): here they're already files of the person's.

import { APP_TOOLS } from "./appTools.ts";
// @ts-ignore: plain JavaScript, shared with the MCP server.
import { inline, markdownBlocks } from "./markdownBlocks.js";
import { withPictures } from "./drawings.ts";

export type NewBlock = { type: string; text: string; rich: string; indent: number; checked: boolean; payload: string };

const LOOKS = ["modern", "classic", "editorial", "academic", "plain"], SIZES = ["a4", "letter", "legal", "a5"];
const THEMES = ["paper", "swiss", "night", "ocean", "chalk", "clay", "mint", "berry"];
const TRANSITIONS = ["none", "dissolve", "push", "cover", "zoom", "morph"];
const CHARTS = ["columns", "bars", "line", "area", "pie", "donut"];
const MAX_SLIDES = 80;

/// What each layout has room for, in order (JotfolkCore's SlideLayout.roles).
const LAYOUTS: Record<string, string[]> = {
  title: ["title", "subtitle"], section: ["title", "subtitle"], closing: ["title", "subtitle"], content: ["title", "body"], twoColumns: ["title", "left", "right"],
  comparison: ["title", "leftTitle", "left", "rightTitle", "right"], pictureRight: ["title", "body", "picture"], pictureLeft: ["title", "body", "picture"], pictureFull: ["picture", "title"],
  number: ["number", "caption", "title"], quote: ["quote", "author"], table: ["title", "table"], chart: ["title", "chart"], titleOnly: ["title"], blank: [],
};
const WORDS: [string, string][] = [["title", "title"], ["subtitle", "subtitle"], ["text", "body"], ["left_title", "leftTitle"], ["left", "left"], ["right_title", "rightTitle"], ["right", "right"],
  ["number", "number"], ["caption", "caption"], ["quote", "quote"], ["author", "author"]];

function encoded(value: unknown): string {
  let binary = "";
  for (const byte of new TextEncoder().encode(JSON.stringify(value))) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function decoded(base64: string): any {
  return base64 ? JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(base64), (c) => c.charCodeAt(0)))) : {};
}

const block = (type: string, payload: unknown = null, text = ""): NewBlock => ({ type, text, rich: "", indent: 0, checked: false, payload: payload ? encoded(payload) : "" });
const words = (value: unknown, most: number) => String(value ?? "").trim().slice(0, most);
const color = (value: unknown): number | undefined => {
  const digits = words(value, 7).replace(/^#/, "");
  if (!digits) return undefined;
  if (!/^[0-9a-f]{6}$/i.test(digits)) throw new Error("A color is written like #2F5FB3.");
  return parseInt(digits, 16);
};
function choice(args: Record<string, unknown>, key: string, all: string[]): string | undefined {
  const said = words(args[key], 40).toLowerCase();
  if (!said) return undefined;
  if (!all.includes(said)) throw new Error(`${key} must be one of: ${all.join(", ")}.`);
  return said;
}

/// The tools as the app words them.
export function officeTools(): { name: string; description: string; parameters: any }[] {
  return ["make_document", "make_presentation"].flatMap((name) => {
    const tool: any = APP_TOOLS.find((one: any) => one.name === name);
    if (!tool) return [];
    return [{ name: name.replace("make_", "write_"), description: tool.description, parameters: structuredClone(tool.parameters) }];
  });
}

/// A whole document as its page's blocks: first how its paper is set up, then its words.
export function documentBlocks(args: Record<string, unknown>): NewBlock[] {
  const paper: Record<string, unknown> = { size: choice(args, "size", SIZES) ?? "a4", look: choice(args, "look", LOOKS) ?? "modern", number: args.page_numbers === false ? "none" : "footerCenter" };
  const margins: Record<string, unknown> = { narrow: { top: 36, bottom: 36, left: 36, right: 36 }, wide: { top: 72, bottom: 72, left: 108, right: 108 } };
  if (args.landscape === true) paper.wide = true;
  if (margins[String(args.margins)]) paper.margins = margins[String(args.margins)];
  if (color(args.accent) !== undefined) paper.accent = color(args.accent);
  if (Number(args.font_size) >= 6) paper.pt = Math.min(Number(args.font_size), 36);
  if (Number(args.line_spacing) >= 0.8) paper.line = Math.min(Number(args.line_spacing), 3);
  if (words(args.header, 200)) paper.header = words(args.header, 200);
  if (words(args.footer, 200)) paper.footer = words(args.footer, 200);
  if (args.cover === true) paper.cover = true;
  const blocks = [block("paper", { paper })];
  for (const [key, role] of [["heading", "title"], ["subtitle", "subtitle"]]) if (words(args[key], 500)) blocks.push(block("paragraph", { para: { role } }, words(args[key], 500)));
  return [...blocks, ...withPictures(String(args.content ?? ""), paperMarkdown)];
}

/// Markdown with the few marks only paper has: [toc], [page], ---, {center}…
export function paperMarkdown(text: string): NewBlock[] {
  const out: NewBlock[] = [];
  let chunk: string[] = [], breaks = false, isCode = false;
  const look = (b: NewBlock, more: Record<string, unknown>) => {
    const payload = decoded(b.payload);
    b.payload = encoded({ ...payload, para: { ...payload.para, ...more } });
  };
  const add = (b: NewBlock) => {
    if (breaks) {
      breaks = false;
      if (["table", "divider", "tableOfContents", "equation"].includes(b.type)) out.push(block("paragraph", { para: { break: true } }));
      else look(b, { break: true });
    }
    out.push(b);
  };
  const flush = () => {
    // Read line by line for the marks: they come off before the rest is read.
    const marks: Record<string, unknown>[] = [];
    let isFenced = false;
    const clean = chunk.map((raw) => {
      if (raw.trim().startsWith("```")) isFenced = !isFenced;
      if (isFenced) return raw;
      const own: Record<string, unknown> = {};
      let line = raw;
      for (let m; (m = /^\s*\{(center|right|left|justify|title|subtitle|caption)\}\s*/i.exec(line)); line = line.slice(m[0].length)) {
        const word = m[1].toLowerCase();
        if (["title", "subtitle", "caption"].includes(word)) own.role = word; else own.align = word;
      }
      if (!Object.keys(own).length) return raw;
      // A sign no one writes, to find the paragraph again once it's been read.
      marks.push(own);
      const heading = /^(#{1,4} )?(.*)$/.exec(line)!;
      return `${heading[1] ?? ""}\uE000${marks.length - 1}\uE001${heading[2]}`;
    }).join("\n");
    chunk = [];
    for (const read of markdownBlocks(clean) as NewBlock[]) {
      const found = /^\uE000(\d+)\uE001/.exec(read.text);
      if (found) {
        const cut = found[0].length;
        read.text = read.text.slice(cut);
        if (read.rich) {
          const runs = (decoded(read.rich).runs as { l: number; n: number; m: number }[]).map((run) => ({ ...run, l: run.l - cut })).filter((run) => run.l >= 0);
          read.rich = runs.length ? encoded({ runs }) : "";
        }
        look(read, marks[Number(found[1])]);
      }
      // On paper "#" is the first heading; elsewhere the page's title is above it.
      if (read.type === "heading2" && /^# /m.test(clean) && headings(clean).has(`# ${read.text}`)) read.type = "heading1";
      add(read);
    }
  };
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim(), said = line.toLowerCase();
    if (line.startsWith("```")) isCode = !isCode;
    if (isCode) { chunk.push(raw); continue; }
    if (said === "[toc]" || said === "[contents]") { flush(); add(block("tableOfContents")); }
    else if (["[page]", "[pagebreak]", "\\pagebreak", "\\newpage"].includes(said)) { flush(); breaks = true; }
    else if (["---", "***", "___"].includes(said)) { flush(); add(block("divider")); }
    else if (line.length > 4 && line.startsWith("$$") && line.endsWith("$$")) { flush(); add(block("equation", null, line.slice(2, -2).trim())); }
    else chunk.push(raw);
  }
  flush();
  if (breaks) out.push(block("paragraph", { para: { break: true } }));
  return out;
}

/// The first-level headings of a text, as they end up written.
function headings(text: string): Set<string> {
  return new Set(text.split("\n").filter((line) => /^\s*# /.test(line)).map((line) => `# ${inline(line.trim().slice(2).trim()).text.replace(/^\uE000\d+\uE001/, "")}`));
}

/// A whole presentation as its page's blocks: how it's set up, then a block for each slide. And
/// what a good presenter would mend.
export function presentationBlocks(args: Record<string, unknown>): { blocks: NewBlock[]; mend: string[] } {
  const specs = Array.isArray(args.slides) ? args.slides : [];
  if (!specs.length) throw new Error("Give its slides, in order.");
  if (specs.length > MAX_SLIDES) throw new Error(`At most ${MAX_SLIDES} slides at a time.`);
  const deck: Record<string, unknown> = {
    theme: choice(args, "theme", THEMES) ?? "paper", shape: "wide", transition: choice(args, "transition", TRANSITIONS) ?? "dissolve",
    numbers: typeof args.slide_numbers === "boolean" ? args.slide_numbers : specs.length > 6, footer: words(args.footer, 120),
  };
  if (color(args.accent) !== undefined) deck.accent = color(args.accent);
  const mend: string[] = [];
  const slides = specs.flatMap((spec, index) => slideBlocks(spec ?? {}, index + 1, mend));
  return { blocks: [block("deck", { deck }), ...slides], mend: mend.slice(0, 12) };
}

/// The layout most like this one that has a place for a picture; none for those full of something else.
function layoutWithPicture(layout: string, hasWords: boolean): string | null {
  if (LAYOUTS[layout].includes("picture")) return layout;
  if (["content", "title", "section", "closing"].includes(layout)) return hasWords ? "pictureRight" : "pictureFull";
  return ["titleOnly", "blank"].includes(layout) ? "pictureFull" : null;
}

/// A slide, and one more after it when its layout is full of something else and it brings a picture.
function slideBlocks(spec: any, number: number, mend: string[]): NewBlock[] {
  const has = (key: string) => Boolean(words(spec[key], 10));
  // Before they're drawn, only whether there'll be one.
  const picture = words(spec.image, 200), hasPicture = Boolean(picture) || has("draw"), hasWords = has("text") || has("subtitle");
  const named = words(spec.layout, 40).replace(/_/g, "").toLowerCase();
  let layout = named ? Object.keys(LAYOUTS).find((one) => one.toLowerCase() === named)
    : spec.chart ? "chart" : has("table") ? "table" : has("quote") ? "quote" : has("number") ? "number" : has("left_title") || has("right_title") ? "comparison"
    : has("left") || has("right") ? "twoColumns" : has("text") ? "content" : number === 1 ? "title" : "titleOnly";
  if (!layout) throw new Error(`Slide ${number}: layout must be one of: ${Object.keys(LAYOUTS).join(", ")}.`);
  let isApart = false;
  if (layout === "pictureFull" && hasWords) layout = "pictureRight";
  if (hasPicture) {
    const fit = layoutWithPicture(layout, hasWords);
    if (fit) layout = fit; else isApart = true;
  }
  const own = slideBlock(spec, layout, number, mend, isApart ? "" : picture);
  return isApart && picture ? [own, slideBlock({}, "pictureFull", number, [], picture)] : [own];
}

function slideBlock(spec: any, layout: string, number: number, mend: string[], picture: string): NewBlock {
  const has = (key: string) => Boolean(words(spec[key], 10));
  const roles = LAYOUTS[layout], items = new Map<string, any>();
  for (const role of roles) items.set(role, { id: crypto.randomUUID().toUpperCase(), k: ["picture", "table", "chart"].includes(role) ? role : "text", role });
  if (picture && items.has("picture")) items.get("picture").picture = picture;
  // What's under the title, in a layout that has words but no subtitle, goes over them.
  const lead = roles.includes("body") && !roles.includes("subtitle") ? slideLines(String(spec.subtitle ?? ""), "subtitle") : [];
  for (const [key, role] of WORDS) {
    if (key === "subtitle" && lead.length) {
      if (!has("text")) items.get("body").p = lead;
      continue;
    }
    const lines = [...(key === "text" ? lead : []), ...slideLines(String(spec[key] ?? ""), role)];
    if (!lines.length) continue;
    const place = role === "body" && !roles.includes("body") ? roles.find((one) => ["left", "caption", "subtitle", "author"].includes(one)) ?? role : role;
    if (!items.has(place)) throw new Error(`Slide ${number}: the layout ${layout} has no place for ${key}. It has: ${roles.map((one) => WORDS.find((w) => w[1] === one)?.[0] ?? one).join(", ") || "none"}.`);
    items.get(place).p = lines;
  }
  if (has("table")) {
    const table = (markdownBlocks(String(spec.table)) as NewBlock[]).find((one) => one.type === "table");
    if (!table) throw new Error(`Slide ${number}: write the table in Markdown, its first row the headings.`);
    if (!items.has("table")) throw new Error(`Slide ${number}: a table needs the layout table.`);
    items.get("table").table = decoded(table.payload).table;
  }
  if (spec.chart) {
    if (!items.has("chart")) throw new Error(`Slide ${number}: a chart needs the layout chart.`);
    items.get("chart").chart = chartOf(spec.chart, number);
  }
  if (spec.one_by_one === true) {
    let step = 1;
    for (const role of ["body", "left", "right"]) {
      const item = items.get(role);
      if (!item?.p?.length) continue;
      Object.assign(item, { step, lines: true });
      step += item.p.length;
    }
  }
  const notes = words(spec.notes, 5000), slide: any = { layout, items: [...items.values()] };
  if (notes) slide.notes = notes;
  if (spec.hidden === true) slide.hidden = true;

  const said = slide.items.flatMap((item: any) => (item.p ?? []).map((line: any) => line.t));
  const reading = slide.items.filter((item: any) => item.role !== "title").flatMap((item: any) => item.p ?? []);
  const count = reading.flatMap((line: any) => line.t.split(/\s+/)).filter(Boolean).length;
  if (count > 75 || reading.length > 14 || slide.items.some((item: any) => (item.p ?? []).length > 7)) mend.push(`Slide ${number} has too much to read (${count} words): split it, or move the detail to its notes.`);
  for (const item of slide.items) {
    if (item.p || item.table || item.chart || item.picture || ["subtitle", "author"].includes(item.role) || (["number", "pictureFull"].includes(layout) && item.role === "title")) continue;
    mend.push(item.role === "picture" ? `Slide ${number} waits for a picture: say in draw what it shows.` : `Slide ${number}: its ${item.role} is empty.`);
  }
  const table = items.get("table")?.table?.rows?.map((row: string[]) => row.filter(Boolean).join(" · ")) ?? [];
  return block("slide", { slide }, [...said, ...table, ...(items.get("chart")?.chart?.labels ?? []), ...(notes ? [notes] : [])].join("\n").slice(0, 20_000));
}

/// Markdown as a slide's lines: bullets, numbers, levels and what's in bold.
function slideLines(text: string, role: string): any[] {
  const isList = ["body", "left", "right"].includes(role);
  return (markdownBlocks(text) as NewBlock[]).filter((one) => one.type !== "table" && one.text.trim()).map((one) => {
    const marker = !isList ? null : one.type === "numbered" ? "number" : ["bulleted", "todo"].includes(one.type) ? "bullet" : null;
    const runs = one.type.startsWith("heading") && role !== "title" ? [{ l: 0, n: one.text.length, m: 1 }] : one.rich ? decoded(one.rich).runs : null;
    return { t: one.text, ...(runs ? { r: { runs } } : {}), ...(marker && one.indent ? { l: Math.min(one.indent, 4) } : {}), ...(marker ? { m: marker } : {}) };
  });
}

function chartOf(spec: any, number: number): unknown {
  const kind = words(spec?.kind, 20).toLowerCase() || "columns";
  if (!CHARTS.includes(kind)) throw new Error(`Slide ${number}: a chart's kind must be one of: ${CHARTS.join(", ")}.`);
  const labels = (Array.isArray(spec.labels) ? spec.labels : []).map((one: unknown) => String(one ?? ""));
  const series = (Array.isArray(spec.series) ? spec.series : []).map((one: any) => ({
    name: String(one?.name ?? ""),
    values: (Array.isArray(one?.values) ? one.values : []).map((value: unknown) => {
      const read = typeof value === "string" ? Number(value.replace(",", ".")) : Number(value);
      return value === null || !Number.isFinite(read) ? null : read;
    }),
  }));
  if (!labels.length || !series.some((one: any) => one.values.some((value: unknown) => value !== null))) throw new Error(`Slide ${number}: a chart needs labels and at least one series of numbers.`);
  if (series.some((one: any) => one.values.length !== labels.length)) throw new Error(`Slide ${number}: each series needs one number per label (${labels.length}).`);
  return { kind, labels, series, showsValues: true };
}
