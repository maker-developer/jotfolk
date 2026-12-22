// The agent's sense of place: the person's pages as a map it always has in front, and the rules
// for where each thing goes. Without them it searched for a word or two and wrote wherever that
// landed.

import type { Agent } from "./prompt.ts";
import type { Store } from "./tools.ts";

const MAX_LINES = 140;

export const WHERE_THINGS_GO = `WHERE THINGS GO (a thing in the wrong place is worse than not done)
Before you make or add anything, decide where the person would look for it later:
- They named a place: there, exactly.
- It belongs to a subject, project or folder they already have: inside that one. Look for it in THEIR PAGES by meaning, not only by the same words (\u201cexamen de fisiología\u201d goes with Medicina). If two could hold it, take the narrower one; if you truly can't tell, ask with ask_choice, naming the two.
- It starts something of its own (a new project, trip, course, app): a new page at the top level, or a folder with its pages inside when it will have several. Never inside a page that only happens to be recent, open or found by a search.
- A page already covers it: add to that page. Never a second page with the same title or purpose.
To-dos:
- A to-do goes on a page only when that page is about the same thing AND already holds to-dos, or is the plan of that very project. An errand, a call, an appointment, a birthday, anything loose goes with NO page: it lands in \u201cTareas\u201d, their list, and with a due day it shows on the Calendar.
- Never put to-dos in notes for studying, in a document, in code, in a page of samples or tests, or in the page that happens to be open.
- Before adding one, check it isn't there already (open_tasks). Several at once for the same thing: one page, one after another.
Then say in your reply where you put it, by the page's title.`;

/// The person's pages as an indented list with their ids and how many open to-dos each holds.
/// Never fails the run: without it the agent looks around by itself.
export async function mapOf(agent: Agent, store: Store): Promise<string> {
  try {
    const [pages, tasks] = await Promise.all([
      store.rpc("page_tree_as", { p_owner: agent.owner_id, p_root: agent.write_root, p_depth: 3 }),
      store.rpc("tasks_open_as", { p_owner: agent.owner_id, p_limit: 200 }).catch(() => []),
    ]);
    if (!Array.isArray(pages)) return "";
    const open = new Map<string, number>();
    for (const task of Array.isArray(tasks) ? tasks : []) open.set(task.page, (open.get(task.page) ?? 0) + 1);
    return drawMap(pages, open);
  } catch {
    return "";
  }
}

export function drawMap(pages: { id: string; title?: string; kind?: string; parent?: string | null; depth?: number }[], open: Map<string, number>): string {
  if (!pages.length) return "(They have no pages yet.)";
  // Too many: the deepest ones go first, and each parent says how many it holds.
  let depth = 3;
  let shown = pages;
  while (shown.length > MAX_LINES && depth > 0) {
    depth -= 1;
    shown = pages.filter((page) => (page.depth ?? 0) <= depth);
  }
  const under = new Map<string, number>();
  for (const page of pages) if (page.parent) under.set(page.parent, (under.get(page.parent) ?? 0) + 1);
  const lines = shown.slice(0, MAX_LINES).map((page) => {
    const facts = [
      page.kind && page.kind !== "document" ? page.kind : "",
      (page.depth ?? 0) === depth && under.get(page.id) ? `${under.get(page.id)} pages inside` : "",
      open.get(page.id) ? `${open.get(page.id)} open to-dos` : "",
    ].filter(Boolean).join(", ");
    return `${"  ".repeat(page.depth ?? 0)}- ${String(page.title ?? "").trim() || "Untitled"}${facts ? ` (${facts})` : ""} [${page.id}]`;
  });
  if (shown.length > MAX_LINES) lines.push(`\u2026 and ${shown.length - MAX_LINES} more: find them with search_pages.`);
  return lines.join("\n");
}
