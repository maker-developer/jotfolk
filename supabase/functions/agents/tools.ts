// What an agent can do with the person's pages, and how each call is carried out. Reads and
// writes go through the database's *_as functions, as the person (see the agents migration);
// every write is noted with what it replaced, so the run can be undone.

import { markdownBlocks, taskBlock } from "./markdownBlocks.js";
import { pageMarkdown } from "./pageMarkdown.js";
import { onDay, placeOf, PROJECTS, written, type Place } from "./places.ts";
import { documentBlocks, officeTools, presentationBlocks } from "./office.ts";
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
  /** Makes a picture and keeps it in the person's files; answers where it is kept. */
  makeImage?(owner: string, prompt: string, shape: "square" | "portrait" | "landscape"): Promise<{ file: string; prompt: string }>;
  /** The person's agents, for working with other agents. */
  agents?: AgentDesk;
  /** Puts the agent's card on the person's Home, replacing the one it had; null takes it away. */
  saveCard?(agent: Agent, run: Run, card: HomeCard | null): Promise<void>;
}

/// An agent's card on Home: what its task leaves to glance at, without a page.
export type HomeCard = {
  title: string;
  body: string;
  figures: { label: string; value: string; note?: string }[];
  items: { text: string; detail?: string; done?: boolean }[];
  links: CardLink[];
  page: string | null;
};

/// Something on the web the card points to: a story, an article, a video, a product.
export type CardLink = { url: string; title: string; text?: string; source?: string; image?: string };

/// What an agent needs to make other agents and hand them work, as the same person.
export interface AgentDesk {
  list(owner: string): Promise<{ id: string; name: string; instructions: string; schedule: unknown; enabled: boolean; working: boolean; last_run_at: string | null }[]>;
  create(owner: string, fields: { name: string; instructions: string; icon: string | null; schedule: Record<string, unknown> | null; can_write: boolean; web: boolean; time_zone: string; write_root: string | null }): Promise<{ id: string; name: string }>;
  /** Starts a run of one of the person's agents; throws when it can't start now. */
  start(owner: string, agent: string, request: string): Promise<{ id: string }>;
  /** Changes an agent's own name or standing task. */
  updateSelf?(owner: string, agent: string, fields: { name?: string; instructions?: string }): Promise<void>;
  /** Sets when an agent works on its own (null: only when asked). */
  schedule?(owner: string, agent: string, schedule: Record<string, unknown> | null): Promise<{ next_run_at: string | null }>;
  /** The agent's latest run: its status and reply. */
  latest(owner: string, agent: string): Promise<{ status: string; summary: string | null; error: string | null; question: string | null; finished_at: string | null } | null>;
}

export type ToolResult = { ok: true; [key: string]: unknown } | { ok: false; error: string };

/// The step the app shows for a call: which tool, about what, where in the app, and how it went.
export type ToolStep = { tool: string; subject: string | null; detail: string | null; failed: boolean; place: Place | null };

/// The cursors an agent can be. An agent keeps its look where pages keep their icon, as
/// "cursor/<shape>/<color>"; blue is Jot's own.
const SHAPES = ["arrow", "drop", "bubble", "gem", "leaf", "pencil", "spark"];
const COLORS = ["tangerine", "violet", "pink", "green", "lime", "red", "aqua", "night", "pearl"];

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
/// How much of a page one read_page call answers; longer pages come in parts.
export const READ_PART = 30_000;
const MAX_CONTENT = 120_000;
const MAX_NOTES = 20;

const WRITING = new Set(["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "complete_task",
  "trash_page", "move_page", "update_task", "write_document", "write_presentation"]);
