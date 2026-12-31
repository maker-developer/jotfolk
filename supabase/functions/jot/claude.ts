// Jot thinking with Claude. The app speaks one format (OpenAI's chat completions): its request
// is put in Claude's words here, and Claude's answer is streamed back as the app reads it, so
// the app doesn't know which model answers.

import { claudeExtras, counted, type ClaudeClient } from "../_shared/models.ts";
import { claudeImage } from "../_shared/photos.ts";
import { parted } from "./compatible.ts";

type Block = Record<string, any>;
type Turn = { role: "user" | "assistant" | "system"; content: string | Block[] };


/// The app's request as Claude takes it. What never changes goes first and is remembered
/// between requests; what changes goes last, so it doesn't spoil what's remembered.
export function claudeRequest(body: Record<string, unknown>, model: string, manual: string | null): Record<string, unknown> {
  const messages = Array.isArray(body.messages) ? body.messages as any[] : [];
  const told = messages.filter((m) => m?.role === "system" || m?.role === "developer").map((m) => String(m.content ?? "")).join("\n\n");
  const { steady: fixed, changing } = parted(told);
  const steady = [fixed, manual].filter(Boolean).join("\n\n");

  const turns = conversation(messages);
  const last = turns.at(-1);
  if (last && Array.isArray(last.content) && last.content.length) {
    last.content[last.content.length - 1] = { ...last.content.at(-1), cache_control: { type: "ephemeral" } };
  }
  if (changing) turns.push({ role: "system", content: changing });

  const tools = (Array.isArray(body.tools) ? body.tools as any[] : []).map((tool) => ({
    name: tool.function?.name,
    description: tool.function?.description ?? "",
    input_schema: tool.function?.parameters ?? { type: "object", properties: {} },
  })).filter((tool) => tool.name);
  const asked = Number(body.max_tokens);
  return {
    model,
    // What it thinks counts too, so there's room for both.
    max_tokens: Math.min((asked > 0 ? asked : 4096) + 12_000, 32_000),
    ...(steady ? { system: [{ type: "text", text: steady, cache_control: { type: "ephemeral" } }] } : {}),
    messages: turns,
    ...(tools.length ? { tools } : {}),
    thinking: { type: "adaptive", display: body.jot_thoughts === false ? "omitted" : "summarized" },
    // Work with tools deserves a thought; a plain answer, a short one.
    output_config: { effort: tools.length ? "medium" : "low" },
    ...claudeExtras(model),
  };
}

/// The conversation in Claude's turns: results of tools in one message right after the calls
/// that asked for them, each call with its result and each result with its call.
export function conversation(messages: any[]): Turn[] {
  const turns: Turn[] = [];
  let open: string[] = [];
  const close = () => {
    // A call left without its result (the app closed half way) is said so.
    if (open.length) turns.push({ role: "user", content: open.map((id) => ({ type: "tool_result", tool_use_id: id, content: "This was interrupted.", is_error: true })) });
    open = [];
  };
  let results: Block[] = [];
  const flush = () => {
    if (!results.length) return;
    const missing = open.map((id) => ({ type: "tool_result", tool_use_id: id, content: "This was interrupted.", is_error: true }));
    turns.push({ role: "user", content: [...results, ...missing] });
    results = [];
    open = [];
  };
  for (const message of messages) {
    if (message?.role === "tool") {
      const id = callID(message.tool_call_id);
      if (!open.includes(id)) continue;
      open = open.filter((other) => other !== id);
      results.push({ type: "tool_result", tool_use_id: id, content: String(message.content ?? "") || "{}" });
      continue;
    }
    if (message?.role !== "user" && message?.role !== "assistant") continue;
    flush();
    close();
    if (message.role === "user" && Array.isArray(message.content)) {
      // Its photos before its words, as Claude reads them best.
      const images = message.content.flatMap((part: any) => part?.type === "image_url" ? [claudeImage(String(part.image_url?.url ?? ""))] : []).filter(Boolean) as Block[];
      const said = message.content.filter((part: any) => part?.type === "text" && String(part.text ?? "").trim()).map((part: any) => ({ type: "text", text: String(part.text).trim() }));
      if (images.length || said.length) turns.push({ role: "user", content: [...images, ...said] });
      continue;
    }
    const text = String(message.content ?? "").trim();
    if (message.role === "user") {
      if (text) turns.push({ role: "user", content: [{ type: "text", text }] });
      continue;
    }
    const blocks: Block[] = text ? [{ type: "text", text }] : [];
    for (const call of message.tool_calls ?? []) {
      const id = callID(call.id);
      if (!call.function?.name || open.includes(id)) continue;
      blocks.push({ type: "tool_use", id, name: call.function.name, input: object(call.function.arguments) });
      open.push(id);
    }
    if (!blocks.length) continue;
    // It always starts with the person.
    if (!turns.length) turns.push({ role: "user", content: [{ type: "text", text: "(Earlier in this conversation)" }] });
    turns.push({ role: "assistant", content: blocks });
  }
  flush();
  close();
  return turns;
}

