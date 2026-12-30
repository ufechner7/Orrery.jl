// Moving wires by hand, with a real mouse. Started by run.jl.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const load = name => { try { return require(name); } catch { return null; } };
const { chromium } = load("playwright-core") ?? require("playwright");
const [url, file] = process.argv.slice(2);
const executablePath = process.env.BROWSER_PATH;
const browser = await chromium.launch(executablePath ? { executablePath } : process.env.CI ? { channel: "chrome" } : {});
const page = await browser.newPage({ viewport: { width: 1400, height: 900 } });
const errors = [];
page.on("pageerror", error => errors.push(error.message));
await page.goto(url);
await page.waitForSelector("path.wire");
await page.waitForTimeout(500);

const wires = () => page.evaluate(async () => (await import("./model.js")).app.doc.connections.map(c => ({ ...c })));
const wire = async to => (await wires()).find(c => c.to === to);
// The points of the wire into an input, as drawn. Wires are drawn in groups, one for each output.
const points = to => page.evaluate(async to => {
  const { app } = await import("./model.js");
  const groups = new Map();
  for (const c of app.doc.connections) groups.set(c.from, [...(groups.get(c.from) ?? []), c]);
  const k = [...groups.values()].flat().findIndex(c => c.to === to);
  const d = document.querySelectorAll("path.wire")[k].getAttribute("d");
  return d.slice(1).split("L").map(p => { const [x, y] = p.split(" ").map(Number); return { x, y }; });
}, to);
const onScreen = p => page.evaluate(({ x, y }) => {
  const q = new DOMPoint(x, y).matrixTransform(document.querySelector("#canvas > g").getScreenCTM());
  return { x: q.x, y: q.y };
}, p);
const middle = (list, k) => ({ x: (list[k].x + list[k + 1].x) / 2, y: (list[k].y + list[k + 1].y) / 2 });
async function drag(from, dx, dy, { drop = true } = {}) {
  const a = await onScreen(from), b = await onScreen({ x: from.x + dx, y: from.y + dy });
  await page.mouse.move(a.x, a.y);
  await page.mouse.down();
  await page.mouse.move((a.x + b.x) / 2, (a.y + b.y) / 2);
  await page.mouse.move(b.x, b.y);
  if (drop) await page.mouse.up();
}
const rightAngled = list => list.slice(1).every((q, k) => (q.x === list[k].x) !== (q.y === list[k].y));
const place = name => page.evaluate(async name => ({ ...(await import("./model.js")).place(name) }), name);
const grab = async name => { const at = await place(name); return { x: at.x + 15, y: at.y + 15 }; };
const select = names => page.evaluate(async names => { const { app } = await import("./model.js"); app.selection = new Set(names); app.wire = null; app.onChange(); }, names);

async function check(name, action) {
  await action();
  assert.deepEqual(errors, [], name);
  console.log("  ✓ " + name);
}

await check("a click selects a wire and leaves its path alone", async () => {
  const at = await onScreen(middle(await points("e.in1"), 1));
  await page.mouse.click(at.x, at.y);
  assert.equal((await wire("e.in1")).bends, undefined);
  assert.equal(await page.locator("path.wire-halo").count(), 1);
  await page.waitForTimeout(500);
});

let before, moved;
await check("a piece that goes up is dragged sideways", async () => {
  before = await points("e.in1");
  assert.equal(before.length, 4, JSON.stringify(before));
  await drag(middle(before, 1), 25, 0);
  moved = await points("e.in1");
  assert.equal(moved.length, 4);
  assert.equal(moved[1].x, Math.round((before[1].x + 25) / 5) * 5);
  assert.deepEqual([moved[0], moved[3]], [before[0], before[3]]);
  assert.deepEqual((await wire("e.in1")).bends, [moved[1].x]);
});

await check("dragging it out and back changes nothing", async () => {
  await drag(middle(moved, 1), 40, 0, { drop: false });
  const at = await onScreen(middle(moved, 1));
  await page.mouse.move(at.x, at.y);
  await page.mouse.up();
  assert.deepEqual(await points("e.in1"), moved);
});

await check("undo and redo", async () => {
  await page.keyboard.press("Control+z");
  assert.deepEqual(await points("e.in1"), before);
  await page.keyboard.press("Control+y");
  assert.deepEqual(await points("e.in1"), moved);
});

await check("Escape cancels a drag", async () => {
  await drag(middle(moved, 1), -20, 0, { drop: false });
  assert.notDeepEqual(await points("e.in1"), moved);
  await page.keyboard.press("Escape");
  await page.mouse.up();
  assert.deepEqual(await points("e.in1"), moved);
});

await check("the wire stretches when a block moves, and stays put otherwise", async () => {
  await drag(await grab("u"), 0, -40);
  const now = await points("e.in1");
  assert.equal(now[0].y, moved[0].y - 40);
  assert.equal(now[1].x, moved[1].x);
  assert.deepEqual(now[3], moved[3]);
  await page.keyboard.press("Control+z");
  assert.deepEqual(await points("e.in1"), moved);
});

await check("a block moved past the bend gets a path of its own, and the old one when it is back", async () => {
  await drag(await grab("u"), 100, 0);
  const now = await points("e.in1");
  assert.ok(rightAngled(now) && now[1].x > now[0].x, JSON.stringify(now));
  assert.deepEqual((await wire("e.in1")).bends, [moved[1].x]);
  await drag(await grab("u"), -100, 0);
  assert.deepEqual(await points("e.in1"), moved);
});

