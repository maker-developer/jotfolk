// How a run gets to the end of its work. A long job doesn't fit in one conversation: it's done
// in stretches, and at the end of each the agent leaves itself a note and goes on in a new one,
// with nobody having to press anything. And before it says it's done, what it made is held once
// against what was asked: what one remembers doing isn't always what's there.

import type { Agent, Run, RunState } from "./prompt.ts";
import { isAppTool, onlyLooks } from "./app.ts";
import { isWriting } from "./tools.ts";

export const LIMITS = {
  /** Requests per stretch, and per run: plenty for a long job, a stop for one going in circles. */
  stretchSteps: 60,
  steps: 240,
  /** Tokens read (most of them cached), so a runaway can't spend without end. */
  stretchTokens: 3_000_000,
  inputTokens: 12_000_000,
  /** Stretches in a row that changed nothing: going round in circles. */
  idle: 2,
  /** Failures in a row (the AI service or the network) before the run gives up. */
  errors: 6,
  /** The longest answer one request may write. */
  outputTokens: 32_000,
};

/// How long to leave the AI service alone after so many failures in a row: about ten minutes in
/// all, so a bad moment of theirs doesn't end a job of ours.
export function pause(errors: number): number {
  return [15, 45, 90, 180, 300][Math.min(Math.max(errors, 1), 5) - 1] * 1000;
}

/// What a run has done, for its notes and its check: a line each, the latest ones.
const LINES = 80;
/// Work besides writing in pages.
const ALSO_WORK = new Set(["set_home_card", "create_image", "create_agent", "message_agent"]);

/// Writes down how a call went, when it was one that does something.
export function note(state: RunState, name: string, args: Record<string, unknown>, result: unknown): void {
  if (!(isWriting(name) || ALSO_WORK.has(name) || (isAppTool(name) && !onlyLooks(name)))) return;
  const said = (result && typeof result === "object" ? result : {}) as Record<string, any>;
  const about = [args.title, args.text, args.name, args.button, args.task, args.page].find((value) => typeof value === "string" && value.trim());
  const call = about ? `${name} \u201c${String(about).trim().slice(0, 120)}\u201d` : name;
  const failed = (state.failed ?? []).filter((line) => !line.startsWith(`${call}: `));
  if (said.ok === false || said.error != null) {
    // Being told it's already there is an answer, not a failure.
    if (/\balready\b/.test(String(said.error))) return;
    state.failed = [...failed, `${call}: ${String(said.error ?? "it failed").slice(0, 200)}`].slice(-20);
    return;
  }
  state.failed = failed;
  const id = said.id ?? said.page;
  state.did = [...(state.did ?? []), typeof id === "string" && id !== about ? `${call} (page ${id})` : call].slice(-LINES);
  state.made = (state.made ?? 0) + 1;
}

/// Whether to hold the work against the request before ending: once, and only when there's
/// enough to check. A question answered or a to-do noted down ends at once.
export function needsCheck(state: RunState, agent: Agent, words: string): boolean {
  if (state.checked || !agent.can_write) return false;
  const made = state.made ?? 0;
  return made >= 3 || (state.failed ?? []).length > 0 || (made > 0 && words.length > 300);
}

/// What the next request has to be: one more of this stretch, the note that ends it, or the
/// last word of the run. `room` is what's left of its agent's day for this run, in tokens.
export function turning(run: Run, state: RunState, room = Infinity): "note" | "last" | undefined {
  if (isSpent(run, room)) return "last";
  if (run.steps >= LIMITS.steps || run.input_tokens >= LIMITS.inputTokens) return "last";
  if (!isFull(run, state)) return undefined;
  const moved = (state.made ?? 0) > (state.stretch?.made ?? 0);
  return !moved && (state.stretch?.idle ?? 0) + 1 >= LIMITS.idle ? "last" : "note";
}

