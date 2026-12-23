// node --test supabase/functions/_shared/photos.test.ts

import { test } from "node:test";
import assert from "node:assert/strict";
import { claudeImage, dataURL, placeOf, withPhotos, withWords } from "./photos.ts";
import { prepare } from "../jot/compatible.ts";
import { conversation } from "../jot/claude.ts";
import { take } from "../agents/claude.ts";

const A = "a".repeat(64), B = "b".repeat(64);
const image = (url: string) => ({ type: "image_url", image_url: { url } });

test("a photo is only ever of the person's own folder", () => {
  assert.equal(placeOf("ABC", A), `abc/${A}`);
  for (const bad of ["../x/" + A, A + "/..", "A".repeat(64), "", null, 7]) assert.equal(placeOf("abc", bad), null);
});

test("photos are put in their place, and any other address is dropped", async () => {
  const asked: string[] = [];
  const load = async (hash: string) => { asked.push(hash); return hash === A ? "data:image/jpeg;base64,AA" : null; };
  const said = await withPhotos([
    { role: "system", content: "x" },
    { role: "user", content: [image("jotfolk-file:" + A), image("https://evil.example/x.png"), image("jotfolk-file:../" + B)] },
    { role: "user", content: [{ type: "text", text: "Mira" }, image("jotfolk-file:" + A), image("jotfolk-file:" + B)] },
  ], load);
  // Each is fetched once.
  assert.deepEqual(asked, [A, B]);
  assert.equal(said[0].content, "x");
  // One by itself goes by itself: nothing is said for the person.
  assert.deepEqual(said[1].content[0], image("data:image/jpeg;base64,AA"));
  assert.ok(!JSON.stringify(said).includes("evil"));
  assert.equal(said[2].content[0].text, "Mira");
  assert.match(said[2].content[2].text, /can't be seen/);
});

test("words are only added when the service asked again for them", () => {
  const messages = [{ role: "user", content: [image("data:image/jpeg;base64,AA")] }], picked: any = { service: "meta", model: "muse" };
  assert.deepEqual((prepare({ messages }, picked, "") as any).messages, messages);
  assert.equal((prepare({ messages }, picked, "", false) as any).messages[0].content.length, 2);
  assert.equal(withWords([{ role: "user", content: "Hola" }])[0].content, "Hola");
});

test("Claude gets them as its own", () => {
  assert.deepEqual(claudeImage("data:image/png;base64,QQ=="), { type: "image", source: { type: "base64", media_type: "image/png", data: "QQ==" } });
  assert.equal(claudeImage("http://x"), null);
  const turns = conversation([{ role: "user", content: [{ type: "text", text: "Mira" }, image("data:image/jpeg;base64,AA")] }]) as any;
  assert.deepEqual(turns[0].content.map((block: any) => block.type), ["image", "text"]);
  const talk: any = { messages: [] };
  take(talk, [{ role: "user", content: [{ type: "input_image", image_url: "https://x.example/a" }] }]);
  assert.deepEqual(talk.messages[0].content, [{ type: "image", source: { type: "url", url: "https://x.example/a" } }]);
});

test("a photo is told by its bytes", () => {
  assert.match(dataURL(new Uint8Array([0xff, 0xd8, 1, 2]))!, /^data:image\/jpeg;base64,/);
  assert.equal(dataURL(new TextEncoder().encode("<svg>")), null);
});
