// node --test supabase/functions/agents/engine.test.ts
// The engine against a pretend OpenAI and database: a whole run, a question, a resume.

import { test } from "node:test";
import assert from "node:assert/strict";
import { advance, OpenAIError, waitingStep, type Engine } from "./engine.ts";
import { APP_MARK, becauseOf, goesByItself, saysNothing, splitRequest } from "./app.ts";
import { drawMap } from "./map.ts";
import { muse } from "./muse.ts";
import { brought, gather, SEARCHES, withinSearches, withoutMarks } from "./searches.ts";
import { appTools } from "./app.ts";
import { onWeb, placeOf, written } from "./places.ts";
import { declarations, runTool, type Store } from "./tools.ts";
import { aboutPerson, stoppedAt, instructions, localNow, type Agent, type Run, spokenOn } from "./prompt.ts";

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
  assert.deepEqual(w.steps.map((s) => s.kind), ["thinking", "going", "tool", "going", "tool", "going", "tool", "message", "done"]);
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

  assert.equal(made[0].icon, null);
  assert.deepEqual(created.step.place, { in: "chat" });

  await runTool("create_agent", { name: "Diario", instructions: "Escribe el diario.", shape: "leaf", color: "green" }, agent(), run, store);
  await runTool("create_agent", { name: "Diario", instructions: "Escribe el diario.", color: "pink", icon: "sparkles" }, agent(), run, store);
  assert.deepEqual(made.slice(1).map((f) => f.icon), ["cursor/leaf/green", "cursor/drop/pink"]);
  const jots = await runTool("create_agent", { name: "Otro", instructions: "Escribe el diario.", color: "blue" }, agent(), run, store);
  assert.equal(jots.result.ok, false);
  assert.equal(made.length, 3);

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

