// What an agent can do with the person's pages, and how each call is carried out. Reads and
// writes go through the database's *_as functions, as the person (see the agents migration);
// every write is noted with what it replaced, so the run can be undone.

import { markdownBlocks, taskBlock } from "./markdownBlocks.js";
import { pageMarkdown } from "./pageMarkdown.js";
import type { Agent, Run } from "./prompt.ts";

/// What the tools need from the database, kept apart so tests can stand in for it.
export interface Store {
  rpc(name: string, args: Record<string, unknown>): Promise<any>;
  /** Whose records a page or block is (the share's owner on a shared page). */
  recordUser(kind: "page" | "block", id: string): Promise<string | null>;
  pageTitle(id: string): Promise<string | null>;
  /** The page a block is on. */
  blockPage(id: string): Promise<string | null>;
  addChange(run: Run, change: { kind: string; record_user: string; page: string; data: Record<string, unknown> }): Promise<void>;
  saveMemory(agent: Agent, memory: string[]): Promise<void>;
}

export type ToolResult = { ok: true; [key: string]: unknown } | { ok: false; error: string };

/// The step the app shows for a call: which tool, about what, and how it went.
export type ToolStep = { tool: string; subject: string | null; detail: string | null; failed: boolean };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
/// How much of a page one read_page call answers; longer pages come in parts.
export const READ_PART = 30_000;
const MAX_CONTENT = 120_000;
const MAX_NOTES = 20;