/// How much of a web page read_link answers.
const LINK_TEXT = 30_000;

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
    fn("project_tree", "A project's pages as a tree (ids, titles, kinds, depth), a few levels deep; with no page, the person's top-level pages.", {
      page: { type: "string", description: "The project's page id. Optional." },
      depth: { type: "integer", description: "How many levels under it, 1 to 6. 3 by default." },
    }, []),
    fn("read_link", "Reads a web page at an address the person gave or you found: its title and main text.", {
      url: { type: "string", description: "The full address, https://…" },
    }, ["url"]),
    fn("list_agents", "The person's other agents: ids, names, what each does, and whether it's working now.", {}, []),
    fn("create_agent", "Makes a new agent for the person: a separate AI worker like you, with its own thread in the Assistant tab, its own memory and, if given, its own schedule. The person sees it as a cursor with the shape and color you give it. You can hand it work afterwards with message_agent.", {
      name: { type: "string", description: "A short name. The one the person said, if they said one." },
      instructions: { type: "string", description: "Its standing task and how to do it, in the person's language, written to it (\u201cYou \u2026\u201d). Specific: what, how often, where to write, what good looks like." },
      shape: { type: "string", enum: SHAPES, description: "Its cursor's shape. Optional." },
      color: { type: "string", enum: COLORS, description: "Its cursor's color. Pick one that tells it apart. Optional." },
      every: { type: "string", enum: ["hour", "day", "week"], description: "How often it works on its own. Omit for only when asked." },
      at: { type: "string", description: "HH:MM, for every day or week. Optional." },
      days: { type: "array", items: { type: "integer" }, description: "For every week: days 1 (Monday) to 7." },
      can_write: { type: "boolean", description: "May it create and change pages? True by default." },
      web: { type: "boolean", description: "May it search the web? True by default." },
    }, ["name", "instructions"]),
    fn("message_agent", "Gives one of the person's agents something to do now, in a message to it. It works on its own; its reply appears in its thread. Read it later with check_agent.", {
      agent: { type: "string", description: "The agent's id, from list_agents or create_agent." },
      message: { type: "string", description: "What to do, as you'd write it to a colleague." },
    }, ["agent", "message"]),
    fn("check_agent", "How another agent's latest work went: still working, its reply, or the question it's waiting on.", {
      agent: { type: "string", description: "The agent's id." },
    }, ["agent"]),
    fn("set_my_schedule", "Sets when you yourself work on your own, without being asked: every hour, every day or some days of the week, at a time. Use it when the person asks you to do something regularly (\u201ccada mañana\u201d, \u201ccada hora\u201d). The most often is every hour; for anything more often, use every hour and say so. every \u201cnever\u201d: only when asked.", {
      every: { type: "string", enum: ["hour", "day", "week", "never"], description: "How often." },
      at: { type: "string", description: "HH:MM, for every day or week. Optional." },
      days: { type: "array", items: { type: "integer" }, description: "For every week: days 1 (Monday) to 7." },
    }, ["every"]),
    fn("set_home_card", "Puts your card on the person's Home screen, replacing the one you had. Home is the person's quick daily summary: your card is your bulletin there, whatever your job is (news, a project, money, studies, tasks, prices, a topic you watch). Show what's new since last time, at a glance: a short summary, a few figures, a list, and the web pages it comes from as links (one link per story, article or thing to open; the person swipes through them inside the card and taps one to read it). Keep it current each time you work. It needs no page; give a page only when the full result lives in one.", {
      title: { type: "string", description: "A short title, like a widget's (“Hoy”, “Gastos de diciembre”)." },
      body: { type: "string", description: "One to three short sentences, light Markdown. Optional." },
      figures: {
        type: "array", description: "Up to 4 figures, each a short label and its value. Optional.",
        items: { type: "object", properties: { label: { type: "string" }, value: { type: "string" }, note: { type: "string", description: "A short change or context, like “+2” or “esta semana”. Optional." } }, required: ["label", "value"] },
      },
      items: {
        type: "array", description: "Up to 8 short lines. Optional.",
        items: { type: "object", properties: { text: { type: "string" }, detail: { type: "string", description: "A word or two on the right, like a day or an amount. Optional." }, done: { type: "boolean" } }, required: ["text"] },
      },
      links: {
        type: "array", description: "Up to 10 web pages, the most important first, each shown as a preview with its picture. Use them for anything that has its own page on the web (each news story, article, video, listing), instead of putting addresses in body or items. Optional.",
        items: {
          type: "object",
          properties: {
            url: { type: "string", description: "The page's full address, as you found it (https://…)." },
            title: { type: "string", description: "Its headline, in the person's language." },
            text: { type: "string", description: "One or two sentences on what it says and why it matters. Optional." },
            source: { type: "string", description: "Who published it, like \u201cEl País\u201d. Optional." },
            image: { type: "string", description: "The address of its main picture, when you have one. Optional: the app finds it otherwise." },
          },
          required: ["url", "title"],
        },
      },
      page: { type: "string", description: "The id of a page the card opens. Optional." },
    }, ["title"]),
    fn("clear_home_card", "Takes your card off the person's Home, when it no longer has anything to show or they ask.", {}, []),
    fn("update_myself", "Changes your own standing task (the instructions you get every run), or your name when the person asks you to change it. Use it when you're new and the person tells you what you're for, and whenever they change what you should do, so your next runs, including the ones on your own, do the new job.", {
      name: { type: "string", description: "The new name the person asked for. Omit it otherwise: you keep the name you were given." },
      instructions: { type: "string", description: "Your whole standing task, written to yourself (\u201cYou \u2026\u201d): what, how often, where results go, what good looks like. Replaces the old one. Optional." },
    }, []),
    fn("remember", "Keeps a short note for your next runs: a preference you learned, or where a long job got to.", {
      note: { type: "string", description: "One short sentence." },
    }, ["note"]),
    fn("forget", "Drops one of your notes that no longer holds.", {
      number: { type: "integer", description: "The note's number, as listed in WHAT YOU REMEMBER." },
    }, ["number"]),
    fn("ask_user", "Asks the person one question and waits for their answer (it can take hours). Only for a decision that is truly theirs and blocks the work.", {
      question: { type: "string", description: "One clear question, in their language." },
    }, ["question"]),
    fn("ask_choice", "Asks the person to pick from a few options, shown as tappable choices (they can also write their own). The run waits for the pick. Use it instead of listing options in words whenever you need them to choose.", {
      question: { type: "string", description: "The question, short." },
      options: { type: "array", items: { type: "string" }, description: "2 to 8 short options." },
      allows_multiple: { type: "boolean", description: "True when they may pick several." },
      recommended: { type: "string", description: "The option you suggest, word for word. Optional." },
    }, ["question", "options"]),
    fn("start_quiz", "Gives the person a real quiz in the app, one question at a time, checked as they go, with their score at the end. Use it whenever they ask for a test, quiz, exam practice or flashcards; never write the questions as text. Build it from their notes when they're about a topic in them (read them first), else from what you know. The run waits; their results come back as their answer.", {
      title: { type: "string", description: "Short title, like the topic." },
      questions: {
        type: "array", description: "5 to 10 questions unless they ask for another number (at most 30).",
        items: {
          type: "object",
          properties: {
            type: { type: "string", enum: ["multiple_choice", "true_false", "short_answer", "flashcard"] },
            question: { type: "string" },
            options: { type: "array", items: { type: "string" }, description: "For multiple_choice: 3 or 4 short options, one right." },
            answer: { type: "string", description: "multiple_choice: the right option's exact text. true_false: true or false. Others: the expected answer, short." },
            explanation: { type: "string", description: "One short sentence on why." },
          },
          required: ["type", "question", "answer"],
        },
      },
    }, ["title", "questions"]),
    fn("finish", "Ends the run, once the task is done and checked. The summary is what the person reads first.", {
      summary: { type: "string", description: "What you did, which pages you made or changed (by title), and anything they should look at. A few sentences." },
      nothing_new: { type: "boolean", description: "True only on a scheduled run that found nothing new since your last reply: the run stays out of your thread and sends no notice." },
    }, ["summary"]),
  ];
  if (agent.can_write) {
    tools.push(
      fn("create_page", "Makes a page with a title and content.", {
        title: { type: "string" }, content,
        parent: { type: "string", description: "The id of the page or folder it goes under, from THEIR PAGES; \u201ctop\u201d only for something that starts a subject of its own." },
        why_here: { type: "string", description: "In a few words, why the person would look for it there." },
      }, ["title", "parent", "why_here"]),
      ...officeTools().map((tool) => ({ type: "function", ...tool, strict: false })),
      fn("append_to_page", "Adds content at the end of a page. For long work, call it once per part.", { page, content }, ["page", "content"]),
      fn("replace_page_content", "Writes a page's text anew: its text blocks are replaced by the content (pictures, files and drawings stay). Use it to rewrite or fix a page you read; it can be undone.", { page, content }, ["page", "content"]),
      fn("rename_page", "Gives a page another title.", { page, title: { type: "string" } }, ["page", "title"]),
      fn("add_task", "Adds a to-do, with a due day if given. A to-do with a due day shows in the Calendar tab on that day: this is how to put something on the person's calendar. Without a page it goes to their \u201cTareas\u201d list, which is right for anything loose.", {
        page: { type: "string", description: "Only when a page is about this very thing and holds its to-dos. Omit it otherwise." },
        text: { type: "string" }, due: { type: "string", description: "yyyy-MM-dd. Optional." },
      }, ["text"]),
      fn("complete_task", "Checks a to-do off (or opens it again with done false).", {
        task: { type: "string", description: "The to-do's id, from open_tasks." }, done: { type: "boolean" },
      }, ["task"]),
      fn("update_task", "Changes a to-do's words, its due day, or both. An empty due takes the day away.", {
        task: { type: "string", description: "The to-do's id, from open_tasks or read_page." },
        text: { type: "string", description: "The new words. Optional." },
        due: { type: "string", description: "yyyy-MM-dd, or empty to take it away. Optional." },
      }, ["task"]),
      fn("move_page", "Puts a page under another page, or at the top level with no parent.", {
        page, parent: { type: "string", description: "The id of the page it goes under. Omit for the top level." },
      }, ["page"]),
      fn("trash_page", "Moves a page, with what's under it, to the trash (the person can bring it back, and undoing the run does). Only when the task asks for it.", { page }, ["page"]),
    );
  }
  tools.push(fn("create_image", "Makes a real picture from a description and shows it in your thread, where the person can add it to a page, make it a page's cover or share it. Use it whenever they ask for an image, drawing, illustration, cover or icon; never draw with text characters. Describe it fully in English: subject, style, colors, composition, any text word for word. One picture per call; it takes up to a minute.", {
    prompt: { type: "string", description: "The full description of the picture." },
    shape: { type: "string", enum: ["square", "portrait", "landscape"], description: "square by default; landscape suits a page cover." },
  }, ["prompt"]));
  if (agent.web) tools.push({ type: "web_search" });
  tools.push({ type: "code_interpreter", container: { type: "auto" } });
  return tools;
}

