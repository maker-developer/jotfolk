// node --test supabase/functions/agents/stretches.test.ts
// Long jobs that go on by themselves, the check before the end, and bad moments of the service.

import { test } from "node:test";
import assert from "node:assert/strict";
import { advance, OpenAIError, type Engine } from "./engine.ts";
import { LIMITS, pause } from "./stretches.ts";
import type { Agent, Run } from "./prompt.ts";

const OWNER = "11111111-1111-4111-8111-111111111111";
const theAgent: Agent = { id: "a1", owner_id: OWNER, name: "Escritor", instructions: "Escribe el libro entero, veinte capítulos.", schedule: null,
  can_write: true, write_root: null, web: true, time_zone: "UTC", memory: [] };
const run = (extra: Partial<Run> = {}): Run => ({ id: "r1", agent_id: "a1", owner_id: OWNER, trigger: "manual", request: "", status: "running", state: {}, steps: 0, input_tokens: 0, output_tokens: 0, ...extra });
const call = (id: string, name: string, args: unknown) => ({ type: "function_call", call_id: id, name, arguments: JSON.stringify(args) });
const says = (text: string) => ({ type: "message", content: [{ type: "output_text", text }] });
const page = (n: number) => call(`p${n}`, "create_page", { title: `Capítulo ${n}`, content: "Texto." });
const end = (summary: string, more = {}) => call(`f-${summary}`, "finish", { summary, ...more });

/// The service answers what `answer` says to each request, the first being 1.
function world(answer: (n: number, body: any) => any[], agent = theAgent) {
  const posts: any[] = [], steps: any[] = [], saves: any[] = [], made: string[] = [];
  let clock = Date.parse("2026-12-22T10:00:00Z");
  let failing = 0, refusing = false;
  const env: Engine = {
    model: "test-model", now: () => clock, sleep: async (ms) => { clock += ms; },
    async openai(method, path, body) {
      if (failing > 0) { failing -= 1; throw new OpenAIError("Overloaded", 529); }
      if (method === "POST") { posts.push(structuredClone(body)); return { id: `resp${posts.length}`, status: "queued" }; }
      const n = Number(path.replace("/responses/resp", ""));
      return { id: `resp${n}`, status: "completed", output: answer(n, posts[n - 1]), usage: { input_tokens: 1000, output_tokens: 10 } };
    },
    async rpc(name, args) {
      if (name === "page_create_as") {
        if (refusing) throw new Error("The database is busy.");
        made.push(String(args.p_title));
        return { id: "44444444-4444-4444-8444-444444444444", title: args.p_title, blocks: ["b1"] };
      }
      return [];
    },
    async recordUser() { return OWNER; }, async pageTitle() { return null; }, async blockPage() { return null; }, async addChange() {}, async saveMemory() {},
    async loadAgent() { return agent; }, async saveRun(_r, patch) { saves.push(structuredClone(patch)); return true; },
    async addStep(_r, step) { steps.push(step); }, async finishedAgent() {},
  };
  /// Wake after wake, the state going through the database each time, until it ends or waits.
  const live = async (r: Run) => {
    for (let wake = 0; wake < 400; wake++) {
      await advance(r, env, clock + 115_000);
      r.state = JSON.parse(JSON.stringify(r.state));
      if (saves.at(-1).status) return saves.at(-1);
      clock += 60_000;
    }
    throw new Error("It never ended.");
  };
  return { env, posts, steps, saves, made, live, fail: (n: number) => { failing = n; }, refuse: (on: boolean) => { refusing = on; } };
}

const lastWords = (body: any) => String(body.input.at(-1)?.content ?? body.input.at(-1)?.output ?? "");
const isNote = (body: any) => /This stretch of the work ends here/.test(lastWords(body));
const isLast = (body: any) => /used all the room/.test(lastWords(body));
const isCheck = (body: any) => /hold what you made against/.test(lastWords(body));

test("a job longer than one stretch goes on by itself to the end, with a note and without repeating", async () => {
  let chapter = 0;
  const w = world((_n, body) => {
    if (isNote(body)) return [says(`Hechos ${chapter} capítulos; falta desde el ${chapter + 1}.`)];
    if (chapter < 100) { chapter += 1; return [page(chapter)]; }
    return [end("El libro está entero.")];
  });
  const r = run();
  const last = await w.live(r);
  assert.equal(last.status, "done");
  assert.equal(last.summary, "El libro está entero.");
  assert.equal(w.made.length, 100);
  assert.equal(new Set(w.made).size, 100, "nothing is written twice");

  const opened = w.posts.filter((p) => !p.previous_response_id);
  assert.equal(opened.length, 2);
  assert.match(lastWords(opened[1]), /Do your task now/);
  assert.match(lastWords(opened[1]), /Hechos 60 capítulos; falta desde el 61/);
  assert.match(lastWords(opened[1]), /create_page \u201cCapítulo 60\u201d/);
  assert.match(opened[1].instructions, /veinte capítulos/);
  assert.ok(!w.steps.some((s) => s.kind === "message"), "its notes to itself aren't shown");
  assert.equal(w.posts.filter(isCheck).length, 1);
});

