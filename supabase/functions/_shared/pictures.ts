// Pictures, for Jot and for the agents: with Meta's Muse Image, or with OpenAI's where Meta's key
// isn't. The keys are the platform's.
// https://dev.meta.ai/docs/muse-image

import { BASES } from "./models.ts";

export type Shape = "square" | "portrait" | "landscape";
export type Picture = { base64: string; type: string; model: string; prompt: string };
export type Keys = { meta: string; openai: string };

/// What a picture counts towards the day's allowance, in tokens: what its cent would buy of the
/// everyday model's answers.
export const PICTURE_TOKENS = 25_000;
export const PROMPT_LENGTH = 4_000;

const SIZES: Record<Shape, string> = { square: "1024x1024", portrait: "1024x1536", landscape: "1536x1024" };

/// The picture wasn't made. `refused`: for what it asked for, and not for a fault of ours.
export class PictureError extends Error {
  refused: boolean;
  status: number;
  constructor(message: string, status: number, refused = false) {
    super(message);
    this.status = status;
    this.refused = refused;
  }
}

export const canDraw = (keys: Keys) => keys.meta !== "" || keys.openai !== "";
export const shapeOf = (value: unknown): Shape => value === "portrait" || value === "landscape" ? value : "square";

/// - Parameter person: who asks, for Meta to tell one's abuse from everyone's: never who they are,
///   only a mark that's always the same (see `markOf`).
export async function draw(prompt: string, shape: Shape, keys: Keys, person?: string, ask: typeof fetch = fetch): Promise<Picture> {
  const isMeta = keys.meta !== "";
  if (!canDraw(keys)) throw new PictureError("Pictures aren't set up on the server yet.", 503);
  const said = prompt.trim().slice(0, PROMPT_LENGTH);
  if (!said) throw new PictureError("The picture needs a description.", 400);
  const body = isMeta
    ? { model: "muse-image-2.0", prompt: said, size: SIZES[shape], n: 1, output_format: "jpeg", ...(person ? { safety_identifier: person } : {}) }
    : { model: "gpt-image-1", prompt: said, size: SIZES[shape], n: 1, quality: "medium", output_format: "jpeg" };
  const response = await ask(`${isMeta ? BASES.meta : BASES.openai}/images/generations`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${isMeta ? keys.meta : keys.openai}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(120_000),
  });
  const json: any = await response.json().catch(() => null);
  if (!response.ok) {
    const code = String(json?.error?.code ?? ""), message = String(json?.error?.message ?? response.status);
    throw new PictureError(message, response.status, response.status === 400 && /policy|safety|moderation/i.test(`${code} ${message}`));
  }
  const base64 = json?.data?.[0]?.b64_json;
  if (typeof base64 !== "string" || !base64) throw new PictureError("The service answered without a picture.", 502);
  return { base64, type: "image/jpeg", model: String(body.model), prompt: json.data[0].revised_prompt ?? said };
}

/// A mark for a person that says nothing of them.
export async function markOf(userId: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`jotfolk:${userId.toLowerCase()}`)));
  return [...digest].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}
