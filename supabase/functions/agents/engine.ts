// Carries a run forward with OpenAI's Responses API, a few steps per wake.
//
// Each request goes in background mode: OpenAI works on it on its side while the function polls,
// so a long think never holds a wake. A run keeps the last response's id; the next request
// continues from it (OpenAI keeps the conversation, reasoning included), so nothing is sent
// twice. When a response asks for tools, they run here, their results are kept in the run as
// they come (a wake that ends half way never runs one twice), and they go back in one request.
// The run ends when the agent calls finish, asks the person something (it waits), fails, or
// reaches its limits. How a long one goes on by itself, and is checked before it ends, is in
// stretches.ts.

import { instructions, NUDGE, type Agent, type Run, type RunState } from "./prompt.ts";
import { appAnswer, appStep, appTools, goesByItself, hasApp, isAppTool, saysNothing, splitRequest } from "./app.ts";
import type { ClaudeClient } from "../_shared/models.ts";
import { claude } from "./claude.ts";
import { mapOf } from "./map.ts";
import { onWeb, THREAD, type Place } from "./places.ts";
import { check, CUT_BY_THE_DAY, CUT_SHORT, goingOn, isFull, isSpent, LAST_OF_THE_DAY, LAST_WORD, LIMITS, needsCheck, nextStretch, note, NOTE_TO_SELF, pause, turning } from "./stretches.ts";
import { brought, gather, withinSearches, withoutMarks } from "./searches.ts";
import { declarations, destination, runTool, type Store, type ToolStep } from "./tools.ts";

export interface Engine extends Store {
  openai(method: "GET" | "POST", path: string, body?: unknown): Promise<any>;
  loadAgent(id: string): Promise<Agent | null>;
  /** Saves the run's progress; false when it was stopped or removed meanwhile. */
  saveRun(run: Run, patch: Partial<Run> & { status?: string; summary?: string | null; error?: string | null; finished?: boolean }): Promise<boolean>;
  addStep(run: Run, step: { kind: string; tool?: string | null; subject?: string | null; detail?: string | null; failed?: boolean; place?: Place | null }): Promise<void>;
  finishedAgent(agent: Agent): Promise<void>;
  /** Addresses where the service can fetch these photos of the person's, for a while. */
  photos?(owner: string, hashes: string[]): Promise<string[]>;
  /** The agent's earlier runs, oldest first, as the conversation they make with the person. */
  history?(run: Run): Promise<unknown[]>;
  /** Who the person is, and what all their agents know of them. */
  about?(owner: string): Promise<{ name: string; known: string[] }>;
  /** What the agent's other runs of the day have used, in tokens: asked only when it has a limit. */
  spentToday?(run: Run): Promise<number>;
  now(): number;
  sleep(ms: number): Promise<void>;
  model: string;
  /** The model the person picked for their agents; without it, `model`. */
  modelFor?(owner: string): Promise<{ service: "meta" | "openai" | "claude"; model: string }>;
  /** Anthropic's client, when the server has its key. */
  claude?: ClaudeClient;
  /** Meta's, with OpenAI's same Responses. */
  meta?(method: "GET" | "POST", path: string, body?: unknown): Promise<any>;
}

class Stop extends Error {}

