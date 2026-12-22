// Jot's server: the app's assistant talks to an AI service through here, so the service's key
// never leaves the server and each person has a daily allowance.
//
// POST /functions/v1/jot   (Authorization: Bearer <the person's session token>)
// Body: an OpenAI-style Chat Completions request (messages, tools, tool_choice, max_tokens),
// plus `jot_thoughts` (false when the app asks for no thinking). The server picks the service
// and the model, and streams the service's answer back unchanged as server-sent events.
//
// The person picks the model in the app, the same for Jot and for their agents (see
// _shared/models.ts): OpenAI's or Claude, with the platform's keys (OPENAI_API_KEY,
// ANTHROPIC_API_KEY), never the person's. Claude's answers go out in the same format.
//
// GET answers the models there are, which can be used, and the one picked.
//
// Errors use the shape {"error": {"code", "message", "status"}}, with these statuses:
// UNAUTHENTICATED (no or expired session), JOT_DAILY_LIMIT (allowance used up),
// JOT_NOT_CONFIGURED (no service set up), JOT_UNAVAILABLE (the service refused the server's
// key, ran out or is down), INVALID_ARGUMENT (a request the server won't send on).

import Anthropic from "npm:@anthropic-ai/sdk@1.24.0";
import { createClient } from "npm:@supabase/supabase-js@2";
import { counted, MODELS, pick, type Model, type Service } from "../_shared/models.ts";
import { answer, claudeRequest } from "./claude.ts";
import { MANUAL } from "../_shared/manual.ts";

const MAX_BODY_BYTES = 2_000_000;
/// Room for a file or a long page in one go; the app asks for less when it needs less.
const MAX_OUTPUT_TOKENS = 16_000;
const ALLOWED_FIELDS = new Set(["messages", "tools", "tool_choice", "max_tokens"]);
// Also read, never sent on: jot_thoughts, jot_manual.

const CHAT_COMPLETIONS = "https://api.openai.com/v1/chat/completions";
const keys: Record<Service, string> = { openai: Deno.env.get("OPENAI_API_KEY") ?? "", claude: Deno.env.get("ANTHROPIC_API_KEY") ?? "" };
const has = (service: Service) => keys[service] !== "";
const claude = has("claude") ? new Anthropic({ apiKey: keys.claude }) : null;

/// The model the person picked for Jot and their agents. Not knowing it isn't a reason not to
/// answer: then it's the first.
async function chosen(userId: string): Promise<string | null> {
  const { data, error } = await admin.from("profiles").select("ai_model").eq("id", userId).limit(1);
  if (error) console.error("model", error.message);
  return (data as { ai_model: string | null }[] | null)?.[0]?.ai_model ?? null;
}

const url = Deno.env.get("SUPABASE_URL")!;
const secretKey = readKey("SUPABASE_SECRET_KEYS") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const publishableKey = readKey("SUPABASE_PUBLISHABLE_KEYS") ?? Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(url, secretKey, { auth: { persistSession: false, autoRefreshToken: false } });
const auth = createClient(url, publishableKey, { auth: { persistSession: false, autoRefreshToken: false } });

function readKey(name: string): string | undefined {
  try {
    return JSON.parse(Deno.env.get(name) ?? "{}")["default"];
  } catch {
    return undefined;
  }
}

function failure(code: number, status: string, message: string): Response {
  return Response.json({ error: { code, message, status } }, { status: code });
}

type Allowance = { plan_id: string; daily_limit: number; used: number; remaining: number };

function allowanceHeaders(allowance: Allowance): Record<string, string> {
  const resets = new Date();
  resets.setUTCHours(24, 0, 0, 0);
  return {
    "X-Jot-Plan": allowance.plan_id,
    "X-Jot-Limit": String(allowance.daily_limit),
    "X-Jot-Remaining": String(allowance.remaining),
    "X-Jot-Resets": resets.toISOString(),
  };
}

