// Jot's server: the app's assistant talks to Gemini through here, so the Gemini key never
// leaves the server and each person has a daily allowance.
//
// POST /functions/v1/jot   (Authorization: Bearer <the person's session token>)
// Body: a Gemini `generateContent` request (systemInstruction, contents, tools,
// generationConfig). The model is chosen here, not by the app. The answer streams back as
// Gemini's own server-sent events, unchanged, so the app reads it like Gemini's.
//
// Errors use Gemini's shape, {"error": {"code", "message", "status"}}, with these statuses:
// UNAUTHENTICATED (no or expired session), JOT_DAILY_LIMIT (allowance used up),
// JOT_NOT_CONFIGURED (no Gemini key on the server), JOT_UNAVAILABLE (Gemini refused the
// server's key or is down), INVALID_ARGUMENT (a request the server won't send on).

import { createClient } from "npm:@supabase/supabase-js@2";

const GEMINI_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const MODEL = Deno.env.get("JOT_MODEL") ?? "gemini-3.6-flash";
const MAX_BODY_BYTES = 2_000_000;
const MAX_OUTPUT_TOKENS = 8192;
const ALLOWED_FIELDS = new Set(["systemInstruction", "contents", "tools", "toolConfig", "generationConfig"]);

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

function failure(code: number, status: string, message: string, extra: Record<string, unknown> = {}): Response {
  return Response.json({ error: { code, message, status }, ...extra }, { status: code });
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

/// Keeps the fields Gemini needs and caps the answer's length.
function sanitize(body: Record<string, unknown>): Record<string, unknown> {
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(body)) {
    if (ALLOWED_FIELDS.has(key)) clean[key] = value;
  }
  const generation = (typeof clean.generationConfig === "object" && clean.generationConfig) ? { ...clean.generationConfig as Record<string, unknown> } : {};
  const asked = Number(generation.maxOutputTokens ?? MAX_OUTPUT_TOKENS);
  generation.maxOutputTokens = Math.min(Number.isFinite(asked) && asked > 0 ? asked : MAX_OUTPUT_TOKENS, MAX_OUTPUT_TOKENS);
  clean.generationConfig = generation;
  return clean;
}

/// Reads token counts out of the streamed events as they pass, without changing them.
function usageTap(onDone: (input: number, output: number) => void): TransformStream<Uint8Array, Uint8Array> {
  const decoder = new TextDecoder();
  let buffer = "";
  let input = 0;
  let output = 0;
  let finished = false;
  // Records once, whether the answer ends or the person stops it midway.
  const finish = () => {
    if (finished) return;
    finished = true;
    onDone(input, output);
  };
  const read = (line: string) => {
    if (!line.startsWith("data:")) return;
    try {
      const usage = JSON.parse(line.slice(5).trim())?.usageMetadata;
      if (!usage) return;
      // Every event repeats the running count; the last one is the request's.
      // Counted the way the app counts it: tool prompts with the input, thinking with the output.
      input = Number(usage.promptTokenCount ?? 0) + Number(usage.toolUsePromptTokenCount ?? 0);
      output = Number(usage.candidatesTokenCount ?? 0) + Number(usage.thoughtsTokenCount ?? 0);
      if (input + output === 0) input = Number(usage.totalTokenCount ?? 0);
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

  if (!GEMINI_KEY) return failure(503, "JOT_NOT_CONFIGURED", "Jot isn't set up on the server yet.");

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
  if (!body || typeof body !== "object" || !Array.isArray(body.contents)) {
    return failure(400, "INVALID_ARGUMENT", "The request has no conversation.");
  }

  const gemini = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(MODEL)}:streamGenerateContent?alt=sse`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI_KEY },
      body: JSON.stringify(sanitize(body)),
      signal: req.signal,
    },
  );

  if (!gemini.ok || !gemini.body) {
    const detail = await gemini.text().catch(() => "");
    console.error("gemini", gemini.status, detail.slice(0, 2000));
    // The server's own key failing is not the person's problem to fix.
    if (gemini.status === 400 && !/api key/i.test(detail)) {
      return new Response(detail, { status: 400, headers: { "Content-Type": "application/json" } });
    }
    if (gemini.status === 429) return failure(429, "RESOURCE_EXHAUSTED", "Jot is busy. Try again in a minute.");
    return failure(502, "JOT_UNAVAILABLE", "Jot isn't available right now. Try again in a minute.");
  }

  const tap = usageTap((input, output) => {
    const record = Promise.resolve(admin.rpc("record_jot_usage", { p_user: userId, p_input: input, p_output: output }))
      .then(({ error }) => { if (error) console.error("usage", error); });
    // Keeps the instance alive until the usage is saved, after the answer has gone out.
    (globalThis as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime?.waitUntil(record);
  });

  return new Response(gemini.body.pipeThrough(tap), {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
      ...allowanceHeaders(allowance),
    },
  });
});