const WRITING = new Set(["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "complete_task"]);

function fn(name: string, description: string, properties: Record<string, unknown>, required: string[]) {
  return { type: "function", name, description, parameters: { type: "object", properties, required, additionalProperties: false }, strict: false };
}

/// The tools offered to an agent: reading always, writing when it may, the web when allowed,
/// and running code for calculations and tables.
export function declarations(agent: Agent): unknown[] {
  const page = { type: "string", description: "The page's id (from search_pages, recent_pages or read_page)." };
  const content = { type: "string", description: "Markdown: # headings, paragraphs, - lists, 1. lists, - [ ] to-dos, > quotes, ``` code, | tables |." };
  const tools: unknown[] = [
    fn("search_pages", "Finds the person's pages whose title or text has every word of the query. Answers ids, titles and a snippet.", {
      query: { type: "string", description: "A few words to look for." },
    }, ["query"]),
    fn("recent_pages", "The person's pages edited last, newest first.", {
      limit: { type: "integer", description: "How many, up to 100. 20 by default." },
    }, []),
    fn("read_page", `Reads a page whole as Markdown: where it lives, its content, its subpages (with ids) and, for a database, its rows. Long pages come in parts of ${READ_PART} characters: ask for the next part when the answer says there are more.`, {
      page, part: { type: "integer", description: "Which part, from 1." },
    }, ["page"]),
    fn("open_tasks", "The person's to-dos not done yet, across their pages, with their page and due day.", {}, []),
    fn("remember", "Keeps a short note for your next runs: a preference you learned, or where a long job got to.", {
      note: { type: "string", description: "One short sentence." },
    }, ["note"]),
    fn("forget", "Drops one of your notes that no longer holds.", {
      number: { type: "integer", description: "The note's number, as listed in WHAT YOU REMEMBER." },
    }, ["number"]),
    fn("ask_user", "Asks the person one question and waits for their answer (it can take hours). Only for a decision that is truly theirs and blocks the work.", {
      question: { type: "string", description: "One clear question, in their language." },
    }, ["question"]),
    fn("finish", "Ends the run, once the task is done and checked. The summary is what the person reads first.", {
      summary: { type: "string", description: "What you did, which pages you made or changed (by title), and anything they should look at. A few sentences." },
    }, ["summary"]),
  ];
  if (agent.can_write) {
    tools.push(
      fn("create_page", "Makes a page with a title and content.", {
        title: { type: "string" }, content, parent: { type: "string", description: "The id of the page it goes under. Optional." },
      }, ["title"]),
      fn("append_to_page", "Adds content at the end of a page. For long work, call it once per part.", { page, content }, ["page", "content"]),
      fn("replace_page_content", "Writes a page's text anew: its text blocks are replaced by the content (pictures, files and drawings stay). Use it to rewrite or fix a page you read; it can be undone.", { page, content }, ["page", "content"]),
      fn("rename_page", "Gives a page another title.", { page, title: { type: "string" } }, ["page", "title"]),
      fn("add_task", "Adds a to-do at the end of a page, with a due day if given.", {
        page, text: { type: "string" }, due: { type: "string", description: "yyyy-MM-dd. Optional." },
      }, ["page", "text"]),
      fn("complete_task", "Checks a to-do off (or opens it again with done false).", {
        task: { type: "string", description: "The to-do's id, from open_tasks." }, done: { type: "boolean" },
      }, ["task"]),
    );
  }
  if (agent.web) tools.push({ type: "web_search" });
  tools.push({ type: "code_interpreter", container: { type: "auto" } });
  return tools;
}

export function isWriting(name: string): boolean {
  return WRITING.has(name);
}

/// Carries out one call. Never throws: a failure comes back for the agent to read and fix.
export async function runTool(name: string, args: Record<string, unknown>, agent: Agent, run: Run, store: Store): Promise<{ result: ToolResult; step: ToolStep }> {
  const step: ToolStep = { tool: name, subject: null, detail: null, failed: false };
  try {
    const result = await carry(name, args, agent, run, store, step);
    return { result, step };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    step.failed = true;
    step.detail = message.slice(0, 500);
    return { result: { ok: false, error: message }, step };
  }
}

async function carry(name: string, args: Record<string, unknown>, agent: Agent, run: Run, store: Store, step: ToolStep): Promise<ToolResult> {
  const owner = agent.owner_id;
  if (isWriting(name) && !agent.can_write) throw new Error("You may only read: you can't change pages.");

  switch (name) {
    case "search_pages": {
      const query = text(args.query, 200);
      if (!query) throw new Error("Give a few words to look for.");
      step.subject = query;
      const pages = await store.rpc("page_search_as", { p_owner: owner, p_query: query, p_limit: 20 });
      step.detail = String(pages.length);
      return { ok: true, pages: pages.map(summary) };
    }
    case "recent_pages": {
      const limit = Math.min(Math.max(Number(args.limit) || 20, 1), 100);
      const pages = await store.rpc("page_recent_as", { p_owner: owner, p_limit: limit, p_rows: false });
      return { ok: true, pages: pages.map(summary) };
    }
    case "read_page": {
      const id = pageID(args.page);
      const page = await store.rpc("page_read_as", { p_owner: owner, p_id: id });
      if (!page) throw new Error("There's no page with that id, or it was moved to the trash.");
      step.subject = title(page.page?.title);
      const markdown = pageMarkdown(page);
      const parts = Math.max(1, Math.ceil(markdown.length / READ_PART));
      const part = Math.min(Math.max(Number(args.part) || 1, 1), parts);
      return {
        ok: true, id, title: title(page.page?.title), part, parts,
        markdown: markdown.slice((part - 1) * READ_PART, part * READ_PART),
        ...(part < parts ? { more: `Part ${part} of ${parts}: read part ${part + 1} next.` } : {}),
      };
    }
    case "open_tasks": {
      const tasks = await store.rpc("tasks_open_as", { p_owner: owner, p_limit: 200 });
      return {
        ok: true,
        tasks: tasks.map((t: any) => ({ id: t.id, text: t.text, page: t.page, pageTitle: title(t.pageTitle), due: payload(t.payload).due ?? null })),
      };
    }
    case "remember": {
      const note = text(args.note, 300);
      if (!note) throw new Error("Write the note.");
      const memory = [...agent.memory, note].slice(-MAX_NOTES);
      await store.saveMemory(agent, memory);
      agent.memory = memory;
      step.subject = note;
      return { ok: true, notes: memory.length };
    }
    case "forget": {
      const index = Number(args.number) - 1;
      if (!(index >= 0 && index < agent.memory.length)) throw new Error("There's no note with that number.");
      step.subject = agent.memory[index];
      const memory = agent.memory.filter((_, i) => i !== index);
      await store.saveMemory(agent, memory);
      agent.memory = memory;
      return { ok: true, notes: memory.length };
    }
    case "create_page": {
      const pageTitle = text(args.title, 200);
      if (!pageTitle) throw new Error("Give the page a title.");
      let parent = args.parent == null || args.parent === "" ? null : pageID(args.parent);
      if (agent.write_root) {
        parent = parent ?? agent.write_root;
        await mayWrite(parent, agent, store);
      }
      const blocks = markdownBlocks(content(args.content));
      const made = await store.rpc("page_create_as", { p_owner: owner, p_title: pageTitle, p_blocks: blocks, p_parent: parent });
      const user = (await store.recordUser("page", made.id)) ?? owner;
      await store.addChange(run, { kind: "created_page", record_user: user, page: made.id, data: {} });
      step.subject = pageTitle;
      step.detail = String(blocks.length);
      return { ok: true, id: made.id, title: made.title, blocks: blocks.length };
    }
    case "append_to_page": {
      const id = pageID(args.page);
      await mayWrite(id, agent, store);
      const blocks = markdownBlocks(content(args.content));
      if (!blocks.length) throw new Error("Write something to add.");
      const added = await store.rpc("page_append_as", { p_owner: owner, p_page: id, p_blocks: blocks });
      const user = (await store.recordUser("page", id)) ?? owner;
      await store.addChange(run, { kind: "added_blocks", record_user: user, page: id, data: { blocks: added.blocks } });
      step.subject = title(added.title);
      step.detail = String(added.blocks.length);
      return { ok: true, page: id, title: title(added.title), added: added.blocks.length };
    }
    case "replace_page_content": {
      const id = pageID(args.page);
      await mayWrite(id, agent, store);
      const blocks = markdownBlocks(content(args.content));
      if (!blocks.length) throw new Error("Write the page's new content.");
      const changed = await store.rpc("page_replace_as", { p_owner: owner, p_page: id, p_blocks: blocks });
      await store.addChange(run, { kind: "replaced_blocks", record_user: changed.user, page: id, data: { removed: changed.removed, added: changed.added } });
      step.subject = title(changed.title);
      step.detail = String(changed.added.length);
      return { ok: true, page: id, title: title(changed.title), blocks: changed.added.length };
    }
    case "rename_page": {
      const id = pageID(args.page);
      await mayWrite(id, agent, store);
      const renamed = await store.rpc("page_rename_as", { p_owner: owner, p_page: id, p_title: text(args.title, 200) });
      await store.addChange(run, { kind: "renamed_page", record_user: renamed.user, page: id, data: { before: renamed.before } });
      step.subject = renamed.title;
      return { ok: true, page: id, title: renamed.title };
    }
    case "add_task": {
      const id = pageID(args.page);
      await mayWrite(id, agent, store);
      const task = text(args.text, 2000);
      if (!task) throw new Error("Say what the to-do is.");
      const due = args.due == null || args.due === "" ? null : day(args.due);
      const added = await store.rpc("page_append_as", { p_owner: owner, p_page: id, p_blocks: [taskBlock(task, due)] });
      const user = (await store.recordUser("page", id)) ?? owner;
      await store.addChange(run, { kind: "added_blocks", record_user: user, page: id, data: { blocks: added.blocks } });
      step.subject = task;
      return { ok: true, task: added.blocks[0], page: id, due };
    }
    case "complete_task": {
      const task = String(args.task ?? "").trim().toLowerCase();
      if (!UUID.test(task)) throw new Error("That isn't a to-do id. Use one from open_tasks.");
      const done = args.done !== false;
      if (agent.write_root) {
        const on = await store.blockPage(task);
        if (!on) throw new Error("There's no to-do with that id. Use one from open_tasks.");
        await mayWrite(on, agent, store);
      }
      const changed = await store.rpc("task_set_as", { p_owner: owner, p_task: task, p_done: done });
      const user = (await store.recordUser("block", task)) ?? owner;
      await store.addChange(run, { kind: "set_task", record_user: user, page: changed.page, data: { task, before: !done } });
      step.subject = changed.text;
      return { ok: true, task, done };
    }
    default:
      throw new Error(`There's no tool called ${name}.`);
  }
}

/// Refuses a page outside the agent's project.
async function mayWrite(page: string, agent: Agent, store: Store): Promise<void> {
  if (!agent.write_root) return;
  const inside = await store.rpc("page_is_under", { p_page: page, p_root: agent.write_root });
  if (!inside) throw new Error("That page is outside the project you may write in. Work only inside your project.");
}

function summary(page: any) {
  return { id: page.id, title: title(page.title), kind: page.kind, snippet: page.snippet ?? "", parent: page.parent ?? null };
}

function title(value: unknown): string {
  return String(value ?? "").trim() || "Untitled";
}

function text(value: unknown, max: number): string {
  return String(value ?? "").trim().slice(0, max);
}

function content(value: unknown): string {
  return String(value ?? "").slice(0, MAX_CONTENT);
}

function pageID(value: unknown): string {
  const id = String(value ?? "").trim().toLowerCase();
  if (!UUID.test(id)) throw new Error("That isn't a page id. Use one from search_pages, recent_pages or read_page.");
  return id;
}

function day(value: unknown): string {
  const text = String(value);
  const date = new Date(`${text}T12:00:00Z`);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(text) || Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== text) {
    throw new Error("Give the due day as yyyy-MM-dd.");
  }
  return text;
}

function payload(base64: unknown): Record<string, any> {
  if (typeof base64 !== "string" || !base64) return {};
  try {
    return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(base64), (c) => c.charCodeAt(0))));
  } catch {
    return {};
  }
}