test("one that never ends stops at the run's limit, with its own last words", async () => {
  let n = 0;
  const w = world((_n, body) => isNote(body) ? [says("Sigo.")] : isLast(body) ? [says("Llevo muchos; quedan otros.")] : [page(++n)]);
  const r = run();
  const last = await w.live(r);
  assert.equal(last.status, "done");
  assert.equal(last.summary, "Llevo muchos; quedan otros.");
  assert.equal(r.steps, LIMITS.steps + 1);
  assert.equal(w.posts.filter(isLast).length, 1);
});

test("one that goes in circles without making anything stops much sooner", async () => {
  const w = world((n, body) => isNote(body) ? [says("Sigo mirando.")] : isLast(body) ? [says("No encontré nada.")] : [call(`c${n}`, "search_pages", { query: "x" })]);
  const r = run();
  const last = await w.live(r);
  assert.equal(last.summary, "No encontré nada.");
  assert.ok(r.steps <= LIMITS.stretchSteps * 2 + 2, `${r.steps} steps`);
});

test("what was made is held once against what was asked, and what's missing is done", async () => {
  const w = world((n) => [[page(1), page(2), page(3)], [end("Los cuatro capítulos.")], [page(4)], [end("Ahora sí, los cuatro.")]][n - 1]);
  const r = run({ trigger: "chat", request: "Escribe cuatro capítulos" });
  const last = await w.live(r);
  assert.equal(last.summary, "Ahora sí, los cuatro.");
  assert.deepEqual(w.made, ["Capítulo 1", "Capítulo 2", "Capítulo 3", "Capítulo 4"]);
  assert.equal(w.posts[2].input[0].type, "function_call_output", "the finish gets its answer");
  assert.match(lastWords(w.posts[2]), /Escribe cuatro capítulos/);
  assert.match(lastWords(w.posts[2]), /create_page \u201cCapítulo 3\u201d \(page 4444/);
  assert.equal(w.posts.length, 4);
  assert.equal(w.steps.filter((s) => s.kind === "done").length, 1);
});

test("words in place of finish are checked too", async () => {
  const w = world((n) => [[page(1), page(2), page(3)], [says("Hecho.")], [end("Hecho y mirado.")]][n - 1]);
  const last = await w.live(run({ trigger: "chat", request: "Tres capítulos" }));
  assert.equal(last.summary, "Hecho y mirado.");
  assert.equal(w.posts.filter(isCheck).length, 1);
});

test("a small thing, a question or a quiet round end at once", async () => {
  const small = world((n) => [[page(1)], [end("Apuntado.")]][n - 1]);
  await small.live(run({ trigger: "chat", request: "Apunta esto" }));
  assert.equal(small.posts.length, 2);

  const chat = world(() => [says("Son las diez.")]);
  await chat.live(run({ trigger: "chat", request: "¿Qué hora es?" }));
  assert.equal(chat.posts.length, 1);

  const quiet = world((n) => [[page(1), page(2), page(3)], [end("Nada.", { nothing_new: true })]][n - 1]);
  const last = await quiet.live(run({ trigger: "schedule" }));
  assert.equal(last.quiet, true);
  assert.equal(quiet.posts.length, 2);
});

test("a write that failed isn't passed off as done; put right, it's forgotten", async () => {
  const w = world((n) => {
    w.refuse(n === 1);
    return [[page(1)], [end("Creada.")], [page(1)], [end("Creada de verdad.")]][n - 1];
  });
  const r = run({ trigger: "chat", request: "Crea el capítulo 1" });
  const last = await w.live(r);
  assert.match(lastWords(w.posts[2]), /CALLS THAT FAILED[^]*Capítulo 1\u201d: The database is busy/);
  assert.equal(last.summary, "Creada de verdad.");
  assert.deepEqual(r.state.failed, []);
});

test("being told it's already there is an answer, not a failure", async () => {
  const w = world((n) => [[call("t1", "add_task", { text: "Llamar al banco" })], [end("Ya la tenías.")]][n - 1]);
  const rpc = w.env.rpc;
  w.env.rpc = async (name, args) => name === "tasks_open_as" ? [{ id: "x", text: "Llamar al banco", page: "p", pageTitle: "Tareas" }] : rpc(name, args);
  const last = await w.live(run({ trigger: "chat", request: "Apunta llamar al banco" }));
  assert.equal(last.summary, "Ya la tenías.");
  assert.equal(w.posts.length, 2);
  assert.match(w.steps.find((s) => s.failed)?.detail ?? "", /already on/);
});

test("a finish at the very end of a stretch is checked in the next one", async () => {
  const w = world((n) => [[page(1), page(2), page(3)], [end("Los tres.")], [end("Los tres, mirados.")]][n - 1]);
  const last = await w.live(run({ steps: LIMITS.stretchSteps - 1 }));
  assert.ok(isNote(w.posts[1]));
  assert.equal(w.posts[2].previous_response_id, undefined);
  assert.ok(isCheck(w.posts[2]));
  assert.equal(last.summary, "Los tres, mirados.");
});

test("a request that doesn't arrive is sent again without doing the work twice", async () => {
  const w = world((n) => [[page(1), page(2)], [end("Hecho.")]][n - 1]);
  const post = w.env.openai;
  let broken = true;
  w.env.openai = async (method, path, body: any) => {
    if (method === "POST" && body.previous_response_id && broken) { broken = false; throw new OpenAIError("Bad gateway", 502); }
    return post(method, path, body);
  };
  const last = await w.live(run());
  assert.equal(last.status, "done");
  assert.deepEqual(w.made, ["Capítulo 1", "Capítulo 2"]);
  assert.deepEqual(w.posts[1].input.map((i: any) => i.call_id), ["p1", "p2"]);
});

test("a bad moment of the service is waited out; one that lasts ends the run and says why", async () => {
  const w = world((n) => [[page(1)], [end("Hecho.")]][n - 1]);
  w.fail(LIMITS.errors - 1);
  const start = w.env.now();
  await advance(run(), w.env, start + 115_000);
  assert.equal(Date.parse(w.saves.at(-1).lease_until), start + pause(1), "it isn't tried again at once");
  assert.equal((await w.live(run({ state: { errors: 1 } }))).status, "done");

  const gone = world(() => []);
  gone.fail(1000);
  const last = await gone.live(run());
  assert.equal(last.status, "failed");
  assert.match(last.error, /Overloaded/);
  assert.ok([1, 2, 3, 4, 5].reduce((sum, n) => sum + pause(n), 0) >= 10 * 60_000);
});

const isDayEnd = (body: any) => /most the person lets you use in a day/.test(lastWords(body));

test("at its limit for the day it stops, and says what's done and what's left", async () => {
  let chapter = 0;
  const w = world((_n, body) => isDayEnd(body) ? [says("Hechos dos; faltan dieciocho.")] : [page(chapter += 1)], { ...theAgent, daily_tokens: 5_000 });
  // The morning's run used three thousand: two requests of a thousand and ten fit, and the third is the last.
  w.env.spentToday = async () => 3_000;
  const last = await w.live(run());
  assert.equal(last.status, "done");
  assert.equal(last.summary, "Hechos dos; faltan dieciocho.");
  assert.deepEqual(w.made, ["Capítulo 1", "Capítulo 2"]);
  assert.equal(w.posts.length, 3);
  assert.deepEqual(w.posts[2].input.filter((i: any) => i.call_id).map((i: any) => i.call_id), ["p2"], "what it had just done goes with it");
});

test("without words of its own at the limit, it says so for it", async () => {
  const w = world((_n, body) => isDayEnd(body) ? [] : [page(1)], { ...theAgent, daily_tokens: 1_000 });
  w.env.spentToday = async () => 0;
  assert.match((await w.live(run())).summary, /limit for today/);
});

test("raised meanwhile, it goes on; with no limit, the day isn't even asked for", async () => {
  const limited: Agent = { ...theAgent, daily_tokens: 1_500 };
  const w = world((n) => n <= 2 ? [page(n)] : [end("Hechos.")], limited);
  w.env.spentToday = async () => { limited.daily_tokens = 1_000_000; return 0; };
  // Asked with the old limit in this wake, with the new one in the next.
  const r = run();
  await advance(r, w.env, w.env.now() + 10_001);
  assert.equal((await w.live(r)).summary, "Hechos.");

  const free = world((n) => n === 1 ? [page(1)] : [end("Hecho.")]);
  free.env.spentToday = async () => { throw new Error("Not needed."); };
  assert.equal((await free.live(run())).status, "done");
});
