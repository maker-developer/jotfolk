// node --test supabase/functions/agents/engine.test.ts
// The engine against a pretend OpenAI and database: a whole run, a question, a resume.

import { test } from "node:test";
import assert from "node:assert/strict";
import { advance, OpenAIError, waitingStep, type Engine } from "./engine.ts";
import { declarations, runTool, type Store } from "./tools.ts";
import { instructions, localNow, type Agent, type Run } from "./prompt.ts";

const OWNER = "11111111-1111-4111-8111-111111111111";
const ROOT = "22222222-2222-4222-8222-222222222222";
const OUTSIDE = "33333333-3333-4333-8333-333333333333";

function agent(extra: Partial<Agent> = {}): Agent {
  return {
    id: "a1", owner_id: OWNER, name: "Escritor", instructions: "Escribe el libro entero.", schedule: null,
    can_write: true, write_root: null, web: true, time_zone: "Europe/Madrid", memory: [], ...extra,
  };
}

function run(extra: Partial<Run> = {}): Run {
  return { id: "r1", agent_id: "a1", owner_id: OWNER, trigger: "manual", request: "", status: "running", state: {}, steps: 0, input_tokens: 0, output_tokens: 0, ...extra };
}

/// A pretend world: OpenAI answers from a script, one response per request.
function world(script: any[][], theAgent = agent(), alreadyMade = 0) {
  const posts: any[] = [];
  const steps: any[] = [];
  const changes: any[] = [];
  const rpcs: any[] = [];
  const saves: any[] = [];
  let clock = 1_000_000;
  let made = alreadyMade;
  const env: Engine = {
    model: "test-model",
    now: () => clock,
    sleep: async (ms) => { clock += ms; },
    async openai(method, path, body) {
      if (method === "POST") {
        posts.push(body);
        made += 1;
        return { id: `resp${made}`, status: "queued" };
      }
      const index = Number(path.replace("/responses/resp", "")) - 1;
      const output = script[index];
      if (!output) throw new Error(`No scripted response ${index + 1}`);
      return { id: `resp${index + 1}`, status: "completed", output, usage: { input_tokens: 100, output_tokens: 10 } };
    },
    async rpc(name, args) {
      rpcs.push({ name, args });
      switch (name) {
        case "page_search_as": return [{ id: ROOT, title: "Libro", snippet: "Había una vez" }];
        case "page_create_as": return { id: "44444444-4444-4444-8444-444444444444", title: args.p_title, shared: false };
        case "page_append_as": return { page: args.p_page, title: "Libro", blocks: ["b1", "b2"] };
        case "page_is_under": return args.p_page === ROOT;
        default: throw new Error(`unexpected rpc ${name}`);
      }
    },
    async recordUser() { return OWNER; },
    async pageTitle() { return "Libro"; },
    async blockPage() { return ROOT; },
    async addChange(_run, change) { changes.push(change); },
    async saveMemory(a, memory) { a.memory = memory; },
    async loadAgent() { return theAgent; },
    async saveRun(_run, patch) { saves.push(structuredClone(patch)); return true; },
    async addStep(_run, step) { steps.push(step); },
    async finishedAgent() {},
  };
  return { env, posts, steps, changes, rpcs, saves };
}

const call = (id: string, name: string, args: unknown) => ({ type: "function_call", call_id: id, name, arguments: JSON.stringify(args) });

test("a whole run: thinks, searches, writes, is told to finish, finishes", async () => {
  const w = world([
    [{ type: "reasoning", summary: [{ type: "summary_text", text: "Primero busco el libro." }] }, call("c1", "search_pages", { query: "libro" })],
    [call("c2", "create_page", { title: "Capítulo 2", content: "# Capítulo 2\n\nTexto completo." }), call("c3", "append_to_page", { page: ROOT, content: "Más texto" })],
    [{ type: "message", content: [{ type: "output_text", text: "He terminado." }] }],
    [call("c4", "finish", { summary: "Escribí el capítulo 2." })],
  ]);
  const r = run();
  await advance(r, w.env, 10_000_000);

  assert.equal(w.posts.length, 4);
  assert.equal(w.posts[0].previous_response_id, undefined);
  assert.equal(w.posts[1].previous_response_id, "resp1");
  assert.deepEqual(w.posts[1].input.map((i: any) => i.call_id), ["c1"]);
  assert.deepEqual(w.posts[2].input.map((i: any) => i.call_id), ["c2", "c3"]);
  assert.match(w.posts[3].input[0].content, /without calling finish/);
  assert.equal(w.posts[0].background, true);
  assert.match(w.posts[0].instructions, /Escribe el libro entero/);

  const last = w.saves.at(-1);
  assert.equal(last.status, "done");
  assert.equal(last.summary, "Escribí el capítulo 2.");
  assert.equal(r.steps, 4);
  assert.equal(r.input_tokens, 400);
  assert.deepEqual(w.steps.map((s) => s.kind), ["thinking", "tool", "tool", "tool", "message", "done"]);
  assert.deepEqual(w.changes.map((c) => c.kind), ["created_page", "added_blocks"]);
});

