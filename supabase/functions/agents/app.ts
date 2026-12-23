// The person's app, when they're in it. An agent works on the server, but with the app open it
// also has hands there: the app sends, with the person's message, where they are; and it carries
// out the app's own tools in front of them, on their device, and answers what came of it. A
// call to the app waits as a question does (the run's state keeps it), and the app answers it by
// itself unless it has to ask the person first.

import { APP_TOOLS } from "./appTools.ts";
import type { Agent, Run } from "./prompt.ts";

/// What sets the app's own words apart from the person's, in a request and in an answer. The
/// app hides whatever follows it (JotfolkCore's AgentApp).
export const APP_MARK = "\u27E6app\u27E7";

export type AppPresence = {
  /** The device that carries the calls out: only that one does. */
  device: string;
  /** Where the person is, in words, as the app says it. */
  where: string;
  /** It can look on the map and knows how to ask where they are; older ones can't. */
  map?: boolean;
};

/// The person's words, and where they were when they wrote them; null when the app didn't say.
export function splitRequest(request: unknown): { words: string; app: AppPresence | null } {
  const text = String(request ?? "");
  const at = text.lastIndexOf(APP_MARK);
  if (at < 0) return { words: text.trim(), app: null };
  const words = text.slice(0, at).trim();
  try {
    const said = JSON.parse(text.slice(at + APP_MARK.length));
    const device = String(said?.device ?? "").slice(0, 80);
    return { words, app: device ? { device, where: String(said?.where ?? "").slice(0, 2000), ...(said?.map === true ? { map: true } : {}) } : null };
  } catch {
    return { words, app: null };
  }
}

/// What the app answered to a call, without its mark.
export function appAnswer(answer: string): string {
  return answer.startsWith(APP_MARK) ? answer.slice(APP_MARK.length) : answer;
}

/// Whether this run has the app: the person sent it from there, and it isn't on its schedule.
export function hasApp(run: Run): boolean {
  return run.trigger !== "schedule" && splitRequest(run.request).app !== null;
}

/// The ones that only look: an agent that may not write has only these.
const LOOKING = new Set(["open_place", "read_home", "read_comments", "list_library", "list_trash", "read_sheet", "look_at_screen", "find_places", "where_they_are"]);
/// Only for an app that has the map.
const ON_THE_MAP = new Set(["find_places", "where_they_are"]);
const NAMES = new Set(APP_TOOLS.map((tool) => tool.name));

export function appTools(agent: Agent, run?: Run): unknown[] {
  const hasMap = run !== undefined && splitRequest(run.request).app?.map === true;
  return APP_TOOLS
    .filter((tool) => hasMap || !ON_THE_MAP.has(tool.name))
    // Kept to one project, it doesn't arrange the rest of the app.
    .filter((tool) => LOOKING.has(tool.name) || (agent.can_write && !(agent.write_root && ["change_home", "make_smart_folder", "remove_smart_folder"].includes(tool.name))))
    .map((tool) => ({ type: "function", name: tool.name, description: `[In the app, in front of the person] ${tool.description}`, parameters: tool.parameters, strict: false }));
}

/// A call that changes nothing in the app.
export function onlyLooks(name: string): boolean {
  return LOOKING.has(name);
}

export function isAppTool(name: string): boolean {
  return NAMES.has(name);
}

/// The step a call to the app waits on, for the app to read.
export function appStep(name: string, args: Record<string, unknown>): { kind: string; tool: string; subject: string | null; detail: string } {
  const about = args.button ?? args.title ?? args.name ?? args.text ?? args.agent ?? null;
  return { kind: "question", tool: `app.${name}`, subject: about == null ? null : String(about).slice(0, 300), detail: JSON.stringify(args) };
}