await check("the path moves along when both blocks do", async () => {
  await select(["u", "e"]);
  await drag(await grab("u"), 30, 20);
  assert.deepEqual(await points("e.in1"), moved.map(p => ({ x: p.x + 30, y: p.y + 20 })));
  await page.keyboard.press("ArrowLeft");
  assert.deepEqual(await points("e.in1"), moved.map(p => ({ x: p.x + 20, y: p.y + 20 })));
  await page.keyboard.press("Control+z");
  await page.keyboard.press("Control+z");
  assert.deepEqual(await points("e.in1"), moved);
});

await check("a wire cannot be pulled back into its own block", async () => {
  await drag(middle(moved, 1), -150, 0);
  const now = await points("e.in1");
  assert.ok(now[1].x > now[0].x, JSON.stringify(now));
  await page.keyboard.press("Control+z");
  assert.deepEqual(await points("e.in1"), moved);
});

await check("a straight wire gets a detour", async () => {
  const straight = await points("x.in");
  assert.equal(straight.length, 2, JSON.stringify(straight));
  await drag(middle(straight, 0), 0, -50);
  const now = await points("x.in");
  assert.equal(now.length, 6);
  assert.equal(now[2].y, now[3].y);
  assert.equal(now[2].y, Math.round((straight[0].y - 50) / 5) * 5);
  assert.ok(rightAngled(now));
  // Dragged back, it is straight again.
  await drag(middle(now, 2), 0, 50);
  assert.deepEqual(await points("x.in"), straight);
  await page.keyboard.press("Control+z");
  await page.keyboard.press("Control+z");
});

let feedback;
await check("the feedback wire, which arrives from below or beside", async () => {
  const start = await points("e.in2"), pieces = start.slice(1).map((q, k) => ({ k, length: Math.abs(q.x - start[k].x), across: q.y === start[k].y }));
  const { k } = pieces.filter(p => p.across).sort((a, b) => b.length - a.length)[0];
  const at = start[k].y;
  await drag(middle(start, k), 0, 40);
  feedback = await points("e.in2");
  assert.ok(feedback.some((p, j) => j > 0 && p.y === Math.round((at + 40) / 5) * 5 && feedback[j - 1].y === p.y), JSON.stringify(feedback));
  assert.ok(rightAngled(feedback));
  assert.deepEqual([feedback[0], feedback.at(-1)], [start[0], start.at(-1)]);
});

await check("branches that share a piece move together", async () => {
  for (const to of ["view.in", "below.in"]) {      // first, a longer piece that they share
    const path = await points(to);
    await drag({ x: path[1].x, y: (path[1].y + 3 * path[2].y) / 4 }, 60, 0);
  }
  const all = () => Promise.all(["view.in", "below.in", "e.in2"].map(points));
  const [up, down, back] = await all();
  assert.deepEqual(up.slice(0, 2), down.slice(0, 2));
  await drag({ x: up[1].x - 6, y: up[0].y }, 0, 20);
  const [movedUp, movedDown, movedBack] = await all();
  assert.deepEqual(movedUp.slice(0, 3), movedDown.slice(0, 3));
  assert.equal(movedUp[2].y, up[0].y + 20);
  assert.deepEqual(movedUp.slice(0, 3), movedBack.slice(0, 3));      // it had moved along with the others
  await page.keyboard.press("Control+z");
  assert.deepEqual(await all(), [up, down, back]);
  feedback = back;
});

await check("copies keep the path", async () => {
  await select(["u", "e", "x"]);
  await page.keyboard.press("Control+c");
  await page.keyboard.press("Control+v");
  assert.deepEqual((await wire("e2.in1")).bends, (await wire("e.in1")).bends.map(x => x + 30));
  assert.deepEqual((await wire("e2.in2")).bends, (await wire("e.in2")).bends.map(x => x + 30));
  assert.equal((await wire("x2.in")).bends, undefined);
  await page.keyboard.press("Control+z");
});

await check("grouping keeps the paths inside", async () => {
  const wanted = (await wire("e.in2")).bends;
  await select(["e", "x"]);
  await page.keyboard.press("Control+g");
  const inner = await page.evaluate(async () => (await import("./model.js")).app.doc.blocks.find(b => b.type === "Subsystem").connections);
  assert.deepEqual(inner.find(c => c.to === "e.in2").bends, wanted);
  await page.keyboard.press("Control+z");
});

await check("Route automatically", async () => {
  const at = await onScreen(middle(await points("e.in1"), 1));
  await page.mouse.click(at.x, at.y);
  await page.getByRole("button", { name: "Route automatically" }).click();
  assert.deepEqual(await points("e.in1"), before);
  assert.equal(await page.getByRole("button", { name: "Route automatically" }).count(), 0);
  await page.locator("#undo").click();
  assert.deepEqual(await points("e.in1"), moved);
});

await check("a double-click still names the signal", async () => {
  await page.waitForTimeout(500);
  const at = await onScreen(middle(await points("e.in1"), 1));
  await page.mouse.dblclick(at.x, at.y);
  await page.locator(".name-box").fill("command");
  await page.keyboard.press("Enter");
  assert.equal((await wire("e.in1")).name, "command");
  assert.deepEqual(await points("e.in1"), moved);
});

await check("the file keeps the paths", async () => {
  await page.keyboard.press("Control+s");
  await page.waitForFunction(() => document.body.innerText.includes("Saved."));
  const text = readFileSync(file, "utf8");
  assert.ok(text.includes(`bends = [${moved[1].x}]`), text);
  await page.reload();
  await page.waitForSelector("path.wire");
  assert.deepEqual(await points("e.in1"), moved);
  assert.deepEqual(await points("e.in2"), feedback);
});

if (process.env.PICTURE) {
  await page.keyboard.press("Space");
  await page.screenshot({ path: process.env.PICTURE });
}
await browser.close();
