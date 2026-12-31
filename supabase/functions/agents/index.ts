// The agents' worker. pg_cron wakes it every minute while there is work, and the app wakes it
// at once when a run starts or gets an answer (both through public.agents_wake(), with the
// secret kept in the vault). Each wake: makes runs for the agents whose time came, takes the
// runs no other wake holds, and carries each forward for about a minute and a half, in the
// background, so the caller isn't kept waiting. See supabase/migrations/20261227120000_agents.sql.
//
// Secrets: META_API_KEY, OPENAI_API_KEY and ANTHROPIC_API_KEY (the accounts that pay for the agents' work).
// The person picks the model for all their agents in the app (see _shared/models.ts).

import Anthropic from "npm:@anthropic-ai/sdk@1.24.0";
import { createClient } from "npm:@supabase/supabase-js@2";
import { BASES, pick, type ClaudeClient, type Service } from "../_shared/models.ts";
import { placeOf } from "../_shared/photos.ts";
import { draw, markOf, shapeOf } from "../_shared/pictures.ts";
import { advance, OpenAIError, type Engine } from "./engine.ts";
import { becauseOf, splitRequest } from "./app.ts";
import { muse } from "./muse.ts";
import { spokenOn, stoppedAt, type Agent, type Run, aboutPerson, KNOWN_RECORD } from "./prompt.ts";

const url = Deno.env.get("SUPABASE_URL")!;
const secretKey = readKey("SUPABASE_SECRET_KEYS") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(url, secretKey, { auth: { persistSession: false, autoRefreshToken: false } });
const keys: Record<Service, string> = { meta: Deno.env.get("META_API_KEY") ?? "", openai: Deno.env.get("OPENAI_API_KEY") ?? "", claude: Deno.env.get("ANTHROPIC_API_KEY") ?? "" };
const has = (service: Service) => keys[service] !== "";
/// For runs begun before there was a choice, and if no model has its key.
const model = "gpt-6-luna";

/// How long one wake works: the platform ends a function after 150 s.
const WAKE_MS = 115_000;
/// Runs carried at once in one wake.
const AT_ONCE = 4;

function readKey(name: string): string | undefined {
  try {
    return JSON.parse(Deno.env.get(name) ?? "{}")["default"];
  } catch {
    return undefined;
  }
}

let tickSecret: string | null = null;

async function expectedSecret(): Promise<string | null> {
  if (tickSecret) return tickSecret;
  const { data } = await admin.rpc("agents_tick_secret");
  tickSecret = typeof data === "string" && data ? data : null;
  return tickSecret;
}