/// The request as the service gets it: the app's conversation, the server's model, a capped
/// length, and the settings that keep each service's models on track.
function prepare(body: Record<string, unknown>, model: string): Record<string, unknown> {
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(body)) {
    if (ALLOWED_FIELDS.has(key)) clean[key] = value;
  }
  const asked = Number(clean.max_tokens ?? 4096);
  delete clean.max_tokens;
  // OpenAI's reasoning models take max_completion_tokens, not max_tokens.
  clean.max_completion_tokens = Math.min(Number.isFinite(asked) && asked > 0 ? asked : 4096, MAX_OUTPUT_TOKENS);
  clean.model = model;
  // The app's chat asks for the manual of the app the agents read too, so both know it alike.
  if (body.jot_manual === true && Array.isArray(clean.messages)) clean.messages = withManual(clean.messages);
  clean.stream = true;
  clean.stream_options = { include_usage: true };
  // With tools, OpenAI's chat completions only take reasoning off for this model; without
  // them, short reasoning keeps answers quick and cheap.
  const hasTools = Array.isArray(clean.tools) && clean.tools.length > 0;
  clean.reasoning_effort = hasTools || body.jot_thoughts === false ? "none" : "low";
  return clean;
}

/// The conversation with the app's manual after its first system message (or as one).
export function withManual(messages: unknown[]): unknown[] {
  const copy = [...messages];
  const first = copy.findIndex((m: any) => m?.role === "system" || m?.role === "developer");
  if (first >= 0 && typeof (copy[first] as any).content === "string") {
    copy[first] = { ...(copy[first] as any), content: `${(copy[first] as any).content}\n\n${MANUAL}` };
  } else {
    copy.unshift({ role: "system", content: MANUAL });
  }
  return copy;
}