test("asks the person, waits, and goes on with the answer", async () => {
  const w = world([
    [call("c1", "search_pages", { query: "libro" }), call("c2", "ask_user", { question: "¿Primera o tercera persona?" })],
    [call("c3", "finish", { summary: "Listo." })],
  ]);
  const r = run();
  await advance(r, w.env, 10_000_000);
  assert.equal(w.saves.at(-1).status, "waiting");
  assert.equal(r.state.ask_call, "c2");
  assert.equal(r.state.outputs?.length, 1);
  assert.equal(w.posts.length, 1);

  // The person answers (agent_answer sets it), and a later wake takes the run again.
  r.state.answer = "Tercera persona";
  await advance(r, w.env, 20_000_000);
  assert.equal(w.posts.length, 2);
  assert.deepEqual(w.posts[1].input.map((i: any) => i.call_id), ["c1", "c2"]);
  assert.match(w.posts[1].input[1].output, /Tercera persona/);
  assert.equal(w.saves.at(-1).status, "done");
});

test("a resumed wake doesn't run a tool twice", async () => {
  const w = world([
    [call("c1", "create_page", { title: "Uno" }), call("c2", "create_page", { title: "Dos" })],
    [call("c3", "finish", { summary: "Hecho." })],
  ], agent(), 1);
  const r = run({ state: { response_id: "resp1", logged: "resp1", outputs: [{ type: "function_call_output", call_id: "c1", output: "{\"ok\":true}" }] }, steps: 1 });
  await advance(r, w.env, 10_000_000);
  const created = w.rpcs.filter((c) => c.name === "page_create_as").map((c) => c.args.p_title);
  assert.deepEqual(created, ["Dos"]);
  assert.deepEqual(w.posts[0].input.map((i: any) => i.call_id), ["c1", "c2"]);
});

test("an agent with a project can't write outside it, and is told so", async () => {
  const w = world([
    [call("c1", "append_to_page", { page: OUTSIDE, content: "x" }), call("c2", "create_page", { title: "Nueva" })],
    [call("c3", "finish", { summary: "Ok." })],
  ], agent({ write_root: ROOT }));
  await advance(run(), w.env, 10_000_000);
  const results = w.posts[1].input.map((i: any) => JSON.parse(i.output));
  assert.equal(results[0].ok, false);
  assert.match(results[0].error, /outside the project/);
  assert.equal(results[1].ok, true);
  assert.equal(w.rpcs.find((c) => c.name === "page_create_as").args.p_parent, ROOT);
  assert.equal(w.rpcs.some((c) => c.name === "page_append_as"), false);
});

test("a wrong key or no credit ends the run with OpenAI's words", async () => {
  const w = world([]);
  w.env.openai = async () => { throw new OpenAIError("You exceeded your current quota.", 401); };
  await advance(run(), w.env, 10_000_000);
  assert.equal(w.saves.at(-1).status, "failed");
  assert.match(w.saves.at(-1).error, /quota/);
});

test("a model that refuses the reasoning setting is asked again without it", async () => {
  const w = world([[call("c1", "finish", { summary: "Ok." })]]);
  const post = w.env.openai;
  let refused = false;
  w.env.openai = async (method, path, body: any) => {
    if (method === "POST" && body.reasoning && !refused) { refused = true; throw new OpenAIError("Unsupported parameter: 'reasoning.summary'", 400); }
    return post(method, path, body);
  };
  const r = run();
  await advance(r, w.env, 10_000_000);
  assert.equal(r.state.plain, true);
  assert.equal(w.saves.at(-1).status, "done");
});