/// The run has used up what the person lets its agent use in a day.
export function isSpent(run: Run, room: number): boolean {
  return run.input_tokens + run.output_tokens >= room;
}

export function isFull(run: Run, state: RunState): boolean {
  return run.steps - (state.stretch?.steps ?? 0) >= LIMITS.stretchSteps
    || run.input_tokens - (state.stretch?.tokens ?? 0) >= LIMITS.stretchTokens;
}

/// The state a new stretch begins with: the note, what was done, and no conversation.
export function nextStretch(run: Run, state: RunState, words: string): RunState {
  const made = state.made ?? 0;
  const { response_id: _1, logged: _2, outputs: _3, nudges: _4, map: _5, turning: _6, found: _7, ...kept } = state;
  return {
    ...kept,
    note: words.trim().slice(0, 12_000),
    stretch: {
      steps: run.steps, tokens: run.input_tokens, made,
      idle: made > (state.stretch?.made ?? 0) ? 0 : (state.stretch?.idle ?? 0) + 1,
    },
  };
}

export const NOTE_TO_SELF = `[Jotfolk] This stretch of the work ends here. You go on at once in a new one, by yourself, without this conversation: only what you write now comes with you. Write that note to yourself, without calling tools:
1. What's done: the pages, by title and id.
2. What's left, exactly and in order.
3. What the rest needs from here: facts and figures with where they came from, names, what the person answered or prefers, how you're writing it.
If nothing at all is left, call finish instead.`;

export const LAST_WORD = `[Jotfolk] This work has used all the room one run has. Call no more tools. Write your reply to the person now, in their language: what's done, by the pages' titles, and what's left, plainly and without calling it finished. They can tell you to go on from there.`;

/// The same, when it's the day's limit: the person put it there, and can raise it.
export const LAST_OF_THE_DAY = `[Jotfolk] You've reached the most the person lets you use in a day. Call no more tools. Write your reply to them now, in their language: what's done, by the pages' titles, and what's left, plainly and without calling it finished. Say in one short sentence that you've reached today's limit, and that you can go on tomorrow, or now if they raise it in your details.`;

/// What it says when it ends without words of its own.
export const CUT_SHORT = "I couldn't finish all of it in one go. Tell me to go on and I'll pick it up from here.";
export const CUT_BY_THE_DAY = "I've reached my limit for today, so this isn't finished. I can go on tomorrow, or now if you raise it in my details.";

/// How a new stretch opens, after the request.
export function goingOn(state: RunState): string {
  return `[Jotfolk] You're already at this: it's a long job and this is a new stretch of it. Go on from where you were; don't start over or repeat what's done, and don't tell the person about stretches.

YOUR NOTE FROM THE LAST ONE
${state.note || "(You left none: look at what's there and go on.)"}

${record(state)}`;
}

/// The check before the end.
export function check(state: RunState, asked: string): string {
  return `[Jotfolk] Not yet: before you end, hold what you made against what was asked.

WHAT WAS ASKED
${asked.slice(0, 8_000)}

${record(state)}

Go through what was asked, point by point. For each thing, look at what exists now with your tools (read_page, project_tree, open_tasks\u2026), not at what you remember, and count whatever has a number. What's missing or doesn't match, do it now. Add nothing nobody asked for. Then call finish with your whole reply to the person, without mentioning this check; if something truly can't be done, say so plainly in it.`;
}

function record(state: RunState): string {
  const did = state.did ?? [], failed = state.failed ?? [], more = (state.made ?? 0) - did.length;
  return [
    "WHAT THE APP RECORDED YOU DID",
    ...(more > 0 ? [`(${more} earlier things, and then:)`] : []),
    ...(did.length ? did.map((line) => `- ${line}`) : ["- Nothing yet."]),
    ...(failed.length ? ["", "CALLS THAT FAILED (each put right another way, or still to do?)", ...failed.map((line) => `- ${line}`)] : []),
  ].join("\n");
}
