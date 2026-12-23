// Calls with Jot and the person's agents (beta). The app opens a WebSocket here and this opens Meta's, with the platform's
// key, which stays on the server. See relay.ts.
//
// GET /functions/v1/calls   (Authorization: Bearer <the person's session token>)
//   answers {"available", "remaining", "limit"}: whether one can call now, and the seconds left today.
// The same with `Upgrade: websocket` starts a call. The app first says {"type":"call.start", "voice",
// "about", "history", "goes_on", "who", "task", "hops", "sample"}; then sound as "a<base64 PCM16 24 kHz>" and {"type":"cancel"|"speak"|
// "tell"|"result", ...}. It hears Meta's own events, and from here {"type":"relay.time", "remaining"},
// {"type":"relay.life", "seconds"}: how long this line can last. The platform closes a function after a
// while, about two minutes and a half, so a long call is made of several lines: before one ends the app
// opens the next, with what's been said, on the same function under its other name (calls-b), which is
// another one for the platform and always has its whole life ahead.

import { createClient } from "npm:@supabase/supabase-js@2";
import { markOf } from "../_shared/pictures.ts";
import { ENDED, envelope, fromApp, GOODBYE, handshake, kind, Meter, opening, passes, SHORT, toSay, VOICE_URL } from "./relay.ts";

const url = Deno.env.get("SUPABASE_URL")!;
const secretKey = readKey("SUPABASE_SECRET_KEYS") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const publishableKey = readKey("SUPABASE_PUBLISHABLE_KEYS") ?? Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(url, secretKey, { auth: { persistSession: false, autoRefreshToken: false } });
const auth = createClient(url, publishableKey, { auth: { persistSession: false, autoRefreshToken: false } });
const key = Deno.env.get("META_API_KEY") ?? "";

/// How long the platform lets a function live, less a margin: 150 s on its free plan.
const LIFE_MS = 142_000;
const born = Date.now();
/// Calls each person has open here: one, and room for one that was lost and hasn't been noticed.
const open = new Map<string, number>();

function readKey(name: string): string | undefined {
  try {
    return JSON.parse(Deno.env.get(name) ?? "{}")["default"];
  } catch {
    return undefined;
  }
}

const failure = (code: number, status: string, message: string) => Response.json({ error: { code, message, status } }, { status: code });

Deno.serve(async (req) => {
  if (req.method !== "GET") return failure(405, "INVALID_ARGUMENT", "Use GET.");
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return failure(401, "UNAUTHENTICATED", "Sign in again.");
  const { data: claimsData, error: claimsError } = await auth.auth.getClaims(token);
  const claims = claimsData?.claims;
  if (claimsError || !claims?.sub || claims.role !== "authenticated" || claims.is_anonymous === true) return failure(401, "UNAUTHENTICATED", "Sign in again.");
  const user = String(claims.sub);

  const { data, error } = await admin.rpc("call_allowance", { p_user: user });
  const allowance = (data as { enabled: boolean; day_limit: number; remaining: number }[] | null)?.[0];
  if (error || !allowance) {
    console.error("call allowance", error?.message);
    return failure(503, "CALLS_UNAVAILABLE", "Calls aren't available right now.");
  }
  const available = key !== "" && allowance.enabled;
  if ((req.headers.get("upgrade") ?? "").toLowerCase() !== "websocket") {
    return Response.json({ available, remaining: allowance.remaining, limit: allowance.day_limit });
  }
  if (!available) return failure(503, "CALLS_UNAVAILABLE", "Calls aren't available right now.");
  if (allowance.remaining <= 0) return failure(429, "CALLS_DAILY_LIMIT", "Today's calling time is used up.");
  if ((open.get(user) ?? 0) >= 2) return failure(429, "CALLS_BUSY", "There's already a call.");
  // Too little life left in this one for a call to be worth starting: the app tries again.
  if (Date.now() - born > LIFE_MS - 30_000) return failure(503, "CALLS_AGAIN", "Try again.");

  const { socket, response } = Deno.upgradeWebSocket(req);
  const over = carry(socket, user, allowance.remaining, await markOf(user));
  // @ts-ignore EdgeRuntime is the Supabase Edge Runtime's global: it keeps this alive while it's open.
  EdgeRuntime.waitUntil(over);
  return response;
});