test("time runs out: the run is let go for the next wake", async () => {
  const w = world([]);
  w.env.openai = async (method) => method === "POST" ? { id: "resp1", status: "queued" } : { id: "resp1", status: "in_progress" };
  const r = run();
  await advance(r, w.env, 1_000_000 + 60_000);
  assert.equal(w.saves.at(-1).lease_until, null);
  assert.equal(w.saves.at(-1).status, undefined);
  assert.equal(r.state.response_id, "resp1");
});

test("tools: reading always; writing only when allowed; the web when allowed", () => {
  const names = (a: Agent) => declarations(a).map((t: any) => t.name ?? t.type);
  assert.ok(names(agent()).includes("create_page"));
  assert.ok(names(agent()).includes("web_search"));
  assert.ok(!names(agent({ can_write: false })).includes("create_page"));
  assert.ok(!names(agent({ web: false })).includes("web_search"));
});

test("instructions name the project and the person's day", () => {
  const text = instructions(agent({ write_root: ROOT, memory: ["Le gustan los capítulos cortos"] }), run({ request: "Solo el capítulo 3" }), "Libro", new Date("2026-12-20T08:00:00Z"));
  assert.match(text, /only inside the project “Libro”/);
  assert.match(text, /TALKING WITH THE PERSON/);
  assert.match(text, /1\. Le gustan los capítulos cortos/);
  assert.match(localNow("Europe/Madrid", new Date("2026-12-20T08:00:00Z")), /Sunday, 20 December 2026.*09:00/);
  assert.match(localNow("Not/AZone", new Date("2026-12-20T08:00:00Z")), /UTC/);
});

test("a message starts the run, after the earlier conversation", async () => {
  const w = world([[call("c1", "finish", { summary: "Sí, mañana a las 8." })]]);
  w.env.history = async () => [{ role: "user", content: "Do your task now." }, { role: "assistant", content: "Hecho el resumen." }];
  const r = run({ request: "¿Lo harás mañana también?" });
  await advance(r, w.env, 1_000_000 + 100_000);
  assert.deepEqual(w.posts[0].input.map((i: any) => i.content), ["Do your task now.", "Hecho el resumen.", "¿Lo harás mañana también?"]);
  assert.equal(w.steps.at(-1).kind, "done");
});

test("a plain reply to a message ends the run with those words", async () => {
  const w = world([[{ type: "message", content: [{ type: "output_text", text: "¡Hola! Aquí estoy." }] }]]);
  await advance(run({ request: "Hola" }), w.env, 1_000_000 + 100_000);
  assert.equal(w.posts.length, 1);
  assert.equal(w.saves.at(-1).summary, "¡Hola! Aquí estoy.");
});

