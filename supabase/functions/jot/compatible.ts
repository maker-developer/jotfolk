// The app's request for the services that speak Chat Completions: Meta's and OpenAI's. They differ
// in what they take, above all about thinking.
// https://dev.meta.ai/docs/protocols/chat-completions

import type { Model } from "../_shared/models.ts";
import { withWords } from "../_shared/photos.ts";

/// Room for a file or a long page in one go; the app asks for less when it needs less.
const MAX_OUTPUT_TOKENS = 16_000;
/// Muse thinks inside the same count, so it gets room of its own for it.
const THINKING_ROOM = 6_000;
const ALLOWED_FIELDS = new Set(["messages", "tools", "tool_choice", "max_tokens"]);
// Also read, never sent on: jot_thoughts, jot_manual, jot_call.

/// The request as the service gets it: the app's conversation, the server's model, a capped
/// length, and the settings that keep each service's models on track.
/// - Parameter inOrder: for Meta, what never changes first and what changes last (see `ordered`).
export function prepare(body: Record<string, unknown>, picked: Model, manual: string, inOrder = true): Record<string, unknown> {
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(body)) {
    if (ALLOWED_FIELDS.has(key)) clean[key] = value;
  }
  const asked = Number(clean.max_tokens ?? 4096);
  delete clean.max_tokens;
  const isMeta = picked.service === "meta";
  // Reasoning models take max_completion_tokens, not max_tokens.
  clean.max_completion_tokens = Math.min(Number.isFinite(asked) && asked > 0 ? asked : 4096, MAX_OUTPUT_TOKENS) + (isMeta ? THINKING_ROOM : 0);
  clean.model = picked.model;
  // The app's chat asks for the manual of the app the agents read too, so both know it alike.
  if (body.jot_manual === true && Array.isArray(clean.messages)) clean.messages = withManual(clean.messages, manual);
  if (isMeta && inOrder && Array.isArray(body.messages)) clean.messages = ordered(body.messages, body.jot_manual === true ? manual : "");
  if (isMeta && !inOrder && Array.isArray(clean.messages)) clean.messages = withWords(clean.messages);
  clean.stream = true;
  clean.stream_options = { include_usage: true };
  const hasTools = Array.isArray(clean.tools) && clean.tools.length > 0;
  if (isMeta) {
    // Left alone it thinks as hard as it can, which is slow and dear. With tools it's work, and a
    // middling amount pays for itself; for words alone, or with somebody waiting on the phone, a
    // little. It can't be told not to.
    clean.reasoning_effort = body.jot_thoughts === false ? "minimal" : hasTools && body.jot_call !== true ? "medium" : "low";
    // "auto" is the only choice it takes, and it's what it does.
    delete clean.tool_choice;
  } else {
    // With tools, OpenAI's chat completions only take reasoning off for this model; without
    // them, short reasoning keeps answers quick and cheap.
    clean.reasoning_effort = hasTools || body.jot_thoughts === false ? "none" : "low";
  }
  return clean;
}

/// Where the app's instructions end and what changes at every message begins (the hour, the pages,
/// the one that's open): AssistantTools.context() starts with it.
const CHANGING = "\n\nNow: ";

export function parted(told: string): { steady: string; changing: string } {
  const at = told.indexOf(CHANGING);
  return at < 0 ? { steady: told, changing: "" } : { steady: told.slice(0, at), changing: told.slice(at).trim() };
}

/// The conversation so that what was read before is remembered, which costs Meta a thirty-fifth:
/// it's remembered from the start up to the first word that changed, so what changes goes last. Its
/// developer messages count for their role and not for their place.
/// https://dev.meta.ai/docs/prompt-caching and /docs/protocols/chat-completions
export function ordered(messages: any[], manual: string): unknown[] {
  const isTold = (m: any) => m?.role === "system" || m?.role === "developer";
  const { steady, changing } = parted(messages.filter(isTold).map((m) => String(m.content ?? "")).join("\n\n"));
  const first = [steady, manual].filter(Boolean).join("\n\n");
  return [
    ...(first ? [{ role: "system", content: first }] : []),
    ...messages.filter((m) => !isTold(m)),
    ...(changing ? [{ role: "developer", content: changing }] : []),
  ];
}

/// The conversation with the app's manual after its first system message (or as one).
export function withManual(messages: unknown[], manual: string): unknown[] {
  const copy = [...messages];
  const first = copy.findIndex((m: any) => m?.role === "system" || m?.role === "developer");
  if (first >= 0 && typeof (copy[first] as any).content === "string") {
    copy[first] = { ...(copy[first] as any), content: `${(copy[first] as any).content}\n\n${manual}` };
  } else {
    copy.unshift({ role: "system", content: manual });
  }
  return copy;
}

/// The same stream, with a sign of life while the model thinks in silence, so nobody on the way
/// takes it for dead. A comment of the event stream's, only between lines: the app doesn't see it.
export function breathing(stream: ReadableStream<Uint8Array>, every = 10_000): ReadableStream<Uint8Array> {
  const reader = stream.getReader(), breath = new TextEncoder().encode(": thinking\n\n");
  let isBetween = true;
  let next: Promise<ReadableStreamReadResult<Uint8Array>> | null = null;
  return new ReadableStream({
    async pull(controller) {
      next ??= reader.read();
      let timer: ReturnType<typeof setTimeout> | undefined;
      const quiet = new Promise<"quiet">((resolve) => { timer = setTimeout(() => resolve("quiet"), every); });
      const got = await Promise.race([next, quiet]).finally(() => clearTimeout(timer));
      if (got === "quiet") {
        if (isBetween) return controller.enqueue(breath);
        // In the middle of a line: it waits for the rest.
        const rest = await next;
        next = null;
        return pass(rest, controller);
      }
      next = null;
      pass(got, controller);
    },
    cancel(reason) { return reader.cancel(reason); },
  });

  function pass(got: ReadableStreamReadResult<Uint8Array>, controller: ReadableStreamDefaultController<Uint8Array>) {
    if (got.done) return controller.close();
    isBetween = got.value.length > 0 ? got.value[got.value.length - 1] === 10 : isBetween;
    controller.enqueue(got.value);
  }
}
