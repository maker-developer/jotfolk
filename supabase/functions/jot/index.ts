// Jot's server: the app's assistant talks to an AI service through here, so the service's key
// never leaves the server and each person has a daily allowance.
//
// POST /functions/v1/jot   (Authorization: Bearer <the person's session token>)
// Body: an OpenAI-style Chat Completions request (messages, tools, tool_choice, max_tokens),
// plus `jot_thoughts` (false when the app asks for no thinking). The server picks the service
// and the model, and streams the service's answer back unchanged as server-sent events.
//
// The service is chosen by the function's secrets, so it can change without a new app:
//   JOT_BACKEND = "cloudflare" | "gemini"  (optional; by default the first one configured)
//   Cloudflare Workers AI: CLOUDFLARE_ACCOUNT_ID + CLOUDFLARE_API_TOKEN
//   Gemini (its OpenAI-compatible endpoint): GEMINI_API_KEY
//   JOT_MODEL (optional): the model id for the chosen service.
//
// Errors use the shape {"error": {"code", "message", "status"}}, with these statuses:
// UNAUTHENTICATED (no or expired session), JOT_DAILY_LIMIT (allowance used up),
// JOT_NOT_CONFIGURED (no service set up), JOT_UNAVAILABLE (the service refused the server's
// key, ran out or is down), INVALID_ARGUMENT (a request the server won't send on).

import { createClient } from "npm:@supabase/supabase-js@2";

const MAX_BODY_BYTES = 2_000_000;
const MAX_OUTPUT_TOKENS = 8192;
const ALLOWED_FIELDS = new Set(["messages", "tools", "tool_choice", "max_tokens"]);

type Backend = { name: "cloudflare" | "gemini"; url: string; key: string; model: string };

function backend(): Backend | null {
  const wanted = (Deno.env.get("JOT_BACKEND") ?? "").toLowerCase();
  const account = Deno.env.get("CLOUDFLARE_ACCOUNT_ID") ?? "";
  const cloudflareToken = Deno.env.get("CLOUDFLARE_API_TOKEN") ?? "";
  const geminiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const model = Deno.env.get("JOT_MODEL") ?? "";
  const cloudflare: Backend | null = account && cloudflareToken
    ? {
      name: "cloudflare",
      url: `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(account)}/ai/v1/chat/completions`,
      key: cloudflareToken,
      model: model || "@cf/zai-org/glm-4.7-flash",
    }
    : null;
  const gemini: Backend | null = geminiKey
    ? {
      name: "gemini",
      url: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
      key: geminiKey,
      model: model || "gemini-3.6-flash",
    }
    : null;
  if (wanted === "gemini") return gemini;
  if (wanted === "cloudflare") return cloudflare;
  return cloudflare ?? gemini;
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
function prepare(body: Record<string, unknown>, service: Backend): Record<string, unknown> {
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(body)) {
    if (ALLOWED_FIELDS.has(key)) clean[key] = value;
  }
  const asked = Number(clean.max_tokens ?? 4096);
  clean.max_tokens = Math.min(Number.isFinite(asked) && asked > 0 ? asked : 4096, MAX_OUTPUT_TOKENS);
  clean.model = service.model;
  clean.stream = true;
  clean.stream_options = { include_usage: true };
  const thoughts = body.jot_thoughts !== false;
  const model = service.model.toLowerCase();
  if (service.name === "cloudflare") {
    // The small models here can fall into loops: a cooler temperature and a light penalty on
    // repeats keep them on track.
    clean.temperature = 0.6;
    clean.frequency_penalty = 0.3;
    // Short reasoning keeps answers quick and saves the daily Neurons.
    if (model.includes("gpt-oss")) clean.reasoning_effort = "low";
    // GLM thinks by default and its thinking leaks into short answers; Jot does better
    // without it. Left out when the app asks again after the service refused the setting.
    if (model.includes("glm") && thoughts) clean.chat_template_kwargs = { enable_thinking: false };
  } else if (service.name === "gemini" && thoughts) {
    clean.reasoning_effort = "low";
  }
  return clean;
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
        input = Number(usage.prompt_tokens ?? usage.input_tokens ?? input);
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
  if (req.method !== "POST") return failure(405, "INVALID_ARGUMENT", "Use POST.");

  // Who is asking: the session token, checked against the project's signing keys.
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return failure(401, "UNAUTHENTICATED", "Sign in again.");
  const { data: claimsData, error: claimsError } = await auth.auth.getClaims(token);
  const claims = claimsData?.claims;
  if (claimsError || !claims?.sub || claims.role !== "authenticated") {
    return failure(401, "UNAUTHENTICATED", "Sign in again.");
  }
  const userId = String(claims.sub);
  const isGuest = claims.is_anonymous === true;

  const service = backend();
  if (!service) return failure(503, "JOT_NOT_CONFIGURED", "Jot isn't set up on the server yet.");

  // What is left of today's allowance.
  const { data: rows, error: allowanceError } = await admin.rpc("jot_allowance", { p_user: userId, p_is_guest: isGuest });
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
  if (raw.byteLength > MAX_BODY_BYTES) return failure(413, "INVALID_ARGUMENT", "This conversation is too long. Start a new one.");
  let body: Record<string, unknown>;
  try {
    body = JSON.parse(new TextDecoder().decode(raw));
  } catch {
    return failure(400, "INVALID_ARGUMENT", "The request isn't valid JSON.");
  }
  if (!body || typeof body !== "object" || !Array.isArray(body.messages)) {
    return failure(400, "INVALID_ARGUMENT", "The request has no conversation.");
  }

  const upstream = await fetch(service.url, {
    method: "POST",
    headers: { "Content-Type": "application/json", "Authorization": `Bearer ${service.key}` },
    body: JSON.stringify(prepare(body, service)),
    signal: req.signal,
  });

  if (!upstream.ok || !upstream.body) {
    const detail = await upstream.text().catch(() => "");
    console.error(service.name, upstream.status, detail.slice(0, 2000));
    // A request the model can't take (a setting it refuses, a malformed turn) goes back as
    // is, so the app can ask again without it. The server's own key, credit or quota failing
    // is not the person's problem to fix.
    const isAboutKeyOrQuota = /api key|authentication|token|neuron|allocation|quota|credit/i.test(detail);
    if ((upstream.status === 400 || upstream.status === 422) && !isAboutKeyOrQuota) {
      return new Response(detail, { status: 400, headers: { "Content-Type": "application/json" } });
    }
    if (upstream.status === 429 && !isAboutKeyOrQuota) return failure(429, "RESOURCE_EXHAUSTED", "Jot is busy. Try again in a minute.");
    return failure(502, "JOT_UNAVAILABLE", "Jot isn't available right now. Try again in a minute.");
  }

  const tap = usageTap(raw.byteLength, (input, output) => {
    const record = Promise.resolve(admin.rpc("record_jot_usage", { p_user: userId, p_input: input, p_output: output }))
      .then(({ error }) => { if (error) console.error("usage", error); });
    // Keeps the instance alive until the usage is saved, after the answer has gone out.
    (globalThis as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime?.waitUntil(record);
  });

  return new Response(upstream.body.pipeThrough(tap), {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
      "X-Jot-Service": service.name,
      ...allowanceHeaders(allowance),
    },
  });
});
