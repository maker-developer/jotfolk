// The photos the person sends to Jot and their agents, for the AI to look at. They're in the person's
// own private files, by their SHA-256; a message only carries that, and they're put in their place here.
// https://dev.meta.ai/docs/media-understanding

/// How the app names a photo in a message (JotfolkCore's ChatCompletions).
export const PHOTO = "jotfolk-file:";
const HASH = /^[0-9a-f]{64}$/;
/// The most one request carries.
const MOST = 16;
const GONE = "(A photo that can't be seen any more.)";

/// The address of a photo in the person's own folder, and no other's; null for anything that isn't one.
export function placeOf(user: string, hash: unknown): string | null {
  return typeof hash === "string" && HASH.test(hash) ? `${user.toLowerCase()}/${hash}` : null;
}

/// A conversation of the app's with its photos in it. `load` answers one as a data URL, or null.
export async function withPhotos(messages: any[], load: (hash: string) => Promise<string | null>): Promise<any[]> {
  const wanted = messages.flatMap((message) => message?.role === "user" && Array.isArray(message.content) ? message.content : [])
    .map((part: any) => String(part?.image_url?.url ?? "")).filter((url: string) => url.startsWith(PHOTO)).map((url: string) => url.slice(PHOTO.length));
  const hashes = [...new Set(wanted)].slice(-MOST);
  const photos = new Map(await Promise.all(hashes.map(async (hash) => [hash, HASH.test(hash) ? await load(hash).catch(() => null) : null] as const)));
  return messages.map((message) => {
    if (!Array.isArray(message?.content)) return message;
    // Only words, and photos of the person's own: no other address is ever looked up for a message.
    const content = message.role === "user" ? message.content.flatMap((part: any) => {
      if (part?.type === "text") return [{ type: "text", text: String(part.text ?? "") }];
      const url = String(part?.image_url?.url ?? "");
      if (part?.type !== "image_url" || !url.startsWith(PHOTO)) return [];
      const photo = photos.get(url.slice(PHOTO.length));
      return [photo ? { type: "image_url", image_url: { url: photo } } : { type: "text", text: GONE }];
    }) : [];
    return { ...message, content };
  });
}

/// For a service that wants words with every photo: a message without any says it has none.
export function withWords(messages: any[]): any[] {
  return messages.map((message) => Array.isArray(message?.content) && !message.content.some((part: any) => part?.type === "text")
    ? { ...message, content: [{ type: "text", text: "(No words with this.)" }, ...message.content] } : message);
}

/// The bytes of a photo as a data URL, by what they really are.
export function dataURL(bytes: Uint8Array): string | null {
  const type = bytes[0] === 0xff && bytes[1] === 0xd8 ? "image/jpeg" : bytes[0] === 0x89 && bytes[1] === 0x50 ? "image/png" : null;
  if (!type || bytes.length > 6_000_000) return null;
  let text = "";
  for (let at = 0; at < bytes.length; at += 0x8000) text += String.fromCharCode(...bytes.subarray(at, at + 0x8000));
  return `data:${type};base64,${btoa(text)}`;
}

/// A data URL or an address as Claude takes a picture.
export function claudeImage(url: string): Record<string, unknown> | null {
  const data = url.match(/^data:(image\/[a-z]+);base64,(.+)$/s);
  if (data) return { type: "image", source: { type: "base64", media_type: data[1], data: data[2] } };
  return url.startsWith("https://") ? { type: "image", source: { type: "url", url } } : null;
}