export function isWriting(name: string): boolean {
  return WRITING.has(name);
}

/// Where a call will take the agent, known before it's carried out; null when the arguments
/// don't say, or when the agent may only read and the call would write.
export function destination(name: string, args: Record<string, unknown>, agent: Agent): Place | null {
  return isWriting(name) && !agent.can_write ? null : placeOf(name, args, agent);
}

/// Carries out one call. Never throws: a failure comes back for the agent to read and fix.
/// The step stays in the place the arguments gave unless the work says a more exact one; a
/// call that failed was nowhere.
export async function runTool(name: string, args: Record<string, unknown>, agent: Agent, run: Run, store: Store): Promise<{ result: ToolResult; step: ToolStep }> {
  const step: ToolStep = { tool: name, subject: null, detail: null, failed: false, place: destination(name, args, agent) };
  try {
    const result = await carry(name, args, agent, run, store, step);
    return { result, step };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    step.failed = true;
    step.place = null;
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
      let parent = args.parent == null || args.parent === "" || /^top/i.test(String(args.parent)) ? null : pageID(args.parent);
      if (agent.write_root) {
        parent = parent ?? agent.write_root;
        await mayWrite(parent, agent, store);
      }
      const twin = await sameTitle(pageTitle, parent, agent, store);
      if (twin) throw new Error(`There's already a page called \u201c${pageTitle}\u201d there (id ${twin}): add to it, or give this one a title that tells them apart.`);
      const blocks = markdownBlocks(content(args.content));
      const made = await store.rpc("page_create_as", { p_owner: owner, p_title: pageTitle, p_blocks: blocks, p_parent: parent });
      const user = (await store.recordUser("page", made.id)) ?? owner;
      await store.addChange(run, { kind: "created_page", record_user: user, page: made.id, data: {} });
      step.subject = pageTitle;
      step.detail = String(blocks.length);
      step.place = written(made.id, made.blocks);
      return { ok: true, id: made.id, title: made.title, blocks: blocks.length };
    }
    case "write_document": case "write_presentation": {
      const pageTitle = text(args.title, 200);
      if (!pageTitle) throw new Error("Give it a title.");
      let parent = args.parent == null || args.parent === "" || /^top/i.test(String(args.parent)) ? null : pageID(args.parent);
      if (agent.write_root) {
        parent = parent ?? agent.write_root;
        await mayWrite(parent, agent, store);
      }
      const twin = await sameTitle(pageTitle, parent, agent, store);
      if (twin) throw new Error(`There's already a page called \u201c${pageTitle}\u201d there (id ${twin}): give this one a title that tells them apart.`);
      const deck = name === "write_presentation" ? presentationBlocks(args) : null, blocks = deck?.blocks ?? documentBlocks({ ...args, content: content(args.content) });
      if (blocks.length > 300) throw new Error("That's too long for one call: write the first part, and add the rest with append_to_page.");
      const made = await store.rpc("page_create_as", { p_owner: owner, p_title: pageTitle, p_blocks: blocks, p_parent: parent });
      const user = (await store.recordUser("page", made.id)) ?? owner;
      await store.addChange(run, { kind: "created_page", record_user: user, page: made.id, data: {} });
      step.subject = pageTitle;
      step.detail = String(blocks.length - 1);
      step.place = written(made.id, made.blocks);
      return { ok: true, id: made.id, title: made.title, ...(deck ? { slides: blocks.length - 1 } : { blocks: blocks.length - 1 }), ...(deck?.mend.length ? { to_mend: deck.mend } : {}) };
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
      step.place = written(id, added.blocks);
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
      step.place = written(id, changed.added);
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
      const id = args.page == null || args.page === "" ? await tasksPage(agent, run, store) : pageID(args.page);
      await mayWrite(id, agent, store);
      const task = text(args.text, 2000);
      if (!task) throw new Error("Say what the to-do is.");
      const due = args.due == null || args.due === "" ? null : day(args.due);
      const again = await sameTask(task, agent, store);
      if (again) throw new Error(`That to-do is already on \u201c${title(again.pageTitle)}\u201d (id ${again.id}). Change it with update_task instead of adding it twice.`);
      const added = await store.rpc("page_append_as", { p_owner: owner, p_page: id, p_blocks: [taskBlock(task, due)] });
      const user = (await store.recordUser("page", id)) ?? owner;
      await store.addChange(run, { kind: "added_blocks", record_user: user, page: id, data: { blocks: added.blocks } });
      step.subject = task;
      // Put on a page the person named, it's worked on there; else, with a day, on the calendar.
      step.place = due && !args.page ? onDay(due, added.blocks[0]) : written(id, added.blocks);
      return { ok: true, task: added.blocks[0], page: id, put_on: title(added.title), due };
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
      step.place = written(changed.page, [task]);
      return { ok: true, task, done };
    }
    case "project_tree": {
      const root = args.page == null || args.page === "" ? null : pageID(args.page);
      const depth = Math.min(Math.max(Number(args.depth) || 3, 1), 6);
      const pages = await store.rpc("page_tree_as", { p_owner: owner, p_root: root, p_depth: depth });
      if (root && !pages.length) throw new Error("There's no page with that id, or it was moved to the trash.");
      step.subject = root ? title(pages[0]?.title) : null;
      step.detail = String(pages.length);
      return { ok: true, pages: pages.map((p: any) => ({ ...p, title: title(p.title) })) };
    }
    case "read_link": {
      const url = webAddress(args.url);
      step.subject = url.hostname;
      const read = await readLink(url);
      step.subject = read.title || url.hostname;
      return { ok: true, url: url.toString(), ...read };
    }
    case "update_task": {
      const task = String(args.task ?? "").trim().toLowerCase();
      if (!UUID.test(task)) throw new Error("That isn't a to-do id. Use one from open_tasks or read_page.");
      const words = args.text == null ? null : text(args.text, 2000) || null;
      const due = args.due == null ? null : args.due === "" ? "" : day(args.due);
      if (words == null && due == null) throw new Error("Give the new words, the due day, or both.");
      if (agent.write_root) {
        const on = await store.blockPage(task);
        if (!on) throw new Error("There's no to-do with that id. Use one from open_tasks.");
        await mayWrite(on, agent, store);
      }
      const changed = await store.rpc("task_update_as", { p_owner: owner, p_task: task, p_text: words, p_due: due });
      await store.addChange(run, { kind: "edited_task", record_user: changed.user, page: changed.page, data: { task, before: changed.before } });
      step.subject = changed.text;
      step.place = due ? onDay(due, task) : written(changed.page, [task]);
      return { ok: true, task, text: changed.text, due: changed.due ?? null };
    }
    case "move_page": {
      const id = pageID(args.page);
      const parent = args.parent == null || args.parent === "" ? null : pageID(args.parent);
      await mayWrite(id, agent, store);
      if (agent.write_root) {
        if (!parent) throw new Error("Keep it inside your project: give a page of the project to move it under.");
        if (id === agent.write_root) throw new Error("Your project itself stays where it is.");
        await mayWrite(parent, agent, store);
      }
      const moved = await store.rpc("page_move_as", { p_owner: owner, p_page: id, p_parent: parent });
      await store.addChange(run, { kind: "moved_page", record_user: moved.user, page: id, data: { before: moved.before ?? null } });
      step.subject = title(moved.title);
      step.detail = parent ? title(moved.parentTitle) : null;
      return { ok: true, page: id, title: title(moved.title), parent };
    }
    case "trash_page": {
      const id = pageID(args.page);
      await mayWrite(id, agent, store);
      if (id === agent.write_root) throw new Error("Your project itself can't go to the trash.");
      const trashed = await store.rpc("page_trash_as", { p_owner: owner, p_page: id });
      await store.addChange(run, { kind: "trashed_page", record_user: trashed.user, page: id, data: {} });
      step.subject = title(trashed.title);
      // The page is gone from its place: the agent is back among the rest.
      step.place = PROJECTS;
      return { ok: true, page: id, title: title(trashed.title), trashed: true };
    }
    case "create_image": {
      if (!store.makeImage) throw new Error("Pictures can't be made here.");
      const prompt = String(args.prompt ?? "").trim().slice(0, 4000);
      if (!prompt) throw new Error("Describe the picture.");
      const shape = args.shape === "portrait" || args.shape === "landscape" ? args.shape : "square";
      const made = await store.makeImage(owner, prompt, shape);
      step.subject = made.prompt.slice(0, 300);
      step.detail = JSON.stringify({ file: made.file, shape });
      return { ok: true, image: made.file, note: "The picture is in your thread now. If they want it in a page or as its cover, put it there with place_image and this image, when you have that tool; if not, the person can from the thread. Say a word about it." };
    }
    case "set_home_card": {
      if (!store.saveCard) throw new Error("Home cards aren't available here.");
      const card = homeCard(args);
      if (card.page) {
        // A page the person can open: the tree of it alone answers nothing otherwise.
        const seen = await store.rpc("page_tree_as", { p_owner: owner, p_root: card.page, p_depth: 1 });
        if (!Array.isArray(seen) || !seen.length) throw new Error("There's no page with that id. Leave page out, or use one from search_pages.");
      }
      await store.saveCard(agent, run, card);
      step.subject = card.title;
      step.detail = JSON.stringify({ figures: card.figures.length, items: card.items.length, links: card.links.length });
      return { ok: true, note: "Your card is on the person's Home now. Set it again on later runs to keep it current." };
    }
    case "clear_home_card": {
      if (!store.saveCard) throw new Error("Home cards aren't available here.");
      await store.saveCard(agent, run, null);
      return { ok: true };
    }
    case "list_agents": {
      const desk = deskOf(store);
      const agents = (await desk.list(owner)).filter((a) => a.id !== agent.id);
      step.detail = String(agents.length);
      return { ok: true, agents: agents.map((a) => ({ ...a, instructions: a.instructions.slice(0, 400) })) };
    }
    case "create_agent": {
      const desk = deskOf(store);
      const agentName = text(args.name, 80);
      const task = String(args.instructions ?? "").trim().slice(0, 8000);
      if (!agentName) throw new Error("Give the agent a name.");
      if (task.length < 10) throw new Error("Write the agent's instructions: what it does and how.");
      const schedule = scheduleOf(args, agent.time_zone);
      const made = await desk.create(owner, {
        name: agentName, instructions: task, icon: lookOf(args), schedule,
        can_write: args.can_write !== false, web: args.web !== false, time_zone: agent.time_zone, write_root: null,
      });
      step.subject = made.name;
      return { ok: true, id: made.id, name: made.name, note: "It's in the Assistant tab, in the list of agents. Hand it work with message_agent." };
    }
    case "update_myself": {
      const desk = deskOf(store);
      if (!desk.updateSelf) throw new Error("You can't change yourself here.");
      const fields: { name?: string; instructions?: string } = {};
      if (args.name != null && text(args.name, 80)) fields.name = text(args.name, 80);
      if (args.instructions != null && String(args.instructions).trim()) {
        const task = String(args.instructions).trim().slice(0, 8000);
        if (task.length < 10) throw new Error("Write your whole task: what you do and how.");
        fields.instructions = task;
      }
      if (!Object.keys(fields).length) throw new Error("Give your new instructions, or the name the person asked for.");
      await desk.updateSelf(owner, agent.id, fields);
      if (fields.name) agent.name = fields.name;
      if (fields.instructions) agent.instructions = fields.instructions;
      step.subject = fields.name ?? agent.name;
      return { ok: true, ...fields };
    }
    case "set_my_schedule": {
      const desk = deskOf(store);
      if (!desk.schedule) throw new Error("Schedules can't be changed here.");
      const schedule = args.every === "never" ? null : scheduleOf(args, agent.time_zone);
      const set = await desk.schedule(owner, agent.id, schedule);
      step.subject = schedule ? String(schedule.every) : "never";
      return { ok: true, schedule, next_run_at: set.next_run_at };
    }
    case "message_agent": {
      const desk = deskOf(store);
      const other = agentID(args.agent);
      if (other === agent.id) throw new Error("That's you: do it yourself.");
      const message = String(args.message ?? "").trim().slice(0, 4000);
      if (!message) throw new Error("Write what it should do.");
      const mine = (await desk.list(owner)).find((a) => a.id === other);
      if (!mine) throw new Error("There's no agent with that id. Use one from list_agents.");
      await desk.start(owner, other, `(From the agent \u201c${agent.name}\u201d) ${message}`);
      step.subject = mine.name;
      step.detail = message.slice(0, 300);
      return { ok: true, agent: other, name: mine.name, note: "It's working on it now. Check later with check_agent, or tell the person its reply will be in its thread." };
    }
    case "check_agent": {
      const desk = deskOf(store);
      const other = agentID(args.agent);
      const mine = (await desk.list(owner)).find((a) => a.id === other);
      if (!mine) throw new Error("There's no agent with that id. Use one from list_agents.");
      step.subject = mine.name;
      const latest = await desk.latest(owner, other);
      return { ok: true, name: mine.name, ...(latest ?? { status: "never run" }) };
    }
    default:
      throw new Error(`There's no tool called ${name}.`);
  }
}