test("a new agent learns its job from the person and sets itself up", async () => {
  const { NEW_AGENT_TASK } = await import("./prompt.ts");
  const fresh = agent({ name: "Lupa", instructions: NEW_AGENT_TASK });
  const told = instructions(fresh, run());
  assert.match(told, /no task yet/);
  assert.match(told, /update_myself/);
  assert.doesNotMatch(told, /YOUR TASK/);
  // It keeps the name the person gave it; only the app's own words for one without a name go.
  assert.match(told, /named you \u201cLupa\u201d, so leave your name as it is/);
  assert.match(instructions(agent({ name: "Nuevo agente", instructions: NEW_AGENT_TASK }), run()), /no name of your own yet/);
  const itself = (declarations(fresh) as any[]).find((t) => t.name === "update_myself");
  assert.deepEqual(Object.keys(itself.parameters.properties), ["name", "instructions"]);

  const updates: any[] = [];
  const store: Store = {
    async rpc() { return null; }, async recordUser() { return OWNER; }, async pageTitle() { return null; },
    async blockPage() { return null; }, async addChange() {}, async saveMemory() {},
    agents: {
      async list() { return []; }, async create() { return { id: "x", name: "x" }; }, async start() { return { id: "r" }; },
      async latest() { return null; }, async updateSelf(_o, id, fields) { updates.push({ id, fields }); },
    },
  };
  const set = await runTool("update_myself", { icon: "newspaper", instructions: "You write a news brief every morning." }, fresh, run(), store);
  assert.equal(set.result.ok, true);
  assert.deepEqual(updates[0].fields, { instructions: "You write a news brief every morning." });
  assert.equal(fresh.name, "Lupa");
  assert.equal((await runTool("update_myself", { icon: "newspaper" }, fresh, run(), store)).result.ok, false);
  assert.equal((await runTool("update_myself", { name: "Noticias" }, fresh, run(), store)).result.ok, true);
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

test("what goes by itself, because something happened, leaves no trace when there was nothing to do", async () => {
  const because = { cause: "late_task", things: ["Enviar el acta"], count: 1, ids: [], said: "P\u00e1sala a hoy." };
  const happened = `(Nobody is saying this to you now\u2026)\n\nP\u00e1sala a hoy.\n${APP_MARK}${JSON.stringify({ because })}`;
  assert.ok(goesByItself(happened) && !goesByItself("Hola") && !goesByItself(`Hola${APP_MARK}{"device":"d"}`) && !goesByItself(`Hola${APP_MARK}{"because":null}`));
  assert.match(becauseOf(happened)!, /Enviar el acta.*P\u00e1sala a hoy/);
  assert.ok(saysNothing("\u2014") && saysNothing("-") && !saysNothing("Hecho.") && !saysNothing("S\u00ed"));

  const nothing = world([[call("c1", "finish", { summary: "\u2014" })]]);
  await advance(run({ trigger: "chat", request: happened }), nothing.env, 10_000_000);
  assert.equal(nothing.saves.at(-1).quiet, true);
  const something = world([[call("c1", "finish", { summary: "La pas\u00e9 a hoy." })]]);
  await advance(run({ trigger: "chat", request: happened }), something.env, 10_000_000);
  assert.equal(something.saves.at(-1).status, "done");
  assert.equal(something.saves.at(-1).quiet, undefined);
  // What the person asked for gets its reply, whatever it is.
  const said = world([[call("c1", "finish", { summary: "\u2014" })]]);
  await advance(run({ trigger: "chat", request: "\u00bfAlgo m\u00e1s?" }), said.env, 10_000_000);
  assert.equal(said.saves.at(-1).quiet, undefined);
  assert.match(instructions(agent(), run({ trigger: "chat", request: happened }), null), /This run started by itself, for something they left to you/);
});

test("a small thing done by itself isn't checked again for how long it's told", async () => {
  const told = "x".repeat(600);
  const steps = () => world([[call("c1", "create_page", { title: "Una", content: "Hola" })], [call("c2", "finish", { summary: "La apunt\u00e9." })]]);
  const own = steps();
  await advance(run({ trigger: "chat", request: `${told}${APP_MARK}${JSON.stringify({ because: { cause: "new_page", things: ["Una"], said: "Ap\u00fantala" } })}` }), own.env, 10_000_000);
  assert.equal(own.saves.at(-1).status, "done");
  // The same length, said by the person, is a job worth holding against what was asked.
  const asked = steps();
  await advance(run({ trigger: "chat", request: told }), asked.env, 10_000_000).catch(() => {});
  assert.notEqual(asked.saves.at(-1).status, "done");
});

test("agents read the one manual of the app", () => {
  const said = instructions(agent(), run(), null);
  assert.match(said, /Code notes/);
  assert.match(said, /There is no Home, no widgets/);
  assert.doesNotMatch(said, /set_home_card|change_home|Your card/);
  assert.match(said, /nothing_new/);
  assert.match(said, /cursors/);
  assert.doesNotMatch(said, /Conversaciones|Conversations|it names itself/);
});

const PAGE = "77777777-7777-4777-8777-777777777777";
const TASK = "88888888-8888-4888-8888-888888888888";

test("each call says where it's going, as the app reads places", () => {
  const a = agent();
  const cases: [string, Record<string, unknown>, unknown][] = [
    ["search_pages", { query: "x" }, { in: "projects" }],
    ["project_tree", { page: PAGE }, { in: "page", page: PAGE }],
    ["read_page", { page: PAGE.toUpperCase() }, { in: "page", page: PAGE }],
    ["append_to_page", { page: PAGE, content: "x" }, { in: "page", page: PAGE, end: true }],
    ["create_page", { title: "x" }, { in: "projects" }],
    ["create_page", { title: "x", parent: PAGE }, { in: "page", page: PAGE }],
    ["open_tasks", {}, { in: "calendar" }],
    ["add_task", { text: "x", due: "2026-12-23" }, { in: "calendar", day: "2026-12-23" }],
    ["add_task", { text: "x", due: "2026-12-23", page: PAGE }, { in: "page", page: PAGE, end: true }],
    ["update_task", { task: TASK, due: "2026-12-23" }, { in: "calendar", day: "2026-12-23", block: TASK }],
    ["read_link", { url: "https://example.com/a?key=secret#b" }, { in: "web", url: "https://example.com/a" }],
    ["create_image", { prompt: "x" }, { in: "chat" }],
    // Nothing is made up when the arguments don't say.
    ["complete_task", { task: TASK }, null],
    ["read_page", { page: "Libro" }, null],
    ["update_task", { task: TASK, due: "2026-02-30" }, null],
    ["made_up", {}, null],
  ];
  for (const [name, args, place] of cases) assert.deepEqual(placeOf(name, args, a), place, name);
  assert.deepEqual(placeOf("create_page", { title: "x" }, agent({ write_root: ROOT })), { in: "page", page: ROOT });
  assert.deepEqual(onWeb("no es una dirección"), { in: "web" });
});

test("what was written is named by its first and last block, and up to 40 of them", () => {
  const ids = Array.from({ length: 50 }, (_, i) => `b${i}`);
  const place = written(PAGE, ids);
  assert.equal(place.block, "b0");
  assert.equal(place.last, "b49");
  assert.equal(place.blocks?.length, 40);
  assert.deepEqual(written(PAGE, undefined), { in: "page", page: PAGE });
});

test("an agent goes to the place before it works there, and says the exact one after", async () => {
  const w = world([
    [call("c1", "append_to_page", { page: ROOT, content: "Más texto" }), call("c2", "add_task", { page: ROOT, text: "Revisar" })],
    [{ type: "web_search_call", action: { type: "search", query: "faros" } }, call("c3", "ask_user", { question: "¿Sigo?" })],
  ]);
  const order: string[] = [];
  const rpc = w.env.rpc, addStep = w.env.addStep;
  w.env.rpc = async (name, args) => { order.push(name); return rpc(name, args); };
  w.env.addStep = async (r, step) => { order.push(step.kind); return addStep(r, step); };
  await advance(run(), w.env, 10_000_000);

  // Its map and the look for twins come first; then it goes, works and says so.
  const seen = order.filter((name) => !["page_tree_as", "tasks_open_as"].includes(name));
  assert.deepEqual(seen.slice(0, 3), ["going", "page_append_as", "tool"]);
  assert.deepEqual(w.steps[0], { kind: "going", tool: "append_to_page", place: { in: "page", page: ROOT, end: true } });
  assert.deepEqual(w.steps[1].place, { in: "page", page: ROOT, block: "b1", last: "b2", blocks: ["b1", "b2"] });
  assert.deepEqual(w.steps.at(-2).place, { in: "web" });
  assert.equal(w.steps.at(-1).kind, "question");
  assert.deepEqual(w.steps.at(-1).place, { in: "chat" });
});

test("a call that can't be made goes nowhere, and a cursor that can't be shown stops nothing", async () => {
  const reader = world([
    [call("c1", "create_page", { title: "No" }), call("c2", "append_to_page", { page: "no", content: "x" })],
    [call("c3", "finish", { summary: "Ok." })],
  ], agent({ can_write: false }));
  await advance(run(), reader.env, 10_000_000);
  assert.deepEqual(reader.steps.map((s) => s.kind), ["tool", "tool", "done"]);
  assert.ok(reader.steps.slice(0, 2).every((s) => s.failed && s.place === null));

  const w = world([[call("c1", "search_pages", { query: "libro" })], [call("c2", "finish", { summary: "Ok." })]]);
  const addStep = w.env.addStep;
  w.env.addStep = async (r, step) => { if (step.kind === "going") throw new Error("down"); return addStep(r, step); };
  await advance(run(), w.env, 10_000_000);
  assert.deepEqual(w.steps.map((s) => s.kind), ["tool", "done"]);
  assert.equal(w.saves.at(-1).status, "done");
});

test("to-dos are worked on in their day, or on their page", async () => {
  const store: Store = {
    async rpc(name, args) {
      switch (name) {
        case "page_tree_as": return [{ id: ROOT, title: "Tareas", kind: "document", parent: null }];
        case "page_append_as": return { title: "Tareas", blocks: [TASK] };
        case "page_create_as": return { id: PAGE, title: args.p_title, shared: false, blocks: ["b1", "b2", "b3"] };
        case "task_set_as": return { page: PAGE, text: "Pan" };
        case "task_update_as": return { page: PAGE, user: OWNER, text: "Pan", due: args.p_due || null, before: {} };
        case "page_trash_as": return { page: PAGE, user: OWNER, title: "Vieja" };
        default: throw new Error("unexpected " + name);
      }
    },
    recordUser: async () => OWNER, pageTitle: async () => null, blockPage: async () => PAGE, addChange: async () => {}, saveMemory: async () => {},
  };
  const place = async (name: string, args: Record<string, unknown>) => (await runTool(name, args, agent(), run(), store)).step.place;
  const block = (page: string, id: string) => ({ in: "page", page, block: id, last: id, blocks: [id] });
  assert.deepEqual(await place("add_task", { text: "Pan", due: "2026-12-23" }), { in: "calendar", day: "2026-12-23", block: TASK });
  assert.deepEqual(await place("add_task", { text: "Pan" }), block(ROOT, TASK));
  assert.deepEqual(await place("add_task", { text: "Pan", due: "2026-12-23", page: PAGE }), block(PAGE, TASK));
  assert.deepEqual(await place("complete_task", { task: TASK }), block(PAGE, TASK));
  assert.deepEqual(await place("update_task", { task: TASK, due: "2026-12-24" }), { in: "calendar", day: "2026-12-24", block: TASK });
  assert.deepEqual(await place("update_task", { task: TASK, due: "" }), block(PAGE, TASK));
  assert.deepEqual(await place("create_page", { title: "Nueva", content: "a" }), { in: "page", page: PAGE, block: "b1", last: "b3", blocks: ["b1", "b2", "b3"] });
  assert.deepEqual(await place("trash_page", { page: PAGE }), { in: "projects" });
});

test("several pages go to the trash in one call, and one that can't doesn't keep the rest", async () => {
  const OTHER = "0a1b2c3d-0000-4000-8000-00000000000b", LOST = "0a1b2c3d-0000-4000-8000-00000000000c";
  const went: string[] = [];
  const store: Store = {
    rpc: async (name: string, args: any) => {
      if (name === "page_can_edit_as") return true;
      if (name !== "page_trash_as") throw new Error("unexpected " + name);
      if (args.p_page === LOST) throw new Error("There's no such page.");
      went.push(args.p_page);
      return { page: args.p_page, user: OWNER, title: args.p_page === OTHER ? "Otra" : "Vieja" };
    },
    recordUser: async () => OWNER, pageTitle: async () => null, blockPage: async () => PAGE, addChange: async () => {}, saveMemory: async () => {},
  };
  const { result, step } = await runTool("trash_page", { pages: [PAGE, OTHER, PAGE, LOST] }, agent(), run(), store);
  assert.deepEqual(went, [PAGE, OTHER]);
  assert.equal(step.detail, "2");
  assert.equal((result as any).trashed.length, 2);
  assert.match((result as any).not_trashed[0], /no such page/);
  const one = await runTool("trash_page", { page: LOST }, agent(), run(), store);
  assert.equal(one.step.failed, true);
});

// MARK: - The app, the map and where things go

const inApp = (words: string) => `${words}\n${APP_MARK}${JSON.stringify({ device: "phone-1", where: "On the calendar, at 2026-12-23." })}`;

test("the person's words come apart from what the app said", () => {
  assert.deepEqual(splitRequest(inApp("Pon una tarea")), { words: "Pon una tarea", app: { device: "phone-1", where: "On the calendar, at 2026-12-23." } });
  assert.deepEqual(splitRequest("Hola"), { words: "Hola", app: null });
  assert.deepEqual(splitRequest(`Hola ${APP_MARK}{roto`), { words: "Hola", app: null });
});

test("with the app open, its calls are carried out there, one after another, and the turn goes on", async () => {
  const w = world([
    [call("c1", "list_library", {}), call("c2", "create_task", { text: "Llamar al banco", due: "2026-12-23" }), call("c3", "search_pages", { query: "banco" })],
    [call("c4", "finish", { summary: "Listo." })],
  ]);
  const r = run({ trigger: "chat", request: inApp("Ordena mis carpetas") });
  await advance(r, w.env, 10_000_000);
  assert.equal(w.posts[0].input.at(-1).content, "Ordena mis carpetas");
  assert.match(w.posts[0].instructions, /On the calendar, at 2026-12-23/);
  const offered = w.posts[0].tools.map((t: any) => t.name);
  assert.ok(offered.includes("make_folder") && offered.includes("create_task") && !offered.includes("add_task"));
  assert.deepEqual([w.steps.at(-1).kind, w.steps.at(-1).tool], ["question", "app.list_library"]);
  assert.equal(w.saves.at(-1).status, "waiting");

  r.state.answer = `${APP_MARK}{"pages":[]}`;
  await advance(r, w.env, 20_000_000);
  assert.equal(w.posts.length, 1, "it waits for the second call before going back to OpenAI");
  assert.equal(w.steps.at(-1).tool, "app.create_task");
  assert.equal(w.steps.at(-1).subject, "Llamar al banco");

  r.state.answer = `${APP_MARK}{"ok":true}`;
  await advance(r, w.env, 30_000_000);
  assert.deepEqual(w.posts[1].input.map((i: any) => i.call_id), ["c1", "c2", "c3"]);
  assert.equal(w.posts[1].input[0].output, '{"pages":[]}');
  assert.equal(w.saves.at(-1).status, "done");
});

test("on its schedule, or without the app, it has only the server's tools", async () => {
  for (const r of [run({ trigger: "schedule", request: inApp("") }), run({ trigger: "chat", request: "Hola" })]) {
    const w = world([[call("c1", "finish", { summary: "Ok." })]]);
    await advance(r, w.env, 10_000_000);
    const offered = w.posts[0].tools.map((t: any) => t.name);
    assert.ok(!offered.includes("change_home") && offered.includes("add_task"));
    assert.match(w.posts[0].instructions, /Not in the app/);
  }
});

test("one that may only read looks at the app and changes nothing in it", async () => {
  const w = world([[call("c1", "finish", { summary: "Ok." })]], agent({ can_write: false }));
  await advance(run({ trigger: "chat", request: inApp("Hola") }), w.env, 10_000_000);
  const offered = w.posts[0].tools.map((t: any) => t.name);
  assert.ok(offered.includes("list_library") && offered.includes("open_place"));
  assert.ok(!offered.includes("make_folder") && !offered.includes("create_task") && !offered.includes("publish_page"));
});

test("the map shows what's inside what, and folds when it's too long", () => {
  const map = drawMap([
    { id: "a", title: "Medicina", depth: 0 }, { id: "b", title: "Fisiología", parent: "a", depth: 1 }, { id: "c", title: "Notas", kind: "database", depth: 0 },
  ], new Map([["b", 3]]));
  assert.equal(map, "- Medicina [a]\n  - Fisiología (3 open to-dos) [b]\n- Notas (database) [c]");
  const many = [{ id: "top", title: "Todo", depth: 0 }, ...Array.from({ length: 300 }, (_, i) => ({ id: `p${i}`, title: `P${i}`, parent: "top", depth: 1 }))];
  assert.equal(drawMap(many, new Map()), "- Todo (300 pages inside) [top]");
});

test("nothing is made twice in the same place", async () => {
  const store = {
    async rpc(name: string, args: any) {
      if (name === "page_tree_as") return [{ id: ROOT, title: "Viaje a Lisboa", parent: args.p_root, depth: 0 }];
      if (name === "tasks_open_as") return [{ id: OUTSIDE, text: "Comprar pan.", page: ROOT, pageTitle: "Tareas" }];
      throw new Error(`unexpected ${name}`);
    },
  } as unknown as Store;
  const page = await runTool("create_page", { title: "viaje a lisboa", parent: "top" }, agent(), run(), store);
  assert.match(String((page.result as any).error), /already a page/);
  const task = await runTool("add_task", { text: "comprar pan", page: ROOT }, agent(), run(), store);
  assert.match(String((task.result as any).error), /already on .Tareas/);
});

test("with Muse it works the same, through Meta, from beginning to end", async () => {
  const w = world([
    [{ type: "function_call", call_id: "c1", name: "finish", arguments: JSON.stringify({ summary: "Hecho." }) }],
  ]);
  const meta = w.env.openai;
  w.env.meta = meta;
  w.env.openai = async () => { throw new Error("not OpenAI's turn"); };
  w.env.modelFor = async () => ({ service: "meta", model: "muse-ember-1.1" });
  const r = run({ request: "Di hecho" });
  await advance(r, w.env, 1_000_000 + 115_000);
  assert.equal(w.posts[0].model, "muse-ember-1.1");
  assert.equal(w.posts[0].background, true);
  assert.deepEqual((r.state as any).model, { service: "meta", model: "muse-ember-1.1" });
  assert.equal(w.saves.at(-1).status, "done");
});

test("Muse goes without running code, and waits for an answer that isn't found yet", async () => {
  const asked: any[] = [], naps: number[] = [];
  let missing = 2;
  const ask = muse(async (method, _path, body) => {
    asked.push(body);
    if (missing-- > 0) throw new OpenAIError(method === "GET" ? "Response not found" : "Previous response with id 'x' not found.", method === "GET" ? 404 : 400);
    return { id: "ok" };
  }, async (ms) => { naps.push(ms); });
  assert.equal((await ask("GET", "/responses/x")).id, "ok");
  assert.equal(naps.length, 2);
  missing = 1;
  const tools = [{ type: "function", name: "a" }, { type: "web_search" }, { type: "code_interpreter", container: { type: "auto" } }];
  await ask("POST", "/responses", { previous_response_id: "x", background: true, tools });
  assert.deepEqual(asked.at(-1).tools.map((t: any) => t.type), ["function", "web_search"]);
  assert.equal(tools.length, 3);
  // What's really wrong is said at once.
  const wrong = muse(async () => { throw new OpenAIError("Invalid value", 400); }, async () => { throw new Error("shouldn't wait"); });
  await assert.rejects(wrong("POST", "/responses", { previous_response_id: "x" }), /Invalid value/);
  const lost = muse(async () => { throw new OpenAIError("gone", 404); }, async () => {});
  await assert.rejects(lost("GET", "/responses/x"), /gone/);
});

test("the marks of sources never reach the person", () => {
  assert.equal(withoutMarks("en **400 W 49th St**\u3010591\u2020L5-L6\u3011. Abre a las 6 \u3010921\u2020L9-L11\u3011 \u2014 ojo"), "en **400 W 49th St**. Abre a las 6 \u2014 ojo");
  assert.equal(withoutMarks("Un título \u3010importante\u3011 se queda"), "Un título \u3010importante\u3011 se queda");
});

test("with Muse, what the searches found goes with the next request, once", async () => {
  const search = { type: "web_search_call", id: "ws", status: "completed", results: [{ type: "text_result", title: "Faros de Galicia", url: "https://faros.example/galicia", snippet: "La Torre de Hércules\u30101\u2020L1\u3011 es romana." }] };
  const w = world([
    [search, call("c1", "remember", { note: "Le gustan los faros" })],
    [call("c2", "search_pages", { query: "faros" })],
    [call("c3", "finish", { summary: "Listo\u3010591\u2020L5-L6\u3011." })],
  ]);
  w.env.meta = w.env.openai;
  w.env.modelFor = async () => ({ service: "meta", model: "muse-ember-1.1" });
  const r = run({ request: "Búscame faros" });
  await advance(r, w.env, 10_000_000);
  assert.equal(w.posts.length, 3);
  assert.deepEqual(w.posts[0].include, ["web_search_call.results"]);
  const told = (post: any) => post.input.filter((i: any) => /What your web searches have brought/.test(i.content ?? ""));
  assert.equal(told(w.posts[0]).length, 0);
  assert.equal(told(w.posts[1]).length, 1);
  assert.match(told(w.posts[1])[0].content, /Faros de Galicia.*La Torre de Hércules es romana/);
  assert.equal(told(w.posts[2]).length, 0);
  // The same words each time, so the service remembers them.
  const same = (post: any) => post.instructions.split("WHAT YOU REMEMBER FROM EARLIER RUNS")[0];
  assert.equal(same(w.posts[0]), same(w.posts[2]));
  assert.ok(same(w.posts[0]).length > w.posts[0].instructions.length * 0.8);
  assert.equal(w.saves.at(-1).summary, "Listo.");
  assert.equal(r.state.found, undefined);
});

test("others keep the conversation themselves: nothing is told twice", async () => {
  const w = world([
    [{ type: "web_search_call", action: { query: "faros" }, results: [{ title: "Faros", url: "https://faros.example", snippet: "x" }] }, call("c1", "search_pages", { query: "faros" })],
    [call("c2", "finish", { summary: "Listo." })],
  ]);
  await advance(run({ request: "Faros" }), w.env, 10_000_000);
  assert.equal(w.posts[0].include, undefined);
  assert.equal(w.posts[1].input.length, 1);
});

test("a run going in circles runs out of searches, not of tools", () => {
  const state: any = {};
  gather(state, Array.from({ length: SEARCHES }, () => ({ type: "web_search_call" })));
  assert.deepEqual(withinSearches([{ type: "web_search" }, { type: "function", name: "finish" }], state).map((t: any) => t.name ?? t.type), ["finish"]);
  assert.equal(withinSearches([{ type: "web_search" }], { searches: SEARCHES - 1 }).length, 1);
  assert.equal(brought(state), null);
});

test("the pages it cites count as found when the results don't come", () => {
  const state: any = {};
  const text = "El faro abre a las diez.";
  gather(state, [{ type: "message", content: [{ type: "output_text", text, annotations: [{ type: "url_citation", url: "https://faro.example", title: "El faro", start_index: 0, end_index: text.length }] }] }]);
  assert.deepEqual(state.found, [{ url: "https://faro.example", title: "El faro", text }]);
});

test("the map is only offered by an app that has it", () => {
  const names = (request: string) => appTools(agent(), run({ request })).map((t: any) => t.name);
  assert.ok(names(`Hola${APP_MARK}{"device":"d","where":"x","map":true}`).includes("find_places"));
  assert.ok(!names(`Hola${APP_MARK}{"device":"d","where":"x"}`).includes("find_places"));
});

test("an app that does all that Jot does is offered all of it, and an older one what it knows", () => {
  const names = (said: string, more = {}) => appTools(agent(more), run({ request: `Hola${APP_MARK}${said}` })).map((t: any) => t.name);
  const all = names('{"device":"d","where":"x","map":true,"hands":2}');
  for (const name of ["use_browser", "sign_in", "read_document", "replace_text", "place_image", "write_file", "show_results", "work_together", "delete_agent"]) assert.ok(all.includes(name), name);
  const old = names('{"device":"d","where":"x","map":true}');
  assert.ok(!old.includes("use_browser") && !old.includes("read_document") && old.includes("make_folder"));
  // What came last goes only to an app that has it, and one that only reads gets what changes nothing.
  const crafts = ["make_board", "merge_pages", "split_page", "replace_everywhere", "look_back", "export_page", "import_file", "work_out", "draw_chart", "page_versions", "undo_work", "recall", "edit_picture", "make_qr", "their_calendar", "add_event", "prepare_message", "watch"];
  const before = names('{"device":"d","hands":4}'), now = names('{"device":"d","hands":5}'), looks = names('{"device":"d","hands":5}', { can_write: false });
  for (const name of crafts) assert.ok(now.includes(name) && !before.includes(name), name);
  assert.deepEqual(crafts.filter((name) => !looks.includes(name)), ["make_board", "merge_pages", "split_page", "replace_everywhere", "import_file", "undo_work", "add_event"]);
  // One that only reads can look and go on the web, never change a page; without the web, neither.
  assert.ok(!all.includes("remember_person") && names('{"device":"d","hands":4}').includes("remember_person"));
  const reads = names('{"device":"d","hands":2}', { can_write: false });
  assert.ok(reads.includes("read_document") && reads.includes("use_browser") && !reads.includes("replace_text") && !reads.includes("delete_agent"));
  assert.ok(!names('{"device":"d","hands":2}', { web: false }).some((name) => ["use_browser", "sign_in", "work_together", "save_link"].includes(name)));
  // Its own tools on the server never share a name with those of the app.
  const own = new Set(declarations(agent()).map((t: any) => t.name));
  assert.deepEqual(all.filter((name: string) => own.has(name)), []);
});

test("the files and the call are told, and without them nothing is", () => {
  const said = (app: Record<string, unknown>) => instructions(agent(), run({ request: `Hola${APP_MARK}${JSON.stringify({ device: "d", where: "Projects", hands: 2, ...app })}` }), null);
  const full = said({ files: ["«Tema 3» (PDF, 2 pages, doc abc123)"], before: ["«Foto» (photo, doc 99ff00)"], call: "They: hola\nYou: dime" });
  assert.match(full, /Sent with this message: «Tema 3» \(PDF, 2 pages, doc abc123\)/);
  assert.match(full, /From before: «Foto»/);
  assert.match(full, /ON A CALL WITH YOU/);
  assert.match(full, /They: hola\nYou: dime/);
  const plain = said({});
  assert.ok(!plain.includes("FILES IN YOUR THREAD") && !plain.includes("ON A CALL"));
  // A call that has just begun, with nothing said yet, is a call too.
  assert.match(said({ call: "" }), /ON A CALL WITH YOU/);
});

test("what a stopped run had done isn't done again", () => {
  assert.match(stoppedAt(["create_page “Viaje” (page x)"]), /already done:\n- create_page “Viaje”/);
  assert.match(stoppedAt(null), /hadn't changed anything/);
});

test("what was said on a call is part of the conversation", () => {
  assert.deepEqual(spokenOn([]), []);
  const turns = spokenOn([{ me: true, text: "Llámame Rober" }, { me: false, text: "Hecho" }]);
  assert.equal(turns.length, 2);
  assert.match(turns[0].content, /They: Llámame Rober\nYou: Hecho/);
  assert.equal(turns[1].role, "assistant");
});

test("photos go to the model by themselves when they came so, and the work goes on without them if they can't", async () => {
  const hash = "a".repeat(64), sent = (words: string) => `${words}${APP_MARK}${JSON.stringify({ device: "d", hands: 2, photos: [hash, "nope"], files: ["«Foto» (a photo)"] })}`;
  const reply = [{ type: "message", content: [{ type: "output_text", text: "Es un atardecer." }] }];
  const one = world([reply]);
  one.env.photos = async (_owner, hashes) => hashes.map((h) => `https://files.example/${h}`);
  await advance(run({ request: sent("") }), one.env, 10_000_000);
  assert.deepEqual(one.posts[0].input[0].content, [{ type: "input_image", image_url: `https://files.example/${hash}` }]);
  assert.match(one.posts[0].instructions, /BRINGS A PHOTO/);
  assert.ok(!JSON.stringify(one.posts[0].input).includes("Do your task"));
  // What it says is the answer, though nothing was written.
  assert.equal(one.saves.at(-1).summary, "Es un atardecer.");

  const two = world([reply]);
  two.env.photos = one.env.photos;
  await advance(run({ request: sent("¿Qué es?") }), two.env, 10_000_000);
  assert.deepEqual(two.posts[0].input[0].content.map((part: any) => part.type), ["input_text", "input_image"]);

  const three = world([reply]), ask = three.env.openai;
  three.env.photos = one.env.photos;
  three.env.openai = async (method, path, body: any) => {
    if (method === "POST" && JSON.stringify(body.input).includes("input_image")) throw new OpenAIError("Couldn't fetch the image", 400);
    return ask(method, path, body);
  };
  await advance(run({ request: sent("¿Qué es?") }), three.env, 10_000_000);
  assert.equal(three.posts[0].input[0].content, "¿Qué es?");
  assert.match(three.posts[0].instructions, /can't be seen now/);
  assert.equal(three.saves.at(-1).status, "done");
});

test("what all their agents know of the person is told once, by the app or by the server", () => {
  const about = aboutPerson(" Vera ", [{ text: "Vieja" }, { text: "Trabaja  de noche" }, { nothing: 1 }]);
  assert.deepEqual(about, { name: "Vera", known: ["Vieja", "Trabaja de noche"] });
  assert.deepEqual(aboutPerson(null, "x"), { name: "", known: [] });
  assert.equal(aboutPerson("", Array.from({ length: 80 }, (_, n) => ({ text: `${n} ${"a".repeat(230)}` }))).known.at(-1)?.slice(0, 2), "79");

  const request = `Hola${APP_MARK}${JSON.stringify({ device: "d", hands: 4, where: "On Projects. What you and all their agents know of them: Trabaja de noche" })}`;
  const times = (text: string, words: string) => text.split(words).length - 1;
  // An account the server couldn't look up: what the app said stands.
  assert.equal(times(instructions(agent(), run({ request }), null), "Trabaja de noche"), 1);
  const told = instructions(agent(), run({ request, state: { about } }), null);
  assert.equal(times(told, "Trabaja de noche"), 1);
  assert.ok(told.includes("- Vieja") && told.includes("On Projects.") && told.includes("remember_person"));
  // On its schedule nobody else tells it who they are.
  const alone = instructions(agent(), run({ trigger: "schedule", request: "", state: { about } }), null);
  assert.ok(alone.includes("The person's name is Vera") && alone.includes("- Trabaja de noche"));
});
