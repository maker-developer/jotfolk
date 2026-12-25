// node --test supabase/functions/jot/compatible.test.ts
// The app's requests as Meta and OpenAI take them, and the pictures.

import { test } from "node:test";
import assert from "node:assert/strict";
import { breathing, ordered, prepare } from "./compatible.ts";
import { draw, markOf, PictureError, shapeOf } from "../_shared/pictures.ts";
import { MODELS, pick } from "../_shared/models.ts";

const ember = MODELS.find((m) => m.id === "ember")!, luna = MODELS.find((m) => m.id === "luna")!;
const tools = [{ type: "function", function: { name: "read_page", parameters: { type: "object", properties: {} } } }];

test("without a choice it's Muse Ember, and without its key the next there is", () => {
  assert.equal(MODELS[0].id, "ember");
  assert.equal(pick(null, () => true)?.id, "ember");
  assert.equal(pick(null, (s) => s !== "meta")?.id, "luna");
  assert.equal(pick("ember", (s) => s === "claude")?.id, "haiku");
  assert.equal(pick("opus", () => true)?.id, "opus");
});

test("Muse always thinks, but only as much as it's worth", () => {
  const words: any = prepare({ messages: [{ role: "user", content: "Hola" }], max_tokens: 700, jot_thoughts: true, algo: 1 }, ember, "MANUAL");
  assert.equal(words.model, "muse-ember-1.1");
  assert.equal(words.reasoning_effort, "low");
  assert.equal(words.max_completion_tokens, 6_700);
  assert.ok(!("max_tokens" in words) && !("algo" in words) && !("jot_thoughts" in words));
  const work: any = prepare({ messages: [], tools, tool_choice: "auto", max_tokens: 90_000 }, ember, "MANUAL");
  assert.equal(work.reasoning_effort, "medium");
  assert.equal(work.max_completion_tokens, 22_000);
  assert.ok(!("tool_choice" in work));
  // "none" would be turned down.
  assert.equal((prepare({ messages: [], tools, jot_thoughts: false }, ember, "") as any).reasoning_effort, "minimal");
  // On a call there's somebody waiting.
  assert.equal((prepare({ messages: [], tools, jot_call: true }, ember, "") as any).reasoning_effort, "low");
});

test("with Muse what never changes goes first and what changes last, so it's remembered", () => {
  const talk = [{ role: "user", content: "Hola" }, { role: "assistant", content: "", tool_calls: [{ id: "a" }] }, { role: "tool", tool_call_id: "a", content: "{}" }];
  const at = (hour: string) => (prepare({ messages: [{ role: "system", content: `You are Jot.\n\nNow: ${hour}\n\nPages: Notas` }, ...talk], tools, jot_manual: true }, ember, "MANUAL") as any).messages;
  const one = at("01:00"), two = at("01:01");
  assert.deepEqual(one[0], { role: "system", content: "You are Jot.\n\nMANUAL" });
  assert.deepEqual(one.slice(1, 4), talk);
  assert.deepEqual(one.at(-1), { role: "developer", content: "Now: 01:00\n\nPages: Notas" });
  assert.deepEqual(one.slice(0, -1), two.slice(0, -1));
  // Nothing that changes: nothing at the end.
  assert.deepEqual(ordered([{ role: "system", content: "Resume." }, { role: "user", content: "x" }], ""), [{ role: "system", content: "Resume." }, { role: "user", content: "x" }]);
  // As before, if it's asked so.
  assert.match((prepare({ messages: [{ role: "system", content: "Jot\n\nNow: 1" }], jot_manual: true }, ember, "MANUAL", false) as any).messages[0].content, /Now: 1\n\nMANUAL/);
});

test("OpenAI's goes on as it was", () => {
  const work: any = prepare({ messages: [{ role: "system", content: "Jot" }], tools, tool_choice: "auto", jot_manual: true }, luna, "MANUAL");
  assert.equal(work.reasoning_effort, "none");
  assert.equal(work.tool_choice, "auto");
  assert.equal(work.max_completion_tokens, 4096);
  assert.equal(work.messages[0].content, "Jot\n\nMANUAL");
});

test("a sign of life while it thinks, and never inside a line", async () => {
  const say = new TextEncoder(), wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
  const slow = new ReadableStream<Uint8Array>({ async start(controller) {
    await wait(70);
    controller.enqueue(say.encode('data: {"a":'));
    await wait(70);
    controller.enqueue(say.encode("1}\n\n"));
    controller.close();
  } });
  let all = "";
  for await (const piece of breathing(slow, 25) as any) all += new TextDecoder().decode(piece);
  assert.ok(all.startsWith(": thinking\n\n"));
  assert.ok(all.includes('data: {"a":1}\n\n'));
});

test("pictures go to Meta when there's its key, and to OpenAI when there isn't", async () => {
  const asked: any[] = [];
  const ask = (async (url: string, options: any) => { asked.push({ url, body: JSON.parse(options.body), key: options.headers.Authorization }); return Response.json({ data: [{ b64_json: "AAAA" }] }); }) as any;
  const made = await draw("Un faro", "landscape", { meta: "m", openai: "o" }, await markOf("ABC"), ask);
  assert.deepEqual(made, { base64: "AAAA", type: "image/jpeg", model: "muse-image-2.0", prompt: "Un faro" });
  assert.equal(asked[0].url, "https://api.meta.ai/v1/images/generations");
  assert.equal(asked[0].body.size, "1536x1024");
  assert.equal(asked[0].body.safety_identifier.length, 64);
  assert.ok(!JSON.stringify(asked[0]).includes("ABC") && !("quality" in asked[0].body));
  await draw("Un faro", shapeOf("cualquiera"), { meta: "", openai: "o" }, undefined, ask);
  assert.equal(asked[1].url, "https://api.openai.com/v1/images/generations");
  assert.equal(asked[1].body.size, "1024x1024");
});

test("what the service won't draw is told apart from what went wrong", async () => {
  const no = (status: number, code: string) => (async () => Response.json({ error: { code, message: "x" } }, { status })) as any;
  await assert.rejects(draw("x", "square", { meta: "m", openai: "" }, undefined, no(400, "content_policy_violation")), (e: any) => e instanceof PictureError && e.refused);
  await assert.rejects(draw("x", "square", { meta: "m", openai: "" }, undefined, no(402, "billing_not_configured")), (e: any) => !e.refused && e.status === 402);
  await assert.rejects(draw("  ", "square", { meta: "m", openai: "" }, undefined, no(200, "")), (e: any) => e.status === 400);
  await assert.rejects(draw("x", "square", { meta: "", openai: "" }), (e: any) => e.status === 503);
});