/// A new agent's look from its shape and color, "cursor/drop/blue"; null when neither is given
/// (the app then gives it one of its own).
function lookOf(args: Record<string, unknown>): string | null {
  if (!args.shape && !args.color) return null;
  const shape = String(args.shape || "drop");
  const color = String(args.color || "tangerine");
  if (!SHAPES.includes(shape)) throw new Error(`shape is one of: ${SHAPES.join(", ")}.`);
  if (!COLORS.includes(color)) throw new Error(`color is one of: ${COLORS.join(", ")}.`);
  return `cursor/${shape}/${color}`;
}

/// A schedule from a tool's every / at / days, in the agent's time zone; null when none.
function scheduleOf(args: Record<string, unknown>, tz: string): Record<string, unknown> | null {
  if (args.every == null || args.every === "") return null;
  const every = String(args.every);
  if (!["hour", "day", "week"].includes(every)) throw new Error("every is hour, day or week.");
  const schedule: Record<string, unknown> = { every, tz };
  if (args.at != null && args.at !== "") {
    if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(String(args.at))) throw new Error("Give the time as HH:MM.");
    schedule.at = String(args.at);
  }
  if (every === "week") {
    const days = Array.isArray(args.days) ? args.days.map(Number).filter((d) => d >= 1 && d <= 7) : [];
    if (!days.length) throw new Error("For every week, give the days: 1 for Monday to 7 for Sunday.");
    schedule.days = [...new Set(days)];
  }
  return schedule;
}

