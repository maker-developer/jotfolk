// The pictures inside what an agent writes with the app closed: a slide's, or those said among a
// text's words, ![what it shows](draw: its description). Each is drawn and kept in the person's files,
// and the block says which file it is; the app puts it in the page when it next opens (the app's
// AwaitedPictures.swift). Said the same way as the app's own tools (JotfolkCore's PictureLines.swift).

import type { NewBlock } from "./office.ts";

export type Shape = "square" | "portrait" | "landscape";
export type Draw = (owner: string, prompt: string, shape: Shape) => Promise<{ file: string; prompt: string }>;
export type Picture = { words: string; source: string };
export type Piece = { words: string } | { picture: Picture };

/// The most that are drawn for one call, how many at a time, and how long before no more are begun:
/// a run's turn ends, and what's half drawn by then would be paid for twice.
export const MOST_DRAWN = 8;
const AT_ONCE = 4, PATIENCE_MS = 45_000;

const FILE = /^([0-9a-f-]{36})\/([0-9a-f]{64})$/i;

/// A file of the person's own, and no one else's.
export function fileOf(source: string, owner: string): string | null {
  const found = FILE.exec(source.trim());
  return found && found[1].toLowerCase() === owner.toLowerCase() ? source.trim().toLowerCase() : null;
}

/// What a source asks to be drawn; null when it names a picture there is.
export function drawingOf(picture: Picture): string | null {
  if (!/^draw:/i.test(picture.source)) return null;
  return picture.source.slice(5).trim() || picture.words || null;
}

/// The text in order, its pictures apart from its words. Code is left as it is.
export function pieces(text: string): Piece[] {
  const out: Piece[] = [];
  let words: string[] = [], isCode = false;
  const flush = () => {
    const said = words.join("\n").replace(/^\n+|\n+$/g, "");
    if (said.trim()) out.push({ words: said });
    words = [];
  };
  for (const line of text.split(/\r?\n/)) {
    if (line.trim().startsWith("```")) isCode = !isCode;
    let rest = line, had = false;
    for (let found; !isCode && (found = next(rest)); rest = rest.slice(found.end)) {
      had = true;
      if (!onlyMarks(rest.slice(0, found.start))) words.push(rest.slice(0, found.start));
      flush();
      out.push({ picture: found.picture });
    }
    if (!had || !onlyMarks(rest)) words.push(rest);
  }
  flush();
  return out;
}

/// The first picture of a line. What it's to be drawn from may have brackets of its own.
function next(line: string): { start: number; end: number; picture: Picture } | null {
  const start = line.indexOf("![");
  if (start < 0 || line[start - 1] === "`") return null;
  const middle = line.indexOf("](", start + 2);
  if (middle < 0) return null;
  let depth = 1, end = line.lastIndexOf(")");
  for (let at = middle + 2; at < line.length; at++) {
    if (line[at] === "(") depth++;
    else if (line[at] === ")" && --depth === 0) { end = at; break; }
  }
  if (end < middle + 2) return null;
  const source = line.slice(middle + 2, end).trim();
  return source ? { start, end: end + 1, picture: { words: line.slice(start + 2, middle).trim(), source } } : null;
}

/// Nothing, or only what would make a list, a quote or a centered line of the picture.
const onlyMarks = (text: string) => /^([-*+•>]|\d+[.)]|\{[a-z]+\})?$/i.test(text.trim());

/// A text as blocks, its pictures as blocks of their own where they were said.
export function withPictures(text: string, read: (words: string) => NewBlock[]): NewBlock[] {
  if (!text.includes("![")) return read(text);
  return pieces(text).flatMap((piece) => "words" in piece ? read(piece.words) : FILE.test(piece.picture.source) ? [pictureBlock(piece.picture)] : []);
}

function pictureBlock(picture: Picture): NewBlock {
  return { type: "image", text: picture.words, rich: "", indent: 0, checked: false, payload: btoa(JSON.stringify({ file: picture.source })) };
}

/// What came of a call's pictures, for its answer: the files made, and what couldn't be had.
export type Told = { made?: { image: string; shows: string }[]; missing?: string[] };