function same(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/// OpenAI's Responses, and Meta's, which speak the same.
const responses = (service: "openai" | "meta") => async (method: "GET" | "POST", path: string, body?: unknown): Promise<any> => {
  const response = await fetch(`${BASES[service]}${path}`, {
    method,
    headers: { "Authorization": `Bearer ${keys[service]}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(40_000),
  });
  const text = await response.text();
  let json: any = null;
  try {
    json = JSON.parse(text);
  } catch {
    // Not JSON: the status says enough.
  }
  if (!response.ok) {
    throw new OpenAIError(json?.error?.message ?? `HTTP ${response.status}`, response.status);
  }
  return json;
};

async function must<T>(query: PromiseLike<{ data: T; error: any }>): Promise<T> {
  const { data, error } = await query;
  if (error) throw new Error(error.message ?? String(error));
  return data;
}

/// Anthropic's errors as the engine reads them: with their status, to know which to try again.
function anthropic(): ClaudeClient {
  const client = new Anthropic({ apiKey: keys.claude });
  return {
    beta: { messages: { stream(body, options) {
      const stream = client.beta.messages.stream(body, options);
      return {
        [Symbol.asyncIterator]: () => stream[Symbol.asyncIterator](),
        async finalMessage() {
          try {
            return await stream.finalMessage();
          } catch (error) {
            if (error instanceof Anthropic.APIError && typeof error.status === "number") throw new OpenAIError(error.message, error.status);
            throw error;
          }
        },
      };
    } } },
  };
}

const env: Engine = {
  model,
  ...(has("claude") ? { claude: anthropic() } : {}),
  ...(has("meta") ? { meta: muse(responses("meta"), (ms) => new Promise((resolve) => setTimeout(resolve, ms))) } : {}),
  async modelFor(owner) {
    const { data } = await admin.from("profiles").select("ai_model").eq("id", owner).limit(1);
    const picked = pick((data as any[] | null)?.[0]?.ai_model, has);
    return picked ? { service: picked.service, model: picked.model } : { service: "openai", model };
  },
  openai: responses("openai"),
  now: () => Date.now(),
  sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  rpc: (name, args) => must(admin.rpc(name, args)),
  async recordUser(kind, id) {
    const rows = await must(admin.from("sync_records").select("user_id").eq("kind", kind).eq("id", id).limit(1));
    return (rows as any[])[0]?.user_id ?? null;
  },
  async pageTitle(id) {
    const rows = await must(admin.from("sync_records").select("data->>title").eq("kind", "page").eq("id", id).limit(1));
    const title = (rows as any[])[0]?.title;
    return typeof title === "string" ? title.trim() || "Untitled" : null;
  },
  async blockPage(id) {
    const rows = await must(admin.from("sync_records").select("data->>page").eq("kind", "block").eq("id", id).eq("deleted", false).limit(1));
    return (rows as any[])[0]?.page ?? null;
  },
  async addChange(run, change) {
    await must(admin.from("agent_changes").insert({ run_id: run.id, owner_id: run.owner_id, ...change }));
  },
  async saveMemory(agent, memory) {
    await must(admin.from("agents").update({ memory }).eq("id", agent.id));
  },
  async loadAgent(id) {
    const rows = await must(admin.from("agents").select("*").eq("id", id).limit(1));
    const agent = (rows as any[])[0];
    return agent ? { ...agent, memory: Array.isArray(agent.memory) ? agent.memory : [] } as Agent : null;
  },
  async saveRun(run, patch) {
    const { finished, ...fields } = patch as Record<string, unknown>;
    const update: Record<string, unknown> = { ...fields, updated_at: new Date().toISOString() };
    if (finished) {
      update.finished_at = new Date().toISOString();
      update.lease_until = null;
    }
    const rows = await must(
      admin.from("agent_runs").update(update).eq("id", run.id).eq("status", "running").select("id"),
    );
    return (rows as any[]).length > 0;
  },
  async addStep(run, step) {
    await must(admin.from("agent_steps").insert({ run_id: run.id, owner_id: run.owner_id, ...step }));
  },
  async photos(owner, hashes) {
    const places = hashes.map((hash) => placeOf(owner, hash)).filter((place) => place !== null);
    const { data, error } = await admin.storage.from("user-files").createSignedUrls(places, 86_400);
    if (error) console.error("photos", error.message);
    return (data ?? []).flatMap((one) => one.signedUrl && !one.error ? [one.signedUrl] : []);
  },
  async history(run) {
    const rows = await must(
      admin.from("agent_runs").select("trigger,request,summary,error,status,created_at,did:state->did")
        .eq("agent_id", run.agent_id).neq("id", run.id).in("status", ["done", "failed", "stopped"])
        // One that stayed quiet isn't in the thread: it would take the place of what they've said.
        .eq("quiet", false)
        .order("created_at", { ascending: false }).limit(8),
    );
    // What was said on calls is part of the same conversation, in its place. Without the table yet, there were none.
    const { data: calls } = await admin.from("agent_calls").select("lines,created_at").eq("agent_id", run.agent_id).order("created_at", { ascending: false }).limit(3);
    const all = [...(rows as any[]), ...((calls as any[] | null) ?? [])].sort((a, b) => Date.parse(a.created_at) - Date.parse(b.created_at));
    return all.flatMap((past) => {
      if (past.lines) return spokenOn(past.lines);
      const { words, app } = splitRequest(past.request);
      const asked = becauseOf(past.request) || words || (app?.photos ? `(They sent ${app.photos.length} photo${app.photos.length === 1 ? "" : "s"}, without words.)` : null)
        || (past.trigger === "schedule" ? "(Scheduled run) Do your task now." : "Do your task now.");
      const replied = (past.status === "stopped" ? stoppedAt(past.did) : String(past.summary ?? (past.error ? `(I couldn't finish: ${past.error})` : ""))).trim().slice(0, 3000);
      return replied ? [{ role: "user", content: asked }, { role: "assistant", content: replied }] : [];
    });
  },
  async about(owner) {
    const [profile, known] = await Promise.all([
      admin.from("profiles").select("display_name").eq("id", owner).limit(1),
      admin.from("sync_records").select("facts:data->facts").eq("user_id", owner).eq("kind", "conversation").eq("id", KNOWN_RECORD).eq("deleted", false).limit(1),
    ]);
    return aboutPerson((profile.data as any[] | null)?.[0]?.display_name, (known.data as any[] | null)?.[0]?.facts);
  },
  async spentToday(run) {
    return Number(await must(admin.rpc("agent_spent", { p_agent: run.agent_id, p_except: run.id }))) || 0;
  },
  async makeImage(owner, prompt, shape) {
    const { base64, prompt: drawn } = await draw(prompt, shapeOf(shape), keys, await markOf(owner));
    const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
    const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
    const hash = [...digest].map((b) => b.toString(16).padStart(2, "0")).join("");
    const file = `${owner.toLowerCase()}/${hash}`;
    const { error } = await admin.storage.from("user-files").upload(file, bytes, { contentType: "application/octet-stream", upsert: true });
    if (error) throw new Error(`The picture couldn't be kept: ${error.message}`);
    return { file, prompt: drawn };
  },
  agents: {
    async list(owner) {
      const rows = await must(admin.from("agents").select("id,name,instructions,schedule,enabled,last_run_at").eq("owner_id", owner).order("created_at"));
      const busy = await must(admin.from("agent_runs").select("agent_id").eq("owner_id", owner).in("status", ["queued", "running", "waiting"]));
      const working = new Set((busy as any[]).map((r) => r.agent_id));
      return (rows as any[]).map((a) => ({ ...a, working: working.has(a.id) }));
    },
    async create(owner, fields) {
      const count = await must(admin.from("agents").select("id").eq("owner_id", owner));
      if ((count as any[]).length >= 30) throw new Error("The person has 30 agents, the most there can be.");
      const next = fields.schedule ? await must(admin.rpc("agent_next_run", { p_schedule: fields.schedule, p_after: new Date().toISOString() })) : null;
      const rows = await must(admin.from("agents").insert({ owner_id: owner, ...fields, next_run_at: next }).select("id,name"));
      return (rows as any[])[0];
    },
    async updateSelf(owner, agent, fields) {
      await must(admin.from("agents").update({ ...fields, updated_at: new Date().toISOString() }).eq("id", agent).eq("owner_id", owner));
    },
    async schedule(owner, agent, schedule) {
      const next = schedule ? await must(admin.rpc("agent_next_run", { p_schedule: schedule, p_after: new Date().toISOString() })) : null;
      await must(admin.from("agents").update({ schedule, next_run_at: next }).eq("id", agent).eq("owner_id", owner));
      return { next_run_at: (next as string | null) ?? null };
    },
    async start(owner, agent, request) {
      const busy = await must(admin.from("agent_runs").select("agent_id").eq("owner_id", owner).in("status", ["queued", "running", "waiting"]));
      if ((busy as any[]).some((r) => r.agent_id === agent)) throw new Error("That agent is already working. Check it later with check_agent.");
      if ((busy as any[]).length >= 4) throw new Error("Too many of the person's agents are working now. Try again when one finishes.");
      if (await must(admin.rpc("agent_is_spent", { p_agent: agent }))) throw new Error("That agent has reached the most the person lets it use in a day. It can work again tomorrow, or if they raise its limit in its details.");
      const rows = await must(admin.from("agent_runs").insert({ agent_id: agent, owner_id: owner, trigger: "chat", request: request.slice(0, 4000) }).select("id"));
      return (rows as any[])[0];
    },
    async latest(owner, agent) {
      const rows = await must(admin.from("agent_runs").select("id,status,summary,error,finished_at").eq("owner_id", owner).eq("agent_id", agent).order("created_at", { ascending: false }).limit(1));
      const run = (rows as any[])[0];
      if (!run) return null;
      let question: string | null = null;
      if (run.status === "waiting") {
        const asked = await must(admin.from("agent_steps").select("detail").eq("run_id", run.id).eq("kind", "question").not("tool", "like", "app.%").order("created_at", { ascending: false }).limit(1));
        question = (asked as any[])[0]?.detail ?? null;
      }
      return { status: run.status, summary: run.summary, error: run.error, question, finished_at: run.finished_at };
    },
  },
  async finishedAgent(agent) {
    await must(admin.from("agents").update({ last_run_at: new Date().toISOString() }).eq("id", agent.id));
  },
};

async function work(): Promise<void> {
  const deadline = Date.now() + WAKE_MS;
  await admin.rpc("agents_enqueue_due");
  if (!has("meta") && !has("openai") && !has("claude")) {
    // Nothing can think without the key: the runs say so instead of waiting for ever.
    const runs = await must(admin.rpc("agents_lease", { p_limit: 10, p_seconds: 60 }));
    for (const run of runs as Run[]) {
      await env.addStep(run, { kind: "error", detail: "The agents aren't set up on the server yet (no key).", failed: true });
      await env.saveRun(run, { status: "failed", error: "The agents aren't set up on the server yet (no key).", finished: true });
    }
    return;
  }
  // Keep taking runs while there's time: a run that ends early frees its place.
  const running = new Set<Promise<void>>();
  while (Date.now() < deadline - 55_000) {
    const room = AT_ONCE - running.size;
    if (room > 0) {
      const runs = await must(admin.rpc("agents_lease", { p_limit: room, p_seconds: Math.ceil((deadline - Date.now()) / 1000) + 30 }));
      for (const run of runs as Run[]) {
        const task = advance({ ...run, state: run.state ?? {} }, env, deadline).catch((error) => console.error("agent run", run.id, error));
        running.add(task);
        task.finally(() => running.delete(task));
      }
      if (!(runs as Run[]).length && running.size === 0) break;
    }
    await Promise.race([...running, new Promise((resolve) => setTimeout(resolve, 3_000))]);
  }
  await Promise.allSettled(running);
  // Work left half way goes on at once, not at the next minute. What another wake holds, or is
  // letting the AI service rest, isn't left: waking for it would be waking for ever.
  const { count } = await admin.from("agent_runs").select("id", { count: "exact", head: true }).in("status", ["queued", "running"])
    .or(`lease_until.is.null,lease_until.lt."${new Date().toISOString()}"`);
  if (count) {
    const { error } = await admin.rpc("agents_wake");
    if (error) console.error("wake again", error.message);
  }
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const expected = await expectedSecret();
  const given = request.headers.get("x-agents-tick") ?? "";
  if (!expected || !same(given, expected)) return new Response("Unauthorized", { status: 401 });
  // Answer at once; the work goes on after the answer.
  // @ts-ignore EdgeRuntime is the Supabase Edge Runtime's global.
  EdgeRuntime.waitUntil(work().catch((error) => console.error("agents wake", error)));
  return new Response(null, { status: 202 });
});
