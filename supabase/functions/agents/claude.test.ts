// node --test supabase/functions/agents/claude.test.ts
// A run that thinks with Claude: the conversation kept in its state, whatever the wakes.

import { test } from "node:test";
import assert from "node:assert/strict";
import { echoed } from "./claude.ts";
import { advance, OpenAIError, type Engine } from "./engine.ts";
import type { Agent, Run } from "./prompt.ts";

const ID = "44444444-4444-4444-8444-444444444444";
const agent: Agent = { id: "a1", owner_id: "11111111-1111-4111-8111-111111111111", name: "Nora", instructions: "Escribe lo que te pidan.", schedule: null,
  can_write: true, write_root: null, web: true, time_zone: "UTC", memory: [] };
const run = (request = "Hazlo"): Run => ({ id: "r1", agent_id: "a1", owner_id: agent.owner_id, trigger: "chat", request, status: "running", state: {}, steps: 0, input_tokens: 0, output_tokens: 0 });
const use = (id: string, name: string, input: unknown) => ({ type: "tool_use", id, name, input });
const said = (content: any[], stop_reason = "tool_use", more = {}) => ({ content, stop_reason, usage: { input_tokens: 10, cache_read_input_tokens: 5, output_tokens: 3 }, ...more });

/// Claude answers from a script; "slow" is an answer that never fits in a wake.
function world(script: any[]) {
  const asked: any[] = [], steps: any[] = [], saves: any[] = [];
  const env: Engine = {
    model: "gpt-6-luna", now: () => Date.now(), sleep: async () => {},
    async openai() { throw new Error("not OpenAI's turn"); },
    async modelFor() { return { service: "claude", model: "claude-opus-5-6" }; },
    claude: { beta: { messages: { stream(body: any, options: any) {
      asked.push(structuredClone(body));
      const next = script.shift();
      return { async *[Symbol.asyncIterator]() {}, finalMessage: () => new Promise((resolve, reject) => {
        if (next instanceof Error) reject(next);
        else if (next === "slow") options.signal.addEventListener("abort", () => reject(new Error("aborted")));
        else if (!next) reject(new OpenAIError("no more script", 400)); else resolve(next);
      }) } as any;
    } } } },
    async rpc(name, args) {
      if (name === "page_create_as") return { id: ID, title: args.p_title, blocks: ["b1"] };
      return [];
    },
    async recordUser() { return agent.owner_id; }, async pageTitle() { return null; }, async blockPage() { return null; }, async addChange() {}, async saveMemory() {},
    async loadAgent() { return agent; }, async saveRun(_r, patch) { saves.push(structuredClone(patch)); return true; },
    async addStep(_r, step) { steps.push(step); }, async finishedAgent() {},
  };
  return { env, asked, steps, saves };
}

test("a whole run: thinks, writes, finishes, and the conversation only grows", async () => {
  const thought = { type: "thinking", thinking: "Primero la página", signature: "s" };
  const w = world([
    said([thought, use("c1", "create_page", { title: "Uno", parent: "top" }), use("c2", "create_page", { title: "Dos", parent: "top" })]),
    said([use("c3", "finish", { summary: "Hecho." })]),
  ]);
  const r = run();
  await advance(r, w.env, Date.now() + 115_000);
  assert.equal(w.saves.at(-1).status, "done");
  assert.equal(w.saves.at(-1).summary, "Hecho.");
  assert.equal(w.asked[0].model, "claude-opus-5-6");
  assert.equal(w.asked[1].system[0].text, w.asked[0].system[0].text);
  assert.deepEqual(w.asked[1].messages.slice(0, 1), w.asked[0].messages);
  assert.deepEqual(w.asked[1].messages[1].content[0], thought);
  assert.deepEqual(w.asked[1].messages[2].content.map((b: any) => b.tool_use_id), ["c1", "c2"]);
  const tools = w.asked[0].tools;
  assert.ok(tools.some((t: any) => t.type === "web_search_20260318") && tools.some((t: any) => t.type === "code_execution_20260521"));
  assert.ok(tools.find((t: any) => t.name === "create_page").input_schema);
  assert.deepEqual([r.input_tokens, r.output_tokens], [30, 6]);
});

