// Agents thinking with Claude. The engine speaks OpenAI's Responses: it asks for an answer,
// comes back for it, and OpenAI keeps the conversation. Claude keeps nothing and answers while
// one waits, so here the conversation lives in the run's state and the answer is made when the
// engine comes back for it. Seen from the engine, both work alike.

import { claudeExtras, type ClaudeClient } from "../_shared/models.ts";
import { claudeImage } from "../_shared/photos.ts";
import type { RunState } from "./prompt.ts";

type Block = Record<string, any>;

/// What a run keeps while it thinks with Claude.
export type Talk = {
  system: string;
  messages: { role: "user" | "assistant"; content: Block[] }[];
  /** How many answers were asked for; the last one is `claude-<n>`. */
  asked: number;
  /** The last answer, once made, as the engine reads it. */
  answer?: any;
  /** The container its code runs in, to go on in the same one. */
  container?: string;
  /** What was made before a pause of Anthropic's own tools, and how many there have been. */
  begun?: any[];
  pauses?: number;
  /** Answers cut in a row for taking longer than a wake. */
  cuts?: number;
};

/// Below this there's no time for an answer worth starting: it waits for the next wake.
const ENOUGH_MS = 50_000;
const OUTPUT_TOKENS = 24_000;
/// Times one answer may go on after a pause of Anthropic's own tools.
const PAUSES = 8;
const PIECES = "\n\nWrite long content in pieces: at most about 1200 words in one create_page, append_to_page or replace_page_content, and as many calls as it takes.";

export type Clock = { now(): number; deadline: number };

/// Stands where the engine's `openai` does.
export function claude(client: ClaudeClient, state: () => RunState, clock: Clock) {
  return async (method: "GET" | "POST", _path: string, body?: any): Promise<any> => {
    const kept = state();
    if (method === "POST") {
      if (!body.previous_response_id || !kept.talk) kept.talk = { system: String(body.instructions ?? "") + PIECES, messages: [], asked: 0 };
      const talk = kept.talk;
      take(talk, body.input ?? []);
      talk.asked += 1;
      talk.answer = undefined;
      return { id: `claude-${talk.asked}`, status: "queued" };
    }
    const talk = kept.talk;
    if (!talk) return { id: "claude-0", status: "failed", error: { message: "This work's conversation was lost. Ask for it again." } };
    if (talk.answer) return talk.answer;
    if (clock.deadline - clock.now() < ENOUGH_MS) return { id: `claude-${talk.asked}`, status: "later" };
    return await think(client, talk, String(body?.model ?? ""), body?.tools ?? [], clock);
  };
}

/// Adds to the conversation what the engine says: words, and results of calls.
export function take(talk: Talk, input: any[]): void {
  const add = (role: "user" | "assistant", blocks: Block[]) => {
    const last = talk.messages.at(-1);
    if (last?.role === role && role === "user") last.content.push(...blocks); else talk.messages.push({ role, content: blocks });
  };
  for (const item of input) {
    if (item?.type === "function_call_output") add("user", [{ type: "tool_result", tool_use_id: item.call_id, content: String(item.output ?? "{}") }]);
    else if (item?.role === "user" && Array.isArray(item.content)) {
      const blocks = item.content.flatMap((part: any) => part?.type === "input_image" ? [claudeImage(String(part.image_url ?? ""))]
        : part?.type === "input_text" && String(part.text ?? "").trim() ? [{ type: "text", text: String(part.text).trim() }] : []).filter(Boolean);
      if (blocks.length) add("user", blocks);
    } else if (item?.role === "user" || item?.role === "assistant") {
      const text = String(item.content ?? "").trim();
      if (text) add(item.role, [{ type: "text", text }]);
    }
  }
  if (talk.messages[0]?.role === "assistant") talk.messages.unshift({ role: "user", content: [{ type: "text", text: "(Earlier in this thread)" }] });
}

/// The engine's tools in Claude's words, with Anthropic's own for the web and for code.
export function claudeTools(tools: any[]): Block[] {
  return tools.map((tool) => {
    if (tool.type === "web_search") return { type: "web_search_20260318", name: "web_search", max_uses: 8 };
    if (tool.type === "code_interpreter") return { type: "code_execution_20260521", name: "code_execution" };
    return { name: tool.name, description: tool.description, input_schema: tool.parameters };
  });
}