/// A card from set_home_card's arguments, trimmed to what Home shows.
export function homeCard(args: Record<string, unknown>): HomeCard {
  const cardTitle = text(args.title, 80);
  if (!cardTitle) throw new Error("Give the card a short title.");
  const list = (value: unknown, max: number) => (Array.isArray(value) ? value : []).filter((x) => x && typeof x === "object").slice(0, max) as Record<string, unknown>[];
  const figures = list(args.figures, 4).map((f) => {
    const note = text(f.note, 30);
    return { label: text(f.label, 40), value: text(f.value, 24), ...(note ? { note } : {}) };
  }).filter((f) => f.label && f.value);
  const items = list(args.items, 8).map((i) => {
    const detail = text(i.detail, 30);
    return { text: text(i.text, 140), ...(detail ? { detail } : {}), ...(i.done === true ? { done: true } : {}) };
  }).filter((i) => i.text);
  const links = list(args.links, 10).map((l) => {
    const url = cardAddress(l.url);
    const linkTitle = text(l.title, 160);
    if (!url || !linkTitle) return null;
    const about = text(l.text, 400);
    const source = text(l.source, 40);
    const image = cardAddress(l.image);
    return { url, title: linkTitle, ...(about ? { text: about } : {}), ...(source ? { source } : {}), ...(image ? { image } : {}) };
  }).filter((l): l is CardLink => l !== null);
  const body = String(args.body ?? "").trim().slice(0, 1200);
  if (!body && !figures.length && !items.length && !links.length) throw new Error("Give the card something to show: body, figures, items or links.");
  const page = args.page == null || args.page === "" ? null : pageID(args.page);
  return { title: cardTitle, body, figures, items, links, page };
}