/// Reads token counts out of the streamed chunks as they pass, without changing them. When the
/// service reports none, it estimates them (four characters a token) so the allowance still
/// counts.
function usageTap(promptBytes: number, onDone: (input: number, output: number) => void): TransformStream<Uint8Array, Uint8Array> {
  const decoder = new TextDecoder();
  let buffer = "";
  let input = 0;
  let output = 0;
  let streamedChars = 0;
  let finished = false;
  const finish = () => {
    if (finished) return;
    finished = true;
    if (input + output === 0) {
      input = Math.ceil(promptBytes / 4);
      output = Math.ceil(streamedChars / 4);
    }
    onDone(input, output);
  };
  const read = (line: string) => {
    if (!line.startsWith("data:")) return;
    const payload = line.slice(5).trim();
    if (!payload || payload === "[DONE]") return;
    try {
      const chunk = JSON.parse(payload);
      const usage = chunk?.usage ?? chunk?.result?.usage;
      if (usage) {
        const read = Number(usage.prompt_tokens ?? usage.input_tokens ?? input);
        const remembered = Number(usage.prompt_tokens_details?.cached_tokens ?? 0);
        input = Number(usage.jot_counted_input ?? counted(read - remembered, remembered));
        output = Number(usage.completion_tokens ?? usage.output_tokens ?? output);
      }
      const delta = chunk?.choices?.[0]?.delta;
      if (delta) streamedChars += JSON.stringify(delta).length;
    } catch {
      // Not JSON: passes through untouched.
    }
  };
  return new TransformStream({
    transform(chunk, controller) {
      controller.enqueue(chunk);
      buffer += decoder.decode(chunk, { stream: true });
      let newline: number;
      while ((newline = buffer.indexOf("\n")) >= 0) {
        read(buffer.slice(0, newline).trim());
        buffer = buffer.slice(newline + 1);
      }
    },
    flush() {
      read(buffer.trim());
      finish();
    },
    cancel() {
      finish();
    },
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST" && req.method !== "GET") return failure(405, "INVALID_ARGUMENT", "Use POST.");

  // Who is asking: the session token, checked against the project's signing keys.
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return failure(401, "UNAUTHENTICATED", "Sign in again.");
  const { data: claimsData, error: claimsError } = await auth.auth.getClaims(token);
  const claims = claimsData?.claims;
  if (claimsError || !claims?.sub || claims.role !== "authenticated") {
    return failure(401, "UNAUTHENTICATED", "Sign in again.");
  }
  const userId = String(claims.sub);
  // The platform pays for the AI: a session without an account doesn't spend it.
  if (claims.is_anonymous === true) return failure(401, "UNAUTHENTICATED", "Sign in again.");

  const picked: Model | null = pick(await chosen(userId), has);
  if (req.method === "GET") {
    return Response.json({ models: MODELS.map((model) => ({ id: model.id, name: model.name, available: has(model.service) })), picked: picked?.id ?? null });
  }
  if (!picked) return failure(503, "JOT_NOT_CONFIGURED", "Jot isn't set up on the server yet.");

  // What is left of today's allowance.
  const { data: rows, error: allowanceError } = await admin.rpc("jot_allowance", { p_user: userId, p_is_guest: false });
  const allowance = (rows as Allowance[] | null)?.[0];
  if (allowanceError || !allowance) {
    console.error("allowance", allowanceError);
    return failure(503, "JOT_UNAVAILABLE", "Jot isn't available right now. Try again in a minute.");
  }
  if (allowance.remaining <= 0) {
    return Response.json(
      { error: { code: 429, message: "Jot's allowance for today is used up.", status: "JOT_DAILY_LIMIT" } },
      { status: 429, headers: allowanceHeaders(allowance) },
    );
  }

  // The request, checked and trimmed.
  const raw = await req.arrayBuffer();
  if (raw.byteLength > MAX_BODY_BYTES) return failure(413, "INVALID_ARGUMENT", "This is too much to send at once. Try a shorter message or fewer attachments.");
  let body: Record<string, unknown>;
  try {
    body = JSON.parse(new TextDecoder().decode(raw));
  } catch {
    return failure(400, "INVALID_ARGUMENT", "The request isn't valid JSON.");
  }
  if (!body || typeof body !== "object" || !Array.isArray(body.messages)) {
    return failure(400, "INVALID_ARGUMENT", "The request has no messages.");
  }

  let stream: ReadableStream<Uint8Array>;
  if (picked.service === "claude" && claude) {
    try {
      stream = await answer(claude as any, claudeRequest(body, picked.model, body.jot_manual === true ? MANUAL : null), req.signal);
    } catch (error) {
      const status = error instanceof Anthropic.APIError ? error.status ?? 0 : 0;
      console.error("claude", status, error instanceof Error ? error.message.slice(0, 2000) : error);
      if (error instanceof Anthropic.RateLimitError || status === 529) return failure(429, "RESOURCE_EXHAUSTED", "Jot is busy. Try again in a minute.");
      return failure(502, "JOT_UNAVAILABLE", "Jot isn't available right now. Try again in a minute.");
    }
  } else {
    const upstream = await fetch(CHAT_COMPLETIONS, {
      method: "POST",
      headers: { "Content-Type": "application/json", "Authorization": `Bearer ${keys.openai}` },
      body: JSON.stringify(prepare(body, picked.model)),
      signal: req.signal,
    });
  
    if (!upstream.ok || !upstream.body) {
      const detail = await upstream.text().catch(() => "");
      console.error("openai", upstream.status, detail.slice(0, 2000));
      // A request the model can't take (a setting it refuses, a malformed turn) goes back as
      // is, so the app can ask again without it. The server's own key, credit or quota failing
      // is not the person's problem to fix.
      const isAboutKeyOrQuota = /api key|invalid_api_key|authentication|billing|quota|credit/i.test(detail);
      if ((upstream.status === 400 || upstream.status === 422) && !isAboutKeyOrQuota) {
        return new Response(detail, { status: 400, headers: { "Content-Type": "application/json" } });
      }
      if (upstream.status === 429 && !isAboutKeyOrQuota) return failure(429, "RESOURCE_EXHAUSTED", "Jot is busy. Try again in a minute.");
      return failure(502, "JOT_UNAVAILABLE", "Jot isn't available right now. Try again in a minute.");
    }
    stream = upstream.body;
  }

  const tap = usageTap(raw.byteLength, (input, output) => {
    const record = Promise.resolve(admin.rpc("record_jot_usage", { p_user: userId, p_input: input, p_output: output }))
      .then(({ error }) => { if (error) console.error("usage", error); });
    // Keeps the instance alive until the usage is saved, after the answer has gone out.
    (globalThis as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime?.waitUntil(record);
  });

  return new Response(stream.pipeThrough(tap), {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
      "X-Jot-Service": picked.service,
      ...allowanceHeaders(allowance),
    },
  });
});
