import assert from "node:assert/strict";
import { test } from "node:test";
import { documentBlocks, officeTools, paperMarkdown, presentationBlocks } from "./office.ts";

const read = (base64: string) => (base64 ? JSON.parse(Buffer.from(base64, "base64").toString("utf8")) : {});

test("a document is its paper and then its words", () => {
  const blocks = documentBlocks({ title: "Carta", heading: "Informe", subtitle: "2026", look: "classic", header: "Jotfolk", cover: true, accent: "#123456", content: "[toc]\n[page]\n# Uno\nTexto **fuerte**\n{right} **Madrid**, hoy\n{center} ## Anexo\n---\n$$x^2$$" });
  assert.deepEqual(blocks.map((b) => b.type), ["paper", "paragraph", "paragraph", "tableOfContents", "heading1", "paragraph", "paragraph", "heading2", "divider", "equation"]);
  assert.deepEqual(read(blocks[0].payload).paper, { size: "a4", look: "classic", number: "footerCenter", accent: 0x123456, header: "Jotfolk", cover: true });
  assert.deepEqual([read(blocks[1].payload).para, read(blocks[2].payload).para], [{ role: "title" }, { role: "subtitle" }]);
  assert.deepEqual(read(blocks[4].payload).para, { break: true });
  assert.equal(blocks[6].text, "Madrid, hoy");
  assert.deepEqual(read(blocks[6].payload).para, { align: "right" });
  assert.deepEqual(read(blocks[6].rich).runs, [{ l: 0, n: 6, m: 1 }]);
  assert.deepEqual([blocks[7].text, read(blocks[7].payload).para], ["Anexo", { align: "center" }]);
  assert.throws(() => documentBlocks({ look: "gothic", content: "x" }), /look must be one of/);
});

test("code keeps its marks, and a table starts a sheet with an empty line", () => {
  const blocks = paperMarkdown("```\n{center} no\n# ni esto\n```\n[page]\n| a |\n|---|\n| b |");
  assert.deepEqual(blocks.map((b) => b.type), ["code", "paragraph", "table"]);
  assert.equal(blocks[0].text, "{center} no\n# ni esto");
  assert.deepEqual(read(blocks[1].payload).para, { break: true });
});

test("a presentation is a block for each slide, as the app keeps them", () => {
  const { blocks, mend } = presentationBlocks({ theme: "night", slides: [
    { layout: "title", title: "El corazón", subtitle: "Cómo late" },
    { layout: "content", title: "Late solo", text: "- Nodo **sinusal**\n  - Marca\n1. Uno", notes: "Despacio", one_by_one: true },
    { chart: { kind: "line", labels: ["a", "b"], series: [{ name: "x", values: [1, "2,5"] }] }, title: "Sube" },
    { layout: "table", title: "Datos", table: "| A | B |\n|---|---|\n| 1 | 2 |" },
    { layout: "pictureRight", title: "Foto", text: "- Una" },
  ] });
  assert.deepEqual(blocks.map((b) => b.type), ["deck", "slide", "slide", "slide", "slide", "slide"]);
  assert.equal(read(blocks[0].payload).deck.theme, "night");
  const second = read(blocks[2].payload).slide, body = second.items[1];
  assert.deepEqual(body.p, [{ t: "Nodo sinusal", r: { runs: [{ l: 5, n: 7, m: 1 }] }, m: "bullet" }, { t: "Marca", l: 1, m: "bullet" }, { t: "Uno", m: "number" }]);
  assert.deepEqual([body.step, body.lines, body.role, second.notes], [1, true, "body", "Despacio"]);
  assert.ok(blocks[2].text.includes("Nodo sinusal") && blocks[2].text.endsWith("Despacio"));
  const chart = read(blocks[3].payload).slide;
  assert.deepEqual([chart.layout, chart.items[1].chart.series[0].values], ["chart", [1, 2.5]]);
  assert.deepEqual(read(blocks[4].payload).slide.items[1].table.rows, [["A", "B"], ["1", "2"]]);
  assert.match(mend.join(), /Slide 5 waits for a picture/);
});

test("a slide that can't be is said, not half made", () => {
  assert.throws(() => presentationBlocks({ slides: [] }), /in order/);
  assert.throws(() => presentationBlocks({ slides: [{ layout: "quote", left: "x" }] }), /Slide 1: the layout quote has no place for left/);
  assert.throws(() => presentationBlocks({ slides: [{ layout: "chart", chart: { kind: "line", labels: ["a", "b"], series: [{ name: "x", values: [1] }] } }] }), /one number per label/);
  assert.throws(() => presentationBlocks({ theme: "neon", slides: [{ title: "x" }] }), /theme must be one of/);
});

test("its tools are the app's own, pictures and all", () => {
  const tools = officeTools();
  assert.deepEqual(tools.map((t) => t.name), ["write_document", "write_presentation"]);
  assert.ok("image" in tools[1].parameters.properties.slides.items.properties);
});

const PICTURE = `11111111-1111-4111-8111-111111111111/${"a".repeat(64)}`;

test("a slide keeps its picture, in the layout that has room for it", () => {
  const { blocks, mend } = presentationBlocks({ slides: [
    { layout: "title", title: "Mar", subtitle: "Un viaje", image: PICTURE },
    { layout: "content", title: "Olas", text: "- Una", image: PICTURE },
    { title: "Sola", image: PICTURE },
    { layout: "quote", quote: "Agua", author: "Nadie", image: PICTURE },
    { layout: "pictureFull", title: "Sin nada" },
  ] });
  const slides = blocks.slice(1).map((one) => read(one.payload).slide);
  const pictures = slides.map((slide) => slide.items.find((item: any) => item.role === "picture")?.picture ?? null);
  assert.deepEqual(slides.map((slide) => slide.layout), ["pictureRight", "pictureRight", "pictureFull", "quote", "pictureFull", "pictureFull"]);
  assert.deepEqual(pictures, [PICTURE, PICTURE, PICTURE, null, PICTURE, null]);
  assert.equal(slides[0].items.find((item: any) => item.role === "body").p[0].t, "Un viaje");
  assert.deepEqual(mend, ["Slide 5 waits for a picture: say in draw what it shows."]);
});

test("a document's pictures are among its words", () => {
  const blocks = documentBlocks({ content: `# Mar\n![Olas al sol](${PICTURE})\nTexto\n![Otra](draw: nunca hecha)` });
  assert.deepEqual(blocks.map((b) => b.type), ["paper", "heading1", "image", "paragraph"]);
  assert.deepEqual([blocks[2].text, read(blocks[2].payload)], ["Olas al sol", { file: PICTURE }]);
});