test("a question to the person, and the answer in another wake", async () => {
  const w = world([said([use("c1", "ask_user", { question: "¿Cuál?" })]), said([use("c2", "finish", { summary: "Ya." })])]);
  const r = run();
  await advance(r, w.env, Date.now() + 115_000);
  assert.equal(w.saves.at(-1).status, "waiting");
  r.state = JSON.parse(JSON.stringify(r.state));
  r.state.answer = "La primera";
  await advance(r, w.env, Date.now() + 115_000);
  assert.equal(w.asked.length, 2, "the first answer isn't asked for again");
  assert.match(w.asked[1].messages.at(-1).content[0].content, /La primera/);
  assert.equal(w.saves.at(-1).status, "done");
});

test("with little time left it waits for the next wake", async () => {
  const w = world([said([use("c1", "finish", { summary: "Ya." })])]);
  const r = run();
  await advance(r, w.env, Date.now() + 30_000);
  assert.equal(w.asked.length, 0);
  assert.equal(w.saves.at(-1).lease_until, null);
  await advance(r, w.env, Date.now() + 115_000);
  assert.equal(w.saves.at(-1).status, "done");
});

test("a pause of Anthropic's own tools goes on as it was, in the same container", async () => {
  const search = { type: "server_tool_use", id: "s1", name: "web_search", input: { query: "faros" } };
  const w = world([said([search], "pause_turn", { container: { id: "box" } }), said([{ type: "web_search_tool_result", tool_use_id: "s1", content: [] }, use("c1", "finish", { summary: "Ya." })])]);
  await advance(run(), w.env, Date.now() + 115_000);
  assert.equal(w.asked[1].messages.at(-1).role, "assistant");
  assert.equal(w.asked[1].container, "box");
  assert.ok(w.steps.some((s) => s.tool === "web_search" && s.subject === "faros"));
  assert.equal(w.saves.at(-1).status, "done");
});

test("an answer cut by its length never carries out the call it was writing", async () => {
  const w = world([said([{ type: "thinking", thinking: "x", signature: "s" }, use("c1", "create_page", { title: "A medi" })], "max_tokens"), said([use("c2", "finish", { summary: "Ya." })])]);
  await advance(run(), w.env, Date.now() + 115_000);
  assert.ok(!w.steps.some((s) => s.tool === "create_page"));
  assert.match(w.asked[1].messages.at(-1).content.at(-1).text, /cut off/);
});

test("a new stretch is a new conversation with its note", async () => {
  const w = world([
    said([use("c1", "create_page", { title: "Uno", parent: "top" })], "tool_use", { container: { id: "box" } }),
    said([{ type: "text", text: "Hecha Uno; falta Dos." }], "end_turn"),
    said([use("c2", "create_page", { title: "Dos", parent: "top" })]),
    said([use("c3", "finish", { summary: "Las dos." })]),
  ]);
  const r = { ...run(), steps: 59 };
  await advance(r, w.env, Date.now() + 115_000);
  assert.equal(w.saves.at(-1).summary, "Las dos.");
  const [, note, next] = w.asked;
  assert.deepEqual(note.messages.at(-1).content.map((b: any) => b.type), ["tool_result", "text"]);
  assert.equal(next.messages.length, 1);
  assert.equal(next.container, undefined, "the old container may be gone by then");
  assert.match(next.messages[0].content[0].text, /^Hazlo[^]*Hecha Uno; falta Dos\./);
  assert.ok(!w.steps.some((s) => s.kind === "message"));
});

test("a wrong key says so at once, with Claude's name", async () => {
  const w = world([new OpenAIError("invalid x-api-key", 401)]);
  await advance(run(), w.env, Date.now() + 115_000);
  assert.equal(w.saves.at(-1).status, "failed");
  assert.match(w.saves.at(-1).error, /^Claude: invalid/);
});

test("what a replaced model left isn't sent back", () => {
  const kept = echoed([{ type: "thinking" }, { type: "text", text: "a" }, { type: "tool_use", id: "1" }, { type: "fallback" }, { type: "thinking" }, { type: "tool_use", id: "2" }], false);
  assert.deepEqual(kept.map((b) => b.type), ["text", "fallback", "thinking", "tool_use"]);
});
