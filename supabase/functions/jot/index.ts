// Jot's server: the app's assistant talks to an AI service through here, so the service's key
// never leaves the server and each person has a daily allowance.
//
// POST /functions/v1/jot   (Authorization: Bearer <the person's session token>)
// Body: an OpenAI-style Chat Completions request (messages, tools, tool_choice, max_tokens),
// plus `jot_thoughts` (false when the app asks for no thinking). The server picks the service
// and the model, and streams the service's answer back unchanged as server-sent events.
//
// The person picks the model in the app, the same for Jot and for their agents (see
// _shared/models.ts): Meta's, OpenAI's or Claude, with the platform's keys (META_API_KEY,
// OPENAI_API_KEY, ANTHROPIC_API_KEY), never the person's. Claude's answers go out in the same format.
//
// GET answers the models there are, which can be used, the one picked, and whether it can draw.
//
// POST /functions/v1/jot/images   {"prompt", "shape": "square"|"portrait"|"landscape"}
// draws a picture (see _shared/pictures.ts) and answers {"image": <base64>, "type", "model"}.
//
// Errors use the shape {"error": {"code", "message", "status"}}, with these statuses:
// UNAUTHENTICATED (no or expired session), JOT_DAILY_LIMIT (allowance used up),
// JOT_NOT_CONFIGURED (no service set up), JOT_UNAVAILABLE (the service refused the server's
// key, ran out or is down), INVALID_ARGUMENT (a request the server won't send on), PICTURE_REFUSED
// (the service won't draw that).

import Anthropic from "npm:@anthropic-ai/sdk@1.24.0";
import { createClient } from "npm:@supabase/supabase-js@2";
import { BASES, counted, MODELS, pick, type Model, type Service } from "../_shared/models.ts";
import { canDraw, draw, markOf, PICTURE_TOKENS, PictureError, shapeOf } from "../_shared/pictures.ts";
import { answer, claudeRequest } from "./claude.ts";
import { breathing, prepare } from "./compatible.ts";
import { dataURL, placeOf, withPhotos } from "../_shared/photos.ts";
import { MANUAL } from "../_shared/manual.ts";

const MAX_BODY_BYTES = 2_000_000;

const keys: Record<Service, string> = { meta: Deno.env.get("META_API_KEY") ?? "", openai: Deno.env.get("OPENAI_API_KEY") ?? "", claude: Deno.env.get("ANTHROPIC_API_KEY") ?? "" };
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

/// Photos looked at a moment ago: a job asks with the same ones at every step.
const photos = new Map<string, string>();

/// A photo of the person's own files, as the services take it.
async function photo(user: string, hash: string): Promise<string | null> {
  const place = placeOf(user, hash);
  if (!place) return null;
  const known = photos.get(place);
  if (known) return known;
  const { data, error } = await admin.storage.from("user-files").download(place);
  if (error || !data) {
    console.error("photo", error?.message);
    return null;
  }
  const url = dataURL(new Uint8Array(await data.arrayBuffer()));
  if (!url) return null;
  photos.set(place, url);
  if (photos.size > 16) photos.delete(photos.keys().next().value!);
  return url;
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
    return Response.json({ models: MODELS.map((model) => ({ id: model.id, name: model.name, available: has(model.service) })), picked: picked?.id ?? null, pictures: canDraw(keys) });
  }
  const draws = new URL(req.url).pathname.replace(/\/+$/, "").endsWith("/images");
  if (!picked && !draws) return failure(503, "JOT_NOT_CONFIGURED", "Jot isn't set up on the server yet.");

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
  const count = (input: number, output: number) => {
    const record = Promise.resolve(admin.rpc("record_jot_usage", { p_user: userId, p_input: input, p_output: output }))
      .then(({ error }) => { if (error) console.error("usage", error); });
    // Keeps the instance alive until the usage is saved, after the answer has gone out.
    (globalThis as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime?.waitUntil(record);
  };
  if (draws) {
    try {
      const picture = await draw(String(body?.prompt ?? ""), shapeOf(body?.shape), keys, await markOf(userId));
      count(0, PICTURE_TOKENS);
      return Response.json({ image: picture.base64, type: picture.type, model: picture.model }, { headers: allowanceHeaders(allowance) });
    } catch (error) {
      const status = error instanceof PictureError ? error.status : 0;
      console.error("picture", status, error instanceof Error ? error.message.slice(0, 500) : error);
      if (error instanceof PictureError && error.refused) return failure(422, "PICTURE_REFUSED", "The service won't draw that. Ask for it another way.");
      if (status === 400) return failure(400, "INVALID_ARGUMENT", "That picture can't be asked for like that.");
      if (status === 429) return failure(429, "RESOURCE_EXHAUSTED", "Jot is busy. Try again in a minute.");
      return failure(502, "JOT_UNAVAILABLE", "The picture couldn't be made right now. Try again in a minute.");
    }
  }
  if (!picked) return failure(503, "JOT_NOT_CONFIGURED", "Jot isn't set up on the server yet.");
  if (!body || typeof body !== "object" || !Array.isArray(body.messages)) {
    return failure(400, "INVALID_ARGUMENT", "The request has no messages.");
  }
  body.messages = await withPhotos(body.messages, (hash) => photo(userId, hash));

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
    const base = picked.service === "meta" ? "meta" : "openai";
    const ask = (inOrder: boolean) => fetch(`${BASES[base]}/chat/completions`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "Authorization": `Bearer ${keys[base]}` },
      body: JSON.stringify(prepare(body, picked, MANUAL, inOrder)),
      signal: req.signal,
    });
    let upstream = await ask(true);
    if (upstream.status === 400 && base === "meta") {
      // In case it's the order it won't take, or a photo without words: once more, all of it at the
      // start as before and words with every photo.
      const again = await ask(false);
      if (again.ok) {
        console.error("meta order", (await upstream.text().catch(() => "")).slice(0, 500));
        upstream = again;
      } else await again.body?.cancel();
    }
  
    if (!upstream.ok || !upstream.body) {
      const detail = await upstream.text().catch(() => "");
      console.error(base, upstream.status, detail.slice(0, 2000));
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
    stream = base === "meta" ? breathing(upstream.body) : upstream.body;
  }

  const tap = usageTap(raw.byteLength, count);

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
