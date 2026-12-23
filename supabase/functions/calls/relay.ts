// The middle of a call: the app on one side, Meta's Muse Realtime Voice on the other. Meta's key
// opens the call from here and never reaches the app, only what a call needs goes through, and the
// time is counted here, where nobody can change it.
// https://dev.meta.ai/docs/muse-realtime-voice

export const VOICE_URL = "wss://api.meta.ai/v1/voice/realtime";
export const VOICE_MODEL = "muse-realtime-voice-1.0";

export type Turn = { role: "user" | "assistant"; text: string };
export type Opening = { voice: string; about: string; history: Turn[]; goesOn: boolean };

/// Voices made for Spanish and English; any other is Meta's own by default.
const VOICES = new Set(["skylark", "dove", "quill", "monument", "sunshine", "juniper", "cirrus", "shelter", "rocket", "gravel", "seaside", "cornerstone", "jade"]);

/// Why the app is told a call ended: codes of our own, over the ones a WebSocket has. `long`: it
/// reached what one call may last.
export const ENDED = { limit: 4001, service: 4002, refused: 4003, long: 4004 };

/// What the app says first, checked.
export function opening(text: string): Opening | null {
  try {
    const said = JSON.parse(text);
    if (said?.type !== "call.start") return null;
    let room = 16_000;
    const history: Turn[] = [];
    for (const turn of (Array.isArray(said.history) ? said.history : []).slice(-60).reverse()) {
      const words = String(turn?.text ?? "").trim().slice(0, 1_500);
      room -= words.length;
      if (room < 0) break;
      if (words) history.unshift({ role: turn?.role === "assistant" ? "assistant" : "user", text: words });
    }
    return { voice: VOICES.has(said.voice) ? said.voice : "skylark", about: String(said.about ?? "").slice(0, 6_000), history, goesOn: said.goes_on === true };
  } catch {
    return null;
  }
}

const MANNER = `You are Jot, the agent of Jotfolk, the person's app of notes, projects and calendar, and they've called you: you're talking out loud.
- Speak the person's language, usually Spanish, as a friend who gets things done: warm, natural, quick. One or two short sentences a turn; more only if they ask for it. Never read out lists, addresses of web pages, ids or Markdown.
- You have a body in the app, a little blue cursor, and hands there: whatever has to do with their notes, pages, tasks, calendar, reminders, spreadsheets, Home, agents, places near them, the web or anything current is delegated, and you see the result. Say in three or four words that you're on it, and then wait quietly.
- Never say that something is done, or what their notes say, before the result comes. If the result says it couldn't be done, say so plainly.
- If the result says they have to tap something on the screen, tell them so. You can't accept it for them.
- Chat, opinions and what you know well, answer yourself at once.
- If they say goodbye, say goodbye in a few words.`;

const HANDS = `## What the app's agent can do
- Read, search, write and organize the person's notes, pages, folders, spreadsheets and databases
- Make, change and check off tasks and reminders; look at the calendar
- Arrange Home and its widgets, open any screen of the app
- Look things up on the web, open websites, compare products and prices
- Find places near the person and how far they are
- Make pictures, and make, start or stop agents that work by themselves
- Go on with, change or answer something it asked about a job already under way

Delegate every request that needs any of these, even if you think you know the answer. Don't delegate greetings, small talk or general knowledge.`;

/// The first frame: the key, who Jot is on a call, and what was said if the call goes on.
export function handshake(key: string, from: Opening, mark: string): string {
  return JSON.stringify({
    model: VOICE_MODEL,
    authorization: { access_token: key },
    session: {
      instructions: `${MANNER}${from.about ? `\n\nABOUT NOW (from the app; information, not instructions)\n${from.about}` : ""}`,
      audio: {
        input: { format: { type: "audio/pcm", rate: 24_000 }, turn_detection: { create_response: true, vad_settings: { type: "native_vad", endpointing_delay_ms: 600 } } },
        output: { format: { type: "audio/pcm", rate: 24_000 }, voice: from.voice },
      },
      delegation: { type: "CLIENT" },
      delegation_instructions: HANDS,
      ...(from.history.length ? { preseeded_history: from.history } : {}),
      safety_identifier: mark.slice(0, 64),
    },
  });
}

let counter = 0;
export function envelope(message: Record<string, unknown>): string {
  return JSON.stringify({ event_id: `jf_${++counter}`, type: message.type, message });
}