/// An address on the open web as text, or "" when it isn't one.
function cardAddress(value: unknown): string {
  const raw = String(value ?? "").trim();
  if (!raw || raw.length > 2000) return "";
  try {
    return webAddress(raw).toString();
  } catch {
    return "";
  }
}

function deskOf(store: Store): AgentDesk {
  if (!store.agents) throw new Error("Working with other agents isn't available here.");
  return store.agents;
}

function agentID(value: unknown): string {
  const id = String(value ?? "").trim().toLowerCase();
  if (!UUID.test(id)) throw new Error("That isn't an agent id. Use one from list_agents.");
  return id;
}

/// A page with that title in the same place, if there is one. Not finding out isn't a reason to
/// stop the work.
async function sameTitle(wanted: string, parent: string | null, agent: Agent, store: Store): Promise<string | null> {
  try {
    const near = await store.rpc("page_tree_as", { p_owner: agent.owner_id, p_root: parent, p_depth: 1 });
    const found = (near as any[]).find((p) => (parent ? p.parent === parent : !p.parent) && fold(p.title) === fold(wanted));
    return found?.id ?? null;
  } catch {
    return null;
  }
}

/// An open to-do with the same words.
async function sameTask(words: string, agent: Agent, store: Store): Promise<{ id: string; pageTitle: string } | null> {
  try {
    const open = await store.rpc("tasks_open_as", { p_owner: agent.owner_id, p_limit: 200 });
    return (open as any[]).find((t) => fold(t.text) === fold(words)) ?? null;
  } catch {
    return null;
  }
}