function callID(value: unknown): string {
  return String(value ?? "").replace(/[^a-zA-Z0-9_-]/g, "_") || "call";
}

function object(value: unknown): Record<string, unknown> {
  try {
    const parsed = typeof value === "string" ? JSON.parse(value || "{}") : value;
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed as Record<string, unknown> : {};
  } catch {
    return {};
  }
}

/// Claude's answer as chat completions chunks (server-sent events): words and thinking as they
/// come, each call whole at the end, then the tokens used.
export async function* chunks(stream: AsyncIterable<any>): AsyncGenerator<string> {
  const line = (value: unknown) => `data: ${JSON.stringify(value)}\n\n`;
  const delta = (fields: Record<string, unknown>, finish: string | null = null) => line({ choices: [{ index: 0, delta: fields, finish_reason: finish }] });
  let calls: { id: string; name: string; json: string; whole: boolean }[] = [];
  const at = new Map<number, number>();
  let input = 0, reading = 0, output = 0, stop = "end_turn", said = false;

  for await (const event of stream) {
    switch (event.type) {
      case "message_start": {
        const usage = event.message?.usage ?? {};
        input = (usage.input_tokens ?? 0) + (usage.cache_creation_input_tokens ?? 0) + (usage.cache_read_input_tokens ?? 0);
        reading = counted(usage.input_tokens ?? 0, usage.cache_read_input_tokens ?? 0, usage.cache_creation_input_tokens ?? 0);
        output = usage.output_tokens ?? 0;
        break;
      }
      case "content_block_start":
        if (event.content_block?.type === "tool_use") {
          at.set(event.index, calls.length);
          calls.push({ id: event.content_block.id, name: event.content_block.name, json: "", whole: false });
        } else if (event.content_block?.type === "fallback") {
          // Another model took over: what the first one was about to do isn't done.
          calls = [];
          at.clear();
        }
        break;
      case "content_block_delta":
        if (event.delta?.type === "text_delta" && event.delta.text) {
          said = true;
          yield delta({ content: event.delta.text });
        } else if (event.delta?.type === "thinking_delta" && event.delta.thinking) {
          yield delta({ reasoning: event.delta.thinking });
        } else if (event.delta?.type === "thinking_delta") {
          // It thinks in silence, and says so about once a second: passed on as a comment, so
          // nobody on the way takes the quiet for a lost connection.
          yield ": thinking\n\n";
        } else if (event.delta?.type === "input_json_delta") {
          const call = calls[at.get(event.index) ?? -1];
          if (call) call.json += event.delta.partial_json ?? "";
        }
        break;
      case "content_block_stop": {
        const call = calls[at.get(event.index) ?? -1];
        if (call) call.whole = true;
        break;
      }
      case "message_delta":
        stop = event.delta?.stop_reason ?? stop;
        output = event.usage?.output_tokens ?? output;
        break;
    }
  }
  // Declined, or cut before a call was whole: a call half written is never carried out.
  // One cut by its length goes marked, so the app says so to the model instead of doing nothing.
  const ready = stop === "refusal" ? [] : calls.map((call, index) => call.whole && !(stop === "max_tokens" && index === calls.length - 1) ? call : { ...call, json: '{"__cut":true}' });
  if (stop === "refusal" && !said) yield delta({ content: "No puedo ayudarte con eso. Prueba a pedírmelo de otra forma." });
  if (ready.length) {
    yield delta({ tool_calls: ready.map((call, index) => ({ index, id: call.id, type: "function", function: { name: call.name, arguments: call.json || "{}" } })) });
  }
  yield delta({}, ready.length ? "tool_calls" : stop === "max_tokens" ? "length" : "stop");
  yield line({ choices: [], usage: { prompt_tokens: input, completion_tokens: output, total_tokens: input + output, jot_counted_input: reading } });
  yield "data: [DONE]\n\n";
}

/// Starts an answer. It fails before anything is sent when Claude turns the request down.
export async function answer(client: ClaudeClient, request: Record<string, unknown>, signal?: AbortSignal): Promise<ReadableStream<Uint8Array>> {
  const lines = chunks(client.beta.messages.stream(request, { signal }));
  const first = await lines.next();
  const encoder = new TextEncoder();
  return new ReadableStream({
    start(controller) {
      if (!first.done) controller.enqueue(encoder.encode(first.value));
    },
    async pull(controller) {
      try {
        const next = await lines.next();
        if (next.done) controller.close(); else controller.enqueue(encoder.encode(next.value));
      } catch (error) {
        // Half way: the app is told in the stream, as OpenAI does.
        console.error("claude, half way", error);
        controller.enqueue(encoder.encode(`data: ${JSON.stringify({ error: { code: 502, message: "Jot isn't available right now. Try again in a minute.", status: "JOT_UNAVAILABLE" } })}\n\n`));
        controller.close();
      }
    },
    async cancel() { await lines.return(undefined); },
  });
}