test("a web page reads as its title and words, without scripts or menus", async () => {
  const { htmlText } = await import("./tools.ts");
  const read = htmlText(`<html><head><title>El faro &amp; la tormenta</title><style>p{}</style></head>
    <body><nav>Inicio · Menú</nav><h1>Capítulo</h1><p>Hola&nbsp;mundo</p><script>alert(1)</script><ul><li>uno</li><li>dos</li></ul></body></html>`);
  assert.equal(read.title, "El faro & la tormenta");
  assert.match(read.text, /# Capítulo/);
  assert.match(read.text, /Hola mundo/);
  assert.match(read.text, /- uno\n- dos/);
  assert.doesNotMatch(read.text, /alert|Menú/);
});

test("only addresses on the open web can be read", async () => {
  const { webAddress } = await import("./tools.ts");
  assert.equal(webAddress("https://example.com/a").hostname, "example.com");
  for (const bad of ["http://localhost:3000", "http://127.0.0.1/", "http://192.168.1.4", "http://10.0.0.1", "file:///etc/passwd", "http://[::1]/", "http://intranet/", "no es una dirección"]) {
    assert.throws(() => webAddress(bad), undefined, bad);
  }
});

test("a dated to-do with no page goes to Tareas, and agents can make and message agents", async () => {
  const calls: { name: string; args: any }[] = [];
  const made: any[] = [];
  const started: any[] = [];
  const store: Store = {
    async rpc(name, args) {
      calls.push({ name, args });
      if (name === "page_tree_as") return [{ id: "44444444-4444-4444-8444-444444444444", title: "Tareas", kind: "document", parent: null, depth: 0 }];
      if (name === "page_append_as") return { title: "Tareas", blocks: ["b1"] };
      throw new Error("unexpected " + name);
    },
    recordUser: async () => OWNER, pageTitle: async () => "Tareas", blockPage: async () => null,
    addChange: async () => {}, saveMemory: async () => {},
    agents: {
      list: async () => [{ id: "55555555-5555-4555-8555-555555555555", name: "Viajes", instructions: "x", schedule: null, enabled: true, working: false, last_run_at: null }],
      create: async (_o, f) => { made.push(f); return { id: "66666666-6666-4666-8666-666666666666", name: f.name }; },
      start: async (_o, a, r) => { started.push({ a, r }); return { id: "r9" }; },
      latest: async () => ({ status: "done", summary: "Hecho.", error: null, question: null, finished_at: null }),
    },
  };
  const run = { id: "r1", agent_id: "a1", owner_id: OWNER } as Run;
  const task = await runTool("add_task", { text: "Viaje a Carolina del Norte", due: "2026-12-23" }, agent(), run, store);
  assert.equal(task.result.ok, true);
  assert.equal(calls.find((c) => c.name === "page_append_as")?.args.p_page, "44444444-4444-4444-8444-444444444444");

  const created = await runTool("create_agent", { name: "Organizador", instructions: "Organiza mis tareas cada mañana.", every: "day", at: "08:00" }, agent(), run, store);
  assert.equal(created.result.ok, true);
  assert.deepEqual(made[0].schedule, { every: "day", tz: "Europe/Madrid", at: "08:00" });

  const sent = await runTool("message_agent", { agent: "55555555-5555-4555-8555-555555555555", message: "Busca vuelos" }, agent(), run, store);
  assert.equal(sent.result.ok, true);
  assert.match(started[0].r, /Escritor.*Busca vuelos/);
  assert.equal((await runTool("check_agent", { agent: "55555555-5555-4555-8555-555555555555" }, agent(), run, store)).result.ok, true);
});

test("choices and quizzes wait as steps the app can show", () => {
  const choice = waitingStep("ask_choice", { question: "¿Qué tipo?", options: ["Test", "Tarjetas", ""], recommended: "Test" })!;
  assert.equal(choice.tool, "ask_choice");
  assert.deepEqual(JSON.parse(choice.detail).options, ["Test", "Tarjetas"]);
  assert.equal(waitingStep("ask_choice", { question: "¿?", options: ["Solo una"] }), null);
  const quiz = waitingStep("start_quiz", { title: "Cultura", questions: [{ type: "true_false", question: "¿El sol es una estrella?", answer: "true" }, { question: "sin respuesta" }] })!;
  assert.equal(quiz.tool, "start_quiz");
  assert.equal(JSON.parse(quiz.detail).questions.length, 1);
  assert.equal(waitingStep("ask_user", { question: "¿Cuándo?" })!.detail, "¿Cuándo?");
});

test("citation marks from web search are dropped", async () => {
  const { cleanText } = await import("./engine.ts");
  const said = "Cinco titulares.\uE200cite\uE202turn341782news11\uE202turn341782news13\uE201 Listo.";
  assert.equal(cleanText(said), "Cinco titulares. Listo.");
});

test("an agent keeps its own card on Home, even when it may only read", async () => {
  const saved: any[] = [];
  const store: Store = {
    async rpc(name, args) {
      assert.equal(name, "page_tree_as");
      return args.p_root === ROOT ? [{ id: ROOT, title: "Libro", depth: 0 }] : [];
    },
    async recordUser() { return OWNER; },
    async pageTitle() { return "Libro"; },
    async blockPage() { return null; },
    async addChange() {},
    async saveMemory() {},
    async saveCard(_agent, _run, card) { saved.push(card); },
  };
  const reader = agent({ can_write: false });
  assert.ok((declarations(reader) as any[]).some((t) => t.name === "set_home_card"));

  const set = await runTool("set_home_card", {
    title: "Hoy", body: "Tres cosas pendientes.",
    figures: [{ label: "Pendientes", value: "3", note: "+1" }, { label: "", value: "x" }, ...Array(6).fill({ label: "a", value: "b" })],
    items: [{ text: "Llamar al banco", detail: "hoy" }, { text: "Pagar luz", done: true }, { text: "" }],
    page: ROOT,
  }, reader, run(), store);
  assert.equal(set.result.ok, true);
  assert.equal(set.step.subject, "Hoy");
  assert.deepEqual(saved[0].figures[0], { label: "Pendientes", value: "3", note: "+1" });
  assert.equal(saved[0].figures.length, 3);
  assert.deepEqual(saved[0].items, [{ text: "Llamar al banco", detail: "hoy" }, { text: "Pagar luz", done: true }]);
  assert.equal(saved[0].page, ROOT);
  assert.deepEqual(saved[0].links, []);

  const news = await runTool("set_home_card", {
    title: "Noticias",
    links: [
      { url: "https://example.com/a", title: "Primera", text: "Qué pasó.", source: "El País", image: "https://example.com/a.jpg" },
      { url: "javascript:alert(1)", title: "Mala" },
      { url: "https://example.com/b", title: "" },
      { url: "https://example.com/c", title: "Tercera", image: "file:///etc/passwd" },
    ],
  }, reader, run(), store);
  assert.equal(news.result.ok, true);
  assert.deepEqual(saved.at(-1).links, [
    { url: "https://example.com/a", title: "Primera", text: "Qué pasó.", source: "El País", image: "https://example.com/a.jpg" },
    { url: "https://example.com/c", title: "Tercera" },
  ]);

  assert.equal((await runTool("set_home_card", { title: "Vacía" }, reader, run(), store)).result.ok, false);
  assert.equal((await runTool("set_home_card", { title: "Otra", body: "x", page: OUTSIDE }, reader, run(), store)).result.ok, false);
  assert.equal((await runTool("clear_home_card", {}, reader, run(), store)).result.ok, true);
  assert.equal(saved.at(-1), null);
});

test("a new agent learns its job from the person and sets itself up", async () => {
  const { NEW_AGENT_TASK } = await import("./prompt.ts");
  const fresh = agent({ name: "Agente nuevo", instructions: NEW_AGENT_TASK });
  const told = instructions(fresh, run());
  assert.match(told, /no task yet/);
  assert.match(told, /update_myself/);
  assert.doesNotMatch(told, /YOUR TASK/);

  const updates: any[] = [];
  const store: Store = {
    async rpc() { return null; }, async recordUser() { return OWNER; }, async pageTitle() { return null; },
    async blockPage() { return null; }, async addChange() {}, async saveMemory() {},
    agents: {
      async list() { return []; }, async create() { return { id: "x", name: "x" }; }, async start() { return { id: "r" }; },
      async latest() { return null; }, async updateSelf(_o, id, fields) { updates.push({ id, fields }); },
    },
  };
  const set = await runTool("update_myself", { name: "Noticias", icon: "newspaper", instructions: "You write a news brief every morning." }, fresh, run(), store);
  assert.equal(set.result.ok, true);
  assert.equal(updates[0].fields.name, "Noticias");
  assert.equal(fresh.name, "Noticias");
  assert.equal((await runTool("update_myself", {}, fresh, run(), store)).result.ok, false);
  assert.equal((await runTool("update_myself", { instructions: "corto" }, fresh, run(), store)).result.ok, false);
});

test("a scheduled run with nothing new stays quiet; one the person asked for never does", async () => {
  const quiet = world([[call("c1", "finish", { summary: "Nada nuevo hoy.", nothing_new: true })]]);
  await advance(run({ trigger: "schedule" }), quiet.env, 10_000_000);
  assert.equal(quiet.saves.at(-1).quiet, true);

  const asked = world([[call("c1", "finish", { summary: "Nada nuevo hoy.", nothing_new: true })]]);
  await advance(run({ trigger: "chat" }), asked.env, 10_000_000);
  assert.equal(asked.saves.at(-1).status, "done");
  assert.equal(asked.saves.at(-1).quiet, undefined);
});

test("agents read the one manual of the app", () => {
  const said = instructions(agent(), run(), null);
  assert.match(said, /Code notes/);
  assert.match(said, /Añadir widget/);
  assert.match(said, /nothing_new/);
});
