// node --test supabase/functions/jot/claude.test.ts
// The app's requests in Claude's words, and Claude's answers in the app's.

import { test } from "node:test";
import assert from "node:assert/strict";
import { chunks, claudeRequest, conversation } from "./claude.ts";
import { pick } from "../_shared/models.ts";

const call = (id: string, name: string, args = "{}") => ({ id, type: "function", function: { name, arguments: args } });

test("what never changes goes first, what changes goes last", () => {
  const request: any = claudeRequest({
    messages: [{ role: "system", content: "You are Jot.\n\nNow: Tuesday 01:00\n\nPages: Notas" }, { role: "user", content: "Hola" }],
    tools: [{ type: "function", function: { name: "read_page", description: "Reads", parameters: { type: "object", properties: {} } } }],
    max_tokens: 8192,
  }, "claude-opus-5-6", "MANUAL");
  assert.equal(request.system[0].text, "You are Jot.\n\nMANUAL");
  assert.deepEqual(request.system[0].cache_control, { type: "ephemeral" });
  assert.deepEqual(request.messages.at(-1), { role: "system", content: "Now: Tuesday 01:00\n\nPages: Notas" });
  assert.deepEqual(request.messages[0].content[0].cache_control, { type: "ephemeral" });
  assert.equal(request.tools[0].input_schema.type, "object");
  assert.equal(request.fallbacks, "default");
  assert.ok(!("tool_choice" in request) && !("temperature" in request));
  assert.ok(!("fallbacks" in (claudeRequest({ messages: [] }, "claude-haiku-5-5", null) as any)));
});

test("every call has its result, and every result its call", () => {
  const turns = conversation([
    { role: "assistant", content: "Hola" },
    { role: "user", content: "Lee dos" },
    { role: "assistant", tool_calls: [call("a:1", "read_page", '{"page":"x"}'), call("b", "read_page"), call("c", "read_page", "{roto")] },
    { role: "tool", tool_call_id: "a:1", content: "uno" },
    { role: "tool", tool_call_id: "nadie", content: "suelto" },
    { role: "user", content: "Sigue" },
    { role: "assistant", content: "Voy", tool_calls: [call("d", "read_page")] },
  ]);
  assert.deepEqual(turns.map((t) => t.role), ["user", "assistant", "user", "assistant", "user", "user", "assistant", "user"]);
  const uses = (turns[3].content as any[]).map((b) => b.id), results = (turns[4].content as any[]).map((b) => b.tool_use_id);
  assert.deepEqual(uses, ["a_1", "b", "c"]);
  assert.deepEqual(results.sort(), uses.sort());
  assert.deepEqual((turns[3].content as any[])[2].input, {});
  assert.equal((turns.at(-1)!.content as any[])[0].is_error, true);
});

test("while it thinks in silence, something still comes", async () => {
  async function* stream() { yield start; yield { type: "content_block_delta", index: 0, delta: { type: "thinking_delta", thinking: "" } }; yield* end("end_turn"); }
  const lines: string[] = [];
  for await (const line of chunks(stream())) lines.push(line);
  assert.equal(lines[0], ": thinking\n\n");
});

async function read(events: any[]) {
  const out: any[] = [];
  async function* stream() { yield* events; }
  for await (const line of chunks(stream())) if (line.startsWith("data:") && !line.includes("[DONE]")) out.push(JSON.parse(line.slice(6)));
  return out;
}
const use = (index: number, id: string, name: string, parts: string[], whole = true) => [
  { type: "content_block_start", index, content_block: { type: "tool_use", id, name } },
  ...parts.map((partial_json) => ({ type: "content_block_delta", index, delta: { type: "input_json_delta", partial_json } })),
  ...(whole ? [{ type: "content_block_stop", index }] : []),
];
const start = { type: "message_start", message: { usage: { input_tokens: 10, cache_read_input_tokens: 90, output_tokens: 1 } } };
const end = (stop_reason: string) => [{ type: "message_delta", delta: { stop_reason }, usage: { output_tokens: 7 } }, { type: "message_stop" }];

test("an answer with thinking, words and calls comes out as the app reads it", async () => {
  const out = await read([start,
    { type: "content_block_delta", index: 0, delta: { type: "thinking_delta", thinking: "Miro" } },
    { type: "content_block_delta", index: 1, delta: { type: "text_delta", text: "Voy." } },
    ...use(2, "t1", "read_page", ['{"pa', 'ge":"x"}']), ...use(3, "t2", "list_tasks", []), ...end("tool_use")]);
  assert.equal(out[0].choices[0].delta.reasoning, "Miro");
  assert.equal(out[1].choices[0].delta.content, "Voy.");
  assert.deepEqual(out[2].choices[0].delta.tool_calls.map((c: any) => [c.index, c.id, c.function.arguments]), [[0, "t1", '{"page":"x"}'], [1, "t2", "{}"]]);
  assert.equal(out[3].choices[0].finish_reason, "tool_calls");
  assert.deepEqual(out[4].usage, { prompt_tokens: 100, completion_tokens: 7, total_tokens: 107, jot_counted_input: 19 });
});

test("a call that was cut, or left by a model that was replaced, isn't carried out", async () => {
  const cut = await read([start, ...use(0, "t1", "read_page", ["{}"]), ...use(1, "t2", "write_page", ['{"te'], false), ...end("max_tokens")]);
  assert.deepEqual(cut.flatMap((c) => c.choices[0]?.delta.tool_calls ?? []).map((c: any) => [c.id, c.function.arguments]), [["t1", "{}"], ["t2", '{"__cut":true}']]);
  const replaced = await read([start, ...use(0, "old", "trash_page", ["{}"]), { type: "content_block_start", index: 1, content_block: { type: "fallback" } },
    ...use(2, "new", "read_page", ["{}"]), ...end("tool_use")]);
  assert.deepEqual(replaced.flatMap((c) => c.choices[0]?.delta.tool_calls ?? []).map((c: any) => c.id), ["new"]);
  const refused = await read([start, ...use(0, "t1", "read_page", ["{}"]), ...end("refusal")]);
  assert.match(refused[0].choices[0].delta.content, /No puedo/);
  assert.ok(!refused.some((c) => c.choices[0]?.delta.tool_calls));
});

test("the model picked is used when its key is there; else, the first that can", () => {
  assert.equal(pick("opus", () => true)?.model, "claude-opus-5-6");
  assert.equal(pick("sonnet", () => true)?.model, "claude-sonnet-5-6");
  assert.equal(pick("opus", (s) => s === "openai")?.id, "luna");
  assert.equal(pick(null, (s) => s === "claude")?.id, "haiku");
  assert.equal(pick("nada", () => true)?.id, "ember");
  assert.equal(pick("luna", () => false), null);
});