/// The call with every picture it asks for made, and its words changed to say which file each is.
/// Nothing here fails the call: a page without one of its pictures is better than no page, and it's said.
export async function drawn(args: Record<string, unknown>, owner: string, draw: Draw | undefined, now: () => number = Date.now): Promise<{ args: Record<string, unknown>; told: Told | null }> {
  const wishes = new Map<string, { prompt: string; shape: Shape; file?: string }>(), missing: string[] = [];
  const key = (prompt: string, shape: Shape) => `${shape} ${prompt}`;
  /// Each picture said, by how it's asked for; `answer` is null on the first look, when it's only noted.
  const settle = (picture: Picture, shape: Shape, isLast: boolean): string | null => {
    const prompt = drawingOf(picture)?.slice(0, 4000);
    if (!prompt) {
      const file = fileOf(picture.source, owner);
      if (!file && isLast) missing.push(`“${picture.source.slice(0, 80)}”: no such picture. Use an image you've been given, or say in draw what it should show.`);
      return file;
    }
    if (isLast) return wishes.get(key(prompt, shape))?.file ?? null;
    if (!wishes.has(key(prompt, shape))) wishes.set(key(prompt, shape), { prompt, shape });
    return null;
  };
  look(args, (picture, shape) => settle(picture, shape, false));
  const all = [...wishes.values()], began = now();
  if (all.length > MOST_DRAWN) missing.push(`Only ${MOST_DRAWN} are drawn for one call: ask for the other ${all.length - MOST_DRAWN} in the next.`);
  if (all.length && !draw) missing.push("Pictures can't be made here.");
  const waiting = draw ? all.slice(0, MOST_DRAWN) : [];
  await Promise.all(Array.from({ length: AT_ONCE }, async () => {
    for (let wish; (wish = waiting.shift());) {
      if (now() - began > PATIENCE_MS) { missing.push(`“${wish.prompt.slice(0, 60)}”: there was no time left for it. Ask for it in another call.`); continue; }
      try {
        wish.file = (await draw!(owner, wish.prompt, wish.shape)).file;
      } catch (error) {
        missing.push(`“${wish.prompt.slice(0, 60)}”: ${error instanceof Error ? error.message.slice(0, 200) : "it couldn't be made this time."}`);
      }
    }
  }));
  const done = look(args, (picture, shape) => settle(picture, shape, true));
  const made = all.flatMap((wish) => wish.file ? [{ image: wish.file, shows: wish.prompt.slice(0, 60) }] : []);
  return { args: done, told: made.length || missing.length ? { ...(made.length ? { made } : {}), ...(missing.length ? { missing } : {}) } : null };
}

/// Every picture in a call, each changed for the file it is, or taken out.
function look(args: Record<string, unknown>, change: (picture: Picture, shape: Shape) => string | null): Record<string, unknown> {
  const out = { ...args };
  if (typeof out.content === "string" && out.content.includes("![")) out.content = replaced(out.content, (picture) => change(picture, "landscape"));
  if (Array.isArray(out.slides)) {
    out.slides = out.slides.map((one) => {
      if (!one || typeof one !== "object") return one;
      const slide: Record<string, unknown> = { ...one as Record<string, unknown> };
      let source = String(slide.image ?? "").trim();
      const wish = String(slide.draw ?? "").trim();
      // One written among a slide's words is the slide's own.
      for (const field of ["text", "left", "right", "caption", "subtitle"]) {
        const text = slide[field];
        if (typeof text !== "string" || !text.includes("![")) continue;
        const first = pieces(text).find((piece) => "picture" in piece) as { picture: Picture } | undefined;
        if (!first) continue;
        slide[field] = replaced(text, () => null).trim();
        if (!source && !wish) source = drawingOf(first.picture) ? `draw: ${drawingOf(first.picture)}` : first.picture.source;
      }
      delete slide.draw;
      delete slide.image;
      if (source || wish) {
        const file = change({ words: "", source: source || `draw: ${wish}` }, shapeOf(slide));
        if (file) slide.image = file;
      }
      return slide;
    });
  }
  return out;
}

/// Beside its words, the picture stands; alone, it fills the slide.
function shapeOf(slide: Record<string, unknown>): Shape {
  const has = (field: string) => Boolean(String(slide[field] ?? "").trim());
  switch (String(slide.layout ?? "").replace(/_/g, "").toLowerCase()) {
    case "pictureright": case "pictureleft": return "portrait";
    case "": case "content": case "title": case "section": case "closing": case "picturefull": return has("text") || has("subtitle") ? "portrait" : "landscape";
    default: return "landscape";
  }
}

function replaced(text: string, change: (picture: Picture) => string | null): string {
  let isCode = false;
  return text.split("\n").map((line) => {
    if (line.trim().startsWith("```")) isCode = !isCode;
    let out = "", rest = line;
    for (let found; !isCode && (found = next(rest)); rest = rest.slice(found.end)) {
      const file = change(found.picture);
      out += rest.slice(0, found.start) + (file ? `![${found.picture.words}](${file})` : "");
    }
    return out + rest;
  }).join("\n");
}