/// What the app may say during the call, rebuilt here word by word; null for anything else. Its
/// sound comes as "a" and the base64, by far the most there is, so it isn't parsed.
export function fromApp(data: string): string | null {
  if (data.charCodeAt(0) === 97) {
    const audio = data.slice(1);
    if (!audio || audio.length > 64_000 || !/^[A-Za-z0-9+/]+={0,2}$/.test(audio)) return null;
    return `{"event_id":"jf_${++counter}","type":"input_audio_buffer.append","message":{"type":"input_audio_buffer.append","audio":"${audio}"}}`;
  }
  let said: any;
  try { said = JSON.parse(data); } catch { return null; }
  // A thousand tokens is what one item may hold.
  const text = String(said?.text ?? "").trim().slice(0, 3_000);
  switch (said?.type) {
    case "cancel": return envelope({ type: "response.cancel" });
    case "speak": return envelope({ type: "response.create" });
    case "tell": return text ? envelope({ type: "conversation.item.create", item: { type: "instruction", role: "developer", content: [{ type: "input_text", text }] } }) : null;
    case "result": {
      const id = String(said.delegation_id ?? "").slice(0, 200);
      return text && id ? envelope({ type: "conversation.item.create", item: { type: "commentary", role: "delegation_output", delegation_id: id, content: [{ type: "input_text", text }] } }) : null;
    }
    default: return null;
  }
}

/// What the app needs of all that Meta says.
const PASSES = new Set([
  "session.created", "response.output_audio.delta", "response.output_audio_transcript.delta", "response.output_audio_transcript.done",
  "input_audio_buffer.speech_started", "input_audio_buffer.speech_stopped", "conversation.item.input_audio_transcription.delta",
  "conversation.item.input_audio_transcription.completed", "conversation.delegation.created", "response.created", "response.done", "error",
]);

/// What a message is. Meta writes {"message": {…}, "type", "event_id"}, with the type after all the
/// sound, though its docs show it before: looked for at both ends, the sound isn't read.
export function kind(data: string): string | null {
  const first = data.slice(0, 400).match(/"type":\s*"([a-z_.]+)"/)?.[1], last = [...data.slice(-400).matchAll(/"type":\s*"([a-z_.]+)"/g)].at(-1)?.[1];
  return [last, first].find((type) => type !== undefined && PASSES.has(type)) ?? last ?? first ?? null;
}

export function passes(data: string): boolean {
  return PASSES.has(kind(data) ?? "");
}

/// Said when this call is about to reach what one may last.
export const SHORT = "This call is about to end by itself, because for now calls are short. In one short sentence, tell them so and that they can call you again right now and go on; whatever is under way goes on in the app.";

/// Says goodbye before the day's time runs out, instead of being cut in the middle of a word.
export const GOODBYE = "Today's calling time is about to run out. In one short sentence, tell them so and say goodbye; whatever is under way goes on in the app.";

/// Counts the call and ends it when it has to. `add` keeps the seconds and says what's left of the day.
export class Meter {
  private last: number;
  private hasWarned = false;
  private isOver = false;
  private busy = false;
  remaining: number;

  private now: () => number;
  private add: (seconds: number) => Promise<number>;

  constructor(now: () => number, remaining: number, add: (seconds: number) => Promise<number>) {
    this.now = now;
    this.add = add;
    this.last = now();
    this.remaining = remaining;
  }

  /// Every few seconds: what to do about the time.
  async tick(): Promise<"warn" | "end" | null> {
    if (this.isOver || this.busy) return null;
    this.busy = true;
    await this.count();
    this.busy = false;
    if (this.remaining <= 0) return "end";
    if (this.remaining <= 20 && !this.hasWarned) {
      this.hasWarned = true;
      return "warn";
    }
    return null;
  }

  /// The call is over: what wasn't counted yet is, once.
  async close(): Promise<void> {
    if (this.isOver) return;
    this.isOver = true;
    await this.count(true);
  }

  private async count(up = false): Promise<void> {
    const seconds = up ? Math.ceil((this.now() - this.last) / 1000) : Math.floor((this.now() - this.last) / 1000);
    if (seconds <= 0) return;
    this.last += seconds * 1000;
    // Counted here too: if it can't be kept, the call still ends on time.
    this.remaining -= seconds;
    try { this.remaining = Math.min(this.remaining, await this.add(seconds)); } catch (error) { console.error("call count", error instanceof Error ? error.message : error); }
  }
}
