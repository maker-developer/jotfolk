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
  /** 2: it carries out all that Jot does (blocks, files, the browser…); 3: documents and presentations too; 4: what all their agents know of the person; 5: boards, files, sums, pictures worked on, their calendar and the rest of CRAFTS. Older ones, only the first tools. */
  hands?: number;
  /** The files sent with this message and the ones from before, a line each, to read with read_document. */
  files?: string[];
  before?: string[];
  /** The photos sent with this message, by their SHA-256 in the person's files: it's given them to look at. */
  photos?: string[];
  /** They're on a call: what was said last on it, and the answer will be read out to them. */
  call?: string;
};

/// What comes before what the app says the agents know of the person, the last thing in where they are.
const KNOWN = "What you and all their agents know of them: ";

/// Where they are without it, when the server has the whole of it.
export function placeOnly(where: string): string {
  const at = where.lastIndexOf(KNOWN);
  return at < 0 ? where : where.slice(0, at).trim();
}

const lines = (value: unknown): string[] => (Array.isArray(value) ? value : []).map((line) => String(line ?? "").replace(/\s+/g, " ").trim().slice(0, 300)).filter(Boolean).slice(0, 12);

/// The person's words, and where they were when they wrote them; null when the app didn't say.
export function splitRequest(request: unknown): { words: string; app: AppPresence | null } {
  const text = String(request ?? "");
  const at = text.lastIndexOf(APP_MARK);
  if (at < 0) return { words: text.trim(), app: null };
  const words = text.slice(0, at).trim();
  try {
    const said = JSON.parse(text.slice(at + APP_MARK.length));
    const device = String(said?.device ?? "").slice(0, 80);
    if (!device) return { words, app: null };
    const files = lines(said?.files), before = lines(said?.before);
    const photos = (Array.isArray(said?.photos) ? said.photos : []).filter((hash: unknown) => typeof hash === "string" && /^[0-9a-f]{64}$/.test(hash)).slice(0, 8);
    return { words, app: {
      device, where: String(said?.where ?? "").slice(0, 2000), ...(said?.map === true ? { map: true } : {}),
      ...(Number(said?.hands) >= 2 ? { hands: Math.min(Number(said.hands), 5) } : {}), ...(files.length ? { files } : {}), ...(before.length ? { before } : {}), ...(photos.length ? { photos } : {}),
      ...(typeof said?.call === "string" ? { call: said.call.slice(-2000) } : {}),
    } };
  } catch {
    return { words, app: null };
  }
}

/// Something happened that the person left to the agent (`watch`): the app sends it to work by
/// itself, and nobody is waiting for a reply. What it was, in a line for the runs that come after;
/// null when the person asked for the run.
export function becauseOf(request: unknown): string | null {
  const text = String(request ?? ""), at = text.lastIndexOf(APP_MARK);
  if (at < 0) return null;
  try {
    const why = JSON.parse(text.slice(at + APP_MARK.length))?.because;
    if (why === null || typeof why !== "object") return null;
    const things = lines(why.things).slice(0, 3).join(", ").slice(0, 300), asked = String(why.said ?? "").replace(/\s+/g, " ").trim().slice(0, 300);
    return `(Nobody said this: it happened, and you did what they left to you for each time.${things ? ` It was: ${things}.` : ""}${asked ? ` What they left to you: \u201c${asked}\u201d` : ""})`;
  } catch {
    return null;
  }
}

export function goesByItself(request: unknown): boolean {
  return becauseOf(request) !== null;
}

/// A reply that only says there was nothing to do: a dash, as such a run is told to give.
export function saysNothing(reply: string): boolean {
  return /^[\s.\u2012-\u2015-]*$/.test(reply);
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
const LOOKING = new Set(["open_place", "read_comments", "list_library", "list_trash", "read_sheet", "look_at_screen", "find_places", "where_they_are",
  "read_blocks", "read_project", "read_file", "check_web", "read_document", "show_results", "work_together", "remember_person",
  // Going back to an earlier version is refused by the app itself to one that may not write.
  "export_page", "work_out", "draw_chart", "page_versions", "recall", "look_back", "make_qr", "edit_picture", "their_calendar", "prepare_message", "watch"]);
/// On websites, where the person is asked by the app: they change no page of theirs.
const ON_THE_WEB = new Set(["use_browser", "sign_in", "work_together", "save_link"]);
/// Only for an app that carries them out.
const LATER = new Set(["read_blocks", "set_reminder", "edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text", "read_project", "read_file", "write_file", "check_web",
  "place_image", "save_link", "read_document", "use_browser", "sign_in", "show_results", "work_together", "update_agent", "stop_agent", "delete_agent"]);
/// Only for an app that has documents and presentations.
const NEWEST = new Set(["make_document", "set_paper", "make_presentation", "edit_slides"]);
/// Only for an app where all their agents know the same of the person.
const SHARED = new Set(["remember_person"]);
/// Only for an app that has the map.
const ON_THE_MAP = new Set(["find_places", "where_they_are"]);
/// Only for an app that makes boards and files, sums exactly, works on pictures, looks at their
/// phone's calendar and goes by itself when something happens.
const CRAFTS = new Set(["make_board", "merge_pages", "split_page", "replace_everywhere", "look_back", "export_page", "import_file", "work_out", "draw_chart",
  "page_versions", "undo_work", "recall", "edit_picture", "make_qr", "their_calendar", "add_event", "prepare_message", "watch"]);
const NAMES = new Set(APP_TOOLS.map((tool) => tool.name));

export function appTools(agent: Agent, run?: Run): unknown[] {
  const app = run === undefined ? null : splitRequest(run.request).app, hasMap = app?.map === true, hands = app?.hands ?? 1, hasAll = hands >= 2;
  return APP_TOOLS
    .filter((tool) => hasMap || !ON_THE_MAP.has(tool.name))
    .filter((tool) => hasAll || !LATER.has(tool.name))
    .filter((tool) => hands >= 3 || !NEWEST.has(tool.name))
    .filter((tool) => hands >= 4 || !SHARED.has(tool.name))
    .filter((tool) => hands >= 5 || !CRAFTS.has(tool.name))
    .filter((tool) => agent.web || !ON_THE_WEB.has(tool.name))
    // Kept to one project, it doesn't arrange the rest of the app.
    .filter((tool) => LOOKING.has(tool.name) || tool.name === "use_browser" || tool.name === "sign_in" || (agent.can_write && !(agent.write_root && ["make_smart_folder", "remove_smart_folder"].includes(tool.name))))
    .map((tool) => ({ type: "function", name: tool.name, description: `[App] ${tool.description}`, parameters: tool.parameters, strict: false }));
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
  const about = args.button ?? args.title ?? args.path ?? args.name ?? args.address ?? args.url ?? args.text ?? args.agent ?? null;
  return { kind: "question", tool: `app.${name}`, subject: about == null ? null : String(about).slice(0, 300), detail: JSON.stringify(args) };
}