/// OpenAI answered with an error worth showing (a wrong key, no credit, an unknown model).
export class OpenAIError extends Error {
  status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

/// Works on the run until `deadline` (ms since 1970), it ends, or it waits for the person.
export async function advance(run: Run, env: Engine, deadline: number): Promise<void> {
  const agent = await env.loadAgent(run.agent_id);
  if (!agent) return;
  // What this run may use of the agent's day: the person may raise it meanwhile, and the next wake sees it.
  const room = agent.daily_tokens && env.spentToday ? agent.daily_tokens - await env.spentToday(run) : Infinity;
  const rootTitle = agent.write_root ? await env.pageTitle(agent.write_root) : null;
  let state: RunState = { ...(run.state ?? {}) };
  const { words, app } = splitRequest(run.request);
  const inApp = hasApp(run), byItself = goesByItself(run.request);
  // What it's told when it goes by itself is long, and it isn't the size of the job.
  const weighed = byItself ? "" : words;
  // One model for the whole run, even if the person picks another meanwhile. One begun before
  // there was a choice goes on with OpenAI's.
  state.model ??= state.response_id || !env.modelFor ? { service: "openai", model: env.model } : await env.modelFor(agent.owner_id);
  const thinker = state.model;
  const isClaude = thinker.service === "claude" && env.claude !== undefined;
  const isMeta = thinker.service === "meta" && env.meta !== undefined;
  const service = isClaude ? "Claude" : isMeta ? "Meta" : "OpenAI";
  const ask = isClaude ? claude(env.claude!, () => state, { now: () => env.now(), deadline }) : isMeta ? env.meta! : env.openai;
  const tools = inApp ? withoutTwins(declarations(agent), appTools(agent, run)) : declarations(agent);

  const save = async (patch: Partial<Run> & Record<string, unknown> = {}) => {
    run.state = state;
    const ok = await env.saveRun(run, { state, steps: run.steps, input_tokens: run.input_tokens, output_tokens: run.output_tokens, ...patch });
    if (!ok) throw new Stop();
  };

  const finish = async (said: string, nothingNew = false) => {
    const summary = cleanText(said).trim() || "Done.";
    await env.addStep(run, { kind: "done", detail: summary.slice(0, 4000), place: THREAD });
    // Only a run nobody asked for may stay quiet: whatever the person said gets its reply.
    const quiet = run.trigger === "schedule" ? nothingNew : byItself && (nothingNew || saysNothing(summary));
    state.found = undefined;
    await save({ status: "done", summary: summary.slice(0, 4000), finished: true, ...(quiet ? { quiet: true } : {}) });
    await env.finishedAgent(agent);
  };

  const fail = async (message: string) => {
    await env.addStep(run, { kind: "error", detail: message.slice(0, 1000), failed: true });
    await save({ status: "failed", error: message.slice(0, 1000), finished: true });
    await env.finishedAgent(agent);
  };

  // What the run is about, in the person's words: their message, or the agent's task.
  const photos = app?.photos ?? [];
  const asked = words || (photos.length ? "(They sent photos, without words.)" : `Your task: ${agent.instructions}`);

  /// Asks OpenAI for the next response. What it means for the run (`then`) is kept only once the
  /// service has the request: one that didn't arrive is made again, the same.
  const submit = async (input: unknown[], then: Partial<RunState> = {}): Promise<void> => {
    const turn = state.response_id ? state.turning ?? turning(run, state, room) : undefined;
    // Meta forgets what its searches found: it's told again, once.
    const known = isMeta && state.response_id ? brought(state) : null;
    // On a call there's someone waiting on the phone: it thinks less and answers sooner.
    // The hour is the run's own, not the minute's: with the same words, what was read before is
    // remembered by the service and costs next to nothing.
    if (!state.clock || env.now() - state.clock > 3_600_000) state.clock = env.now();
    const body: Record<string, unknown> = {
      model: thinker.model,
      instructions: instructions(agent, run, rootTitle, new Date(state.clock)),
      input: [...input, ...(known ? [{ role: "user", content: known }] : []), ...(turn ? [{ role: "user", content: turn === "note" ? NOTE_TO_SELF : isSpent(run, room) ? LAST_OF_THE_DAY : LAST_WORD }] : [])],
      tools: withinSearches(tools, state),
      ...(isMeta && agent.web ? { include: ["web_search_call.results"] } : {}),
      background: true,
      store: true,
      max_output_tokens: LIMITS.outputTokens,
      ...(state.plain ? {} : { reasoning: { effort: app?.call !== undefined ? "low" : "medium", summary: "auto" } }),
      ...(state.response_id ? { previous_response_id: state.response_id } : {}),
    };
    let made;
    try {
      made = await ask("POST", "/responses", body);
    } catch (error) {
      if (error instanceof OpenAIError && error.status === 400 && /reasoning/i.test(error.message) && !state.plain) {
        state.plain = true;
        return submit(input, then);
      }
      throw error;
    }
    state = { ...state, ...then, response_id: made.id, errors: 0, outputs: undefined, turning: turn, ...(known ? { found: undefined } : {}) };
    run.steps += 1;
    await save();
  };

  /// Goes on in a new conversation, with a note of the last one; the loop opens it.
  const goOn = async (words: string, more: Partial<RunState> = {}) => {
    state = { ...nextStretch(run, state, words), ...more };
    await save();
  };

  try {
    while (env.now() < deadline - 10_000) {
      // The person answered the question the run waits on.
      if (state.ask_call && state.answer !== undefined) {
        const said = appAnswer(state.answer);
        // The app's own answer goes as it is; the person's words, as an answer. Then on with the
        // other calls of the same turn: OpenAI wants the result of every one.
        const result = said === state.answer
          ? output(state.ask_call, { ok: true, answer: said })
          : { type: "function_call_output" as const, call_id: state.ask_call, output: said };
        if (state.ask_tool) note(state, state.ask_tool.name, state.ask_tool.args, parse(said));
        state = { ...state, outputs: [...(state.outputs ?? []), result], ask_call: undefined, ask_tool: undefined, answer: undefined };
        await save();
        continue;
      }
      if (state.ask_call) {
        await save({ status: "waiting", lease_until: null });
        return;
      }
      if (!state.response_id) {
        // The person's message starts the run; with none, it's the plain task. What came before
        // (their messages and the agent's replies) goes first, so it's one conversation.
        if (state.map === undefined) {
          state.map = await mapOf(agent, env);
          // Its work is as good as it can be without knowing who it's for.
          try { state.about = await env.about?.(run.owner_id); } catch (error) { console.error("about", String(error).slice(0, 200)); }
          run.state = state;
        }
        const opening = words || (photos.length ? "" : run.trigger === "schedule" ? "It's your scheduled time. Do your task now." : "Do your task now.");
        const before = env.history ? await env.history(run) : [];
        const parts = [...(opening ? [opening] : []), ...(state.stretch ? [goingOn(state)] : []), ...(state.checking ? [check(state, asked)] : [])];
        const seen = photos.length && !state.blind && env.photos ? await env.photos(run.owner_id, photos) : [];
        const said = parts.join("\n\n") || (seen.length ? "" : "(They sent photos, but they can't be seen now: say so.)");
        // Photos go by themselves when they came so.
        const content = seen.length ? [...(said ? [{ type: "input_text", text: said }] : []), ...seen.map((image_url) => ({ type: "input_image", image_url }))] : said;
        try {
          await submit([...before, { role: "user", content }], { checking: undefined });
        } catch (error) {
          if (!seen.length || !(error instanceof OpenAIError) || error.status !== 400) throw error;
          // It won't take them: better its work without them than none.
          console.error("photos", error.message.slice(0, 300));
          state.blind = true;
          await save();
        }
        continue;
      }

      // Claude answers while one waits, and needs to know what it may use.
      const response = await ask("GET", `/responses/${state.response_id}`, isClaude ? { model: thinker.model, tools } : undefined);
      // No time left in this wake for it: the next one asks again.
      if (response.status === "later") break;
      if (response.status === "queued" || response.status === "in_progress") {
        if (env.now() > deadline - 15_000) break;
        await env.sleep(1_200);
        continue;
      }
      if (response.status === "failed" && photos.length && !state.blind && !(state.did?.length) && /image|photo|picture|url|fetch|download/i.test(String(response.error?.message ?? ""))) {
        // It took the request and couldn't get the photos: from the start, without them.
        console.error("photos", String(response.error?.message).slice(0, 300));
        state = { ...state, blind: true, response_id: undefined };
        await save();
        continue;
      }
      if (response.status === "failed" || response.status === "cancelled") {
        await fail(`${service}: ${response.error?.message ?? response.status}`);
        return;
      }

      const items: any[] = response.output ?? [];
      if (state.logged !== response.id) {
        run.input_tokens += response.usage?.input_tokens ?? 0;
        run.output_tokens += response.usage?.output_tokens ?? 0;
        state.cached = (state.cached ?? 0) + (response.usage?.input_tokens_details?.cached_tokens ?? 0);
        gather(state, items);
        // A note to itself isn't something it says to the person.
        for (const item of items) if (!(state.turning === "note" && item.type === "message")) await logItem(item, run, env);
        state.logged = response.id;
        await save();
      }

      const calls = items.filter((item) => item.type === "function_call");
      const reply = messageText(items);
      if (state.turning) {
        const ended = calls.find((call) => call.name === "finish");
        const summary = ended ? String(parse(ended.arguments).summary ?? "").trim() : "";
        if (state.turning === "last") {
          await finish(summary || reply || (isSpent(run, room) ? CUT_BY_THE_DAY : CUT_SHORT));
          return;
        }
        // Nothing left: it's done, after its check. Else, on with what's left.
        if (!ended) await goOn(reply);
        else if (needsCheck(state, agent, weighed)) await goOn(summary, { checked: true, checking: true });
        else {
          await finish(summary || reply);
          return;
        }
        continue;
      }
      if (!calls.length) {
        if (response.status === "incomplete" && response.incomplete_details?.reason === "max_output_tokens") {
          await submit([{ role: "user", content: "Your answer was cut off. Go on, in smaller parts." }]);
          continue;
        }
        // When the person wrote something, words without tools are the reply: no need to push for finish.
        if ((state.nudges ?? 0) >= 2 || (reply && (words || photos.length))) {
          if (needsCheck(state, agent, weighed)) {
            if (isFull(run, state)) await goOn(reply, { checked: true, checking: true });
            else await submit([{ role: "user", content: check(state, asked) }], { checked: true });
            continue;
          }
          await finish(reply || "Done.");
          return;
        }
        await submit([{ role: "user", content: NUDGE }], { nudges: (state.nudges ?? 0) + 1 });
        continue;
      }

      const outputs = [...(state.outputs ?? [])];
      let summary: string | null = null;
      let nothingNew = false;
      let ending: string | null = null;
      for (const call of calls) {
        if (outputs.some((o) => o.call_id === call.call_id)) continue;
        const args = parse(call.arguments);
        if (call.name === "ask_user" || call.name === "ask_choice" || call.name === "start_quiz") {
          // The app shows these in the thread: options to pick, or a quiz to take.
          // The run waits; the answer (or the quiz's results) comes back as the person's words.
          const asked = waitingStep(call.name, args);
          if (!asked) {
            outputs.push(output(call.call_id, { ok: false, error: call.name === "start_quiz" ? "Give at least one question, each with its answer." : "Write the question, and for ask_choice two or more options." }));
            continue;
          }
          await env.addStep(run, { ...asked, place: THREAD });
          state.outputs = outputs;
          state.ask_call = call.call_id;
          await save({ status: "waiting", lease_until: null });
          return;
        }
        if (isAppTool(call.name) && inApp) {
          // The app does it in front of the person, and answers.
          await env.addStep(run, appStep(call.name, args));
          state.outputs = outputs;
          state.ask_call = call.call_id;
          state.ask_tool = { name: call.name, args };
          await save({ status: "waiting", lease_until: null });
          return;
        }
        if (call.name === "finish") {
          summary = String(args.summary ?? "").trim() || "Done.";
          nothingNew = args.nothing_new === true;
          ending = call.call_id;
          continue;
        }
        await goTo(destination(call.name, args, agent), call.name, run, env);
        const { result, step } = await runTool(call.name, args, agent, run, env);
        await logTool(step, run, env);
        note(state, call.name, args, result);
        outputs.push(output(call.call_id, result));
        state.outputs = outputs;
        await save();
      }
      if (summary !== null && ending !== null) {
        if (nothingNew || !needsCheck(state, agent, weighed)) {
          state.outputs = undefined;
          await finish(summary, nothingNew);
          return;
        }
        if (isFull(run, state)) await goOn(summary, { checked: true, checking: true });
        else await submit([...outputs, output(ending, { ok: false, not_yet: check(state, asked) })], { checked: true });
        continue;
      }
      await submit(outputs);
    }
    // Out of time for this wake: let the next one go on.
    await save({ lease_until: null });
  } catch (error) {
    if (error instanceof Stop) return;
    if (error instanceof OpenAIError && error.status >= 400 && error.status < 500 && error.status !== 429) {
      await safely(() => fail(`${service}: ${error.message}`));
      return;
    }
    state.errors = (state.errors ?? 0) + 1;
    const message = error instanceof Error ? error.message : String(error);
    if (state.errors >= LIMITS.errors) {
      await safely(() => fail(message));
    } else {
      // It's tried again in a while, not at once: a bad moment passes.
      await safely(() => save({ lease_until: new Date(env.now() + pause(state.errors!)).toISOString() }));
    }
  }
}

/// The step a question or a quiz waits on: plain words for ask_user; for the others, the
/// question's subject and its whole content as JSON in detail, for the app to show.
export function waitingStep(name: string, args: Record<string, unknown>): { kind: string; tool: string | null; subject: string | null; detail: string } | null {
  if (name === "ask_user") {
    const question = String(args.question ?? "").trim().slice(0, 2000);
    return question ? { kind: "question", tool: null, subject: null, detail: question } : null;
  }
  if (name === "ask_choice") {
    const question = String(args.question ?? "").trim().slice(0, 500);
    const options = (Array.isArray(args.options) ? args.options : []).map((o) => String(o ?? "").trim().slice(0, 80)).filter(Boolean).slice(0, 8);
    if (!question || options.length < 2) return null;
    const recommended = typeof args.recommended === "string" && options.includes(args.recommended) ? args.recommended : null;
    return { kind: "question", tool: "ask_choice", subject: question, detail: JSON.stringify({ question, options, allows_multiple: args.allows_multiple === true, recommended }) };
  }
  const questions = (Array.isArray(args.questions) ? args.questions : []).filter((q: any) => q && String(q.question ?? "").trim() && String(q.answer ?? "").trim()).slice(0, 30);
  if (!questions.length) return null;
  const title = String(args.title ?? "").trim().slice(0, 120) || "Quiz";
  return { kind: "question", tool: "start_quiz", subject: title, detail: JSON.stringify({ title, questions }) };
}

/// In the app, to-dos are made there: it knows hours, lengths and repeats, and they're seen. And so
/// are documents and presentations, when it has them: with their pictures, and slide by slide.
function withoutTwins(own: unknown[], app: unknown[]): unknown[] {
  const twins = new Map([["write_document", "make_document"], ["write_presentation", "make_presentation"]]), has = new Set(app.map((tool: any) => tool.name));
  return [...own.filter((tool: any) => tool.name !== "add_task" && !has.has(twins.get(tool.name) ?? "")), ...app];
}

function output(callID: string, value: unknown) {
  return { type: "function_call_output" as const, call_id: callID, output: JSON.stringify(value) };
}

function parse(text: unknown): Record<string, unknown> {
  try {
    const value = JSON.parse(withoutMarks(String(text ?? "{}")));
    return value && typeof value === "object" ? value : {};
  } catch {
    return {};
  }
}

/// Drops the marks web searches leave in the words, which would show as junk.
export function cleanText(text: string): string {
  return withoutMarks(text)
    .replace(/[ \t]+\n/g, "\n")
    .replace(/ {2,}/g, " ");
}

function messageText(items: any[]): string {
  return cleanText(items
    .filter((item) => item.type === "message")
    .flatMap((item) => item.content ?? [])
    .filter((part: any) => part.type === "output_text")
    .map((part: any) => part.text)
    .join("\n"))
    .trim();
}

/// Writes what a response did into the run's steps: its thinking (the summary OpenAI gives),
/// what it said, and the searches and code it ran on OpenAI's side.
async function logItem(item: any, run: Run, env: Engine): Promise<void> {
  switch (item.type) {
    case "reasoning": {
      const text = (item.summary ?? []).map((part: any) => part.text).join("\n\n").trim();
      if (text) await env.addStep(run, { kind: "thinking", detail: text.slice(0, 4000) });
      break;
    }
    case "message": {
      const text = messageText([item]);
      if (text) await env.addStep(run, { kind: "message", detail: text.slice(0, 4000) });
      break;
    }
    case "web_search_call": {
      const query = item.action?.query ?? item.action?.url ?? null;
      await env.addStep(run, { kind: "tool", tool: "web_search", subject: query ? String(query).slice(0, 300) : null, place: onWeb(item.action?.url) });
      break;
    }
    case "code_interpreter_call":
      await env.addStep(run, { kind: "tool", tool: "code", detail: String(item.code ?? "").slice(0, 2000), place: THREAD });
      break;
  }
}

/// Says where the agent is going before it works there, so its cursor arrives first. Showing
/// it is never worth failing the work.
async function goTo(place: Place | null, tool: string, run: Run, env: Engine): Promise<void> {
  if (!place) return;
  try {
    await env.addStep(run, { kind: "going", tool, place });
  } catch {
    // The cursor stays where it was; the tool's own step says the place again.
  }
}

async function logTool(step: ToolStep, run: Run, env: Engine): Promise<void> {
  await env.addStep(run, { kind: "tool", tool: step.tool, subject: step.subject?.slice(0, 300) ?? null, detail: step.detail, failed: step.failed, place: step.place });
}

async function safely(work: () => Promise<void>): Promise<void> {
  try {
    await work();
  } catch {
    // The run was stopped or removed meanwhile: nothing to keep.
  }
}