function fold(value: unknown): string {
  return String(value ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[.!\u2026\s]+$/g, "").trim();
}

/// Where a to-do with no page goes: the agent's project, else the person's top-level
/// \u201cTareas\u201d page, as Jot does, made the first time.
async function tasksPage(agent: Agent, run: Run, store: Store): Promise<string> {
  if (agent.write_root) return agent.write_root;
  const top = await store.rpc("page_tree_as", { p_owner: agent.owner_id, p_root: null, p_depth: 1 });
  const found = (top as any[]).find((p) => !p.parent && String(p.title ?? "").trim() === "Tareas" && p.kind !== "database");
  if (found) return found.id;
  const made = await store.rpc("page_create_as", { p_owner: agent.owner_id, p_title: "Tareas", p_blocks: [], p_parent: null });
  const user = (await store.recordUser("page", made.id)) ?? agent.owner_id;
  await store.addChange(run, { kind: "created_page", record_user: user, page: made.id, data: {} });
  return made.id;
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

/// An address on the open web: http or https, and not a local or private machine.
export function webAddress(value: unknown): URL {
  let url: URL;
  try {
    url = new URL(String(value ?? "").trim());
  } catch {
    throw new Error("That isn't a web address. Give the full one, https://…");
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") throw new Error("Only web pages (http or https) can be read.");
  const host = url.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  const local = host === "localhost" || host.endsWith(".localhost") || host.endsWith(".local") || host.endsWith(".internal")
    || /^(127\.|10\.|0\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(host)
    || host === "::1" || host.startsWith("fc") || host.startsWith("fd") || host.startsWith("fe80") || !host.includes(".") && !host.includes(":");
  if (local) throw new Error("That address isn't on the open web.");
  return url;
}

/// Fetches a page and keeps its title and readable text.
async function readLink(url: URL): Promise<{ title: string; text: string; more?: string }> {
  const response = await fetch(url, {
    redirect: "follow",
    signal: AbortSignal.timeout(20_000),
    headers: { "User-Agent": "Mozilla/5.0 (compatible; JotfolkAgent/1.0)", "Accept": "text/html,text/plain;q=0.9,*/*;q=0.5" },
  });
  if (!response.ok) throw new Error(`The site answered ${response.status}.`);
  const type = response.headers.get("content-type") ?? "";
  if (!/text|html|json|xml/.test(type)) throw new Error("That address isn't a page of text (it may be a file or a picture).");
  const raw = (await response.text()).slice(0, 2_000_000);
  const { title, text } = type.includes("html") ? htmlText(raw) : { title: "", text: raw.trim() };
  return {
    title, text: text.slice(0, LINK_TEXT),
    ...(text.length > LINK_TEXT ? { more: `The page is longer; this is its first ${LINK_TEXT} characters.` } : {}),
  };
}

/// A page's title and its words, without scripts, styles, menus or markup.
export function htmlText(html: string): { title: string; text: string } {
  const decode = (s: string) => s
    .replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'")
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)));
  const title = decode((html.match(/<title[^>]*>([\s\S]*?)<\/title>/i)?.[1] ?? "").replace(/\s+/g, " ").trim());
  const body = html
    .replace(/<(script|style|noscript|svg|nav|footer|header|form|iframe)[\s\S]*?<\/\1>/gi, " ")
    .replace(/<!--[\s\S]*?-->/g, " ")
    .replace(/<(br|\/p|\/div|\/li|\/h[1-6]|\/tr|\/section|\/article)[^>]*>/gi, "\n")
    .replace(/<li[^>]*>/gi, "\n- ")
    .replace(/<h([1-6])[^>]*>/gi, (_, n) => "\n" + "#".repeat(Number(n)) + " ")
    .replace(/<[^>]+>/g, " ");
  const text = decode(body).split("\n").map((line) => line.replace(/[ \t]+/g, " ").trim()).filter(Boolean).join("\n");
  return { title, text };
}
