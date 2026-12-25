import assert from "node:assert/strict";
import { test } from "node:test";
import { drawn, fileOf, MOST_DRAWN, pieces, withPictures } from "./drawings.ts";
// @ts-ignore: plain JavaScript, shared with the MCP server.
import { markdownBlocks } from "./markdownBlocks.js";
import { runTool, type Store } from "./tools.ts";
import type { Agent, Run } from "./prompt.ts";

const OWNER = "11111111-1111-4111-8111-111111111111", OTHER = "22222222-2222-4222-8222-222222222222";
const kept = (n: number) => `${OWNER}/${String(n).repeat(64)}`;

/// A pretend painter: what it was asked for, and how many it had at hand at once.
function painter(fails: RegExp = /never/) {
  const asked: string[] = [];
  let now = 0, most = 0;
  return {
    asked, get most() { return most; },
    async draw(owner: string, prompt: string, shape: string) {
      asked.push(`${shape} ${prompt}`);
      const mine = asked.length;
      most = Math.max(most, ++now);
      await new Promise((done) => setTimeout(done, 5));
      now -= 1;
      if (fails.test(prompt)) throw new Error("The service won't draw that.");
      return { file: `${owner}/${String(mine % 10).repeat(64)}`, prompt };
    },
  };
}

test("pictures are found among the words, and code is left as it is", () => {
  assert.deepEqual(pieces("Hola ![mar](draw: the sea (at dusk), calm) y más\n```\n![no](draw: x)\n```\n- ![b](a/b)"), [
    { words: "Hola " }, { picture: { words: "mar", source: "draw: the sea (at dusk), calm" } }, { words: " y más\n```\n![no](draw: x)\n```" }, { picture: { words: "b", source: "a/b" } },
  ]);
  assert.deepEqual(withPictures(`Uno\n![Mar](${kept(1)})\n- Dos`, markdownBlocks as any).map((b) => [b.type, b.text]), [["paragraph", "Uno"], ["image", "Mar"], ["bulleted", "Dos"]]);
});

test("each picture a call asks for is drawn once, several at a time, and its place says which file it is", async () => {
  const hand = painter();
  const { args, told } = await drawn({ title: "Mar", slides: [
    { title: "Uno", text: "- a", draw: "waves" }, { title: "Dos", draw: "boats" }, { title: "Tres", text: "![faro](draw: a lighthouse)" },
    { title: "Cuatro", draw: "boats" }, { title: "Cinco", image: kept(9) }, { title: "Seis" },
  ] }, OWNER, hand.draw);
  assert.deepEqual(hand.asked, ["portrait waves", "landscape boats", "landscape a lighthouse"]);
  assert.ok(hand.most > 1);
  const slides = args.slides as any[];
  assert.deepEqual(slides.map((slide) => slide.image), [kept(1), kept(2), kept(3), kept(2), kept(9), undefined]);
  assert.ok(slides.every((slide) => !("draw" in slide)) && slides[2].text === "");
  assert.deepEqual(told!.made!.map((one) => one.image), [kept(1), kept(2), kept(3)]);
  assert.equal(told!.missing, undefined);
});

test("what can't be had is said, and the rest goes on", async () => {
  const hand = painter(/forbidden/);
  const { args, told } = await drawn({ content: `![a](draw: forbidden)\nTexto\n![b](${OTHER}/${"1".repeat(64)})\n![c](https://x.y/z.png)\n![d](draw: a cat)` }, OWNER, hand.draw);
  assert.equal(args.content, `\nTexto\n\n\n![d](${kept(2)})`);
  assert.equal(told!.made!.length, 1);
  assert.match(told!.missing!.join("\n"), /forbidden”: The service won't[\s\S]*22222222[\s\S]*no such picture[\s\S]*x\.y/);
  assert.equal(fileOf(`${OTHER}/${"1".repeat(64)}`, OWNER), null);
});

test("a call draws so many and no more, and begins none without time for it", async () => {
  const many = { slides: Array.from({ length: MOST_DRAWN + 2 }, (_, i) => ({ title: `${i}`, draw: `number ${i}` })) };
  const hand = painter();
  assert.match((await drawn(many, OWNER, hand.draw)).told!.missing!.join(), /ask for the other 2/);
  assert.equal(hand.asked.length, MOST_DRAWN);
  const late = painter();
  let clock = 0;
  const { told } = await drawn(many, OWNER, late.draw, () => (clock += 20_000));
  assert.ok(late.asked.length < MOST_DRAWN && /no time left/.test(told!.missing!.join()));
  assert.match((await drawn({ slides: [{ draw: "x" }] }, OWNER, undefined)).told!.missing!.join(), /can't be made here/);
  assert.equal((await drawn({ content: "Nada" }, OWNER, hand.draw)).told, null);
});

test("an agent alone at night makes a presentation, a document and a page with its own pictures", async () => {
  const hand = painter(), made: any[] = [];
  const store = {
    makeImage: hand.draw, recordUser: async () => OWNER, addChange: async () => {}, pageTitle: async () => "", blockPage: async () => null, saveMemory: async () => {},
    rpc: async (name: string, args: any) => name === "page_create_as" ? (made.push(args), { id: "44444444-4444-4444-8444-444444444444", title: args.p_title, blocks: [] })
      : name === "page_append_as" ? (made.push(args), { title: "Mar", blocks: args.p_blocks.map(() => "b") }) : [],
  } as unknown as Store;
  const agent = { id: "a", owner_id: OWNER, name: "A", instructions: "", schedule: null, can_write: true, write_root: null, web: true, time_zone: "UTC", memory: [] } as Agent;
  const run = { id: "r", agent_id: "a", owner_id: OWNER, trigger: "schedule", request: "", status: "running", state: {}, steps: 0, input_tokens: 0, output_tokens: 0 } as Run;
  const files = (blocks: any[]) => blocks.map((b) => { const p = b.payload ? JSON.parse(atob(b.payload)) : {}; return p.file ?? p.slide?.items.find((i: any) => i.role === "picture")?.picture ?? null; });

  const deck = await runTool("write_presentation", { title: "Mar", slides: [{ title: "Olas", text: "- a", draw: "waves" }] }, agent, run, store);
  assert.deepEqual((deck.result as any).pictures.made, [{ image: kept(1), shows: "waves" }]);
  assert.deepEqual(files(made[0].p_blocks), [null, kept(1)]);
  await runTool("write_document", { title: "Carta", content: "Hola\n![Mar](draw: sea)" }, agent, run, store);
  assert.deepEqual(files(made[1].p_blocks), [null, null, kept(2)]);
  await runTool("create_page", { title: "Notas", content: "![Mar](draw: sky)\nHola" }, agent, run, store);
  assert.deepEqual(files(made[2].p_blocks), [kept(3), null]);
  await runTool("append_to_page", { page: "44444444-4444-4444-8444-444444444444", content: "![Mar](draw: sand)" }, agent, run, store);
  assert.deepEqual(files(made[3].p_blocks), [kept(4)]);
  // What's wrong with it is said before any picture is paid for.
  const bad = await runTool("write_presentation", { title: "Mal", slides: [{ layout: "neon", draw: "x" }] }, agent, run, store);
  assert.ok(!bad.result.ok && hand.asked.length === 4);
});