/// One call, from its first word to its last. Resolves when both ends are closed.
function carry(app: WebSocket, user: string, remaining: number, mark: string): Promise<void> {
  return new Promise((resolve) => {
    let voice: WebSocket | null = null;
    let meter: Meter | null = null;
    let clock: ReturnType<typeof setInterval> | undefined;
    let isOver = false;
    const known = new Set<string>();
    open.set(user, (open.get(user) ?? 0) + 1);

    const end = async (code: number, reason: string) => {
      if (isOver) return;
      isOver = true;
      clearInterval(clock);
      clearTimeout(silence);
      clearTimeout(life);
      clearTimeout(almost);
      clearTimeout(sampling);
      try { voice?.close(1000); } catch { /* already closed */ }
      try { app.close(code, reason); } catch { /* already closed */ }
      const others = (open.get(user) ?? 1) - 1;
      if (others > 0) open.set(user, others); else open.delete(user);
      await meter?.close();
      resolve();
    };
    const say = (message: Record<string, unknown>) => { if (app.readyState === WebSocket.OPEN) app.send(JSON.stringify({ type: message.type, message })); };

    // One that says nothing isn't a call.
    const silence = setTimeout(() => end(ENDED.refused, "nothing said"), 15_000);
    const left = Math.max(LIFE_MS - (Date.now() - born), 1_000);
    const life = setTimeout(() => end(ENDED.long, "a call's time is over"), left);
    const ask = (text: string) => {
      if (voice?.readyState !== WebSocket.OPEN) return;
      voice.send(envelope({ type: "conversation.item.create", item: { type: "instruction", role: "developer", content: [{ type: "input_text", text }] } }));
      voice.send(envelope({ type: "response.create" }));
    };
    let hops = false;
    const almost = setTimeout(() => { if (!hops && (meter?.remaining ?? 0) > 40) ask(SHORT); }, Math.max(left - 16_000, 0));
    // A sample says its sentence and it's over.
    let sampling: ReturnType<typeof setTimeout> | undefined;

    app.onmessage = (event) => {
      if (typeof event.data !== "string") return;
      if (!voice) {
        const from = opening(event.data);
        if (!from) return void end(ENDED.refused, "it didn't start as a call");
        clearTimeout(silence);
        hops = from.hops || from.sample !== "";
        if (from.sample) sampling = setTimeout(() => end(1000, "the sample is over"), 15_000);
        voice = new WebSocket(VOICE_URL);
        voice.onopen = () => {
          voice!.send(handshake(key, from, mark));
          // From here on it's paid for.
          if (!meter && !isOver) {
            meter = new Meter(() => Date.now(), remaining, async (seconds) => {
              const { data, error } = await admin.rpc("call_add", { p_user: user, p_seconds: seconds, p_new: false });
              if (error) throw new Error(error.message);
              return Number(data);
            });
            if (!from.goesOn && !from.sample) admin.rpc("call_add", { p_user: user, p_seconds: 0, p_new: true }).then(() => {}, () => {});
            say({ type: "relay.life", seconds: Math.floor((LIFE_MS - (Date.now() - born)) / 1000) });
            say({ type: "relay.time", remaining });
            clock = setInterval(async () => {
              const what = await meter!.tick();
              if (isOver) return;
              say({ type: "relay.time", remaining: Math.max(meter!.remaining, 0) });
              if (what === "warn") ask(GOODBYE);
              if (what === "end") end(ENDED.limit, "the day's time is over");
            }, 5_000);
          }
        };
        voice.onmessage = (heard) => {
          if (typeof heard.data !== "string") return console.error("voice sent something that isn't words");
          const what = kind(heard.data);
          // What came, never what was said, while the beta is being tried.
          if (what && !known.has(what)) {
            known.add(what);
            console.log("voice says", what);
          }
          if (what === "error") console.error("voice", heard.data.slice(0, 500));
          if (app.readyState === WebSocket.OPEN && passes(heard.data)) app.send(heard.data);
          if (from.sample && what === "session.created") for (const words of toSay(from.sample)) voice!.send(words);
          if (from.sample && (what === "response.done" || what === "error")) end(1000, "the sample is over");
        };
        voice.onerror = () => console.error("voice socket failed");
        voice.onclose = (closed) => {
          if (!isOver && closed.code !== 1000) console.error("voice closed", closed.code, closed.reason);
          end(closed.code === 1000 ? 1000 : ENDED.service, "the voice closed");
        };
        return;
      }
      if (voice.readyState !== WebSocket.OPEN) return;
      const sent = fromApp(event.data);
      if (sent) voice.send(sent);
    };
    app.onclose = () => { end(1000, "hung up"); };
    app.onerror = () => { end(1000, "lost"); };
  });
}