async function think(client: ClaudeClient, talk: Talk, model: string, tools: any[], clock: Clock): Promise<any> {
  const id = `claude-${talk.asked}`;
  const usage = { input_tokens: 0, output_tokens: 0 };
  const output: any[] = talk.begun ?? [];
  const extras = claudeExtras(model);
  while (true) {
    const stopper = new AbortController();
    const timer = setTimeout(() => stopper.abort(), Math.max(1, clock.deadline - clock.now() - 6_000));
    let message: any;
    try {
      message = await client.beta.messages.stream({
        model,
        // One that kept not fitting in a wake gets less room, and is then told to go in parts.
        max_tokens: (talk.cuts ?? 0) > 1 ? 5_000 : OUTPUT_TOKENS,
        cache_control: { type: "ephemeral" },
        system: [{ type: "text", text: talk.system, cache_control: { type: "ephemeral" } }],
        messages: talk.messages,
        tools: claudeTools(tools),
        // The conversation only grows, so what it thought stays valid; if it ever weren't, it's
        // left out instead of stopping the work.
        thinking: { type: "adaptive", display: "summarized", block_binding: { prefix_mismatch_behavior: "drop_block" } },
        output_config: { effort: (talk.cuts ?? 0) > 0 ? "low" : "medium" },
        ...(talk.container ? { container: talk.container } : {}),
        ...extras,
        betas: [...(extras.betas ?? []), "thinking-binding-controls-2026-08-01"],
      }, { signal: stopper.signal }).finalMessage();
    } catch (error) {
      if (!stopper.signal.aborted) throw error;
      return cut(talk, id);
    } finally {
      clearTimeout(timer);
    }
    talk.cuts = 0;
    if (message.container?.id) talk.container = message.container.id;
    usage.input_tokens += (message.usage?.input_tokens ?? 0) + (message.usage?.cache_creation_input_tokens ?? 0) + (message.usage?.cache_read_input_tokens ?? 0);
    usage.output_tokens += message.usage?.output_tokens ?? 0;

    if (message.stop_reason === "refusal") {
      return talk.answer = { id, status: "failed", error: { message: "Claude declined this request." }, usage };
    }
    const isCut = message.stop_reason === "max_tokens";
    const content = echoed(message.content ?? [], isCut);
    talk.messages.push({ role: "assistant", content });
    output.push(...content.flatMap(item));
    if (message.stop_reason === "pause_turn") {
      // Its own tools aren't done yet: asked again as it is, now or in the next wake.
      talk.pauses = (talk.pauses ?? 0) + 1;
      if (talk.pauses > PAUSES) return talk.answer = { id, status: "failed", error: { message: "The web didn't answer in time. Try again." }, usage };
      if (clock.deadline - clock.now() > ENOUGH_MS) continue;
      talk.begun = output;
      return { id, status: "later" };
    }
    talk.begun = undefined;
    talk.pauses = 0;
    return talk.answer = isCut
      ? { id, status: "incomplete", incomplete_details: { reason: "max_output_tokens" }, output, usage }
      : { id, status: "completed", output, usage };
  }
}

/// An answer that didn't fit in a wake is asked for again, shorter each time.
function cut(talk: Talk, id: string): any {
  talk.cuts = (talk.cuts ?? 0) + 1;
  if (talk.cuts >= 4) return { id, status: "failed", error: { message: "This is taking too long. Ask for it in smaller parts." } };
  return { id, status: "later" };
}

/// What goes back to Claude of what it answered: all of it as it came, except what a model that
/// was replaced half way left behind, and a call that was cut before its end.
export function echoed(content: Block[], isCut: boolean): Block[] {
  const change = content.map((block) => block.type).lastIndexOf("fallback");
  const answered = new Set(content.filter((block) => block.tool_use_id).map((block) => block.tool_use_id));
  let kept = content.filter((block, index) => index >= change || !(["thinking", "redacted_thinking", "tool_use"].includes(block.type)
    || (block.type === "server_tool_use" && !answered.has(block.id))));
  if (isCut) {
    kept = kept.filter((block) => block.type !== "tool_use" && !(block.type === "server_tool_use" && !answered.has(block.id)));
    while (["thinking", "redacted_thinking"].includes(kept.at(-1)?.type)) kept = kept.slice(0, -1);
  }
  return kept.length ? kept : [{ type: "text", text: "(cut off)" }];
}

/// A block of Claude's as an item of OpenAI's, for the engine.
function item(block: Block): any[] {
  switch (block.type) {
    case "text": return block.text ? [{ type: "message", content: [{ type: "output_text", text: block.text }] }] : [];
    case "thinking": return block.thinking ? [{ type: "reasoning", summary: [{ text: block.thinking }] }] : [];
    case "tool_use": return [{ type: "function_call", call_id: block.id, name: block.name, arguments: JSON.stringify(block.input ?? {}) }];
    case "server_tool_use":
      if (block.name === "web_search") return [{ type: "web_search_call", action: { type: "search", query: block.input?.query } }];
      return [{ type: "code_interpreter_call", code: String(block.input?.code ?? block.input?.command ?? "") }];
    default: return [];
  }
}
