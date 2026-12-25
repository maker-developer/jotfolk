// Where in the app an agent is working: its cursor goes there. A place is always a real thing,
// by its id, said the way JotfolkCore's AgentPlace reads it.

import type { Agent } from "./prompt.ts";

export type Place = {
  in: "chat" | "projects" | "calendar" | "page" | "web";
  page?: string;
  /** A block of the page (the first, when several were written), or a to-do on its day. */
  block?: string;
  /** The last block written, and up to 40 of them in order. */
  last?: string;
  blocks?: string[];
  /** yyyy-MM-dd, on the calendar. */
  day?: string;
  url?: string;
  /** Where the next thing written in the page would go. */
  end?: true;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
/// How many of the blocks it wrote a place names.
const MAX_BLOCKS = 40;

/// Its own thread, where it talks with the person.
export const THREAD: Place = { in: "chat" };
export const PROJECTS: Place = { in: "projects" };

export function onPage(page: string): Place {
  return { in: "page", page };
}

/// A to-do on its day of the calendar.
export function onDay(day: string, task: string): Place {
  return { in: "calendar", day, block: task };
}

/// What was just written in a page; the page alone when nothing says which blocks.
export function written(page: string, blocks: unknown): Place {
  const ids = Array.isArray(blocks) ? blocks.map(String) : [];
  return ids.length ? { in: "page", page, block: ids[0], last: ids[ids.length - 1], blocks: ids.slice(0, MAX_BLOCKS) } : onPage(page);
}

/// A web page, without what follows its path: a search or a key there is nobody's to pass on.
export function onWeb(address: unknown): Place {
  try {
    const url = new URL(String(address ?? "").trim());
    if (url.protocol === "https:" || url.protocol === "http:") return { in: "web", url: url.origin + url.pathname };
  } catch {
    // No address: just the web.
  }
  return { in: "web" };
}

/// The place a call is about, from its arguments alone; null when they don't say (a to-do given
/// by its id could be on any page).
export function placeOf(name: string, args: Record<string, unknown>, agent: Agent): Place | null {
  const page = id(args.page);
  switch (name) {
    case "search_pages": case "recent_pages":
      return PROJECTS;
    case "project_tree":
      return page ? onPage(page) : PROJECTS;
    case "read_page": case "replace_page_content": case "rename_page": case "move_page":
      return page ? onPage(page) : null;
    case "trash_page": {
      const first = page ?? (Array.isArray(args.pages) ? id(args.pages[0]) : null);
      return first ? onPage(first) : null;
    }
    case "append_to_page":
      return page ? { ...onPage(page), end: true } : null;
    case "create_page": case "write_document": case "write_presentation": {
      const parent = id(args.parent) ?? agent.write_root;
      return parent ? onPage(parent) : PROJECTS;
    }
    case "open_tasks":
      return { in: "calendar" };
    case "add_task": {
      if (page) return { ...onPage(page), end: true };
      const due = day(args.due);
      if (due) return { in: "calendar", day: due };
      return agent.write_root ? { ...onPage(agent.write_root), end: true } : PROJECTS;
    }
    case "update_task": {
      const task = id(args.task);
      const due = day(args.due);
      return task && due ? onDay(due, task) : null;
    }
    case "read_link":
      return onWeb(args.url);
    case "create_image": case "list_agents": case "create_agent": case "message_agent": case "check_agent":
    case "update_myself": case "set_my_schedule": case "remember": case "forget":
      return THREAD;
    default:
      return null;
  }
}

function id(value: unknown): string | null {
  const text = String(value ?? "").trim().toLowerCase();
  return UUID.test(text) ? text : null;
}

function day(value: unknown): string | null {
  const text = String(value ?? "");
  const date = new Date(`${text}T12:00:00Z`);
  return /^\d{4}-\d{2}-\d{2}$/.test(text) && !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === text ? text : null;
}
